class_name CarActuators
extends RefCounted

# Moves a car model's active parts from the motion data its Blender source
# exports as glTF extras, so any car that carries them animates the same way:
#   open_axis + open_deg (+ raise_m)   hinge, matching rd_tools.pose() in Blender
#     low_drag_deg, air_brake_deg      extra wing positions (open_deg is high downforce)
#   deploy_m + deploy_axis(_blender)   slide along a local axis
#   spin_axis_blender                  spin about a local axis
# Parts are grouped by node name, and each group follows one 0..1 state that
# eases towards its target at a fixed travel time. The GT3 RS receives the
# wing and flap positions directly from the physics tick, including on rewind.
#
# The wing has three deployed positions, as on the real car: high downforce
# (the default when up, and always in corners), low drag (flat and back, on
# fast straights) and air brake (tipped up steeply under hard braking). The
# hood flap follows downforce demand. The bargeboards open with the wing.
# The floor seals work at low speed independently of the wing. The end
# seals retract at speed and the side seals stay down in low drag. The
# transition speeds are visual estimates. Fan power remains independent.
#
# The player can take any part off automatic from the car controls (click a
# part of the car, see CarControls): each control in CONTROLS is "auto" or a
# fixed position, and the doors and trunk only move when asked.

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
const SEAL_RETRACT := 90.0 / 3.6
const SEAL_LOWER := 72.0 / 3.6
const SEAL_CLEARANCE := 0.004
const FAN_IDLE := 60.0
const FAN_PER_MS := 3.0
const TO_LOW_DRAG := 0.8
const FROM_LOW_DRAG := 1.5
const BRAKE_TRAVEL := 0.45
# The GT3 RS has a fixed main plane. Both front flap pairs and the upper
# rear plane follow one setting, with no stowed position.
const DRS_SPEED := 100.0 / 3.6
const AERO_MODES := ["auto", "high", "low", "brake"]  # Same order as AeroMode in the core.
const MODES := ["high", "low", "brake"]
const FAN_SPIN_UP := 0.6
const FAN_SPIN_DOWN := 1.4
const TRAVEL := {
	"wing": 1.0,
	"flap": 0.6,
	"skirt": 0.6,
	"skirt_end": 0.6,
	"bargeboard": 0.75,
	"headlight": 0.45,
	"door_l": 1.2,
	"door_r": 1.2,
	"trunk": 1.0,
}
# What the player can set from the car controls: each control's groups (it is
# offered when the model has one of them, or fans for "fans") and its settings,
# the first being the default.
const CONTROLS := {
	"aero": {"groups": ["aero"], "options": AERO_MODES},
	"wing": {"groups": ["wing"], "options": ["auto", "stowed", "high", "low", "brake"]},
	"bargeboards": {"groups": ["bargeboard"], "options": ["auto", "in", "out"]},
	"flap": {"groups": ["flap"], "options": ["auto", "closed", "open"]},
	"fans": {"groups": ["skirt", "skirt_end"], "options": ["auto", "off", "on"]},
	"headlights": {"groups": ["headlight"], "options": ["auto", "off", "on"]},
	"door_l": {"groups": ["door_l"], "options": ["closed", "open"]},
	"door_r": {"groups": ["door_r"], "options": ["closed", "open"]},
	"trunk": {"groups": ["trunk"], "options": ["closed", "open"]},
}

var _parts: Array[Dictionary] = []
var _state := {}
var _target := {}
var _weight := {"high": 1.0, "low": 0.0, "brake": 0.0}
var _fans: Array[Dictionary] = []
var _fan_angle := 0.0
var _end_seals_down := true
var _seal_frame: Node3D
var _ground := Vector4.ZERO
var _aero_up := false
var _linked_aero := false
var aero_setting := 0
var _pushrod: Node3D
var _pin: Node3D
var _stroke := 0.0
var _fixed_lamps := false
var _low_time := 0.0
var mode := "high"
# The player's setting for each control in CONTROLS.
var control := {}
# Only parts explicitly operated since the last live update can move in Look Around.
var preview_groups := {}
var _fan_run := 1.0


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
	if name in ["skirt_front", "skirt_rear"]:
		return "skirt_end"
	if name.begins_with("aero_"):
		return "aero"
	if name.begins_with("door"):
		return "door_r" if name.ends_with("_r") else "door_l"
	for g in [["wing", "wing"], ["bargeboard", "bargeboard"], ["flap_front", "flap"], ["skirt", "skirt"], ["headlight", "headlight"], ["trunk", "trunk"]]:
		if name.begins_with(g[0]):
			return g[1]
	return ""


