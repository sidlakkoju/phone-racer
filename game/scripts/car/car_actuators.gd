class_name CarActuators
extends RefCounted

# Moves a car model's active parts from the motion data its Blender source
# exports as glTF extras, so any car that carries them animates the same way:
#   open_axis + open_deg (+ raise_m)   hinge, matching rd_tools.pose() in Blender
#     low_drag_deg, air_brake_deg      extra wing positions (open_deg is high downforce)
#   deploy_m + deploy_axis(_blender)   slide along a local axis
#   spin_axis_blender                  spin about a local axis
# Parts are grouped by node name, and each group follows one 0..1 state that
# eases towards its target at a fixed travel time. Purely visual: nothing here
# feeds back into the physics.
#
# The wing has three deployed positions, as on the real car: high downforce
# (the default when up, and always in corners), low drag (flat and back, on
# fast straights) and air brake (tipped up steeply under hard braking). The
# front flap and skirts follow downforce demand: out with high downforce and
# the air brake, in for low drag. The bargeboards (the active panels in the
# front fenders) deploy with the wing and stay out at any speed while it is up. The thrusters are fixed to the
# body, as on the real car, so nothing here moves them. The ground-effect fans
# run from a standstill, as on the real car, and speed up as the car does.

const G := 9.81
const AERO_ON := 80.0 / 3.6
const AERO_OFF := 60.0 / 3.6
const AIRBRAKE := 0.5
const AIRBRAKE_SPEED := 100.0 / 3.6
const LOW_DRAG_ON := 200.0 / 3.6
const LOW_DRAG_OFF := 180.0 / 3.6
const LOW_DRAG_HOLD := 0.5
const STRAIGHT_LAT_G := 0.3
const STRAIGHT_STEER := 0.1
const CORNER_LAT_G := 0.5
const CORNER_STEER := 0.2
const FAN_IDLE := 60.0
const FAN_PER_MS := 3.0
const MODE_TRAVEL := 0.45
const MODES := ["high", "low", "brake"]
const TRAVEL := {
	"wing": 1.0,
	"downforce": 0.6,
	"bargeboard": 0.6,
	"headlight": 0.45,
	"door": 1.2,
	"trunk": 1.0,
}

var _parts: Array[Dictionary] = []
var _state := {}
var _target := {}
var _weight := {"high": 1.0, "low": 0.0, "brake": 0.0}
var _fans: Array[Dictionary] = []
var _fan_angle := 0.0
var _aero_up := false
var _low_time := 0.0
var mode := "high"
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
	for g in [["wing", "wing"], ["bargeboard", "bargeboard"], ["flap_front", "downforce"], ["skirt", "downforce"], ["headlight", "headlight"], ["door", "door"], ["trunk", "trunk"]]:
		if name.begins_with(g[0]):
			return g[1]
	return ""


func build(scene: Node) -> void:
	for n in scene.find_children("*", "Node3D", true, false):
		var extras = n.get_meta("extras", {})
		if not (extras is Dictionary):
			continue
		var node := n as Node3D
		var group := _group(String(node.name))
		if extras.has("open_axis") and group != "":
			var open := deg_to_rad(float(extras.get("open_deg", 0.0)))
			_parts.append({
				"node": node,
				"rest": node.transform,
				"group": group,
				"axis": blender_axis(String(extras["open_axis"])),
				"angles": {
					"high": open,
					"low": deg_to_rad(float(extras["low_drag_deg"])) if extras.has("low_drag_deg") else open,
					"brake": deg_to_rad(float(extras["air_brake_deg"])) if extras.has("air_brake_deg") else open,
				},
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
	var steer := absf(car.input_steer)
	var lat_g := absf(car.angular_velocity.y * v) / G
	if v > AERO_ON or (braking > AIRBRAKE and v > AERO_OFF):
		_aero_up = true
	elif v < AERO_OFF:
		_aero_up = false
	_update_mode(v, braking, steer, lat_g, delta)
	_target["wing"] = 1.0 if _aero_up else 0.0
	_target["downforce"] = 1.0 if _aero_up and mode != "low" else 0.0
	_target["bargeboard"] = 1.0 if _aero_up else 0.0
	_target["headlight"] = 1.0 if CarLights.on else 0.0
	_target["door"] = 1.0 if doors_open else 0.0
	_target["trunk"] = 1.0 if trunk_open else 0.0
	var moved := false
	for g in TRAVEL:
		var s: float = _state[g]
		var t: float = _target[g]
		if s != t:
			_state[g] = move_toward(s, t, delta / TRAVEL[g])
			moved = true
	for m in MODES:
		var w: float = _weight[m]
		var want := 1.0 if m == mode else 0.0
		if w != want:
			_weight[m] = move_toward(w, want, delta / MODE_TRAVEL)
			moved = true
	if moved:
		_apply_all()
	if not _fans.is_empty():
		_fan_angle = wrapf(_fan_angle + (FAN_IDLE + FAN_PER_MS * v) * delta, -PI, PI)
		for f in _fans:
			var rest: Transform3D = f["rest"]
			(f["node"] as Node3D).transform = Transform3D(rest.basis * Basis(f["axis"], _fan_angle), rest.origin)


func _update_mode(v: float, braking: float, steer: float, lat_g: float, delta: float) -> void:
	var straight := lat_g < STRAIGHT_LAT_G and steer < STRAIGHT_STEER
	_low_time = _low_time + delta if v > LOW_DRAG_ON and straight else 0.0
	if braking > AIRBRAKE and v > AIRBRAKE_SPEED:
		mode = "brake"
	elif mode == "low":
		if v < LOW_DRAG_OFF or lat_g > CORNER_LAT_G or steer > CORNER_STEER:
			mode = "high"
	elif _low_time > LOW_DRAG_HOLD:
		mode = "low"
	else:
		mode = "high"


# Sets every group to its open state at once, in one wing position, for
# previews and tests.
func pose(amount: float, wing_mode := "high") -> void:
	mode = wing_mode
	for m in MODES:
		_weight[m] = 1.0 if m == wing_mode else 0.0
	for g in TRAVEL:
		_state[g] = amount
		_target[g] = amount
	_apply_all()


func _apply_all() -> void:
	var total := 0.0
	for m in MODES:
		total += _weight[m]
	for p in _parts:
		var node: Node3D = p["node"]
		var rest: Transform3D = p["rest"]
		var group: String = p["group"]
		var amount := _ease(_state[group])
		if p.has("slide"):
			node.transform = Transform3D(rest.basis, rest.origin + rest.basis * (p["slide"] as Vector3) * amount)
			continue
		var angles: Dictionary = p["angles"]
		var angle: float = angles["high"]
		if group == "wing" and total > 0.0:
			angle = 0.0
			for m in MODES:
				angle += angles[m] * _weight[m] / total
		var basis := rest.basis
		if p["axis"] != Vector3.ZERO:
			basis = rest.basis * Basis(p["axis"], angle * amount)
		node.transform = Transform3D(basis, rest.origin + (p["raise"] as Vector3) * amount)


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
