extends Node3D
## A small die-cast version of the box car. Keep the original footprint,
## slab sides, single-spoke wheels and the stock lamps and suspension.
const DRIVER := Vector3(-0.315, 0.485, 0.235)
const AXIS := Vector3(-0.315, 0.295, -0.205)
const PIVOT := Vector2(-0.13, -0.192)
const ARC := Vector2(0.085, PI - 0.085)
const STROKE := 0.46

var portable := false
var trim: Array[MeshInstance3D] = []
var car: Car
var paint: StandardMaterial3D
var cream := _finish(Color("#ffe9bb"), 0.12)
var rubber := _finish(Color("#20212a"), 0.04)
var ink := _finish(Color("#111621"), 0.2)
var chrome := _finish(Color("#d0cfbd"), 0.77)
var gold := _finish(Color("#ffac24"), 0.23)
var navy := _finish(Color("#275389"), 0.14)
var glazing := _finish(Color("#1f3849a8"), 0.16)
var wheel := Node3D.new()
var helmet := Node3D.new()
var windshield := ShaderMaterial.new()
var screen := MeshInstance3D.new()
var wiper := Node3D.new()
var front: MeshInstance3D
var sleeves: Array[MeshInstance3D] = []
var steer := 0.0
var head := Vector2.ZERO
var age := 1.4
var period := 3.0
var clock := 0.0
var flow := 0.0


func fit(target: Car, player := true) -> void:
	car = target
	name = "Classic"
	process_priority = 80
	var shell := car.get_node("Visuals")
	# Only the three boxes are direct children. Wheel pivots, lights and
	# contact shadows continue to belong to the car's original nodes.
	for child in shell.get_children():
		if child is MeshInstance3D and child.mesh is BoxMesh:
			child.hide()
	shell.add_child(self)
	# Supply a driver eye only for this car, never on the cached catalog entry.
	if player:
		var view := car.definition.duplicate() as CarDefinition
		view.driver_eye = DRIVER - Vector3.UP * car.visual_ground_offset()
		view.cockpit_pitch = -0.103
		view.cockpit_fov = 59.0
		car.cockpit_override = view
	paint = _finish(car.body_color, 0.19)
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.08
	glazing.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glazing.roughness = 0.095
	_shell()
	_cockpit()
	_windshield()
	if not player:
		age = fmod(absf(car.position.z), 2.0)


func remove_trim() -> void:
	for node in trim:
		node.free()
	for child in get_parent().get_children():
		if child is MeshInstance3D and child.mesh is BoxMesh:
			child.show()
	car.cockpit_override = null


