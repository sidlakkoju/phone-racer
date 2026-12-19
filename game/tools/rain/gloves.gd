extends Node3D
## Hands ride the actual yoke, including its steering smoothing. The two
## sleeves on each side solve shoulder to wrist in the car's rest space.

const WRIST := Vector3(0.204, -0.018, 0.093)
const UPPER := 0.304
const LOWER := 0.276
const INK := Color("#1b2330")
const PAD := Color("#38404a")
const IVORY := Color("#f1e9d9")
const GOLD := Color("#f78526")
const TEAL := Color("#0d5050")
const CLOTH := Color("#242b33")
const SEGMENTS := 24

var wheel: Node3D
var seat: Vector3
var lower: Array[MeshInstance3D] = []
var upper: Array[MeshInstance3D] = []
var fabric := ShaderMaterial.new()
var surface := SurfaceTool.new()


func fit(shell: Node3D, yoke: Node3D, center: Vector3) -> void:
	name = "Arms"
	wheel = yoke
	seat = center
	process_physics_priority = 90
	shell.add_child(self)
	fabric.shader = preload("gloves.gdshader")
	fabric.set_shader_parameter("nap", preload("res://env/surfaces/noise.webp"))
	var hand := _glove()
	var forearm := _sleeve(true)
	var bicep := _sleeve(false)
	for side in [-1.0, 1.0]:
		var glove := _part(wheel, hand)
		glove.scale = Vector3(side, 1, 1)
		lower.append(_part(self, forearm))
		upper.append(_part(self, bicep))
	_physics_process(0.0)


