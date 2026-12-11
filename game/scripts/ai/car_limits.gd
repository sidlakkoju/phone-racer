class_name CarLimits
extends RefCounted

const G := 9.81
const LAT_FACTOR := 0.84
const BRAKE_FACTOR := 0.91
const TRACTION_FACTOR := 0.62

var mu_lat := 1.0
var mu_brake := 1.05
var normal_g := G
var downforce_k := 0.0
var drag_k := 0.0
var rolling := 0.0
var brake_full := 15.0
var top_speed := 80.0
var mass := 1450.0
## The tuning these limits come from (for the native line solver).
var tuning: CarTuning

var _accel_table := PackedFloat32Array()
const TABLE_STEP := 1.0


func _init(t: CarTuning) -> void:
	tuning = t
	mass = t.mass
	mu_lat = t.tire_grip * LAT_FACTOR
	mu_brake = t.tire_grip * BRAKE_FACTOR
	downforce_k = 0.5 * Car.AIR_DENSITY * t.downforce_area() / t.mass
	drag_k = 0.5 * Car.AIR_DENSITY * t.total_drag_area() / t.mass
	rolling = t.rolling_resistance * G
	normal_g = G * pow(1.0 + t.fan_downforce / t.mass, t.load_sensitivity)
	brake_full = t.brake_torque / (0.5 * (t.wheel_radius_front + t.wheel_radius_rear)) / t.mass
	_accel_table.resize(121)
	top_speed = 0.0
	for i in _accel_table.size():
		var v := i * TABLE_STEP
		var best := 0.0
		for ratio: float in t.gear_ratios:
			var rpm := v / t.wheel_radius_rear * ratio * t.final_drive * 60.0 / TAU
			if rpm > t.shift_up_rpm + 150.0 or rpm > t.redline_rpm:
				continue
			var force := Car.torque_at(t, maxf(rpm, t.launch_rpm)) * ratio * t.final_drive * t.drivetrain_efficiency / t.wheel_radius_rear
			best = maxf(best, force)
		var traction := t.tire_grip * TRACTION_FACTOR * (normal_g + downforce_k * v * v)
		var a := minf(best / t.mass, traction) - drag_k * v * v - rolling
		_accel_table[i] = a
		if a > 0.05:
			top_speed = v


func lateral(v: float) -> float:
	return mu_lat * (normal_g + downforce_k * v * v)


func braking(v: float) -> float:
	return mu_brake * (normal_g + downforce_k * v * v) + drag_k * v * v + rolling


func accel(v: float) -> float:
	var x := clampf(v / TABLE_STEP, 0.0, _accel_table.size() - 1.001)
	var i := int(x)
	return lerpf(_accel_table[i], _accel_table[i + 1], x - i)


func corner_speed(kappa: float, scale: float) -> float:
	var k := absf(kappa)
	var mu := mu_lat * scale
	var denom := k - mu * downforce_k
	if denom <= 1e-6:
		return top_speed
	return minf(sqrt(mu * G / denom), top_speed)