# Cache the weights of FL, FR, RL and RR for the four corners of each
# skirt before the wheels are reparented to the suspension. A rigid blade
# must clear the highest point under its own span, even during pitch/roll.
static func _seal_weights(scene: Node, panel: MeshInstance3D) -> Array[Vector4]:
	var weights: Array[Vector4] = []
	var front := scene.find_child("wheel_fl", true, false) as Node3D
	var rear := scene.find_child("wheel_rl", true, false) as Node3D
	if front == null or rear == null:
		return weights
	var bounds := panel.transform * panel.get_aabb()
	for z: float in [bounds.position.z, bounds.end.z]:
		var t := inverse_lerp(front.position.z, rear.position.z, z)
		for x: float in [bounds.position.x, bounds.end.x]:
			var u := inverse_lerp(front.position.x, -front.position.x, x)
			var v := inverse_lerp(rear.position.x, -rear.position.x, x)
			weights.append(Vector4((1-u)*(1-t), u*(1-t), (1-v)*t, v*t))
	return weights


func build(scene: Node) -> void:
	for n in scene.find_children("*", "Node3D", true, false):
		var extras = n.get_meta("extras", {})
		if not (extras is Dictionary):
			continue
		var node := n as Node3D
		var group := _group(String(node.name))
		if extras.has("stroke_m"):
			_pushrod = node
			_stroke = float(extras["stroke_m"])
			_pin = scene.find_child("wing_pin", true, false) as Node3D
		elif extras.has("open_axis") and group != "":
			var open := deg_to_rad(float(extras.get("open_deg", 0.0)))
			_parts.append({
				"node": node,
				"rest": node.transform,
				"group": group,
				"axis": blender_axis(String(extras["open_axis"])),
				"pitch_start": float(extras.get("pitch_start", 0.0)),
				"angles": {
					"high": open,
					"low": deg_to_rad(float(extras["low_drag_deg"])) if extras.has("low_drag_deg") else open,
					"brake": deg_to_rad(float(extras["air_brake_deg"])) if extras.has("air_brake_deg") else open,
				},
				"raise": Vector3(0, float(extras.get("raise_m", 0.0)), 0),
			})
		elif extras.has("deploy_m") and group != "":
			var axis_name := String(extras.get("deploy_axis", extras.get("deploy_axis_blender", "-Z")))
			var part := {
				"node": node,
				"rest": node.transform,
				"group": group,
				"slide": blender_axis(axis_name) * float(extras["deploy_m"]),
			}
			if group in ["skirt", "skirt_end"] and node is MeshInstance3D:
				_seal_frame = scene as Node3D
				part["contacts"] = _seal_weights(scene, node)
			_parts.append(part)
		elif extras.has("spin_axis_blender"):
			_fans.append({"node": node, "rest": node.transform, "axis": blender_axis(String(extras["spin_axis_blender"]))})
	for g in TRAVEL:
		_state[g] = 0.0
		_target[g] = 0.0
	_fixed_lamps = scene.find_child("glass_headlights", true, false) != null
	_linked_aero = has_group("aero")
	if _linked_aero:
		mode = "low"
		_weight = {"high": 0.0, "low": 1.0, "brake": 0.0}
	for c in CONTROLS:
		control[c] = CONTROLS[c]["options"][0]
	_apply_all()


func has_group(group: String) -> bool:
	for p in _parts:
		if p["group"] == group:
			return true
	return false


func is_empty() -> bool:
	return _parts.is_empty() and _fans.is_empty()


## The controls this model has parts for, in CONTROLS order.
func controls() -> Array:
	var out := []
	for c: String in CONTROLS:
		if (c == "fans" and not _fans.is_empty()) or (c == "headlights" and _fixed_lamps):
			out.append(c)
			continue
		for g: String in CONTROLS[c]["groups"]:
			if has_group(g):
				out.append(c)
				break
	return out


