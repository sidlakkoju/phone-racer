extends SceneTree

var failures := 0


func drive() -> DriveScene:
	return DriveScene.current


func touch() -> TouchControls:
	return drive().touch


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _px(p: Vector2) -> Vector2:
	return p * Vector2(get_root().size) / touch().size


func _touch(index: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = _px(p)
	e.pressed = down
	Input.parse_input_event(e)


func _drag(index: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = _px(p)
	Input.parse_input_event(e)


func _tap(p: Vector2) -> void:
	_touch(9, p, true)
	await _wait(3)
	_touch(9, p, false)
	await _wait(3)


func _rect(key: String) -> Rect2:
	return touch()._r(key)


func _tilt(deg: float) -> void:
	var a := deg_to_rad(deg)
	Input.set_gravity(Vector3(sin(a), -cos(a), 0.0) * 9.8)


func _go() -> void:
	_tilt(0.0)
	await _wait(30)
	var d := drive()
	var t := touch()
	_check(t != null and d.receiver.local, "touch controls exist and the receiver is local")
	_check(t.visible, "touch controls show while driving")
	_check(d.receiver.connected, "the local receiver counts as connected")
	_tilt(12.0)
	await _wait(10)
	_check(absf(t.tilt_degrees() - 12.0) < 0.5, "tilting 12 degrees reads %.1f degrees" % t.tilt_degrees())
	_check(d.car.input_steer > 0.05, "tilting right steers right (input %.3f)" % d.car.input_steer)
	_tilt(-12.0)
	await _wait(10)
	_check(d.car.input_steer < -0.05, "tilting left steers left (input %.3f)" % d.car.input_steer)
	t.recenter()
	await _wait(5)
	_check(absf(t.tilt_degrees()) < 0.1, "center makes the current tilt straight ahead")
	_tilt(0.0)
	await _wait(5)
	t.recenter()
	var th := _rect("throttle")
	var h := t.size.y
	var mid := Vector2(th.get_center().x, h - h * TouchControls.REST_ZONE - (h * (TouchControls.FULL_TRAVEL - TouchControls.REST_ZONE)) * 0.5)
	_touch(1, mid, true)
	await _wait(10)
	_check(absf(d.receiver.throttle - 0.5) < 0.05, "throttle strip at half travel gives %.2f" % d.receiver.throttle)
	_check(d.car.input_throttle > 0.4, "the car gets the throttle (%.2f)" % d.car.input_throttle)
	var br := _rect("brake")
	_touch(2, Vector2(br.get_center().x, h * 0.2), true)
	await _wait(10)
	_check(d.receiver.brake > 0.99 and d.receiver.throttle > 0.4, "brake and throttle work together (brake %.2f)" % d.receiver.brake)
	_touch(1, mid, false)
	_touch(2, mid, false)
	await _wait(10)
	_check(d.receiver.throttle == 0.0 and d.receiver.brake == 0.0, "lifting both fingers releases the pedals")
	await _tap(_rect("pause").get_center())
	await _wait(10)
	_check(d.time.paused, "Pause pauses")
	_check(d.pause_menu.visible, "the pause menu shows")
	await create_timer(0.4).timeout
	await _tap(_rect("pause").get_center())
	await _wait(10)
	_check(not d.time.paused, "Pause again resumes")
	_touch(1, mid, true)
	await _wait(240)
	_touch(1, mid, false)
	_touch(3, _rect("rewind").get_center(), true)
	await _wait(30)
	_check(d.time.rewinding, "holding Rewind rewinds")
	_touch(3, _rect("rewind").get_center(), false)
	await _wait(10)
	_check(not d.time.rewinding and d.time.frozen, "releasing Rewind freezes until throttle")
	_touch(1, Vector2(th.get_center().x, h * 0.2), true)
	await _wait(10)
	_touch(1, mid, false)
	await _wait(5)
	_check(not d.time.frozen and not d.time.paused, "throttle resumes after rewind")
	_touch(4, _rect("look_back").get_center(), true)
	await _wait(5)
	_check((t.buttons & TouchControls.BUTTON_LOOK_BACK) != 0 and d.camera._phone_back, "holding Look back looks back")
	_touch(4, _rect("look_back").get_center(), false)
	await _wait(5)
	_check(not d.camera._phone_back, "releasing Look back looks ahead")
	var mode := d.camera.mode
	await _tap(_rect("view").get_center())
	await _wait(5)
	await create_timer(0.4).timeout
	_check(d.camera.mode != mode, "View picks the next camera (%s)" % d.camera.mode_name())
	await _tap(_rect("reset_view").get_center())
	await _wait(5)
	_check(d.camera.mode == ChaseCamera.CHASE, "Reset view goes back to the chase camera")
	var pad := _rect("look_pad")
	_touch(5, pad.get_center(), true)
	await _wait(3)
	_check((t.buttons & TouchControls.BUTTON_ORBIT) != 0 and (t.buttons & TouchControls.BUTTON_GLANCE) != 0, "holding Look around glances")
	for i in 6:
		_drag(5, pad.get_center() + Vector2(-12.0 * (i + 1), 0))
		await _wait(2)
	_check(d.receiver.orbit_yaw < -0.1, "dragging Look around turns the view (yaw %.2f)" % d.receiver.orbit_yaw)
	_touch(5, pad.get_center(), false)
	await _wait(3)
	_check((t.buttons & TouchControls.BUTTON_ORBIT) == 0, "releasing Look around ends the glance")
	_touch(5, pad.get_center(), true)
	await _wait(2)
	var lock := _rect("lock")
	for i in 10:
		_drag(5, pad.get_center().lerp(lock.get_center(), (i + 1) / 10.0))
		await _wait(2)
	_touch(5, lock.get_center(), false)
	await _wait(3)
	_check(t._locked and (t.buttons & TouchControls.BUTTON_ORBIT) != 0 and (t.buttons & TouchControls.BUTTON_GLANCE) == 0, "pulling down locks the look")
	await _tap(pad.get_center())
	_check(not t._locked and (t.buttons & TouchControls.BUTTON_ORBIT) == 0, "tapping the pad unlocks it")
	await _tap(_rect("more").get_center())
	_check(t.more_open, "More opens the tray")
	var line := d.line_view.visible
	await _tap(_rect("tile:line").get_center())
	_check(d.line_view.visible != line, "LINE toggles the racing line")
	await _tap(_rect("tile:race").get_center())
	_check(t.submenu == "race", "RACE opens its menu")
	await _tap(_rect("item:race").get_center())
	await _wait(10)
	_check(d.race.in_race() and not t.more_open, "Start race starts a race and closes the tray")
	await _tap(_rect("more").get_center())
	await _tap(_rect("tile:settings").get_center())
	await _wait(5)
	_check(d.settings_panel.visible and not t.visible, "SETTINGS opens the settings panel and hides the controls")
	d.settings_panel.close()
	await _wait(5)
	d.time.resume()
	await _wait(5)
	await _tap(_rect("more").get_center())
	_check(t.more_open, "More opens the tray again")
	await create_timer(0.4).timeout
	await _tap(_rect("pause").get_center())
	await _wait(5)
	_check(d.time.paused and not t.more_open, "Pause works with the tray open")
	Input.emulate_mouse_from_touch = false
	var brake := _rect("brake")
	_touch(6, Vector2(brake.get_center().x, t.size.y * 0.3), true)
	await _wait(8)
	var resume := Rect2()
	for entry: Array in d.pause_menu._hits:
		if String(entry[2]) == "pause:resume":
			resume = entry[0]
	_check(resume.has_area(), "the pause menu lays out its Resume row")
	await _tap(resume.get_center() + d.pause_menu.global_position)
	await _wait(6)
	_check(not d.time.paused, "Resume answers a second finger while the brake is held")
	_touch(6, Vector2.ZERO, false)
	await _wait(4)
	Input.emulate_mouse_from_touch = true
	await _tap(_rect("more").get_center())
	await _tap(_rect("tile:settings").get_center())
	await _wait(5)
	_check(d.settings_panel.visible and d.time.paused, "SETTINGS from the tray pauses the race")
	d.settings_panel.close()
	await _wait(5)
	_check(d.pause_menu.visible, "closing settings leaves the pause menu up")
	d.time.resume()
	await _wait(5)
	await _tap(_rect("more").get_center())
	await _tap(_rect("tile:menu").get_center())
	await _wait(10)
	_check(d.menu.active and not t.visible, "MAIN MENU opens the front end")
	_check(d.receiver.throttle == 0.0 and d.receiver.buttons == 0, "nothing is held while the menu is open")
	print("touch_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
