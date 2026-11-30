extends SceneTree

const G := 9.81

var car: Car
var scenarios := ["settle", "launch", "brake", "skidpad", "limit", "power_oversteer", "backward_brake"]
var index := -1
var t := 0.0
var m := {}
var prev_vel := Vector3.ZERO
var lat_filtered := 0.0


func _initialize() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	car = Car.new()
	var tuning_path := OS.get_environment("TUNING")
	car.tuning = load(tuning_path) if tuning_path != "" else CarTuning.new()
	world.add_child(car)
	get_root().add_child(world)
	_next()


func _next() -> void:
	index += 1
	t = 0.0
	m = {"max_speed": 0.0, "max_lat_g": 0.0, "max_slip": 0.0, "spun": false, "stopped_at": -1.0}
	if index >= scenarios.size():
		quit()
		return
	lat_filtered = 0.0
	var start := Vector3(0, 0.7, 1900.0 if scenarios[index] == "launch" else 0.0)
	car.reset_to(Transform3D(Basis(), start))


func _launch_speed(v: float) -> void:
	car.linear_velocity = -car.global_transform.basis.z * v
	for w in car.wheels:
		w.spin = v / Car.WHEEL_RADIUS


func _hold_speed(target: float) -> float:
	return clampf((target - car.speed) * 0.6, 0.0, 1.0)


func _physics_process(delta: float) -> bool:
	if index >= scenarios.size():
		return true
	t += delta
	var name: String = scenarios[index]
	var v := car.speed
	var yaw_rate := car.angular_velocity.y
	var accel := (car.linear_velocity - prev_vel) / delta
	prev_vel = car.linear_velocity
	lat_filtered = lerpf(lat_filtered, absf(accel.dot(car.global_transform.basis.x)) / G, 0.1)
	var lat_g := lat_filtered
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var duration := 10.0
	match name:
		"settle":
			duration = 4.0
			if t > 3.0:
				m["rest_speed"] = car.linear_velocity.length()
				m["ride_height"] = car.global_position.y
				var total := 0.0
				for w in car.wheels:
					total += w.load
				m["load_vs_weight"] = total / (car.mass * G)
				m["front_load_pct"] = (car.wheels[0].load + car.wheels[1].load) / maxf(total, 1.0) * 100.0
		"launch":
			duration = 40.0
			throttle = 1.0 if t > 1.0 else 0.0
			if t > 1.0:
				if v >= 100.0 / 3.6 and not m.has("t100"):
					m["t100"] = t - 1.0
				if v >= 200.0 / 3.6 and not m.has("t200"):
					m["t200"] = t - 1.0
				m["max_speed"] = maxf(m["max_speed"], v * 3.6)
				m["gear"] = car.gear
		"brake":
			duration = 8.0
			if t > 1.0 and not m.has("braking"):
				_launch_speed(100.0 / 3.6)
				m["braking"] = true
				m["start_z"] = car.global_position.z
				m["start_t"] = t
			if m.has("braking"):
				brake = 1.0
				if t - m["start_t"] > 0.1 and v < 0.2 and m["stopped_at"] < 0.0:
					m["stopped_at"] = t - m["start_t"]
					m["distance"] = absf(car.global_position.z - m["start_z"])
				m["abs_seen"] = m.get("abs_seen", false) or car.abs_active
		"skidpad":
			duration = 12.0
			if t > 1.0 and not m.has("go"):
				_launch_speed(60.0 / 3.6)
				m["go"] = true
			steer = 0.35
			throttle = _hold_speed(60.0 / 3.6)
			if t > 9.0:
				m["lat_g"] = lat_g
				m["radius"] = absf(v / yaw_rate) if absf(yaw_rate) > 0.01 else 0.0
				m["slip_deg"] = rad_to_deg(car.body_slip)
				m["speed_kmh"] = v * 3.6
		"limit":
			duration = 9.0
			if t > 1.0 and not m.has("go"):
				_launch_speed(80.0 / 3.6)
				m["go"] = true
			if t > 1.0:
				steer = clampf((t - 1.5) / 6.0, 0.0, 1.0)
				throttle = _hold_speed(80.0 / 3.6)
				m["max_lat_g"] = maxf(m["max_lat_g"], lat_g)
				m["max_slip"] = maxf(m["max_slip"], absf(rad_to_deg(car.body_slip)))
				m["spun"] = m["spun"] or absf(car.body_slip) > deg_to_rad(60.0)
		"power_oversteer":
			duration = 9.0
			if t > 1.0 and not m.has("go"):
				_launch_speed(40.0 / 3.6)
				m["go"] = true
			if t > 1.0 and t < 2.0:
				steer = 0.5
				throttle = _hold_speed(40.0 / 3.6)
			elif t >= 2.0 and t < 4.5:
				steer = 0.5
				throttle = 1.0
				m["max_slip"] = maxf(m["max_slip"], absf(rad_to_deg(car.body_slip)))
				m["spun"] = m["spun"] or absf(car.body_slip) > deg_to_rad(80.0)
			else:
				steer = 0.0
				throttle = 0.0
				m["final_slip"] = absf(rad_to_deg(car.body_slip))
				m["final_speed"] = v * 3.6
		"backward_brake":
			duration = 6.0
			if t > 1.0 and not m.has("go"):
				_launch_speed(-25.0 / 3.6)
				m["go"] = true
				m["gear_before"] = car.gear
			if t > 1.0:
				brake = 1.0
				m["speed_after_1s"] = v * 3.6 if t < 2.0 else m.get("speed_after_1s", 0.0)
				if t > 1.1 and absf(v) < 0.3 and not m.has("stopped_in"):
					m["stopped_in"] = t - 1.0
				m["gear_end"] = car.gear
				m["final_kmh"] = v * 3.6
	car.input_steer = steer
	car.input_throttle = throttle
	car.input_brake = brake
	if t >= duration:
		_report(name)
		_next()
	return false


func _report(name: String) -> void:
	var parts: PackedStringArray = []
	for k in m.keys():
		if k in ["go", "braking", "start_z", "start_t"]:
			continue
		var value = m[k]
		parts.append("%s=%s" % [k, ("%.2f" % value) if value is float else str(value)])
	print("%-16s %s" % [name, "  ".join(parts)])
