extends SceneTree

# Exercise the actual keyboard controls, colliders and controller at 120 Hz.
const RUNS := [KEY_U, KEY_K, KEY_Y, KEY_F]
var drive: DriveScene
var tick := 0
var run := 0
var since := -120
var failures := 0
var roll := 0.0
var apex := 0.0
var inverted := false
var stopped := 0.0
var crossed := 0
var previous_vy := 0.0
var peak := 0.0
var contact := false
var gas := 0.0
var launch_time := 0.0
var parked: Array[Vector3] = []


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")  # the default flight tune, not a saved one
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.shift_pressed = shift
		e.pressed = down
		Input.parse_input_event(e)


func _check(ok: bool, message: String) -> void:
	print("ok  " if ok else "FAIL  ", message)
	if not ok:
		failures += 1


func _physics_process(dt: float) -> bool:
	tick += 1
	if tick == 60:
		drive.race.settings.car = float(CarCatalog.index_of("roadster"))
	if tick == 120:
		drive.start_mode("free", "playground")
	if tick < 180:
		return false
	var car := drive.car
	var code: Key = RUNS[run]
	if since == -120:
		_key(code, true)
	if since == -10 and code == KEY_U:
		_key(KEY_Y)
	if since == 0:
		_check(car._core.jet_forces().is_empty() and car._core.nitrogen_kg() == 250.0, "staged with a full supply")
		roll = 0.0
		apex = 0.0
		inverted = false
		stopped = 0.0
		crossed = 0
		contact = false
		parked.clear()
		for other in drive.playground.lineup:
			parked.append(other.global_position)
		_key(code)
	since += 1
	if since <= 1:
		return false
	var jets := car._core.jet_forces()
	if not jets.is_empty() and since < 2400:
		var up := car.global_basis.y
		apex = maxf(apex, car.position.y)
		roll += car.angular_velocity.dot(car.global_basis.z) * dt
		inverted = inverted or up.y < -0.95
		contact = contact or car.contact_count > 0 or car.wall_hits > 0
		if absf(up.y) < 0.35 and car.position.y > 5.0 and car.linear_velocity.length() < 0.5:
			stopped += dt
		if code == KEY_U or code == KEY_K:
			if crossed < parked.size() and car.position.z < parked[crossed].z:
				_check(absf(car.position.x - parked[crossed].x) < 1.5 and car.position.y > 2.0, "above car %d at %.2f m" % [crossed + 1, car.position.y])
				crossed += 1
		if code == KEY_F:
			var rear := jets[4] + jets[5] + jets[6] + jets[7]
			if rear > 0.0:
				launch_time += dt
			peak = maxf(peak, rear)
			gas += rear * dt / (55.0 * 9.80665)
			if jets[0] + jets[1] + jets[2] + jets[3] + jets[8] + jets[9] > 0.0 or rear > 80000.0:
				_check(false, "only rear bank during launch, limited to 80 kN")
		previous_vy = car.linear_velocity.y
		return false

	_check(since < 2400 and car._core.nitrogen_kg() < 250.0 and car._core.nitrogen_kg() > 0.0,
			"completed %s in %.3f s with %.1f kg remaining" % [OS.get_keycode_string(code), (since - 2) * dt, car._core.nitrogen_kg()])
	if code == KEY_F:
		_check(peak == 80000.0 and absf(250.0 - gas - car._core.nitrogen_kg()) < 0.001, "four 20 kN jets draw %.2f kg" % gas)
		_check(car.speed >= 26.8224 and car.speed < 27.5 and launch_time < 0.65,
				"%.3f seconds of thrust to %.2f mph" % [launch_time, car.speed / 0.44704])
	else:
		_check(car.global_basis.y.y > 0.99 and car.wheels.any(func(w): return w.grounded) and absf(previous_vy) < 0.85,
				"upright touchdown at %.3f m/s vertical" % previous_vy)
		_check(not contact, "no chassis contacts")
		if code == KEY_Y:
			_check(stopped > 0.7 and inverted and apex > 18.0 and car.global_basis.z.z < -0.98, "wall stop, overhang and return at %.2f m apex" % apex)
			_check(absf(roll - PI) < 0.15, "half roll %.1f degrees" % rad_to_deg(roll))
		else:
			_check(crossed == 5 and apex > 5.0, "cleared all five parked cars, apex %.2f m" % apex)
			_check(inverted == (code == KEY_K) and absf(roll - (TAU if code == KEY_K else 0.0)) < 0.15, "roll %.1f degrees" % rad_to_deg(roll))
	run += 1
	since = -120
	if run == RUNS.size():
		print("RESULT ", failures, " failures")
		quit(1 if failures else 0)
		return true
	return false
