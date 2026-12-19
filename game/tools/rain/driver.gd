extends Node3D
## Motion in shell space, independent of the driving camera. Keep the neck
## and shoulder joints together when the harness takes load under braking.

const Gloves := preload("gloves.gd")
const WAIST := Vector3(0.0, 0.475, -0.055)
const NECK := Vector3(0.0, 0.808, -0.012)
const IVORY := Color("#f7f4ea")
const INK := Color("#0c1119")
const TEAL := Color("#095162")
const GOLD := Color("#df8834")
const CLOTH := Color("#1d2630")
const STEPS := 64
var surface := SurfaceTool.new()
var model: CarModel
var car: Car
var helmet: MeshInstance3D
var torso: MeshInstance3D
var arms: Gloves
var last_velocity := Vector3.ZERO
var load_g := Vector3.ZERO
var glance := 0.0
var breath := 0.0
var rs := false


func fit(target: Car) -> void:
	name = "Pilot"
	car = target
	model = car.model()
	rs = car.definition.id == "gt3rs"
	model.scene.add_child(self)
	# Seat position relative to each GLB's origin, including model offset.
	position = Vector3(-0.344, 0.058, 0.344) if rs else Vector3(-0.409, 0.0, 0.428)
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_helmet()
	helmet = _finish(0.19, 0.28)
	helmet.name = "Helmet"
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_suit()
	torso = _finish(0.64, 0.0)
	torso.name = "Harness"
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_seated()
	_finish(0.71, 0.0).name = "Lap"
	arms = Gloves.new()
	arms.fit(self, car)
	process_physics_priority = 90
	process_priority = 90
	last_velocity = car.linear_velocity
	_process(0.0)
	_physics_process(0.0)


func _process(_delta: float) -> void:
	# The cockpit camera is inside the helmet. Hide it before each cut,
	# including frames that render without a physics tick.
	helmet.visible = not model.interior_view
	torso.visible = helmet.visible


func _physics_process(delta: float) -> void:
	var dv := car.linear_velocity - last_velocity
	last_velocity = car.linear_velocity
	# Reset the pose on teleport or rewind, skipping discontinuous impulses.
	if delta <= 0.0 or dv.length() > 5.0:
		load_g = Vector3.ZERO
		glance = 0.0
	else:
		var g := (car.global_basis.inverse() * dv / (delta * 9.81)).limit_length(2.0)
		load_g = load_g.lerp(g, 1.0 - exp(-delta * 11.0))
		var lead := car.angular_velocity.y * 0.31 - car.steer_angle * 0.82
		lead *= smoothstep(0.5, 7.0, car.speed)
		glance = lerpf(glance, clampf(lead, -0.4, 0.4), 1.0 - exp(-delta * 7.0))
	breath = fmod(breath + 1.65 * delta, TAU)
	var lift := sin(breath) * 0.0028 - load_g.y * 0.007
	var spine := Basis.from_euler(Vector3(-0.053 * load_g.z, glance * 0.21, load_g.x * 0.043))
	torso.transform = Transform3D(spine, WAIST - spine * WAIST + Vector3.UP * lift)
	var head := Basis.from_euler(Vector3(-load_g.z * 0.055, glance, load_g.x * 0.023))
	helmet.transform = torso.transform * Transform3D(head, NECK - head * NECK)
	arms.pose(torso.transform, load_g, delta)


func _finish(roughness: float, metal: float) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	material.metallic = metal
	surface.set_material(material)
	surface.generate_normals()
	surface.index()
	var part := MeshInstance3D.new()
	part.layers = Graphics.WATCHED_LAYER
	part.visibility_range_end = 24.0
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.mesh = surface.commit()
	add_child(part)
	return part


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	if rs and tint == TEAL:
		tint = Color("#2158af")
	elif rs and tint == GOLD:
		tint = Color("#b5d2ec")
	surface.set_color(tint)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(p)


func _helmet() -> void:
	# Horizontal sections of the chin guard, wraparound lens, brow and crown.
	# Dimensions are height, half-width, forward reach and rearward reach.
	const RINGS := [
		Vector4(0.795, 0.087, 0.136, 0.076), Vector4(0.804, 0.100, 0.168, 0.091),
		Vector4(0.814, 0.105, 0.181, 0.102), Vector4(0.855, 0.115, 0.175, 0.121),
		Vector4(0.873, 0.119, 0.163, 0.126), Vector4(0.895, 0.122, 0.156, 0.131),
		Vector4(0.906, 0.124, 0.163, 0.135), Vector4(0.949, 0.128, 0.160, 0.139),
		Vector4(0.994, 0.124, 0.150, 0.137), Vector4(1.002, 0.122, 0.142, 0.136),
		Vector4(1.013, 0.120, 0.137, 0.134), Vector4(1.045, 0.111, 0.117, 0.126),
		Vector4(1.076, 0.093, 0.095, 0.111), Vector4(1.099, 0.066, 0.062, 0.083),
		Vector4(1.113, 0.035, 0.022, 0.044), Vector4(1.118, 0.0, -0.010, 0.010)]
	var previous: Array[Vector3] = []
	for row in RINGS.size():
		var section: Vector4 = RINGS[row]
		var ring: Array[Vector3] = []
		for i in STEPS:
			var a := TAU * i / STEPS
			var z := (section.w - section.z - cos(a) * (section.w + section.z)) * 0.5
			ring.append(Vector3(section.y * sin(a), section.x, z))
		if row > 0:
			for i in STEPS:
				var j := (i + 1) % STEPS
				var col := mini(i, STEPS - i - 1)
				var tint := _finish_color(row, col)
				_quad(previous[i], previous[j], ring[j], ring[i], tint)
		previous = ring
	for side in [-1.0, 1.0]:
		var pivot := Vector3(side * 0.126, 0.951, -0.008)
		_oval(pivot, Vector3(0.005, 0.024, 0.024), INK)
		_oval(pivot + Vector3.RIGHT * side * 0.004, Vector3(0.003, 0.015, 0.015), GOLD)
		_oval(pivot + Vector3.RIGHT * side * 0.006, Vector3(0.002, 0.009, 0.009), INK)