func get_control(id: String) -> String:
	return control.get(id, "")


func set_control(id: String, value: String) -> void:
	if CONTROLS.has(id) and value in CONTROLS[id]["options"]:
		if control.get(id) != value:
			for group in CONTROLS[id]["groups"]:
				preview_groups[group] = true
			if id == "wing":
				preview_groups["flap"] = true
				preview_groups["bargeboard"] = true
		control[id] = value
		if id == "aero":
			aero_setting = AERO_MODES.find(value)


# The native step returns the target and the actual blend used for the loads.
func sync_aero(target: int, low: float, brake: float) -> void:
	if not _linked_aero:
		return
	mode = AERO_MODES[target]
	if _weight["low"] == low and _weight["brake"] == brake:
		return
	_weight["low"] = low
	_weight["brake"] = brake
	_weight["high"] = 1.0 - low - brake
	_apply_all()


## The headlights' own setting: -1 follows the lighting, 0 off, 1 on.
func lights_forced() -> int:
	match control.get("headlights", "auto"):
		"on":
			return 1
		"off":
			return 0
	return -1


## How hard the ground-effect fans run, 0 (stopped) to 1, for their sound;
## 1 on a car without them, whose sound has no fans anyway.
func fan_level() -> float:
	return _fan_run if not _fans.is_empty() else 1.0


func state(group: String) -> float:
	return _state.get(group, 0.0)


func update(car: Car, delta: float, inspecting := false) -> void:
	if delta <= 0.0:
		return
	if inspecting and preview_groups.is_empty():
		return
	if not inspecting and not preview_groups.is_empty():
		preview_groups.clear()
	if not _linked_aero:
		_update_deployables(car, 0.0 if inspecting else delta)
	var lit := lights_forced()
	_target["headlight"] = 1.0 if (CarLights.on if lit < 0 else lit == 1) else 0.0
	_target["door_l"] = 1.0 if control["door_l"] == "open" else 0.0
	_target["door_r"] = 1.0 if control["door_r"] == "open" else 0.0
	_target["trunk"] = 1.0 if control["trunk"] == "open" else 0.0
	var moved := false
	for g in TRAVEL:
		if inspecting and not preview_groups.has(g):
			continue
		var s: float = _state[g]
		var t: float = _target[g]
		if s != t:
			_state[g] = move_toward(s, t, delta / TRAVEL[g])
			moved = true
	if not _linked_aero and (not inspecting or preview_groups.has("wing")):
		# The level wing drops quickly, but takes longer to rise from low
		# drag. A brake request always takes priority, even mid-transition.
		var travel := TO_LOW_DRAG if mode == "low" else FROM_LOW_DRAG
		if mode == "brake" or _weight["brake"] > 0.0:
			travel = BRAKE_TRAVEL
		for m in MODES:
			var w: float = _weight[m]
			var want := 1.0 if m == mode else 0.0
			if w != want:
				_weight[m] = move_toward(w, want, delta / travel)
				moved = true
	if _seal_frame != null and (_state["skirt"] > 0.0 or _state["skirt_end"] > 0.0):
		# Read existing tyre contacts only. No extra ray casts or changes to
		# suspension, fan power or the collision shape.
		var frame := _seal_frame.global_transform
		for i in 4:
			var wheel = car.wheels[i]
			var y := 0.0
			if wheel.grounded:
				y = frame.basis.y.dot(wheel.contact - frame.origin)
			if absf(_ground[i] - y) > 0.0005:
				_ground[i] = y
				moved = true
	if moved:
		_apply_all()
	if not _fans.is_empty() and not inspecting:
		var run := 0.0 if control["fans"] == "off" or car.hover_active() else 1.0
		_fan_run = move_toward(_fan_run, run, delta / (FAN_SPIN_UP if run > _fan_run else FAN_SPIN_DOWN))
		_fan_angle = wrapf(_fan_angle + (FAN_IDLE + FAN_PER_MS * absf(car.speed)) * _fan_run * _fan_run * delta, -PI, PI)
		_spin_fans(_fan_angle)


