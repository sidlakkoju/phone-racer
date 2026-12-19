extends Node
## Scene-tree side of Ultra RT. Only value data crosses to the render thread.
## Keep one effect on the active camera, out of the mirror and probe viewports.

const Effect := preload("effect.gd")
const Track := preload("track.gd")
const Cars := preload("cars.gd")

var drive: DriveScene
var effect := Effect.new()
var car_meshes := Cars.new()
var source: Camera3D
var saved: Compositor
var applied: Compositor
var signature := []
var nodes: Array[Node3D] = []
var offsets: Array[Transform3D] = []
var batches := []
var collected := false


func start(scene: DriveScene) -> void:
	drive = scene
	name = "RayTracing"
	process_priority = 96


func _fixed(vertices: PackedVector3Array, indices: PackedInt32Array, base: Color, kind: int, poses: Array[Transform3D]) -> void:
	if vertices.size() >= 3 and not poses.is_empty():
		batches.append([vertices, indices, base, kind, poses])


func _moving(vertices: PackedVector3Array, indices: PackedInt32Array, base: Color, kind: int, node: Node3D, offset: Transform3D) -> void:
	if vertices.size() >= 3:
		batches.append([vertices, indices, base, kind])
		nodes.append(node)
		offsets.append(offset)


func _detach() -> void:
	if is_instance_valid(source) and source.compositor == applied:
		source.compositor = saved
	source = null
	applied = null
	saved = null


func _process(_delta: float) -> void:
	var eye := drive.view_3d().get_camera_3d()
	if eye == null:
		return
	var cut := eye != source
	if cut:
		_detach()
		source = eye
		saved = eye.compositor
		applied = Compositor.new()
		var passes: Array[CompositorEffect] = [effect]
		if saved != null:
			passes.append_array(saved.compositor_effects)
		applied.compositor_effects = passes
		eye.compositor = applied

	# Wait until the track and all its static batches have entered the tree.
	var fixed := []
	if not collected:
		Track.new().collect(drive, _fixed)
		fixed = batches
		batches = []
		collected = true
	var cars := drive._marking_cars()
	var id := []
	for car: Car in cars:
		id.append([car.get_node_or_null("Visuals"), car.body_color, car._finish_watched])
	var rebuild := signature != id
	if rebuild:
		signature = id
		nodes.clear()
		offsets.clear()
		for car: Car in cars:
			car_meshes.collect(car, _moving)
	var transforms: Array[Transform3D] = []
	for i in nodes.size():
		if not is_instance_valid(nodes[i]):
			signature = []
			return
		transforms.append(nodes[i].get_global_transform_interpolated() * offsets[i])
	var light := drive.lighting()
	var sun := light.sun
	var direction := sun.global_basis.z.normalized()
	var sky: String = light.preset.key
	var state := PackedFloat32Array([
		direction.x, direction.y, direction.z, sun.light_energy if sun.visible else 0.0,
		sun.light_color.r, sun.light_color.g, sun.light_color.b, float(sky == "rain"),
		float(sky == "night"), float(sky == "golden"), float(eye == drive.camera and drive.camera.is_inside()), 0.0,
	])
	RenderingServer.call_on_render_thread(effect.sync.bind(fixed, batches, rebuild, transforms, state, cut))
	batches = []


func _exit_tree() -> void:
	_detach()
	RenderingServer.call_on_render_thread(effect.release)
