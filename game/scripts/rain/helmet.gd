extends RefCounted
## Millimetre sections in a frame centred between the driver's temples.
## One indexed surface shares the same shell, visor and fasteners on every view.

enum Finish { SHELL, TRIM, VISOR, ALLOY, RECESS }
const PROFILE := [
	# Height, half-width, reach towards chin and reach towards headrest.
	Vector4(-124, 80, 125, 82), Vector4(-124, 96, 164, 92),
	Vector4(-122, 99, 171, 94), Vector4(-116, 100, 173, 98),
	Vector4(-115, 98, 171, 98), Vector4(-113, 100, 171, 98),
	Vector4(-107, 102, 170, 101), Vector4(-93, 107, 161, 109),
	Vector4(-78, 111, 158, 115), Vector4(-61, 114, 152, 121),
	Vector4(-49, 116, 149, 127), Vector4(-44, 117, 145, 128),
	Vector4(-39, 117, 139, 129), Vector4(-27, 118, 137, 131),
	Vector4(0, 119, 136, 135), Vector4(26, 119, 135, 136),
	Vector4(40, 118, 133, 135), Vector4(48, 118, 137, 134),
	Vector4(51, 117, 138, 134), Vector4(55, 116, 136, 132),
	Vector4(62, 114, 133, 130), Vector4(65, 113, 131, 129),
	Vector4(72, 111, 128, 125), Vector4(75, 110, 126, 124), Vector4(82, 106, 120, 120),
	Vector4(96, 98, 107, 110), Vector4(109, 87, 93, 98),
	Vector4(120, 74, 77, 83), Vector4(129, 59, 60, 66),
	Vector4(136, 42, 41, 46), Vector4(140, 25, 23, 29),
	Vector4(142, 9, 6, 12), Vector4(142.3, 0, -3, 3)]
const CENTER := Vector3(0, 0.949, -0.044)
const PITCH := -0.087
static var _meshes: Dictionary[bool, ArrayMesh] = {}
var surface := SurfaceTool.new()
var compact := Graphics.web() or Graphics.mobile()


func build(rs: bool) -> ArrayMesh:
	if _meshes.has(rs):
		return _meshes[rs]
	var material := ShaderMaterial.new()
	material.shader = preload("helmet.gdshader")
	if not rs:
		material.set_shader_parameter("accent", Color("#ac661e"))
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	_shell()
	_shield()
	for side: float in [-1.0, 1.0]:
		# Visor pivot, eccentric tear-off post, and head restraint anchor.
		_fastener(Vector3(125 * side, 4, -14), Vector3(side, 0, -0.08), 12.5)
		_fastener(Vector3(117 * side, -5, -62), Vector3(0.93 * side, 0, -0.36), 4.0)
		_fastener(Vector3(104 * side, -43, 52), Vector3(side, -0.3, 0.49), 11.7)
	surface.generate_normals()
	surface.index()
	_meshes[rs] = surface.commit()
	return _meshes[rs]


func _shell() -> void:
	var steps := 64 if compact else 96
	var previous := PackedVector3Array()
	for row in PROFILE.size():
		var s: Vector4 = PROFILE[row]
		var ring := PackedVector3Array()
		for i in steps:
			var a := TAU * i / steps
			# Rake the lower rim up behind the jaw. Flatten the cheek panels
			# and recess them below the lip of the shield.
			var jaw := 1.0 - smoothstep(-118.0, -40.0, s.x)
			var y := s.x + jaw * (1.0 - cos(a)) * 14.0
			var x := sin(a) * s.y
			var z := (s.w - s.z - cos(a) * (s.w + s.z)) * 0.5
			var cheek := smoothstep(0.2, 0.9, cos(a)) * smoothstep(0.2, 0.72, absf(sin(a)))
			x *= 1.0 - 0.1 * cheek * smoothstep(-110.0, -70.0, s.x) * (1.0 - smoothstep(-70.0, -45.0, s.x))
			# Raised air channels over the brow and a lip over the rear exhaust.
			var intake := 1.0 - smoothstep(0.10, 0.26, absf(absf(wrapf(a, -PI, PI)) - 0.54))
			z -= intake * 7.0 * smoothstep(60.0, 74.0, y) * (1.0 - smoothstep(76.0, 109.0, y))
			var lip := smoothstep(39.0, 50.0, y) * (1.0 - smoothstep(51.0, 96.0, y))
			z += 19.0 * smoothstep(0.2, 0.9, -cos(a)) * lip
			ring.append(Vector3(x, y, z))
		if row:
			_band(previous, ring, Finish.TRIM if row <= 4 else Finish.SHELL)
		previous = ring


func _shield() -> void:
	# The curved shield wraps past the eye port and narrows over the hinges.
	var previous := PackedVector3Array()
	for row in 13:
		var t := row / 12.0
		var ring := PackedVector3Array()
		for i in 57:
			var a := (i - 28) * (1.63 - 0.14 * pow(2.0 * t - 1.0, 2)) / 28.0
			var taper := smoothstep(0.72, 1.65, absf(a))
			var y := lerpf(-44.0 + 28.0 * taper, 49.0 - 24.0 * taper, t)
			var bulge := sin(t * PI)
			var x := (122 + 4.0 * bulge) * sin(a)
			var z := -7.0 - (143.0 - 10.0 * t + 4.0 * bulge) * cos(a)
			ring.append(Vector3(x, y, z))
		if row:
			_band(previous, ring, Finish.VISOR, true)
		if row == 0 or row == 12:
			var edge := PackedVector3Array()
			for v in ring:
				edge.append(v * Vector3(0.935, 1, 0.935))
			if row == 0:
				_band(edge, ring, Finish.TRIM, true)
			else:
				_band(ring, edge, Finish.TRIM, true)
		previous = ring


func _fastener(center: Vector3, axis: Vector3, radius: float) -> void:
	var steps := 12 if compact else 24
	axis = axis.normalized()
	var across := Vector3.UP.cross(axis).normalized()
	var up := axis.cross(across)
	var previous := PackedVector3Array()
	for profile: Vector2 in [Vector2(1, -0.45), Vector2(1, 0.15), Vector2(0.86, 0.28),
			Vector2(0.61, 0.3), Vector2(0.52, 0.39), Vector2(0.28, 0.39), Vector2.ZERO]:
		var ring := PackedVector3Array()
		for i in steps:
			var a := TAU * i / steps
			var r := cos(a) * up + sin(a) * across
			ring.append(center + radius * (r * profile.x + axis * profile.y))
		if not previous.is_empty():
			var finish := Finish.TRIM if profile.x > 0.65 else Finish.ALLOY
			_band(previous, ring, Finish.RECESS if profile.x == 0.0 else finish)
		previous = ring


func _band(low: PackedVector3Array, high: PackedVector3Array, finish: Finish, open := false) -> void:
	surface.set_uv2(Vector2(finish, 0.0))
	for i in low.size() - int(open):
		var j := (i + 1) % low.size()
		for point: Vector3 in [low[i], low[j], high[j], low[i], high[j], high[i]]:
			surface.set_uv(Vector2(atan2(absf(point.x), -point.z), point.y))
			surface.add_vertex(CENTER + point.rotated(Vector3.RIGHT, PITCH) * 0.001)