func _spin_fans(angle: float) -> void:
	for f in _fans:
		var rest: Transform3D = f["rest"]
		(f["node"] as Node3D).transform = Transform3D(rest.basis * Basis(f["axis"], angle), rest.origin)


func _update_deployables(car: Car, delta: float) -> void:
	# Only forward motion should deploy the automatic aero.
	var v := car.speed
	var braking := car.input_brake
	var steer := absf(car.input_steer)
	var lat_g := absf(car.angular_velocity.y * v) / G
	if v > AERO_ON or (braking > AIRBRAKE and v > AERO_OFF):
		_aero_up = true
	elif v < AERO_OFF:
		_aero_up = false
	_update_mode(v, braking, steer, lat_g, delta)
	var wing: String = control["wing"]
	if wing in MODES:
		mode = wing
	var wing_up := _aero_up if wing == "auto" else wing != "stowed"
	var downforce := wing_up and mode != "low"
	_target["wing"] = 1.0 if wing_up else 0.0
	_target["flap"] = _forced("flap", "open", "closed", downforce)
	_target["bargeboard"] = _forced("bargeboards", "out", "in", wing_up)
	var seal_speed := absf(v)
	if seal_speed > SEAL_RETRACT:
		_end_seals_down = false
	elif seal_speed < SEAL_LOWER:
		_end_seals_down = true
	_target["skirt_end"] = _forced("fans", "on", "off", _end_seals_down)
	_target["skirt"] = 0.0 if control["fans"] == "off" else 1.0
	if car.hover_active():
		_target["skirt"] = 0.0
		_target["skirt_end"] = 0.0


func _forced(id: String, on: String, off: String, auto: bool) -> float:
	var c: String = control[id]
	return 1.0 if c == on or (c == "auto" and auto) else 0.0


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


## Showroom only. Draw a sample of the authored travel without writing control
## overrides, native aero weights or saved settings. An empty group restores
## the current automatic or manually selected pose.
func preview(group := "", travel := 0.0, fan_angle := 0.0) -> void:
	_apply_all(group, travel)
	_spin_fans(fan_angle if group == "fans" else _fan_angle)


func _apply_all(preview_group := "", stroke := 0.0) -> void:
	var total := 0.0
	for m in MODES:
		total += _weight[m]
	for p in _parts:
		var node: Node3D = p["node"]
		var rest: Transform3D = p["rest"]
		var group: String = p["group"]
		var amount := 1.0 if group == "aero" else _ease(_state[group])
		if group == preview_group and group != "aero":
			amount = stroke
		if p.has("slide"):
			var travel := rest.basis * (p["slide"] as Vector3) * amount
			if p.has("contacts"):
				# The exported skirt origins sit on the rubber wear edges.
				for weights: Vector4 in p["contacts"]:
					var limit := weights.dot(_ground) + SEAL_CLEARANCE - rest.origin.y
					travel.y = maxf(travel.y, minf(0.0, limit))
			node.transform = Transform3D(rest.basis, rest.origin + travel)
			continue
		var angles: Dictionary = p["angles"]
		var angle: float = angles["high"]
		if group == "aero" and preview_group == "aero":
			# The GT3 RS links the two flap pairs and upper wing. The
			# air-brake stroke beyond high downforce is for braking only.
			angle = lerpf(angles["low"], angles["high"], stroke)
		elif (group == "wing" or group == "aero") and total > 0.0:
			var start: float = p["pitch_start"]
			if start > 0.0:
				amount = smoothstep(start, 1.0, amount)
			if group != preview_group:
				angle = 0.0
				for m in MODES:
					angle += angles[m] * _weight[m] / total
		var basis := rest.basis
		if p["axis"] != Vector3.ZERO:
			basis = rest.basis * Basis(p["axis"], angle * amount)
		node.transform = Transform3D(basis, rest.origin + (p["raise"] as Vector3) * amount)
	# Both hydraulic rods share a mesh pointing down local Y. Their upper
	# bearings stay on the uprights while the lower pins ride the flap.
	if _pin != null and _stroke > 0.0:
		var end := _pin.get_parent_node_3d().transform * _pin.position
		var up := (_pushrod.position - end) / _stroke
		_pushrod.basis = Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up).normalized())


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
