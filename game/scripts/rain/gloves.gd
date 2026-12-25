extends Node3D
## Hands ride the actual yoke, including its steering smoothing. The two
## sleeves on each side solve shoulder to wrist in the car's rest space.

# The shared fabric shader uses UV.x to choose a stitching pattern.
enum PanelType { HARDWARE = -4, STRAP, JACKET, PALM, DIGIT, FOREARM, UPPER_ARM }

const WRIST := Vector3(0.200, -0.031, 0.089)
const UPPER := 0.304
const LOWER := 0.276
const INK := Color("#101317")
const PAD := Color("#303337")
const LEATHER := Color("#212428")
const TEAL := Color("#246366")
const CLOTH := Color("#202329")
const SEGMENTS := 24

var car: Car
var wheel: Node3D
var seat: Vector3
var rs := false
var last_gear := 0
var paddle := Vector2.ZERO
var palms: Array[Node3D] = []
var fingers: Array[MeshInstance3D] = []
var paddling: Array[MeshInstance3D] = []
var thumbs: Array[MeshInstance3D] = []
var lower: Array[MeshInstance3D] = []
var upper: Array[MeshInstance3D] = []
# Only the cuff colour varies by car. Keep a single set of the other
# meshes, including the two pairs of independently animated fingers.
static var fabric: ShaderMaterial
static var _hand: ArrayMesh
static var _digits: ArrayMesh
static var _pair: ArrayMesh
static var _thumb_mesh: ArrayMesh
static var _bicep: ArrayMesh
static var _forearms: Dictionary[bool, ArrayMesh] = {}
var surface: SurfaceTool


func fit(pilot: Node3D, target: Car) -> void:
	name = "Arms"
	car = target
	last_gear = car.gear
	wheel = car.model().steering_wheel
	seat = pilot.position
	pilot.add_child(self)
	build_meshes(car.definition.id == "gt3rs")
	for i in 2:
		var palm := _part(self, _hand)
		palms.append(palm)
		fingers.append(_part(palm, _digits))
		paddling.append(_part(palm, _pair))
		thumbs.append(_part(palm, _thumb_mesh))
		lower.append(_part(self, _forearms[rs]))
		upper.append(_part(self, _bicep))


func build_meshes(porsche: bool) -> void:
	rs = porsche
	if not _forearms.has(rs):
		surface = SurfaceTool.new()
		if fabric == null:
			fabric = ShaderMaterial.new()
			fabric.shader = preload("gloves.gdshader")
			fabric.set_shader_parameter("nap", preload("res://env/surfaces/noise.webp"))
			_hand = _glove()
			_digits = _fingers(2)
			_pair = _fingers(0)
			_thumb_mesh = _thumb()
			_bicep = _sleeve(false)
		_forearms[rs] = _sleeve(true)
		surface = null


