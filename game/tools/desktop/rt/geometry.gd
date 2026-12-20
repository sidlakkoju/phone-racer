extends RefCounted
## Render-thread acceleration structures. Share one triangle buffer and BLAS
## between all placements of a mesh. Only the transforms of moving parts change.

const INPUT := RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT | RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT
# Inline queries use no hit shaders. Godot 4.8 still checks for a nonempty
# range on every instance. Encode one unused record at offset zero.
const QUERY_RANGE := 1 << 32
const STRIDE := 32

var rd: RenderingDevice
var tlas: RID
var materials: RID
var instances: Array[RDAccelerationStructureInstance] = []
var fixed_count := 0
var fixed_data := PackedByteArray()
var fixed_handles: Array[RID] = []
var car_handles: Array[RID] = []


func _build(vertices: PackedVector3Array, indices: PackedInt32Array, handles: Array[RID], attributes: PackedVector2Array, leaves: bool) -> Array:
	var g := RDAccelerationStructureGeometry.new()
	g.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	g.vertex_count = vertices.size()
	g.vertex_stride = 12
	g.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	var data := vertices.to_byte_array()
	if not attributes.is_empty():
		# The last two floats are UVs on branches or octahedral normals
		# on glass. Only branches require an any-hit transparency test.
		if attributes.size() != vertices.size() or (leaves and indices.is_empty()):
			return []
		if leaves:
			g.flags = 0
		g.vertex_stride = 20
		data.resize(vertices.size() * 20)
		for i in vertices.size():
			var p := vertices[i]
			data.encode_float(i * 20, p.x)
			data.encode_float(i * 20 + 4, p.y)
			data.encode_float(i * 20 + 8, p.z)
			data.encode_float(i * 20 + 12, attributes[i].x)
			data.encode_float(i * 20 + 16, attributes[i].y)
	g.vertex_buffer = rd.vertex_buffer_create(data.size(), data, INPUT)
	if not g.vertex_buffer.is_valid():
		return []
	handles.append(g.vertex_buffer)
	var vertex_address := rd.buffer_get_device_address(g.vertex_buffer)
	if vertex_address == 0:
		return []
	var index_address := 0
	if not indices.is_empty():
		g.index_count = indices.size()
		g.index_buffer = rd.index_buffer_create(indices.size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, indices.to_byte_array(), false, INPUT)
		if not g.index_buffer.is_valid():
			return []
		handles.append(g.index_buffer)
		index_address = rd.buffer_get_device_address(g.index_buffer)
		if index_address == 0:
			return []
	var blas := rd.blas_create([g], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	if not blas.is_valid():
		return []
	handles.append(blas)
	if rd.blas_build(blas) != OK:
		return []
	return [blas, vertex_address, index_address]


func _add(groups: Array, moving: bool, table: PackedByteArray) -> bool:
	var meshes := {}
	var handles := car_handles if moving else fixed_handles
	var start := table.size()
	table.resize(start + STRIDE * groups.size())
	for i in groups.size():
		var group: Array = groups[i]
		var attributes: PackedVector2Array = group[5]
		var kind: int = group[3]
		var leaves := kind == 1 and not attributes.is_empty()
		var key := [group[0], group[1], attributes, leaves]
		if not meshes.has(key):
			meshes[key] = _build(group[0], group[1], handles, attributes, leaves)
		var surface: Array = meshes[key]
		if surface.is_empty():
			return false
		var base: Color = group[2]
		var row := start + i * STRIDE
		table.encode_float(row, base.r)
		table.encode_float(row + 4, base.g)
		table.encode_float(row + 8, base.b)
		# Material 11 is the interpolated variant of glass (7).
		table.encode_float(row + 12, 11 if moving and not attributes.is_empty() else kind)
		table.encode_s64(row + 16, surface[1])
		table.encode_s64(row + 24, surface[2])
		for pose: Transform3D in ([Transform3D.IDENTITY] if moving else group[4]):
			var instance := RDAccelerationStructureInstance.new()
			instance.blas = surface[0]
			instance.transform = pose
			instance.mask = 8 if moving else (4 if kind == 1 else (2 if kind == 2 else 1))
			instance.id = row / STRIDE
			instance.hit_sbt_range = QUERY_RANGE
			instances.append(instance)
	return true


func update(fixed: Array, cars: Array, rebuild: bool, poses: Array[Transform3D]) -> bool:
	if not fixed.is_empty():
		if not _add(fixed, false, fixed_data):
			return false
		fixed_count = instances.size()
		rebuild = true
	if rebuild:
		_release_grid()
		var data := fixed_data.duplicate()
		if not _add(cars, true, data) or data.is_empty():
			return false
		materials = rd.storage_buffer_create(data.size(), data)
		if not materials.is_valid():
			return false
		tlas = rd.tlas_create(instances.size(), RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	if not tlas.is_valid() or poses.size() + fixed_count != instances.size():
		return false
	for i in poses.size():
		instances[fixed_count + i].transform = poses[i]
	return rd.tlas_build(tlas, instances) == OK


func _free(handles: Array[RID]) -> void:
	while not handles.is_empty():
		var handle: RID = handles.pop_back()
		if handle.is_valid():
			rd.free_rid(handle)


func _release_grid() -> void:
	if tlas.is_valid():
		rd.free_rid(tlas)
		tlas = RID()
	if materials.is_valid():
		rd.free_rid(materials)
		materials = RID()
	instances.resize(fixed_count)
	_free(car_handles)


func release() -> void:
	_release_grid()
	_free(fixed_handles)
	instances.clear()
