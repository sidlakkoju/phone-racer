class_name GarageInspection
extends RefCounted

## Orbit the parked model, never the player's physics body. Coordinates are
## relative to the grid box, with +Z at the rear and Y measured from the road.
const HOME := Vector3(2.145, 6.86, 2.42) # azimuth, horizontal radius, height
const CENTER := Vector3(0, 0.55, 0)
const STEERING := ["max_steer_deg", "high_speed_steer_deg", "rear_steer_low", "rear_steer_high"]

var orbit := HOME
var aim := CENTER
var fov := 33.35
var field := ""
var group := ""
var whole := true
var _pose := HOME
var _look := CENTER
var _lens := 33.35
var _zoom := 1.0
var _turn := Vector2.ZERO
var _display: Car
var _body_rest := Transform3D.IDENTITY
var _travel := 0.0
var _fan_angle := 0.0
var _delay := 0.0
var _value := 0.0
var _manual := false
var _blades: Array[MeshInstance3D] = []
var _cutaway: ShaderMaterial
var _duct: ShaderMaterial


func reset() -> void:
	_show_blades(false)
	if is_instance_valid(_display):
		for w in _display.wheels:
			w.steered.rotation.y = 0.0
		if _display.model() != null:
			_display.model().actuators.preview()
			if _display.has_method(&"set_parked_suspension"):
				_display.call(&"set_parked_suspension", _display.tuning)
			else:
				_display.model().transform = _body_rest
	_display = null
	field = ""
	group = ""


func begin() -> void:
	reset()
	orbit = HOME
	aim = CENTER
	fov = 33.35
	overview(false)


func overview(manual := true) -> void:
	whole = true
	_manual = manual
	_turn = Vector2.ZERO
	_zoom = 1.0


func drag(motion: Vector2) -> void:
	_manual = true
	_turn.x += motion.x * 0.006
	_turn.y = clampf(_turn.y + motion.y * 0.005, -1.1, 1.15)


func zoom(factor: float) -> void:
	_manual = true
	_zoom = clampf(_zoom * factor, 0.38, 1.5)


func replay() -> void:
	_travel = 0.0
	_delay = 0.12


func can_focus() -> bool:
	return _pose != HOME


func focus(panel: TuningPanel) -> void:
	var row := panel.selected_row()
	if row < 0:
		return
	overview(false)
	var t := panel.schema.car.tuning
	var model := panel.schema.car.model()
	var act := model.actuators if model != null else null
	var linked := act != null and act.has_group("aero")
	field = panel.schema.field(row)
	_value = panel.schema.value(row)
	_pose = HOME
	_look = CENTER
	_lens = 33.35
	group = ""
	match field:
		"downforce_front":
			if linked:
				group = "aero"
				_pose = Vector3(0.455, 3.86, 0.64)
				_look = Vector3(0.59, 0.26, -1.87)
				_lens = 23.0
			elif act != null and act.has_group("flap"):
				group = "flap"
				_pose = Vector3(0.72, 4.4, 1.45)
				_look = Vector3(0, 0.74, -1.76)
				_lens = 24.0
			else:
				_pose = Vector3(0.54, 5.25, 1.18)
				_look = Vector3(0, 0.44, -1.6)
		"downforce_rear":
			if linked:
				group = "aero"
			elif act != null and act.has_group("wing"):
				group = "wing"
			_pose = Vector3(2.68, 4.88, 1.88 if group != "" else 1.25)
			_look = Vector3(0, 1.2 if linked else (0.95 if group != "" else 0.48), t.body_length * 0.43)
			_lens = 28.0
		"fan_downforce":
			if act != null and "fans" in act.controls():
				group = "fans"
				_pose = Vector3(PI, 4.1, 0.38)
				_look = Vector3(0, 0.36, 2.03)
				_lens = 26.0
		_:
			var rear := field in GarageSetup.REAR or field in ["spring_rear", "anti_roll_rear"]
			if rear or panel._category_name() in ["Steering", "Tyres & brakes"] or field in ["spring_front", "anti_roll_front"]:
				_pose = Vector3(2.18 if rear else 0.95, 4.18, 0.85)
				_look = Vector3(t.body_width * 0.44, 0.44, t.wheelbase * (0.5 if rear else -0.5))
				_lens = 29.0
	whole = not can_focus()
	_delay = 0.38 if not whole else 0.0
	_travel = 0.0


