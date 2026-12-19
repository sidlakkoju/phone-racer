extends RefCounted
## The exterior-view driver is in the rest pose of the Roadster's left seat.
## All parts share one mesh. The visor and shell use a glossier finish.

const CENTER := Vector3(-0.409, 0.0, 0.428)
const IVORY := Color("#f7f4ea")
const INK := Color("#0c1119")
const TEAL := Color("#095162")
const GOLD := Color("#df8834")
const CLOTH := Color("#1d2630")
const STEPS := 64
var surface := SurfaceTool.new()


func fit(shell: Node3D) -> void:
	# The fixed glass follows CarModel.set_interior_view(), including replays.
	var glass := shell.find_child("glass", true, false) as MeshInstance3D
	if glass == null:
		return
	var driver := MeshInstance3D.new()
	driver.name = "Pilot"
	driver.layers = Graphics.WATCHED_LAYER
	driver.visibility_range_end = 24.0
	driver.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_helmet()
	var mesh := _finish(0.19, 0.28)
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_suit()
	driver.mesh = _finish(0.64, 0.0, mesh)
	glass.add_child(driver)
	driver.transform = glass.global_transform.affine_inverse() * shell.global_transform


func _finish(roughness: float, metal: float, mesh: ArrayMesh = null) -> ArrayMesh:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	material.metallic = metal
	surface.set_material(material)
	surface.generate_normals()
	surface.index()
	return surface.commit(mesh)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(CENTER + p)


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


func _suit() -> void:
	_oval(Vector3(0, 0.58, -0.066), Vector3(0.178, 0.237, 0.119), CLOTH)
	_oval(Vector3(0, 0.737, -0.043), Vector3(0.245, 0.075, 0.109), CLOTH)
	_oval(Vector3(0, 0.796, 0), Vector3(0.087, 0.087, 0.103), INK)
	for side in [-1.0, 1.0]:
		var shoulder := Vector3(0.184 * side, 0.735, -0.052)
		var elbow := Vector3(0.225 * side, 0.581, -0.285)
		var hand := Vector3(0.172 * side, 0.708, -0.609)
		_sleeve(shoulder, elbow, 0.070)
		_sleeve(elbow, hand, 0.053)
		_oval(hand, Vector3(0.043, 0.060, 0.047), INK)
		_oval(hand + Vector3(-side * 0.024, 0.025, 0.004), Vector3(0.024, 0.037, 0.029), INK)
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


func _sleeve(a: Vector3, b: Vector3, radius: float) -> void:
	var rotation := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	_oval((a + b) * 0.5, Vector3(radius, a.distance_to(b) * 0.5 + 0.044, radius), CLOTH, rotation)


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
