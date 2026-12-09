class_name CarStats
extends RefCounted

const PS := 735.499
const LAUNCH_HEIGHT := 0.45
const STEP := 0.005


static func compute(t: CarTuning) -> Dictionary:
	var power := 0.0
	var rpm := t.idle_rpm
	while rpm <= t.redline_rpm:
		power = maxf(power, Car.torque_at(t, rpm) * rpm * TAU / 60.0)
		rpm += 25.0
	return {
		"power_ps": power / PS,
		"weight_kg": t.mass,
		"zero_100_s": _zero_to(t, 100.0 / 3.6),
		"zero_60mph_s": _zero_to(t, 60.0 / SpeedUnits.MPS_TO_MPH),
		"top_kmh": _top_speed(t) * 3.6,
	}


## The zero_100 stat is 0–100 km/h in metric and 0–60 mph otherwise;
## zero_label() names it.
static func describe(def: CarDefinition, metric := SpeedUnits.metric) -> Dictionary:
	var s := compute(def.factory_tuning)
	var power := "%s PS" % thousands(roundi(s["power_ps"]))
	var weight := "%s kg" % thousands(roundi(s["weight_kg"]))
	return {
		"detail": "%s · %s · RWD" % [power, weight],
		"stats": {
			"power": power,
			"weight": weight,
			"zero_100": "%.1f s" % s["zero_100_s" if metric else "zero_60mph_s"],
			"top": "%d %s" % [roundi(SpeedUnits.from_mps(s["top_kmh"] / 3.6, metric)), SpeedUnits.label(metric)],
		},
	}


static func zero_label(metric := SpeedUnits.metric) -> String:
	return "0–100" if metric else "0–60"


static func thousands(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out


static func _drive_force(t: CarTuning, v: float, gear: int, launch: bool) -> float:
	var ratio := t.gear_ratios[gear] * t.final_drive
	var rpm := v / t.wheel_radius_rear * ratio * 60.0 / TAU
	if rpm > t.redline_rpm:
		return 0.0
	if launch:
		rpm = maxf(rpm, t.launch_rpm)
	rpm = maxf(rpm, t.idle_rpm)
	return Car.torque_at(t, rpm) * ratio * t.drivetrain_efficiency / t.wheel_radius_rear


static func _resist(t: CarTuning, v: float) -> float:
	return 0.5 * Car.AIR_DENSITY * t.total_drag_area() * v * v + t.rolling_resistance * t.mass * 9.81


static func _top_speed(t: CarTuning) -> float:
	var top := 0.0
	var v := 1.0
	while v < 150.0:
		var f := 0.0
		for g in t.gear_ratios.size():
			f = maxf(f, _drive_force(t, v, g, false))
		if f >= _resist(t, v):
			top = v
		v += 0.1
	return top


static func _zero_to(t: CarTuning, target: float) -> float:
	var front_share := (t.wheelbase * 0.5 + t.com_forward) / t.wheelbase
	var v := 0.0
	var time := 0.0
	var gear := 0
	var shifting := 0.0
	var accel := 0.0
	var per_kg := CarTuning.AERO_KGF / (0.5 * Car.AIR_DENSITY * CarTuning.AERO_REF_SPEED * CarTuning.AERO_REF_SPEED)
	while v < target and time < 60.0:
		var ratio := t.gear_ratios[gear] * t.final_drive
		var rpm := v / t.wheel_radius_rear * ratio * 60.0 / TAU
		if rpm > t.shift_up_rpm and gear < t.gear_ratios.size() - 1:
			gear += 1
			shifting = t.shift_time
		var rear_load := t.mass * 9.81 * (1.0 - front_share) + t.mass * accel * LAUNCH_HEIGHT / t.wheelbase
		rear_load += 0.5 * Car.AIR_DENSITY * v * v * t.downforce_rear * per_kg
		var traction := rear_load * t.tire_grip * t.rear_grip_scale
		var drive := 0.0 if shifting > 0.0 else minf(_drive_force(t, v, gear, v < 8.0), traction)
		shifting -= STEP
		accel = (drive - _resist(t, v)) / t.mass
		v += accel * STEP
		time += STEP
	return time
