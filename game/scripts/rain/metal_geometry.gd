extends RefCounted
## One immutable triangle mesh per model. Only the car's transform and paint
## change between frames. Each triangle has one material ID for the Metal hit.

const Cars := preload("res://scripts/rain/ray_cars.gd")
const GROUND := 2

var _cars := {}


class MeshData:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var kinds := PackedInt32Array()

	func append(points: PackedVector3Array, faces: PackedInt32Array, kind: int, pose: Transform3D) -> void:
		if faces.is_empty():
			return
		var start := vertices.size()
		vertices.append_array(pose * points)
		if start != 0:
			for i in faces.size():
				faces[i] += start
		indices.append_array(faces)
		var materials := PackedInt32Array()
		materials.resize(faces.size() / 3)
		materials.fill(kind)
		kinds.append_array(materials)

	func result() -> Array:
		if indices.is_empty():
			return []
		var data := [vertices, indices, kinds]
		data.make_read_only()
		return data


func car_key(car: Car) -> String:
	var def := car.definition
	if def == null:
		return ""
	# This key may be read every frame. Use the instantiated model instead
	# of checking the filesystem for the optional HD asset.
	var model := car.model()
	var file := model.scene.scene_file_path if model != null else ""
	var key := def.id + "|" + file + "|" + def.trim
	# White is a finish on the factory GT3 RS mesh.
	return key + "|" + ("stock" if car.rim_style == "white" else car.rim_style)


func car_mesh(car: Car) -> Array:
	if not car.visuals or car.definition == null or not car.is_inside_tree():
		return []
	var key := car_key(car)
	if not _cars.has(key):
		# Use factory ride height and straight wheels even when enabled mid-turn.
		# Never cache a pose from the first car's suspension or spinning wheels.
		var hubs := {}
		for wheel in car.wheels:
			var centre := Vector3(wheel.mount.x, car.visual_ground_offset() + wheel.radius, wheel.mount.z)
			hubs[wheel.spinner] = Transform3D(Basis.IDENTITY, centre)
			hubs[wheel.steered] = hubs[wheel.spinner]
		var mesh := MeshData.new()
		var source := Cars.new()
		source.compact = true
		source.collect(car, _part.bind(car, hubs, mesh))
		var data := mesh.result()
		if data.is_empty():
			return []
		_cars[key] = data
	return _cars[key]


func _part(points: PackedVector3Array, faces: PackedInt32Array, _color: Color, kind: int,
		frame: Node3D, offset: Transform3D, car: Car, hubs: Dictionary, mesh: MeshData) -> void:
	var pose: Transform3D
	var model := car.model()
	if hubs.has(frame):
		pose = hubs[frame]
	elif hubs.has(frame.get_parent()):
		# Classic emits the tire and spoke in their own local frames.
		pose = hubs[frame.get_parent()] * frame.transform
	elif model != null:
		pose = model.global_transform.affine_inverse() * frame.global_transform
		pose.origin.y += model.rest_y
	else:
		pose = car.global_transform.affine_inverse() * frame.global_transform
	mesh.append(points, faces, kind, pose * offset)


func road_mesh(track: RaceTrack) -> Array:
	if track.surfaces == null or not track.surfaces.is_inside_tree():
		return []
	var mesh := MeshData.new()
	for part in ["Road", "PitLane"]:
		var node := track.surfaces.get_node_or_null(part) as MeshInstance3D
		if node == null or node.mesh == null:
			continue
		for surface in node.mesh.get_surface_count():
			var arrays := node.mesh.surface_get_arrays(surface)
			mesh.append(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], GROUND, node.global_transform)
	return mesh.result()
