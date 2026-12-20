extends MultiMeshInstance3D
## Visible running gear in the gap between the Roadster's inner liners and
## brake bells. All four corners share one batch, with no collision bodies.

const PARTS := 18
const POSE_EPSILON := 0.0002
static var _tube: CylinderMesh
var _last := PackedVector3Array()


func _init() -> void:
	name = "Suspension"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 32.0
	set_meta("gfx_reach", visibility_range_end)
	if _tube == null:
		var metal := StandardMaterial3D.new()
		metal.vertex_color_use_as_albedo = true
		metal.metallic = 0.48
		metal.roughness = 0.48
		_tube = CylinderMesh.new()
		_tube.top_radius = 1.0
		_tube.bottom_radius = 1.0
		_tube.height = 1.0
		_tube.radial_segments = 12
		_tube.rings = 0
		_tube.material = metal
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _tube
	multimesh.instance_count = 4 * PARTS
	multimesh.custom_aabb = AABB(Vector3(-0.95, 0.10, -1.7), Vector3(1.9, 0.5, 3.4))
	_last.resize(4)
	for i in multimesh.instance_count:
		var shade := Color("575c60")
		match i % PARTS:
			2, 6, 11, 16: shade = Color("97999b")
			3, 4, 5, 12, 17: shade = Color("292b2e")
			8, 9, 13, 14: shade = Color("74777b")
		multimesh.set_instance_color(i, shade.srgb_to_linear())


func _link(index: int, a: Vector3, b: Vector3, radius: float, aspect := 1.0) -> void:
	var d := b - a
	var x := d.cross(Vector3.UP).normalized() if d.x != 0.0 else Vector3.RIGHT
	var z := x.cross(d).normalized()
	var basis := Basis(x * radius, d, z * (radius * aspect))
	multimesh.set_instance_transform(index, Transform3D(basis, (a + b) * 0.5))


## Work in the sprung model's frame. Only the upright follows the steering
## axis. Each arm reaches from a fixed chassis pivot to its own ball joint.
func pose(w: Car.Wheel, hub: Vector3) -> void:
	var corner := (0 if w.front else 2) + (0 if w.left else 1)
	var side := -1.0 if w.left else 1.0
	var out := w.steered.basis.x * side
	# Skip parked cars and sub-millimetre spring jitter. The wheel centres'
	# lateral and longitudinal positions are fixed for the life of this model.
	var state := Vector3(out.x, hub.y, out.z)
	if state.distance_squared_to(_last[corner]) < POSE_EPSILON * POSE_EPSILON:
		return
	_last[corner] = state
	var base := corner * PARTS
	var carrier := hub - out * (0.149 if w.front else 0.094)
	var lower := carrier + Vector3.DOWN * 0.108
	var upper := carrier + Vector3.UP * 0.119
	# The brake bell's inner face sits 36.5 mm behind the wheel centre.
	_link(base, carrier, hub - out * 0.036, 0.064)
	_link(base + 1, lower, upper, 0.033, 1.24)
	# The exported rear drive unit already ends in a short axle stub.
	var socket := Vector3(side * (0.435 if w.front else 0.641), w.radius, hub.z)
	var axis := (carrier - socket).normalized()
	_link(base + 2, socket, carrier, 0.022)
	for i in 3:
		var end := carrier - axis * (i * 0.014)
		_link(base + 3 + i, end - axis * 0.011, end, 0.049 - i * 0.005)
	_link(base + 6, carrier - out * 0.004, carrier + out * 0.012, 0.066)
	# The inside shoulder sweeps right up to the front liner at 60° lock.
	var nose := 0.016 if w.front else 0.052
	_link(base + 7, socket - Vector3.RIGHT * side * 0.012, socket + Vector3.RIGHT * side * nose, 0.031 if w.front else 0.044)
	for j in 2:
		var joint := lower if j == 0 else upper
		var mount := Vector3(side * (0.16 if w.front else 0.55), w.radius + (-0.10 if j == 0 else 0.11), hub.z)
		var span := Vector3.BACK * (0.11 if w.front else 0.16)
		var index := base + 8 + 5 * j
		var width := 0.024 if j == 0 else 0.019
		_link(index, mount - span, joint, width, 0.56)
		_link(index + 1, mount + span, joint, width, 0.56)
		_link(index + 2, joint - Vector3.UP * 0.021, joint + Vector3.UP * 0.021, 0.032)
		_link(index + 3, joint - Vector3.UP * 0.024, joint + Vector3.UP * 0.024, 0.022)
		_link(index + 4, joint - Vector3.UP * 0.027, joint + Vector3.UP * 0.027, 0.014)