func _part(parent: Node3D, mesh: ArrayMesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.layers = Graphics.WATCHED_LAYER
	node.visibility_range_end = 24.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


func _physics_process(_delta: float) -> void:
	# The elbow is on the circle where spheres around shoulder and wrist
	# intersect. Bias the solution down and out to clear the rib cage.
	var yoke := wheel.transform
	for i in 2:
		var side := 2.0 * i - 1.0
		var shoulder := seat + Vector3(0.184 * side, 0.735, -0.052)
		var wrist := yoke * (WRIST * Vector3(side, 1, 1))
		var axis := wrist - shoulder
		var d := axis.length()
		axis /= d
		var reach := (UPPER * UPPER - LOWER * LOWER + d * d) / (2.0 * d)
		var pole := Vector3(0.44 * side, -1, 0).slide(axis).normalized()
		var elbow := shoulder + axis * reach + pole * sqrt(maxf(0.0, UPPER * UPPER - reach * reach))
		lower[i].transform = Transform3D(Basis.looking_at(wrist - elbow), wrist)
		upper[i].transform = Transform3D(Basis.looking_at(elbow - shoulder), elbow)


func _glove() -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The back of the glove arches from the knuckles to the cuff.
	_loft([
		Vector3(0.204, 0.009, -0.011), Vector3(0.206, 0.009, 0.002),
		Vector3(0.208, 0.007, 0.018), Vector3(0.204, 0.004, 0.036),
		Vector3(0.200, 0.000, 0.052), Vector3(0.202, -0.009, 0.074),
		WRIST, WRIST + Vector3.BACK * 0.019],
		[Vector2(0.009, 0.035), Vector2(0.016, 0.046), Vector2(0.022, 0.049), Vector2(0.031, 0.048),
		Vector2(0.035, 0.046), Vector2(0.033, 0.041), Vector2(0.032, 0.037), Vector2(0.024, 0.030)],
		[INK, TEAL, TEAL, TEAL, TEAL, INK, INK], true)
	# Each finger wraps across the front of the suede grip and hooks
	# behind the switch pad. Use a shorter reach for the little finger.
	for i in 4:
		var y := 0.044 - 0.023 * i
		var tip := 0.146 if i < 3 else 0.158
		var r := 0.0128 - i * 0.00065
		_tube([Vector3(0.211, y, 0.024), Vector3(0.208, y, 0.005),
			Vector3(0.202, y, -0.017), Vector3(0.190, y, -0.032),
			Vector3(0.166, y, -0.035), Vector3(tip, y, -0.023),
			Vector3(tip - 0.004, y, -0.011)], r, [TEAL, TEAL, INK, PAD, PAD, INK])
	# Opposed thumb rests across the top of the switch pod.
	_tube([Vector3(0.198, -0.008, 0.069), Vector3(0.178, 0.006, 0.053),
		Vector3(0.163, 0.019, 0.039), Vector3(0.152, 0.030, 0.032),
		Vector3(0.150, 0.032, 0.031), Vector3(0.142, 0.041, 0.024), Vector3(0.141, 0.044, 0.011)],
		0.0175, [TEAL, TEAL, PAD, IVORY, INK, PAD])
	return _finish()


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
	surface.set_uv(Vector2(1.0 if forearm else 0.0, 0.0))
	var path := []
	var widths := []
	var tints := []
	# Axial station, sleeve radius and fabric of the band that follows.
	var profile := [
		[-0.027, 0.002, INK], [-0.019, 0.030, INK], [-0.005, 0.039, TEAL],
		[0.012, 0.042, IVORY], [0.018, 0.043, GOLD], [0.021, 0.043, TEAL],
		[0.032, 0.044, INK], [0.035, 0.043, PAD], [0.037, 0.046, INK], [0.071, 0.049, INK],
		[0.074, 0.050, IVORY], [0.076, 0.050, TEAL], [0.089, 0.051, INK], [0.094, 0.047, CLOTH],
		[0.103, 0.052, CLOTH], [0.112, 0.047, CLOTH], [0.126, 0.056, CLOTH], [0.14, 0.051, CLOTH],
		[0.16, 0.055, CLOTH], [0.18, 0.057, CLOTH], [0.2, 0.054, CLOTH], [0.211, 0.060, CLOTH],
		[0.238, 0.059, CLOTH], [0.269, 0.065, CLOTH],
		[0.303, 0.055, CLOTH], [0.325, 0.034, CLOTH], [0.334, 0, CLOTH]
	] if forearm else [
		[-0.060, 0, CLOTH], [-0.04, 0.045, CLOTH], [0, 0.063, CLOTH],
		[0.048, 0.061, CLOTH], [0.11, 0.066, CLOTH], [0.198, 0.077, CLOTH],
		[0.268, 0.081, CLOTH], [0.307, 0.075, CLOTH], [0.35, 0.030, CLOTH], [0.36, 0, CLOTH]
	]
	for row: Array in profile:
		path.append(Vector3.BACK * row[0])
		widths.append(Vector2.ONE * row[1])
		tints.append(row[2])
	_loft(path, widths, tints)
	return _finish()


# Sweep oval sections along a centre line. The first basis direction
# stays in the horizontal plane to keep the glove seams aligned.
func _loft(path: Array, widths: Array, tints: Array, palm := false) -> void:
	var previous: Array[Vector3] = []
	for k in path.size():
		var at: Vector3 = path[k]
		var tangent: Vector3 = (path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]).normalized()
		var right := Vector3.UP.cross(tangent).normalized()
		var up := tangent.cross(right)
		var ring: Array[Vector3] = []
		for i in SEGMENTS:
			var t := TAU * i / SEGMENTS
			var offset: Vector3 = right * cos(t) * widths[k].x + up * sin(t) * widths[k].y
			if at.z > 0.1 and widths[k].x > 0.0 and not palm:
				# Break up the folds of the suit along the forearm.
				offset.z += sin(t * 3.0 + 18.0 * at.z) * 0.009
				offset *= 1.0 + 0.053 * sin(t * 4.0 - 30.0 * at.z)
			ring.append(at + offset)
		if k > 0:
			for i in SEGMENTS:
				var j := (i + 1) % SEGMENTS
				var col: Color = tints[k - 1]
				if palm and k < 6:
					if i in [3, 4, 5]:
						col = IVORY
					elif i == 2:
						col = GOLD
					elif i in [10, 11, 12, 13, 14]:
						col = PAD
				surface.set_color(col)
				for p: Vector3 in [previous[i], ring[i], ring[j], previous[i], ring[j], previous[j]]:
					surface.add_vertex(p)
		previous = ring


func _finish() -> ArrayMesh:
	surface.set_material(fabric)
	surface.generate_normals()
	surface.index()
	return surface.commit()