func step(panel: TuningPanel, car: Car, delta: float) -> void:
	if car == null or car.definition != panel.schema.car.definition:
		return
	if _display != car:
		_display = car
		if car.model() != null:
			_body_rest = car.model().transform
	var row := panel.selected_row()
	if field != panel.schema.field(row) or (whole and can_focus() and not _manual and _value != panel.schema.value(row)):
		focus(panel)
	_value = panel.schema.value(row)
	var k := 1.0 - exp(-delta * 10.0)
	# As the user orbits away from a detail, widen the view before the
	# opposite side of the car can occlude it.
	var wide := 1.0 if whole else smoothstep(0.18, 1.45, absf(_turn.x))
	var to := _pose.lerp(HOME, wide)
	var target := _look.lerp(CENTER, wide)
	var away := smoothstep(0.0, 1.2, absf(_turn.x)) * wide
	target.y -= 0.16 * away
	var pitch := atan2(to.z - target.y, to.y)
	var length := Vector2(to.y, to.z - target.y).length()
	pitch = clampf(pitch + _turn.y, -0.3, 1.26)
	var azimuth := (HOME.x if whole else _pose.x) + _turn.x
	orbit.x = lerp_angle(orbit.x, azimuth, k)
	orbit.y = lerpf(orbit.y, length * cos(pitch), k)
	orbit.z = lerpf(orbit.z, maxf(0.12, target.y + length * sin(pitch)), k)
	aim = aim.lerp(target, k)
	fov = lerpf(fov, lerpf(_lens, 33.35 + 5.0 * away, wide) * _zoom, k)
	_preview(panel, row, delta)
	_show_blades(cutaway() and not whole and wide < 0.4 and orbit.y < 4.8)


func cutaway() -> bool:
	return group == "aero" and field == "downforce_front"


func _show_blades(on: bool) -> void:
	if not on:
		for mesh in _blades:
			if is_instance_valid(mesh):
				mesh.material_overlay = null
		_blades.clear()
		return
	if not _blades.is_empty():
		return
	if _cutaway == null:
		_cutaway = ShaderMaterial.new()
		_cutaway.shader = preload("res://scripts/menu/duct_preview.gdshader")
		_duct = _cutaway.duplicate()
		_duct.set_shader_parameter("housing", true)
		_cutaway.render_priority = 1
	for part in ["aero_vane", "aero_blade", "aero_duct"]:
		var mesh := _display.find_child(part, true, false) as MeshInstance3D
		if mesh != null:
			_blades.append(mesh)
			mesh.material_overlay = _duct if part == "aero_duct" else _cutaway


func _preview(panel: TuningPanel, row: int, delta: float) -> void:
	var schema := panel.schema
	var t := schema.car.tuning
	var fast := field in ["rear_steer_high", "high_speed_steer_deg"]
	var lock := deg_to_rad(t.high_speed_steer_deg if fast else t.max_steer_deg)
	if field.begins_with("rear_steer"):
		lock = minf(lock, deg_to_rad(5.0 if fast else 6.5))
	var k := 1.0 - exp(-delta * 12.0)
	for w in _display.wheels:
		var angle := lock if w.front else t.rear_steer(lock, 30.0 if fast else 0.0)
		w.steered.rotation.y = lerpf(w.steered.rotation.y, -angle if field in STEERING else 0.0, k)
	var model := _display.model()
	if model == null:
		return
	# Follow a held slider directly. Ease discrete edits such as a reset.
	var sliding := panel._dragging and field in ["spring_front", "spring_rear"]
	_suspension(t, 1.0 if sliding else k)
	# Downforce is a load at 200 km/h, not a hinge angle. Illustrate its
	# relative setting over the real rig's travel on this model only.
	_delay = maxf(0.0, _delay - delta)
	var fraction := clampf(_value / schema.max_value(row), 0.0, 1.0) if group != "" else 0.0
	_travel = move_toward(_travel, sqrt(fraction) if _delay == 0.0 else 0.0, delta * 1.75)
	_fan_angle = wrapf(_fan_angle + delta * CarActuators.FAN_IDLE * _travel, -PI, PI)
	model.actuators.preview(group, _travel, _fan_angle)


func _suspension(t: CarTuning, k: float) -> void:
	# Use the model's travel limits when the parked suspension rig is available.
	if _display.has_method(&"set_parked_suspension"):
		_display.call(&"set_parked_suspension", t, k)
		return
	var model := _display.model()
	var base := _display.tuning
	var front := clampf(t.static_compression(true) - base.static_compression(true), -0.06, 0.045)
	var rear := clampf(t.static_compression(false) - base.static_compression(false), -0.06, 0.04)
	model.position.y = lerpf(model.position.y, _body_rest.origin.y - (front + rear) * 0.5, k)
	model.rotation.x = lerpf(model.rotation.x, atan2(rear - front, t.wheelbase), k)
