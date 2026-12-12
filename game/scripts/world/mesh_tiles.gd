class_name MeshTiles
extends RefCounted


## With a pacer (the web build), the work is spread over frames; callers await it.
static func build(name: String, arrays: Array, material: Material, tile: float, pacer: BuildPacer = null) -> Node3D:
	var root := Node3D.new()
	root.name = name
	var parts: Array[Array] = await split(arrays, tile, pacer)
	for i in parts.size():
		if pacer != null and pacer.due():
			await pacer.frame()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[i])
		mesh.surface_set_material(0, material)
		var mi := MeshInstance3D.new()
		mi.name = "%s%d" % [name, i]
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


static func split(arrays: Array, tile: float, pacer: BuildPacer = null) -> Array[Array]:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var tiles := NativeMeshTiles.new()
	while not tiles.partition(verts, idx, tile):
		if pacer != null and pacer.due():
			await pacer.frame()
	var out: Array[Array] = []
	for k in tiles.tile_count():
		if pacer != null and pacer.due():
			await pacer.frame()
		var part := []
		part.resize(Mesh.ARRAY_MAX)
		part[Mesh.ARRAY_INDEX] = tiles.next_indices(idx)
		for a in Mesh.ARRAY_MAX:
			if a == Mesh.ARRAY_INDEX or arrays[a] == null:
				continue
			if arrays[a] is PackedVector3Array:
				part[a] = tiles.gather3(arrays[a])
			elif arrays[a] is PackedVector2Array:
				part[a] = tiles.gather2(arrays[a])
			else:
				part[a] = _gather(arrays[a], tiles.source_vertices(), 4 if a == Mesh.ARRAY_TANGENT else 1)
			if pacer != null and pacer.due():
				await pacer.frame()
		out.append(part)
	return out


static func _gather(src: Variant, used: PackedInt32Array, stride: int) -> Variant:
	var dst: Variant = src.duplicate()
	dst.resize(used.size() * stride)
	for i in used.size():
		for s in stride:
			dst[i * stride + s] = src[used[i] * stride + s]
	return dst
