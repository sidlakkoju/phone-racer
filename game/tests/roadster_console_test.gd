extends SceneTree

# Also run with PHONE_RACER_TOUCH=1. A window exercises the rendered hit
# rectangles and the camera ray, including when the screen is turned away.
var d: DriveScene
var failed := false
var touch: bool
var drawn := DisplayServer.get_name() != "headless"


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	d = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	root.add_child(d)
	_run.call_deferred()


func _wait(n := 4) -> void:
	for i in n:
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	failed = failed or not ok


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	root.push_input(e, true)


func _tap(p: Vector2) -> void:
	for down in [true, false]:
		if touch:
			var e := InputEventScreenTouch.new()
			e.index = 4
			e.position = p
			e.pressed = down
			root.push_input(e, true)
		else:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = p
			e.pressed = down
			root.push_input(e, true)
		await _wait(2)


func _choose(id: String) -> void:
	var c := d.roadster_console
	if drawn:
		if not c.hits.has(id):
			_check(false, "missing hit " + id)
			return
		await _tap(c.to_global((c.hits[id] as Rect2).get_center()))
	else:
		c.activate(id)
	await _wait(3)


func _run() -> void:
	await _wait(10)
	touch = d.touch != null
	d.menu.set_value("car", "roadster")
	d.menu.set_value("mode", "free")
	d.menu.start()
	await _wait(30)
	d.camera.set_mode(ChaseCamera.COCKPIT)
	d.camera.snap()
	await _wait(30)
	var model := d.car.model()
	var display := model._instruments.get_child(0)
	_check(display.page_at(Vector3(-0.15, 0.58, -0.37)) == "Setup", "glass lower left maps to Setup")
	_check(display.page_at(Vector3(0.15, 0.58, -0.37)) == "Home", "glass lower right exits track mode")
	_check(display.page_at(Vector3.ZERO) == "", "ignore the screen mount")
	if touch:
		d.time.pause()
		await _wait()
		await _tap(d.touch._r("roadster").get_center())
	elif drawn:
		var on_glass := model._screen.to_global(Vector3(0.15, 0.58, -0.37))
		await _tap(d.camera.unproject_position(on_glass))
	else:
		_key(KEY_I)
	await _wait()
	var c := d.roadster_console
	_check(c != null and c.page == "Home" and d.time.paused, "display opens on the player's Roadster")
	if c == null:
		quit(1)
		return
	_check(not d.pause_menu.visible and (not touch or not d.touch.visible), "no pause sheet behind the console")
	var angle := c.studio.yaw
	c._press(8, Vector2(430, 160), true, false)
	c._move(8, Vector2(398, 180))
	c._press(8, Vector2(398, 180), false, false)
	_check(c.studio.yaw != angle and c.selected == "", "drag rotates without selecting a part")
	await _wait()
	await _choose("pin/wing")
	_check(c.selected == "wing", "wing diamond opens options")
	await _wait(48)
	await _choose("set/wing/high")
	await _wait(16)
	var act := model.actuators
	_check(act.get_control("wing") == "high" and act.state("wing") > 0, "real wing moves while paused")
	_check(CarControls.saved.get("wing") == "high", "exterior part cards share the selection")
	await _choose("page/Setup")
	await _choose("preset/Low Drag")
	_check(c._preset() == "Low Drag", "preset updates all four actuators")
	await _choose("preset/Custom")
	_check(act.get_control("wing") == "high", "Custom restores the previous overrides")
	var t := d.car.tuning
	var total := t.downforce_front + t.downforce_rear
	var front := t.downforce_front
	var bias := t.brake_bias_front
	var abs_on := t.abs_enabled
	await _choose("aero/1")
	await _choose("tune/brake_bias_front/-1")
	await _choose("tune/abs_enabled/1")
	_check(t.downforce_front > front and is_equal_approx(t.downforce_rear + t.downforce_front, total), "aero transfer preserves total load")
	_check(t.brake_bias_front < bias and t.abs_enabled != abs_on and d.schema.unsaved, "tuning changes are live and unsaved")
	await _choose("page/Track")
	await _choose("page/Home")
	await _choose("page/Dynamics")
	await _choose("page/Lights/tab")
	await _choose("set/headlights/on")
	_check(act.get_control("headlights") == "on", "Vehicle light controls reach the car")
	await _choose("page/Display/tab")
	var line := d.line_view.visible
	await _choose("line")
	_check(d.line_view.visible != line, "display controls the real racing line")
	await _choose("page/Listen")
	await _choose("radio/select/1")
	_check(d.roadster_radio.song == 1 and d.roadster_radio.playing, "selected music plays")
	await _choose("radio/play")
	_check(not d.roadster_radio.playing, "pause stops playback")
	await _choose("page/Home")
	await _choose("close")
	_check(d.roadster_console == null and d.time.paused == touch, "Close restores the previous pause state")
	if touch:
		d.time.resume()
	await _wait(6)
	_check(is_instance_valid(display.docked), "parked cockpit retains the selected page")
	_key(KEY_I)
	await _wait()
	_key(KEY_ESCAPE)
	await _wait()
	_check(not d.time.paused and d.roadster_console == null, "Esc closes only the display")
	d.car.linear_velocity = -d.car.global_basis.z * 8
	await _wait(8)
	_check(not is_instance_valid(display.docked), "pulling away restores live telemetry")
	d.camera.set_mode(ChaseCamera.CHASE)
	await _wait()
	_check(not is_instance_valid(display), "leaving cockpit releases the live viewport")
	d.menu.open("car")
	d.menu.set_value("car", "gt3rs")
	d.menu.start()
	await _wait(15)
	_key(KEY_I)
	_check(d.roadster_console == null and not d.time.paused, "other cars keep their controls")
	quit(1 if failed else 0)
