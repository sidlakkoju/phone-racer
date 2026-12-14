extends SceneTree

# Run with PHONE_RACER_TOUCH=1 as well to exercise local tilt and touch.
var d: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	d = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	root.add_child(d)
	_go.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + message)


func _wait(n := 3) -> void:
	for i in n:
		await process_frame


func _pointer(p: Vector2, action: String) -> void:
	var e: InputEvent
	if d.receiver.local:
		if action == "drag":
			e = InputEventScreenDrag.new()
		else:
			e = InputEventScreenTouch.new()
			e.pressed = action == "press"
		e.position = p
	else:
		if action == "drag":
			e = InputEventMouseMotion.new()
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
		else:
			e = InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = action == "press"
		e.position = p
	root.push_input(e, true)
	await _wait()


func _go() -> void:
	if d.receiver.local:
		Input.emulate_mouse_from_touch = false
		Input.set_gravity(Vector3.DOWN * 9.8)
	await _wait(20)
	var s := d.menu.settings()
	s.steering_sensitivity = 0
	var shaper := d.shaper
	shaper.max_tilt_deg = 60
	shaper.deadzone = 0.1
	shaper.exponent = 1.7
	var angle := deg_to_rad(30.0)
	var normal := pow((0.5 - 0.1) / 0.9, 1.7)
	_check(is_equal_approx(shaper.shape(angle), normal), "default keeps a custom tune")
	for step in [-10, 0, 10]:
		_check(shaper.shape(0.05, step) == 0 and shaper.shape(deg_to_rad(60), step) == 1 and shaper.shape(-angle, step) == -shaper.shape(angle, step), "deadzone, full lock and symmetry at %d" % step)
	d.time.pause()
	var panel := d.settings_panel
	panel.open()
	await _wait(70)
	var r := panel._sensitivity_bar
	var center := r.get_center() + panel.position
	_check(r.has_area(), "slider visible in settings")
	await _pointer(center - Vector2(r.size.x, 0) * 0.5, "press")
	_check(s.steering_sensitivity == -10 and shaper.shape(angle, -10) < normal, "press Low for gentler steering")
	await _pointer(center + Vector2(r.size.x, 0), "drag")
	await _pointer(center + Vector2(r.size.x, 0), "release")
	_check(s.steering_sensitivity == 10, "drag past High clamps and releases")
	await _pointer(center + Vector2(20, -16), "press")
	await _pointer(center + Vector2(20, -16), "release")
	_check(s.steering_sensitivity == 0, "tap Default to restore the tune")
	panel._act("steering_sensitivity", 1)
	_check(s.steering_sensitivity == 1, "keyboard step")
	panel.close()
	d.time.resume()
	if d.receiver.local:
		Input.set_gravity(Vector3(sin(angle), -cos(angle), 0) * 9.8)
	else:
		var packet := PackedByteArray()
		packet.resize(PhoneReceiver.INPUT_SIZE)
		packet.encode_float(16, angle)
		d.receiver._take_input(packet, "127.0.0.1", 12345, Time.get_ticks_usec())
	await _wait(8)
	_check(d.car.input_steer > normal and is_equal_approx(d.car.input_steer, shaper.shape(angle, 1)), "car receives adjusted tilt from " + d.hud.input_source)
	_check(shaper.max_tilt_deg == 60 and shaper.deadzone == 0.1 and shaper.exponent == 1.7, "advanced settings unchanged")
	print("sensitivity_test: %d failures" % failures)
	quit(0 if failures == 0 else 1)