static func _part(parent: Node3D, mesh: ArrayMesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.layers = Graphics.WATCHED_LAYER
	node.visibility_range_end = 24.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


# The GT3's round wheel can rotate several turns. When a hand reaches
# the limit of its travel, ease it to the next grip while the other hand
# stays planted. Offset the two release windows to avoid crossing arms.
func _shuffle(angle: float, side: float) -> Vector2:
	const STEP := deg_to_rad(126.0)
	const WINDOW := deg_to_rad(42.0)
	var start := deg_to_rad(42.0 if side * angle < 0.0 else 84.0)
	var turn := maxf(absf(angle) - start, 0.0)
	var phase := smoothstep(0.0, WINDOW, fmod(turn, STEP))
	var advance := floorf(turn / STEP) + phase
	return Vector2(angle - signf(angle) * STEP * advance, 4.0 * phase * (1.0 - phase))


func pose(body: Transform3D, g: Vector3, delta: float) -> void:
	if rs and car.gear != last_gear:
		if car.gear > 0 and last_gear > 0:
			paddle[1 if car.gear > last_gear else 0] = 1.0
		last_gear = car.gear
	var rim := wheel.transform
	rim.origin -= seat
	# The GT3 wheel is drawn in its local XZ plane. The Roadster yoke
	# uses XY and its lock is limited to one quarter turn either way.
	if rs:
		rim.basis *= Basis(Vector3.RIGHT, -PI * 0.5)
	var rotation := -car.steer_angle * CarModel.STEERING_RATIO if rs else atan2(rim.basis.x.y, rim.basis.x.x)
	for i in 2:
		var side := 2.0 * i - 1.0
		var grip := _shuffle(rotation, side) if rs else Vector2(rotation, 0.0)
		var released := grip.y
		var brace := clampf(absf(g.x) * 0.35 + maxf(g.z, 0.0) * 0.46 + absf(grip.x) * 0.31, 0.0, 1.0)
		var pivot := Vector3(0.171, 0.0, 0.003)
		var at := Vector3(0.160, 0.0, 0.018) if rs else pivot
		at += Vector3(0.019, 0.0, 0.042) * released
		var base := rim.basis * Basis(Vector3.BACK, grip.x - rotation)
		base *= Basis.from_scale(Vector3(side, 1.0, 1.0))
		# Roll the grip around the rim towards the elbow. At the top of
		# the wheel the wrist drops instead of pointing up at the roof.
		var rest := body * Vector3(side * 0.26, 0.54, -0.25)
		var reach := base.transposed() * (rest - rim.origin) - at
		var roll := clampf(atan2(reach.x, reach.z) - 0.30, -0.55, 0.24)
		var pitch := clampf(atan2(-reach.y, reach.z) * 0.32, -0.30, 0.30)
		var bend := Basis.from_euler(Vector3(pitch + g.z * 0.03, roll, 0.0))
		var palm := Transform3D(base * bend, rim.origin + base * (at - bend * pivot))
		palms[i].transform = palm
		var shift := sin(PI * paddle[i])
		paddle[i] = maxf(0.0, paddle[i] - delta * 5.5)
		var flex := -released * 0.68 + brace * 0.05
		var curl := Basis(Vector3.UP, flex)
		var hinge := Vector3(0.204, 0.0, 0.016)
		fingers[i].transform = Transform3D(curl, hinge - curl * hinge)
		# Let the index and middle fingers reach the paddle while the
		# little and ring fingers stay around the rim.
		curl = Basis(Vector3.UP, flex - shift * 0.38)
		paddling[i].transform = Transform3D(curl, hinge - curl * hinge)
		var thumb := Basis.from_euler(Vector3(0.18 * brace - 0.48 * released, -0.16 * shift, 0.11 * brace))
		var root := Vector3(0.196, -0.011, 0.064)
		thumbs[i].transform = Transform3D(thumb, root - thumb * root)
		_solve_arm(i, body, palm * WRIST, grip.x, side, released)


func _solve_arm(i: int, body: Transform3D, wrist: Vector3, twist: float, side: float, released: float) -> void:
	# The elbow is on the circle where spheres around shoulder and wrist
	# intersect. Extend the shoulder girdle when reaching across the rim.
	var shoulder := body * Vector3(0.184 * side, 0.735, -0.052)
	var axis := (wrist - shoulder).normalized()
	var reach := shoulder.distance_to(wrist)
	shoulder += axis * maxf(0.0, reach - UPPER - LOWER + 0.008)
	var d := shoulder.distance_to(wrist)
	var along := (UPPER * UPPER - LOWER * LOWER + d * d) / (2.0 * d)
	var pole := Vector3((0.34 + 0.16 * released) * side, -1, 0).slide(axis).normalized()
	var elbow := shoulder + axis * along + pole * sqrt(maxf(0.0, UPPER * UPPER - along * along))
	var cuff := Basis.looking_at(wrist - elbow) * Basis(Vector3.BACK, twist * 0.62)
	lower[i].transform = Transform3D(cuff, wrist)
	upper[i].transform = Transform3D(Basis.looking_at(elbow - shoulder), elbow)


func _glove() -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Raised knuckles taper towards the wrist. The thumb pad overlaps
	# the heel of the palm even with the thumb opened to change grip.
	_loft([
		Vector3(0.202, 0.006, -0.006), Vector3(0.203, 0.006, 0.006),
		Vector3(0.204, 0.005, 0.018), Vector3(0.201, 0.002, 0.033),
		Vector3(0.197, -0.004, 0.050), Vector3(0.198, -0.018, 0.074),
		WRIST, WRIST + Vector3.BACK * 0.019],
		[Vector2(0.008, 0.033), Vector2(0.013, 0.042), Vector2(0.019, 0.045), Vector2(0.022, 0.044),
		Vector2(0.025, 0.043), Vector2(0.025, 0.037), Vector2(0.026, 0.034), Vector2(0.024, 0.027)],
		[INK, LEATHER, LEATHER, LEATHER, LEATHER, INK, INK], PanelType.PALM)
	return _finish(surface)


func _fingers(start: int) -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Stagger the knuckles around the rim and shorten the little finger.
	for i in range(start, start + 2):
		var y := 0.037 - 0.021 * i
		var tip := 0.139 + absf(i - 1.0) * 0.003
		var r := 0.0123 - i * 0.00055
		var setback := 0.002 * i
		_tube([Vector3(0.202, y * 0.86, 0.020), Vector3(0.206, y, 0.004 + setback),
			Vector3(0.201, y, -0.014 + setback), Vector3(0.191, y, -0.027 + setback * 0.5),
			Vector3(0.171, y, -0.032), Vector3(tip + 0.008, y, -0.024),
			Vector3(tip, y, -0.006 + setback)], r, [LEATHER, LEATHER, INK, LEATHER, PAD, INK])
	return _finish(surface)


func _thumb() -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_loft([Vector3(0.196, -0.011, 0.064), Vector3(0.184, 0.005, 0.054),
		Vector3(0.167, 0.019, 0.041), Vector3(0.157, 0.030, 0.036),
		Vector3(0.150, 0.041, 0.028), Vector3(0.147, 0.049, 0.016),
		Vector3(0.147, 0.051, 0.009), Vector3(0.147, 0.052, 0.006)],
		[Vector2(0.016, 0.019), Vector2(0.022, 0.023), Vector2(0.017, 0.018), Vector2(0.014, 0.015),
		Vector2(0.0145, 0.016), Vector2(0.013, 0.014), Vector2(0.010, 0.011), Vector2.ZERO],
		[LEATHER, LEATHER, PAD, INK, LEATHER, LEATHER, INK])
	return _finish(surface)


func _tube(path: Array, radius: float, tints: Array) -> void:
	var widths := []
	for i in path.size():
		widths.append(Vector2.ONE * radius * (0.78 if i == path.size() - 1 else 1.0))
	var end: Vector3 = path.back()
	var previous: Vector3 = path[-2]
	var forward := (end - previous).normalized()
	path.append(end + forward * radius * 0.67)
	widths.append(Vector2.ZERO)
	tints.append(tints.back())
	_loft(path, widths, tints)


func _sleeve(forearm: bool) -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var path := []
	var widths := []
	var tints := []
	# Axial station, sleeve radius and fabric of the band that follows.
	var profile := [
		[-0.025, 0.002, INK], [-0.019, 0.026, INK], [-0.008, 0.034, LEATHER],
		[0.006, 0.036, LEATHER], [0.011, 0.035, INK], [0.015, 0.037, LEATHER],
		[0.026, 0.039, LEATHER], [0.034, 0.040, INK], [0.036, 0.042, INK], [0.071, 0.045, INK],
		[0.073, 0.043, LEATHER], [0.082, 0.045, TEAL], [0.085, 0.046, LEATHER],
		[0.093, 0.047, INK], [0.095, 0.044, CLOTH], [0.101, 0.049, CLOTH],
		[0.109, 0.045, CLOTH], [0.118, 0.054, CLOTH], [0.128, 0.047, CLOTH],
		[0.146, 0.056, CLOTH], [0.158, 0.051, CLOTH], [0.185, 0.057, CLOTH],
		[0.203, 0.062, CLOTH], [0.216, 0.054, CLOTH], [0.227, 0.064, CLOTH],
		[0.24, 0.056, CLOTH], [0.255, 0.063, CLOTH], [0.276, 0.061, CLOTH],
		[0.292, 0.059, CLOTH], [0.3065, 0.053, CLOTH], [0.319, 0.043, CLOTH],
		[0.329, 0.0305, CLOTH], [0.335, 0.016, CLOTH], [0.337, 0, CLOTH]
	] if forearm else [
		[-0.061, 0, CLOTH], [-0.059, 0.016, CLOTH], [-0.053, 0.0305, CLOTH],
		[-0.043, 0.043, CLOTH], [-0.0305, 0.053, CLOTH], [-0.016, 0.059, CLOTH],
		[0, 0.061, CLOTH], [0.020, 0.061, CLOTH], [0.029, 0.057, CLOTH],
		[0.047, 0.065, CLOTH], [0.058, 0.056, CLOTH], [0.070, 0.066, CLOTH],
		[0.083, 0.061, CLOTH], [0.102, 0.070, CLOTH], [0.123, 0.065, CLOTH],
		[0.17, 0.073, CLOTH], [0.194, 0.076, CLOTH], [0.21, 0.069, CLOTH],
		[0.228, 0.078, CLOTH], [0.245, 0.073, CLOTH], [0.275, 0.080, CLOTH],
		[0.307, 0.075, CLOTH], [0.334, 0.059, CLOTH], [0.35, 0.030, CLOTH], [0.36, 0, CLOTH]
	]
	for row: Array in profile:
		path.append(Vector3.BACK * row[0])
		widths.append(Vector2.ONE * row[1])
		tints.append(row[2])
	_loft(path, widths, tints, PanelType.FOREARM if forearm else PanelType.UPPER_ARM)
	return _finish(surface)


# Sweep oval sections along a centre line. The first basis direction
# stays in the horizontal plane to keep the glove seams aligned.
func _loft(path: Array, widths: Array, tints: Array, panel := PanelType.DIGIT) -> void:
	surface.set_uv(Vector2(panel, 0.0))
	var forearm := panel == PanelType.FOREARM
	var segments := SEGMENTS
	if panel == PanelType.DIGIT and (Graphics.web() or Graphics.mobile()):
		segments = 14
	var previous: Array[Vector3] = []
	for k in path.size():
		var at: Vector3 = path[k]
		var tangent: Vector3 = (path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]).normalized()
		var right := Vector3.UP.cross(tangent).normalized()
		var up := tangent.cross(right)
		var ring: Array[Vector3] = []
		# Leave the two concentric caps round as the elbow flexes.
		var d := LOWER - at.z if forearm else at.z
		var folds := 0.0
		if k < tints.size() and tints[k] == CLOTH:
			folds = smoothstep(0.0, 0.05, d) * smoothstep(0.0, 0.05, (LOWER if forearm else UPPER) - d)
		for i in segments:
			var t := TAU * i / segments
			var offset: Vector3 = right * cos(t) * widths[k].x + up * sin(t) * widths[k].y
			if folds > 0.0:
				offset *= 1.0 + folds * (0.066 * sin(t * 4.0 - 30.0 * d) + 0.043 * cos(t * 2.0 + 57.0 * d))
				offset.z += folds * sin(t * 2.0 + 24.0 * d) * 0.014
			ring.append(at + offset)
		if k > 0:
			for i in segments:
				var j := (i + 1) % segments
				var col: Color = tints[k - 1]
				if panel == PanelType.PALM and k < 6:
					if i in [2, 3, 20, 21]:
						col = PAD
					elif i in [9, 10, 11, 12, 13, 14]:
						col = INK
				if rs and col == TEAL:
					col = Color("#295688")
				surface.set_color(col)
				for p: Vector3 in [previous[i], ring[i], ring[j], previous[i], ring[j], previous[j]]:
					surface.add_vertex(p)
		previous = ring


static func _finish(st: SurfaceTool) -> ArrayMesh:
	st.set_material(fabric)
	st.generate_normals()
	st.index()
	return st.commit()