func _finish(color: Color, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = 0.32
	return m


func _part(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = at
	mi.layers = Graphics.WATCHED_LAYER
	parent.add_child(mi)
	return mi


# Project the outside band of a subdivided box onto a rounded edge.
# The flat faces keep the Classic's simple outline under moving highlights.
func _box(parent: Node3D, size: Vector3, at: Vector3, m: Material, radius := 0.0) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	if radius <= 0.0:
		return _part(parent, box, at, m)
	box.subdivide_width = 3
	box.subdivide_height = 3
	box.subdivide_depth = 3
	var arrays := box.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var core := size * 0.5 - Vector3.ONE * radius
	for i in v.size():
		# Move the inner rows to the tangent points of the bevel.
		var p := v[i]
		for k in 3:
			if absf(p[k]) < size[k] * 0.49:
				p[k] = signf(p[k]) * core[k]
		var c := p.clamp(-core, core)
		n[i] = (p - c).normalized()
		v[i] = c + n[i] * radius
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	var rounded := ArrayMesh.new()
	rounded.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _part(parent, rounded, at, m)


func _ball(parent: Node3D, at: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 24
	sphere.rings = 12
	var part := _part(parent, sphere, at, m)
	part.scale = size
	return part


func _shell() -> void:
	_box(self, Vector3(1.7, 0.4, 4.1), Vector3.ZERO, paint, 0.054)
	_box(self, Vector3(1.46, 0.064, 1.96), Vector3(0, 0.644, 0.25), cream, 0.031)
	_box(self, Vector3(1.43, 0.051, 1.98), Vector3(0, 0.209, 0.25), rubber, 0.017)
	_box(self, Vector3(1.39, 0.405, 0.017), Vector3(0, 0.42, 1.194), glazing)
	_box(self, Vector3(1.51, 0.061, 0.298), Vector3(0, 0.231, -1.88), rubber, 0.023)
	_box(self, Vector3(1.08, 0.075, 0.022), Vector3(0, -0.024, -2.053), ink, 0.01)
	for side: float in [-1.0, 1.0]:
		for z: float in [-0.7, 1.19]:
			_box(self, Vector3(0.066, 0.415, 0.068), Vector3(side * 0.68, 0.42, z), paint, 0.018)
		_box(self, Vector3(0.013, 0.405, 1.87), Vector3(side * 0.687, 0.42, 0.249), glazing)
		_box(self, Vector3(0.037, 0.421, 0.048), Vector3(side * 0.686, 0.42, 0.65), rubber)
		_box(self, Vector3(0.054, 0.092, 0.047), Vector3(side * 0.723, 0.255, -0.57), rubber)
		_box(self, Vector3(0.143, 0.063, 0.018), Vector3(side * 0.78, 0.301, -0.532), chrome, 0.008)
		_box(self, Vector3(0.173, 0.093, 0.086), Vector3(side * 0.78, 0.301, -0.57), cream, 0.032)
		_box(self, Vector3(0.021, 0.042, 1.77), Vector3(side * 0.852, -0.124, 0.0), cream)
		_box(self, Vector3(1.59, 0.078, 0.071), Vector3(0, -0.11, side * 2.05), chrome, 0.025)
		_box(self, Vector3(0.38, 0.149, 0.029), Vector3(side * 0.59, 0.06, -2.052), ink, 0.013)
		_box(self, Vector3(0.336, 0.109, 0.03), Vector3(side * 0.61, 0.1, 2.052), rubber, 0.013)
		for z: float in [-1.226, 1.626]:
			_box(self, Vector3(0.14, 0.007, 2.0 * (2.0 - absf(z))), Vector3(side * 0.098, 0.201, z), cream)
		_box(self, Vector3(0.14, 0.007, 0.277), Vector3(side * 0.098, 0.263, -1.88), cream)
		_box(self, Vector3(0.14, 0.30, 0.008), Vector3(side * 0.098, 0, 2.049), cream)
	for tire in car.wheels:
		var side := -1.0 if tire.left else 1.0
		var offset := side * (tire.width * 0.5 + 0.002)
		var lip := TorusMesh.new()
		lip.inner_radius = 0.207
		lip.outer_radius = 0.252
		lip.rings = 28
		lip.ring_segments = 8
		var rim := _part(tire.spinner, lip, Vector3(offset, 0, 0), cream)
		rim.rotation.z = PI / 2.0
		trim.append(rim)
		trim.append(_ball(tire.spinner, Vector3(offset + side * 0.012, 0, 0), Vector3(0.042, 0.131, 0.131), gold))


func _cockpit() -> void:
	_box(self, Vector3(1.37, 0.092, 0.198), Vector3(0, 0.227, -0.592), rubber, 0.031)
	_box(self, Vector3(1.27, 0.023, 0.016), Vector3(0, 0.243, -0.493), cream)
	for side: float in [-1.0, 1.0]:
		_box(self, Vector3(0.389, 0.302, 0.105), Vector3(0.315 * side, 0.345, 0.47), rubber, 0.045)
		_box(self, Vector3(0.253, 0.103, 0.086), Vector3(0.315 * side, 0.508, 0.466), rubber, 0.039)
	# Short padded suit and two broad shoulder belts under the helmet.
	_box(self, Vector3(0.321, 0.176, 0.18), Vector3(DRIVER.x, 0.249, 0.30), navy, 0.062)
	for side: float in [-1.0, 1.0]:
		_box(self, Vector3(0.037, 0.161, 0.198), Vector3(DRIVER.x + side * 0.084, 0.262, 0.30), cream, 0.018)
		_ball(self, Vector3(DRIVER.x + side * 0.151, 0.264, 0.292), Vector3(0.108, 0.105, 0.122), navy)
	add_child(helmet)
	helmet.position = DRIVER + Vector3(0, -0.045, 0.074)
	_ball(helmet, Vector3.ZERO, Vector3(0.316, 0.316, 0.33), gold)
	_ball(helmet, Vector3(0, 0.006, -0.057), Vector3(0.307, 0.156, 0.272), ink)
	_ball(helmet, Vector3.ZERO, Vector3(0.069, 0.322, 0.337), cream)
	for side: float in [-1.0, 1.0]:
		_ball(helmet, Vector3(side * 0.147, 0.003, -0.032), Vector3(0.03, 0.053, 0.053), rubber)
		_ball(helmet, Vector3(side * 0.159, 0.003, -0.032), Vector3(0.013, 0.027, 0.027), chrome)
	_box(self, Vector3(0.118, 0.101, 0.303), Vector3(AXIS.x, 0.251, -0.362), rubber, 0.038)
	add_child(wheel)
	wheel.position = AXIS
	var rim := TorusMesh.new()
	rim.inner_radius = 0.112
	rim.outer_radius = 0.139
	_part(wheel, rim, Vector3.ZERO, rubber).rotation.x = PI / 2.0
	_box(wheel, Vector3(0.238, 0.025, 0.013), Vector3.ZERO, chrome)
	_box(wheel, Vector3(0.026, 0.12, 0.013), Vector3(0, -0.06, 0), chrome)
	_ball(wheel, Vector3.ZERO, Vector3(0.077, 0.077, 0.047), paint)
	_box(wheel, Vector3(0.018, 0.027, 0.031), Vector3(0, 0.126, 0), gold)
	for side: float in [-1.0, 1.0]:
		_ball(wheel, Vector3(side * 0.127, 0.013, 0.008), Vector3(0.07, 0.091, 0.101), cream)
		_ball(wheel, Vector3(side * 0.10, 0.005, 0.036), Vector3(0.039, 0.07, 0.045), cream)
		sleeves.append(_ball(self, Vector3.ZERO, Vector3.ONE, navy))


func _windshield() -> void:
	front = _box(self, Vector3(1.371, 0.40, 0.012), Vector3(0, 0.421, -0.704), glazing)
	# Rotate a local XZ plane upright. The drop shader uses the same
	# in-plane coordinates as the pivot on the outside of the glass.
	var pane := PlaneMesh.new()
	pane.size = Vector2(1.37, 0.4)
	windshield.shader = Graphics.shader("res://scripts/rain/droplets.gdshader", false, "PORTABLE_RAIN") if portable else preload("droplets.gdshader")
	windshield.set_shader_parameter("pivot", PIVOT)
	windshield.set_shader_parameter("arc", ARC)
	windshield.set_shader_parameter("stroke", STROKE)
	windshield.set_shader_parameter("reach", Vector2(0.057, 0.365))
	screen.mesh = pane
	screen.material_override = windshield
	screen.rotation.x = -PI / 2.0
	screen.position = Vector3(0, 0.421, -0.71)
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)
	add_child(wiper)
	wiper.position = Vector3(PIVOT.x, 0.421 + PIVOT.y, -0.724)
	_box(wiper, Vector3(0.365, 0.009, 0.009), Vector3(0.183, 0, 0), rubber)
	_box(wiper, Vector3(0.31, 0.019, 0.014), Vector3(0.212, 0, 0), ink)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() as ChaseCamera
	var inside := cam != null and cam.target == car and cam.is_inside() and not cam.looking_back
	front.visible = not inside
	screen.visible = inside
	helmet.visible = not inside
	paint.albedo_color = car.body_color
	steer = lerpf(steer, clampf(-car.steer_angle * 6.0, -1.35, 1.35), 1.0 - exp(-delta * 21.0))
	wheel.rotation.z = steer
	head = head.lerp(Vector2(0.21 * car.input_brake, steer * 0.33), 1.0 - exp(-delta * 6.0))
	helmet.rotation = Vector3(-head.x, head.y, -head.y * 0.46)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var shoulder := Vector3(DRIVER.x + side * 0.162, 0.262, 0.31)
		var wrist := wheel.transform * Vector3(side * 0.127, 0.013, 0.044)
		var basis := Basis.looking_at(wrist - shoulder)
		var size := Vector3(0.092, 0.09, shoulder.distance_to(wrist) + 0.101)
		sleeves[i].transform = Transform3D(basis.scaled_local(size), shoulder.lerp(wrist, 0.5))
	clock += delta
	age += delta
	var air := smoothstep(0.0, 50.0, car.speed)
	flow += delta * (0.091 * air - 0.005)
	if age > 2.0 * STROKE + lerpf(3.4, 1.25, air):
		period = age
		age = 0.0
	if cam != null and cam.target == car and (age == 0.0 or (age >= STROKE and age - delta < STROKE)):
		get_tree().call_group(&"rain_audio", &"wipe", STROKE)
	wiper.rotation.z = lerpf(ARC.x, ARC.y, 0.5 - 0.5 * cos(PI * minf(2.0, age / STROKE)))
	if inside:
		windshield.set_shader_parameter("cycle", Vector4(age, period, clock, flow))
		windshield.set_shader_parameter("air", air)
