class_name TuningSchema
extends RefCounted

const SHAPER_PATH := "res://tuning/steering.tres"

const ROWS := [
	["Phone tilt", "shaper", "max_tilt_deg", 1.0, 15.0, 120.0],
	["Phone tilt", "shaper", "deadzone", 0.005, 0.0, 0.3],
	["Phone tilt", "shaper", "exponent", 0.05, 0.5, 3.0],
	["Steering", "car", "max_steer_deg", 1.0, 10.0, 60.0],
	["Steering", "car", "high_speed_steer_deg", 0.5, 2.0, 30.0],
	["Steering", "car", "steer_speed_ref", 1.0, 10.0, 90.0],
	["Steering", "car", "steer_smoothing", 0.005, 0.0, 0.2],
	["Steering", "car", "countersteer_assist", 0.05, 0.0, 1.5],
	["Steering", "car", "rear_steer_low", 0.01, -0.3, 0.0],
	["Steering", "car", "rear_steer_high", 0.01, 0.0, 0.4],
	["Assists", "car", "tc_enabled", 1.0, 0.0, 1.0],
	["Assists", "car", "tc_min_speed", 5.0, 0.0, 200.0],
	["Assists", "car", "tc_slip_limit", 0.1, 1.0, 4.0],
	["Assists", "car", "abs_enabled", 1.0, 0.0, 1.0],
	["Tires", "car", "tire_grip", 0.02, 0.5, 1.7],
	["Tires", "car", "rear_grip_scale", 0.01, 0.6, 1.4],
	["Tires", "car", "peak_slip_ratio", 0.005, 0.03, 0.3],
	["Tires", "car", "peak_slip_angle_deg", 0.25, 2.0, 20.0],
	["Tires", "car", "tire_falloff", 0.05, 1.05, 1.95],
	["Tires", "car", "load_sensitivity", 0.01, 0.6, 1.0],
	["Suspension", "car", "spring_front", 1000.0, 10000.0, 250000.0],
	["Suspension", "car", "spring_rear", 1000.0, 10000.0, 250000.0],
	["Suspension", "car", "damper_bump", 100.0, 500.0, 20000.0],
	["Suspension", "car", "damper_rebound", 100.0, 500.0, 20000.0],
	["Suspension", "car", "anti_roll_front", 1000.0, 0.0, 150000.0],
	["Suspension", "car", "anti_roll_rear", 1000.0, 0.0, 150000.0],
	["Engine", "car", "peak_torque", 10.0, 100.0, 1500.0],
	["Engine", "car", "final_drive", 0.05, 2.0, 10.0],
	["Engine", "car", "shift_up_rpm", 100.0, 4000.0, 9500.0],
	["Engine", "car", "shift_down_rpm", 100.0, 1500.0, 8000.0],
	["Engine", "car", "lsd_stiffness", 5.0, 0.0, 200.0],
	["Engine", "car", "lsd_preload", 10.0, 0.0, 1000.0],
	["Engine", "car", "torque_vectoring", 0.5, 0.0, 20.0],
	["Engine", "car", "reverse_engage_kmh", 0.5, 0.5, 20.0],
	["Brakes", "car", "brake_torque", 250.0, 1000.0, 30000.0],
	["Brakes", "car", "brake_bias_front", 0.01, 0.3, 0.9],
	["Body", "car", "mass", 25.0, 600.0, 3000.0],
	["Body", "car", "com_height", 0.01, -0.3, 0.6],
	["Body", "car", "com_forward", 0.02, -0.6, 0.6],
	["Downforce (kg at 200 km/h)", "car", "downforce_front", 5.0, 0.0, 500.0],
	["Downforce (kg at 200 km/h)", "car", "downforce_rear", 5.0, 0.0, 700.0],
	["Aero", "car", "fan_downforce", 50.0, 0.0, 5000.0],
	["Aero", "car", "aero_ride_sensitivity", 0.05, 0.0, 2.0],
	["Aero", "car", "drag_area", 0.02, 0.1, 2.0],
]

var car: Car
var rows: Array = ROWS.duplicate()
var _targets := {}
var _paths := {}
var _defaults := {}


func _init(target_car: Car, target_shaper: SteeringShaper) -> void:
	car = target_car
	register("car", car.tuning, car.definition.tuning_path())
	register("shaper", target_shaper, SHAPER_PATH)


func register(key: String, resource: Resource, path: String, extra_rows: Array = []) -> void:
	_targets[key] = resource
	_paths[key] = path
	_defaults[key] = resource.get_script().new()
	if resource is CarTuning:
		var def := CarCatalog.find((resource as CarTuning).car_id)
		if def != null:
			_defaults[key] = def.factory_tuning
	if resource is EngineSound:
		var def := CarCatalog.find((resource as EngineSound).car_id)
		if def != null and def.engine_sound != null:
			_defaults[key] = def.engine_sound
	rows.append_array(extra_rows)


func is_toggle(i: int) -> bool:
	return String(rows[i][2]).ends_with("_enabled")


func _target(i: int) -> Resource:
	return _targets.get(rows[i][1])


func value(i: int) -> float:
	var target := _target(i)
	return float(target.get(rows[i][2])) if target else 0.0


func default_value(i: int) -> float:
	var d: Resource = _defaults.get(rows[i][1])
	return float(d.get(rows[i][2])) if d else 0.0


func set_value(i: int, v: float) -> void:
	var row: Array = rows[i]
	var target := _target(i)
	if target == null:
		return
	if is_toggle(i):
		v = 1.0 if v > 0.5 else 0.0
	else:
		v = clampf(snappedf(v, float(row[3]) * 0.1), float(row[4]), float(row[5]))
	target.set(row[2], v)
	if row[1] == "car":
		car.apply_tuning()


func nudge(i: int, direction: float, scale := 1.0) -> void:
	if is_toggle(i):
		set_value(i, 0.0 if value(i) > 0.5 else 1.0)
	else:
		set_value(i, value(i) + direction * float(rows[i][3]) * scale)


func reset(i: int) -> void:
	set_value(i, default_value(i))


func save() -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tuning"))
	var failed: PackedStringArray = []
	for key in _targets:
		if ResourceSaver.save(_targets[key], _paths[key]) != OK:
			failed.append(key)
	return "Saved" if failed.is_empty() else "Save failed: %s" % ", ".join(failed)


func schema_dict() -> Dictionary:
	var out := []
	for i in rows.size():
		var row: Array = rows[i]
		out.append({"g": row[0], "n": row[2], "s": row[3], "min": row[4], "max": row[5], "d": default_value(i), "b": is_toggle(i)})
	return {"t": "schema", "rows": out, "v": values()}


func values() -> Array:
	var result := []
	for i in rows.size():
		result.append(value(i))
	return result
