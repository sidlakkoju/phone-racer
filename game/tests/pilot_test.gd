extends SceneTree

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1


func _wait(count: int) -> void:
	for i in count:
		await physics_frame


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _run() -> void:
	var link := PhoneReceiver.new()
	var packet := PackedByteArray()
	packet.resize(52)
	packet.encode_float(44, 0.25)
	packet.encode_float(48, -0.5)
	link._ingest(packet, 1, 0, 1, "phone")
	_check(link._flight_angles == Vector2(0.25, -0.5), "extended motion packet")
	for length in [44, 40, 32]:
		packet.resize(length)
		_check(link._ingest(packet, 54 - length, 0, 2, "phone") and link._flight_angles == Vector2.ZERO, "legacy %d-byte packet clears angles" % length)
	link.free()
	await _wait(40)
	drive.race.settings.car = float(CarCatalog.index_of("roadster"))
	drive.start_mode("free", "playground")
	drive.goto("runway")
	await _wait(140)
	var touch := drive.touch
	var car := drive.car
	var gas := touch._r("throttle_track").position
	var boost := touch._r("boost").get_center()
	var fly := touch._r("fly").get_center()
	touch._down(1, gas)
	touch._down(2, boost)
	await _wait(16)
	var jets := car._core.jet_forces()
	_check(car.input_throttle > 0.99 and jets.size() == 10 and jets[4] == 20000 and jets[7] == 20000, "throttle plus full boost")
	touch._up(2, boost, false)
	await _wait(6)
	_check(not car._core.jet_active() and car.input_throttle > 0.99, "release only boost")
	touch._down(2, fly)
	touch._up(2, fly, false)
	await _wait(120)
	_check(car.pilot_mode() == 1 and car.wheels.all(func(w): return not w.grounded), "take off while accelerating")
	touch._up(1, gas, false)
	var heading := car.global_basis.get_euler().y
	Input.set_gravity(Vector3(0.25, -0.96, -0.12) * 9.8)
	Input.set_gyroscope(Vector3(0, 0.4, 0))
	await _wait(60)
	var angles := car.global_basis.get_euler()
	_check(angles.z < -0.08 and angles.x < -0.04, "phone sets roll and pitch")
	_check(angles.y - heading > 0.05, "phone yaw turns the nose")
	Input.set_gravity(Vector3(0, -9.8, 0))
	Input.set_gyroscope(Vector3.ZERO)
	touch._down(2, boost)
	await _wait(12)
	jets = car._core.jet_forces()
	_check(jets.size() == 10 and jets[4] > 10000, "airborne boost")
	touch._up(2, boost, false)
	touch._down(2, fly)
	touch._up(2, fly, false)
	await _wait(8)
	_check(car.pilot_mode() == 2, "assisted descent")
	var vy := 0.0
	for i in 240:
		if car.pilot_mode() == 0:
			break
		vy = car.linear_velocity.y
		await physics_frame
	_check(car.pilot_mode() == 0 and absf(vy) < 1.0, "soft touchdown %.2f m/s" % vy)
	drive.goto("runway")
	await _wait(130)
	_key(KEY_SPACE, true)
	await _wait(86)
	jets = car._core.jet_forces()
	_check(car.linear_velocity.length() > 26.83 and jets.size() == 10 and jets[4] > 0.0, "Space continues past 60 mph")
	_key(KEY_S, true)
	await _wait(5)
	_check(not car._core.jet_active(), "brake cuts ground boost")
	_key(KEY_SPACE, false)
	_key(KEY_S, false)
	drive.goto("runway")
	await _wait(130)
	_key(KEY_J, true)
	await _wait(3)
	_key(KEY_J, false)
	await _wait(100)
	_key(KEY_D, true)
	_key(KEY_W, true)
	_key(KEY_Q, true)
	await _wait(55)
	angles = car.global_basis.get_euler()
	_check(angles.z < -0.1 and angles.x < -0.08 and not drive.camera.looking_back, "keyboard flight overrides pedals and rear view")
	_key(KEY_D, false)
	_key(KEY_W, false)
	_key(KEY_Q, false)
	drive.receiver.connected = false
	drive.receiver.set_physics_process(false)
	await _wait(5)
	_check(car.pilot_mode() == 2, "loss of phone starts assisted descent")
	quit(1 if failures else 0)
