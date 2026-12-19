extends SubViewport

## Isolated product view. Only created while using the full-size console.
## Reuse the imported meshes, hinges and motion logic without a second Car.
const SHADER := preload("res://scripts/car/roadster_studio.gdshader")
const CUTAWAY := ["drive_unit", "copv_", "battery_pack", "plumbing", "thruster_rear", "caliper_"]
const FOCUS := Vector3(0, 0.61, 0)

var camera := Camera3D.new()
var model: Node3D
var _parts := {}
var _headlights := 0.0
var yaw := 1.12
var pitch := 0.19
var target_yaw := yaw
var target_pitch := pitch
var _materials := {}
var _components: Array[MeshInstance3D] = []
var _anchors := {}
var _gold := StandardMaterial3D.new()


func build(car: Car) -> void:
	size = Vector2i(1280, 600)
	own_world_3d = true
	transparent_bg = true
	gui_disable_input = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	msaa_3d = Viewport.MSAA_2X
	camera.fov = 19.5
	add_child(camera)
	model = car.definition.model_scene().instantiate()
	add_child(model)
	CarModel.apply_trim(model, car.definition.trim)
	# Match the fitted wheel and brake geometry in the studio.
	for w in car.wheels:
		var wheel := w.spinner.find_child("wheel_*", false, false)
		for part in [wheel, w.spinner.find_child("disc_*", false, false), w.steered.find_child("caliper_*", false, false)]:
			if part == null:
				continue
			var copy := model.find_child(part.name, true, false) as MeshInstance3D
			if part == wheel:
				part = Car.Rims.active(w)
			copy.mesh = part.mesh
			copy.basis = part.basis
	# Follow the real model, including any in-flight animation. Avoid
	# stepping the fan, hinges or aero a second time in the preview.
	for node in model.find_children("*", "Node3D", true, false):
		var extras: Dictionary = node.get_meta("extras", {})
		if extras.has("open_axis") or extras.has("deploy_m") or extras.has("spin_axis_blender"):
			_parts[node] = car.model().scene.get_node(model.get_path_to(node))
	_gold.albedo_color = Color("bb884b", 0.38)
	_gold.emission_enabled = true
	_gold.emission = Color("170e05")
	_gold.metallic = 0.55
	_gold.roughness = 0.42
	_gold.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_gold.no_depth_test = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -55, 0)
	light.light_energy = 2.0
	add_child(light)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var key := String(mesh.name)
		var id := CarPicker.owner_of(mesh, model)
		if key in CarPicker.ANCHORS.get(id, []):
			if not _anchors.has(id):
				_anchors[id] = []
			_anchors[id].append(mesh)
		if CarModel._named(key, CUTAWAY):
			_components.append(mesh)
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i)
			mesh.set_surface_override_material(i, _finish(material.resource_name))
	update_view(car, 0, false)


func _finish(key: String) -> ShaderMaterial:
	if _materials.has(key):
		return _materials[key]
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	var shine := 0.09
	match key:
		"paint":
			shine = 1.0
		"glass", "glass_ws":
			shine = 0.27
		"rim", "rim_face", "rim_edge", "aluminium", "titanium", "wheel_frame", "wheel_gold", "silver_dark":
			shine = 0.72
		"carbon", "gloss_black", "rim_disc", "metal_dark":
			shine = 0.27
		"light_tail":
			mat.set_shader_parameter("lamp", Color("ff1611"))
		"lens":
			mat.set_shader_parameter("lamp", Color("f5faff"))
	mat.set_shader_parameter("grid", key in ["paint", "glass", "glass_ws"])
	mat.set_shader_parameter("finish", shine)
	_materials[key] = mat
	return mat


func update_view(car: Car, delta: float, xray: bool) -> void:
	for part: Node3D in _parts:
		var source: Node3D = _parts[part]
		part.transform = source.transform
	_headlights = car.model().actuators.state("headlight")
	for mesh in _components:
		mesh.material_override = _gold if xray else null
	if _materials.has("light_head"):
		_materials.light_head.set_shader_parameter("lamp", Color.WHITE * _headlights)
	render_target_update_mode = SubViewport.UPDATE_ONCE
	var k := 1.0 - exp(-delta * 9)
	yaw = lerp_angle(yaw, target_yaw, k)
	pitch = lerpf(pitch, target_pitch, k)
	var direction := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var distance := 8.7 + smoothstep(0.22, 1.3, pitch) * (0.9 + 6.9 * absf(cos(yaw)))
	camera.look_at_from_position(FOCUS + direction * distance, FOCUS)


func drag(by: Vector2) -> void:
	yaw = wrapf(yaw - by.x * 0.009, -PI, PI)
	pitch = clampf(pitch + by.y * 0.006, 0.03, 1.39)
	target_pitch = pitch
	target_yaw = yaw


func pins(bounds: Rect2) -> Dictionary:
	var result := {}
	for id: String in _anchors:
		if id == "door_r" and sin(yaw) >= 0 or id == "door_l" and sin(yaw) < 0:
			continue
		var nearest := Vector3.ZERO
		var dist := INF
		for mesh: MeshInstance3D in _anchors[id]:
			var p := mesh.global_transform * mesh.get_aabb().get_center()
			var d := camera.position.distance_squared_to(p)
			if d < dist:
				nearest = p
				dist = d
		result[id] = bounds.position + camera.unproject_position(nearest) * bounds.size / Vector2(size)
	return result


func _screen(p: Vector3, bounds: Rect2) -> Vector2:
	return bounds.position + camera.unproject_position(p) * bounds.size / Vector2(size)


func lighting(canvas: Node2D, bounds: Rect2) -> void:
	# The two small headlamp apertures and the continuous rear light bar.
	# Project their spill along the car's axis so it follows the orbit.
	var rear := cos(yaw) < 0
	var tint := Color("ff180a") if rear else Color("eff6ff")
	var strength := smoothstep(0, 0.32, absf(cos(yaw))) * (1.0 if rear else _headlights)
	if strength <= 0.01:
		return
	var left := _screen(Vector3(-0.8, 0.84, 2.2), bounds)
	var right := _screen(Vector3(0.8, 0.84, 2.2), bounds)
	if rear:
		for i in range(8, 0, -1):
			canvas.draw_line(left, right, Color(tint, 0.09 * strength), 6.0 * i, true)
	for side in [-1, 1]:
		var p := Vector3(0.60 * side, 0.59, -1.95)
		if rear:
			p = Vector3(0.78 * side, 0.84, 2.2)
		var a := _screen(p, bounds)
		var b := _screen(p + Vector3(0, -0.2, 1.9 if rear else -2.0), bounds)
		var normal := (b - a).normalized().orthogonal()
		for i in range(8, 0, -1):
			var w := normal * i
			var col := Color(tint, strength * (0.027 if rear else 0.065))
			var clear := Color(tint, 0)
			canvas.draw_polygon(PackedVector2Array([a - w, a + w, b + w * 6, b - w * 6]),
				PackedColorArray([col, col, clear, clear]))