func _finish_color(row: int, col: int) -> Color:
	if row <= 2 or (row == 4 and col in [0, 2, 6, 8]):
		return INK
	if row >= 6 and row <= 9 and col < 15:
		if row == 6 or row == 9 or col == 14:
			return INK
		# Blue smoke at the front, purple tint at the edges of the shield.
		return Color("#112f40").lerp(Color("#432a52"), pow(col / 14.0, 2.0))
	if row == 3 and col > 9:
		return TEAL
	if row == 10 and col < 15:
		return GOLD
	var stripe := mini(col, STEPS / 2 - col - 1)
	if stripe < 2:
		return TEAL
	if stripe == 2:
		return GOLD
	return IVORY


# Keep the pelvis and knees fixed against the seat even while the
# harness allows the upper body to move under lateral load.
func _seated() -> void:
	_oval(Vector3(0, 0.423, -0.068), Vector3(0.192, 0.109, 0.134), CLOTH)
	for side: float in [-1.0, 1.0]:
		var hip := Vector3(0.094 * side, 0.421, -0.064)
		var knee := Vector3(0.128 * side, 0.446, -0.454)
		var foot := Vector3(0.084 * side, 0.155, -0.708)
		_oval(hip.lerp(knee, 0.46), Vector3(0.092, 0.098, 0.244), CLOTH, Basis.looking_at(knee - hip))
		_oval(knee, Vector3(0.079, 0.084, 0.086), INK)
		_oval(knee.lerp(foot, 0.5), Vector3(0.070, 0.070, 0.235), CLOTH, Basis.looking_at(foot - knee))
		_oval(Vector3(0.137 * side, 0.516, -0.142), Vector3(0.042, 0.017, 0.114), TEAL, Basis(Vector3.UP, side * 0.95))
	_oval(Vector3(0, 0.526, -0.203), Vector3(0.061, 0.039, 0.016), INK)
	_oval(Vector3(0, 0.529, -0.217), Vector3(0.025, 0.025, 0.009), Color("#ac2517"))


func _suit() -> void:
	_oval(Vector3(0, 0.58, -0.066), Vector3(0.178, 0.237, 0.119), CLOTH)
	_oval(Vector3(0, 0.737, -0.043), Vector3(0.245, 0.075, 0.109), CLOTH)
	_oval(Vector3(0, 0.796, 0), Vector3(0.087, 0.087, 0.103), INK)
	for side in [-1.0, 1.0]:
		_harness(side)


func _harness(side: float) -> void:
	const STRAP := [
		Vector3(0.048, 0.479, -0.195), Vector3(0.085, 0.676, -0.172),
		Vector3(0.094, 0.746, -0.16), Vector3(0.106, 0.79, -0.131),
		Vector3(0.12, 0.81, -0.086), Vector3(0.125, 0.811, -0.04),
		Vector3(0.125, 0.788, 0.073)]
	var width := Vector3.RIGHT * 0.03
	for i in STRAP.size() - 1:
		var a: Vector3 = STRAP[i] * Vector3(side, 1, 1)
		var b: Vector3 = STRAP[i + 1] * Vector3(side, 1, 1)
		_quad(a - width, a + width, b + width, b - width, TEAL)
		_quad(a + width, a + width * 1.14, b + width * 1.14, b + width, GOLD)
		_quad(a - width * 1.14, a - width, b - width, b - width * 1.14, GOLD)

	# Slotted adjuster against the chest webbing.
	var center := Vector3(0.084 * side, 0.685, -0.177)
	var edge := Vector3.RIGHT * 0.0325
	var up := Vector3.UP * 0.019
	for k: float in [-1.0, 1.0]:
		var a := center + k * up
		var b := a + Vector3.UP * 0.005
		_quad(a - edge, a + edge, b + edge, b - edge, IVORY)
		a = center + k * edge
		b = a + Vector3.RIGHT * 0.005
		_quad(a - up, b - up, b + up, a + up, IVORY)


func _oval(center: Vector3, radii: Vector3, color: Color, rotation := Basis.IDENTITY) -> void:
	var previous: Array[Vector3] = []
	for row in 11:
		var angle := PI * (row / 10.0 - 0.5)
		var ring: Array[Vector3] = []
		for i in 16:
			var p := Vector3(0, sin(angle), -cos(angle)).rotated(Vector3.DOWN, TAU * i / 16.0)
			ring.append(center + rotation * (p * radii))
		if row > 0:
			for i in 16:
				var j := (i + 1) % 16
				_quad(previous[i], previous[j], ring[j], ring[i], color)
		previous = ring
