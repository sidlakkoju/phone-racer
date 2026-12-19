extends Node3D
## Motion in shell space, independent of the driving camera. Keep the neck
## and shoulder joints together when the harness takes load under braking.

const Helmet := preload("helmet.gd")
const Gloves := preload("gloves.gd")
const WAIST := Vector3(0.0, 0.475, -0.055)
const NECK := Vector3(0.0, 0.803, -0.043)
const INK := Color("#0d0e12")
const WEBBING := Color("#35393c")
const EDGE := Color("#181a1c")
const CLOTH := Color("#202329")
const BUCKLE := Color("#747878")

# The body meshes never deform. Reuse them across races and car swaps,
# while the animated nodes and IK remain local to each car.
static var _harness_mesh: ArrayMesh
static var _lap_mesh: ArrayMesh
var surface: SurfaceTool
var compact := Graphics.web() or Graphics.mobile()
var model: CarModel
var car: Car
var helmet: MeshInstance3D
var torso: MeshInstance3D
var arms: Gloves
var last_velocity := Vector3.ZERO
var load_g := Vector3.ZERO
var glance := 0.0
var breath := 0.0
var head_g := Vector3.ZERO


## Build each piece once behind the iOS launch screen. No dummy car,
## lights or animation nodes need to enter the scene tree.
static func prewarm() -> void:
	Helmet.new().build()
	var hands := Gloves.new()
	hands.build_meshes(false)
	hands.build_meshes(true)
	hands.free()
	var suit := new()
	suit._build_suit()
	suit.free()


func _build_suit() -> void:
	if _harness_mesh == null:
		surface = SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_uv(Vector2(Gloves.PanelType.JACKET, 0))
		_suit()
		_harness_mesh = _finish()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_seated()
		_lap_mesh = _finish()
		surface = null


func fit(target: Car) -> void:
	name = "Pilot"
	car = target
	model = car.model()
	var rs := car.definition.id == "gt3rs"
	model.scene.add_child(self)
	# Seat position relative to each GLB's origin, including model offset.
	position = Vector3(-0.344, 0.058, 0.344) if rs else Vector3(-0.409, 0.0, 0.428)
	# Only the paint is different between the two helmets.
	helmet = _part(Helmet.new().build())
	var paint := ShaderMaterial.new()
	paint.shader = preload("helmet.gdshader")
	if not rs:
		paint.set_shader_parameter("accent", Color("#ac661e"))
	helmet.material_override = paint
	helmet.name = "Helmet"
	arms = Gloves.new()
	arms.fit(self, car)
	_build_suit()
	torso = _part(_harness_mesh)
	torso.name = "Harness"
	_part(_lap_mesh).name = "Lap"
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
		head_g = Vector3.ZERO
	else:
		var g := (car.global_basis.inverse() * dv / (delta * 9.81)).limit_length(2.0)
		load_g = load_g.lerp(g, 1.0 - exp(-delta * 11.0))
		head_g = head_g.lerp(load_g, 1.0 - exp(-delta * 8.0))
		var lead := _look_ahead()
		lead *= smoothstep(0.5, 7.0, car.speed)
		glance = lerpf(glance, clampf(lead, -0.4, 0.4), 1.0 - exp(-delta * 7.0))
	breath = fmod(breath + 1.65 * delta, TAU)
	var lift := sin(breath) * 0.0028 - load_g.y * 0.007
	# The shoulder belts restrain the chest. The head takes a moment to
	# follow, and tips towards the apex to keep the eyes close to level.
	var spine := Basis.from_euler(Vector3(-0.061 - 0.040 * load_g.z, glance * 0.22, load_g.x * 0.038))
	torso.transform = Transform3D(spine, WAIST - spine * WAIST + Vector3.UP * lift)
	var head := Basis.from_euler(Vector3(-head_g.z * 0.064, glance, glance * 0.27 + head_g.x * 0.017))
	helmet.transform = torso.transform * Transform3D(head, NECK - head * NECK)
	arms.pose(torso.transform, load_g, delta)


# Look through the approaching bend before the hands turn the wheel.
# In a slide or away from the road, follow the car instead.
func _look_ahead() -> float:
	var lead := car.angular_velocity.y * 0.44 - car.steer_angle * 1.16
	var track := car.track
	var i: int = car.wheels[0].track_hint
	if track == null or i < 0 or i >= track.points.size() or car.speed < 7.0:
		return lead
	var tangent := track.tangents[i]
	var alignment := -car.global_basis.z.dot(tangent)
	if alignment < 0.65 or car.global_position.distance_squared_to(track.points[i]) > 100.0:
		return lead
	var steps := roundi(minf(car.speed * 0.86, 48.0) / RaceTrack.SAMPLE_SPACING)
	var next := track.tangents[(i + steps) % track.tangents.size()]
	var bend := tangent.signed_angle_to(next, Vector3.UP)
	return lerpf(lead, bend * 0.89, smoothstep(0.65, 0.97, alignment) * 0.58)


func _finish() -> ArrayMesh:
	surface.set_material(Gloves.fabric)
	surface.generate_normals()
	surface.index()
	return surface.commit()


