class_name CarActuators
extends RefCounted

# Moves a car model's active parts from the motion data its Blender source
# exports as glTF extras, so any car that carries them animates the same way:
#   open_axis + open_deg (+ raise_m)   hinge, matching rd_tools.pose() in Blender
#   deploy_m + deploy_axis(_blender)   slide along a local axis
#   spin_axis_blender                  spin about a local axis
# Parts are grouped by node name, and each group follows one 0..1 state that
# eases towards its target at a fixed travel time. Purely visual: nothing here
# feeds back into the physics.

const AERO_ON := 80.0 / 3.6
const AERO_OFF := 60.0 / 3.6
const AIRBRAKE := 0.5
const THRUST_BRAKE := 0.6
const THRUST_SPEED := 100.0 / 3.6
const FAN_IDLE := 60.0
const FAN_PER_MS := 3.0
# The wing rises first, then pitches; the arms follow the rise to stay on the
# wing brackets.
const WING_RISE_END := 0.7
const WING_PITCH_START := 0.4
const TRAVEL := {
	"aero": 0.9,
	"headlight": 0.45,
	"skirt": 0.6,
	"thruster": 0.15,
	"door": 1.2,
	"trunk": 1.0,
}

var _parts: Array[Dictionary] = []
var _state := {}
var _target := {}
var _fans: Array[Dictionary] = []
var _fan_angle := 0.0
var _aero_up := false
# Doors and trunk stay shut until the game has a reason to open them.
var doors_open := false
var trunk_open := false


static func blender_axis(name: String) -> Vector3:
	var s := name.strip_edges().to_upper()
	var sign := -1.0 if s.begins_with("-") else 1.0
	match s.trim_prefix("-").trim_prefix("+"):
		"X":
			return Vector3(sign, 0, 0)
		"Y":
			return Vector3(0, 0, -sign)
		"Z":
			return Vector3(0, sign, 0)
	return Vector3.ZERO


static func _group(name: String) -> String:
	for g in [["wing_arm", "wing_arm"], ["wing", "wing"], ["bargeboard", "aero"], ["flap_front", "aero"], ["headlight", "headlight"], ["skirt", "skirt"], ["thruster", "thruster"], ["door", "door"], ["trunk", "trunk"]]:
		if name.begins_with(g[0]):
			return g[1]
	return ""


func build(scene: Node) -> void:
	for n in scene.find_children("*", "Node3D", true, false):
		var extras = n.get_meta("extras", {})
		if not (extras is Dictionary):
			continue
		var node := n as Node3D
		var name := String(node.name)
		var group := _group(name)
		if extras.has("open_axis") and group != "":
			_parts.append({
				"node": node,
				"rest": node.transform,
				"group": group,
				"axis": blender_axis(String(extras["open_axis"])),
				"angle": deg_to_rad(float(extras.get("open_deg", 0.0))),
				"raise": Vector3(0, float(extras.get("raise_m", 0.0)), 0),
			})
		elif extras.has("deploy_m") and group != "":
			var axis_name := String(extras.get("deploy_axis", extras.get("deploy_axis_blender", "-Z")))
			_parts.append({
				"node": node,
				"rest": node.transform,
				"group": group,
				"slide": blender_axis(axis_name) * float(extras["deploy_m"]),
			})
		elif extras.has("spin_axis_blender"):
			_fans.append({"node": node, "rest": node.transform, "axis": blender_axis(String(extras["spin_axis_blender"]))})
	for g in TRAVEL:
		_state[g] = 0.0
		_target[g] = 0.0
	_apply_all()


func has_group(group: String) -> bool:
	for p in _parts:
		if p["group"] == group:
			return true
	return false


func is_empty() -> bool:
	return _parts.is_empty() and _fans.is_empty()


func state(group: String) -> float:
	return _state.get(group, 0.0)


func update(car: Car, delta: float) -> void:
	if delta <= 0.0:
		return
	var v := absf(car.speed)
	var braking := car.input_brake
	if v > AERO_ON or (braking > AIRBRAKE and v > AERO_OFF):
		_aero_up = true
	elif v < AERO_OFF:
		_aero_up = false
	_target["aero"] = 1.0 if _aero_up else 0.0
	_target["skirt"] = _target["aero"]
	_target["headlight"] = 1.0 if CarLights.on else 0.0
	_target["thruster"] = 1.0 if braking > THRUST_BRAKE and v > THRUST_SPEED else 0.0
	_target["door"] = 1.0 if doors_open else 0.0
	_target["trunk"] = 1.0 if trunk_open else 0.0
	var moved := false
	for g in TRAVEL:
		var s: float = _state[g]
		var t: float = _target[g]
		if s != t:
			_state[g] = move_toward(s, t, delta / TRAVEL[g])
			moved = true
	if moved:
		_apply_all()
	if not _fans.is_empty():
		var skirt: float = _state["skirt"]
		if skirt > 0.0:
			_fan_angle = wrapf(_fan_angle + skirt * (FAN_IDLE + FAN_PER_MS * v) * delta, -PI, PI)
			for f in _fans:
				var rest: Transform3D = f["rest"]
				(f["node"] as Node3D).transform = Transform3D(rest.basis * Basis(f["axis"], _fan_angle), rest.origin)


# Sets every group to its open state at once, for previews and tests.
func pose(amount: float) -> void:
	for g in TRAVEL:
		_state[g] = amount
		_target[g] = amount
	_apply_all()


func _apply_all() -> void:
	for p in _parts:
		var node: Node3D = p["node"]
		var rest: Transform3D = p["rest"]
		var group: String = p["group"]
		if p.has("slide"):
			node.transform = Transform3D(rest.basis, rest.origin + rest.basis * (p["slide"] as Vector3) * _ease(_state[group]))
			continue
		var turn := 0.0
		var rise := 0.0
		match group:
			"wing":
				var a: float = _state["aero"]
				rise = _ease(clampf(a / WING_RISE_END, 0.0, 1.0))
				turn = _ease(clampf((a - WING_PITCH_START) / (1.0 - WING_PITCH_START), 0.0, 1.0))
			"wing_arm":
				var a: float = _state["aero"]
				turn = _ease(clampf(a / WING_RISE_END, 0.0, 1.0))
			_:
				turn = _ease(_state[group])
				rise = turn
		var basis := rest.basis
		if p["angle"] != 0.0 and p["axis"] != Vector3.ZERO:
			basis = rest.basis * Basis(p["axis"], p["angle"] * turn)
		node.transform = Transform3D(basis, rest.origin + (p["raise"] as Vector3) * rise)


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