func _part(mesh: ArrayMesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.layers = Graphics.WATCHED_LAYER
	part.visibility_range_end = 24.0
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.mesh = mesh
	add_child(part)
	return part


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(p)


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
		_oval(Vector3(0.106 * side, 0.514, -0.162), Vector3(0.095, 0.024, 0.014), EDGE, Basis(Vector3.UP, -side * 0.58))
	_oval(Vector3(0, 0.526, -0.203), Vector3(0.061, 0.039, 0.016), INK)
	_oval(Vector3(0, 0.529, -0.217), Vector3(0.025, 0.025, 0.009), Color("#ac2517"))


func _suit() -> void:
	# Half widths and front/back profile of the jacket. A high padded
	# collar fills the space between the shoulder belts and chin guard.
	const CHEST := [
		Vector4(0.41, 0.171, 0.182, 0.05), Vector4(0.51, 0.166, 0.198, 0.064),
		Vector4(0.547, 0.17, 0.196, 0.064), Vector4(0.558, 0.165, 0.19, 0.068),
		Vector4(0.591, 0.17, 0.19, 0.068), Vector4(0.648, 0.188, 0.192, 0.062),
		Vector4(0.696, 0.203, 0.19, 0.064), Vector4(0.733, 0.22, 0.177, 0.068),
		Vector4(0.768, 0.212, 0.162, 0.056), Vector4(0.790, 0.19, 0.142, 0.045),
		Vector4(0.804, 0.149, 0.134, 0.039), Vector4(0.818, 0.079, 0.128, 0.034)]
	var prev := PackedVector3Array()
	for section: Vector4 in CHEST:
		var ring := PackedVector3Array()
		for i in 40:
			var a := TAU * i / 40.0
			var z := lerpf(-section.z, section.w, 0.5 - cos(a) * 0.5)
			ring.append(Vector3(sin(a) * section.y, section.x, z))
		if not prev.is_empty():
			for i in 40:
				var j := (i + 1) % 40
				_quad(prev[i], prev[j], ring[j], ring[i], CLOTH if section.x < 0.79 else EDGE)
		prev = ring
	_oval(Vector3(0, 0.818, -0.037), Vector3(0.089, 0.084, 0.095), INK)
	for side: float in [-1.0, 1.0]:
		_harness(side)


func _harness(side: float) -> void:
	const STRAP := [
		Vector3(0.031, 0.493, -0.216), Vector3(0.064, 0.587, -0.198),
		Vector3(0.086, 0.679, -0.191), Vector3(0.092, 0.734, -0.179),
		Vector3(0.097, 0.769, -0.159), Vector3(0.103, 0.799, -0.121),
		Vector3(0.105, 0.81, -0.090), Vector3(0.106, 0.812, -0.026),
		Vector3(0.112, 0.794, 0.042), Vector3(0.118, 0.761, 0.098)]
	var width := Vector3.RIGHT * 0.028
	for i in STRAP.size() - 1:
		var a: Vector3 = STRAP[i] * Vector3(side, 1, 1)
		var b: Vector3 = STRAP[i + 1] * Vector3(side, 1, 1)
		surface.set_color(WEBBING)
		var corners := [a - width, a + width, b - width, b + width]
		for j: int in [0, 1, 3, 0, 3, 2]:
			surface.set_uv(Vector2(Gloves.PanelType.STRAP, width.x if j % 2 else -width.x))
			surface.add_vertex(corners[j])
		surface.set_uv(Vector2(Gloves.PanelType.JACKET, 0))
		for edge: float in [-1.0, 1.0]:
			var line := width * edge * 1.07
			var rim := Vector3.RIGHT * 0.002
			_quad(a + line - rim, a + line + rim, b + line + rim, b + line - rim, EDGE)
	surface.set_uv(Vector2(Gloves.PanelType.HARDWARE, 0))
	var center := Vector3(0.086 * side, 0.681, -0.199)
	var edge := Vector3.RIGHT * 0.034
	var up := Vector3.UP * 0.019
	for k: float in [-1.0, 1.0]:
		_oval(center + up * k, Vector3(0.038, 0.0045, 0.0045), BUCKLE)
		_oval(center + edge * k, Vector3(0.0045, 0.022, 0.0045), BUCKLE)
	surface.set_uv(Vector2(Gloves.PanelType.JACKET, 0))
	_oval(center, Vector3(0.035, 0.006, 0.006), EDGE)


func _oval(center: Vector3, radii: Vector3, color: Color, rotation := Basis.IDENTITY) -> void:
	var previous: Array[Vector3] = []
	var rows := 6 if compact else 10
	var segments := 12 if compact else 16
	for row in rows + 1:
		var angle := PI * (float(row) / rows - 0.5)
		var ring: Array[Vector3] = []
		for i in segments:
			var p := Vector3(0, sin(angle), -cos(angle)).rotated(Vector3.DOWN, TAU * i / segments)
			ring.append(center + rotation * (p * radii))
		if row > 0:
			for i in segments:
				var j := (i + 1) % segments
				_quad(previous[i], previous[j], ring[j], ring[i], color)
		previous = ring
