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


func _hold_frames(n: int) -> void:
	await _wait(n)


func _go() -> void:
	_tilt(0.0)
	await _wait(30)
	var d := drive()
	var t := touch()
	var u: float = t._l["u"]
	_check(t != null and d.receiver.local, "touch controls exist and the receiver is local")
	_check(t.visible, "touch controls show while driving")
	_check(d.receiver.connected, "the local receiver counts as connected")
	_check(d.hud.compact, "the HUD uses its compact phone layout")
	_check(t.coach_showing(), "the pedal hints show before the first pedal press")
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
	var w := t.size.x
	var h := t.size.y
	var thr := Vector2(w * 0.8, h * 0.5)
	_touch(1, thr, true)
	await _wait(6)
	_check(not t.coach_showing(), "the hints go away once a pedal is used")
	_check(d.receiver.throttle > 0.99, "touching the right side gives full throttle (%.2f)" % d.receiver.throttle)
	_drag(1, thr + Vector2(0, TouchControls.THROTTLE_TRAVEL * u * 0.5))
	await _wait(6)
	_check(absf(d.receiver.throttle - 0.5) < 0.05, "sliding down half the travel eases to %.2f" % d.receiver.throttle)
	_check(d.car.input_throttle > 0.4, "the car gets the throttle (%.2f)" % d.car.input_throttle)
	_drag(1, thr + Vector2(0, -40.0 * u))
	await _wait(4)
	_drag(1, thr + Vector2(0, -40.0 * u + TouchControls.THROTTLE_TRAVEL * u * 0.5))
	await _wait(6)
	_check(absf(d.receiver.throttle - 0.5) < 0.05, "the throttle re-anchors when the thumb slides above where it landed (%.2f)" % d.receiver.throttle)
	var brk := Vector2(w * 0.2, h * 0.6)
	_touch(2, brk, true)
	await _wait(6)
	_check(absf(d.receiver.brake - TouchControls.BRAKE_START) < 0.02, "touching the left side brakes at %.2f" % d.receiver.brake)
	_drag(2, brk + Vector2(0, -TouchControls.BRAKE_TRAVEL * u))
	await _wait(6)
	_check(d.receiver.brake > 0.99 and d.receiver.throttle > 0.4, "sliding up brakes fully, with the throttle still held (brake %.2f)" % d.receiver.brake)
	_touch(1, thr, false)
	_touch(2, brk, false)
	await _wait(6)
	_check(d.receiver.throttle == 0.0 and d.receiver.brake == 0.0, "lifting both thumbs releases the pedals")
	_touch(0, thr, true)
	_touch(1, brk, true)
	await _wait(6)
	var cancel := InputEventScreenTouch.new()
	cancel.index = 0
	cancel.position = _px(thr)
	cancel.canceled = true
	Input.parse_input_event(cancel)
	await _wait(5)
	_check(d.receiver.throttle == 0.0 and d.receiver.brake > 0.1, "a cancelled throttle touch releases only the throttle")
	_touch(0, Vector2(w * 0.95, h * 0.95), false)
	await _wait(5)
	_check(d.receiver.brake > 0.1, "a stray release far from the brake thumb leaves the brake held")
	_touch(0, brk, false)
	await _wait(6)
	_check(d.receiver.brake == 0.0, "the brake lets go when iOS reports its release under another finger's index")
	_touch(0, thr, true)
	_touch(1, brk, true)
	await _wait(6)
	for k in range(1, 11):
		_drag(5, thr + Vector2(0, TouchControls.THROTTLE_TRAVEL * u * 0.05 * k))
		await _wait(1)
	await _wait(6)
	_check(absf(d.receiver.throttle - 0.5) < 0.05, "a held thumb that iOS renumbers keeps working the throttle (%.2f)" % d.receiver.throttle)
	_touch(0, brk, false)
	await _wait(6)
	_check(d.receiver.brake == 0.0 and d.receiver.throttle > 0.4, "a brake release reported under the throttle's old index lets go of the brake, not the throttle")
	_touch(5, thr + Vector2(0, TouchControls.THROTTLE_TRAVEL * u * 0.5), false)
	await _wait(6)
	_check(d.receiver.throttle == 0.0, "the renumbered throttle thumb releases")
	_touch(0, thr, true)
	_touch(1, brk, true)
	await _wait(6)
	_touch(0, brk, false)
	await _wait(6)
	_check(d.receiver.brake == 0.0 and d.receiver.throttle > 0.9, "a brake release under a still throttle's index lets go of the brake only")
	_touch(0, thr, false)
	await _wait(6)
	_check(d.receiver.throttle == 0.0, "the still throttle thumb then releases")
	var mid := Vector2(w * 0.5, h * 0.45)
	var mode := d.camera.mode
	await _tap(mid)
	await _wait(5)
	await create_timer(0.4).timeout
	_check(d.camera.mode != mode, "tapping the middle picks the next camera (%s)" % d.camera.mode_name())
	_touch(4, mid, true)
	await create_timer(0.4).timeout
	await _wait(3)
	_check((t.buttons & TouchControls.BUTTON_LOOK_BACK) != 0 and d.camera._phone_back, "holding the middle looks back")
	_touch(4, mid, false)
	await _wait(5)
	_check(not d.camera._phone_back, "letting go looks ahead again")
	await create_timer(0.3).timeout
	await _tap(_rect("pause").get_center())
	await _wait(10)
	_check(d.time.paused and t.sheet_open(), "Pause pauses and opens the pause sheet")
	_check(not d.pause_menu.visible, "the desktop pause menu stays hidden on the phone")
	var look := Vector2(w * 0.5, h * 0.06)
	if t._r("sheet").has_point(look):
		look = Vector2(w * 0.1, h * 0.5)
	_touch(5, look, true)
	for i in 6:
		_drag(5, look + Vector2(-14.0 * (i + 1) * u, 0))
		await _wait(2)
	_check((t.buttons & TouchControls.BUTTON_ORBIT) != 0 and d.receiver.orbit_yaw < -0.1, "dragging the scene while paused looks around (yaw %.2f)" % d.receiver.orbit_yaw)
	_touch(5, look, false)
	await _wait(3)
	_check((t.buttons & TouchControls.BUTTON_ORBIT) != 0, "the look stays where it was left")
	await _tap(look)
	await _tap(look)
	await _wait(3)
	_check((t.buttons & TouchControls.BUTTON_ORBIT) == 0, "a double tap resets the view")
	var line := d.line_view.visible
	await _tap(_rect("tile:line").get_center())
	_check(d.line_view.visible != line, "the Racing line tile toggles the line")
	await _tap(_rect("tile:settings").get_center())
	await _wait(5)
	_check(d.settings_panel.visible and not t.visible, "the Settings tile opens settings and hides the controls")
	d.settings_panel.close()
	await _wait(5)
	_check(t.sheet_open() and t.visible, "closing settings returns to the pause sheet")
	await _tap(_rect("resume").get_center())
	await _wait(10)
	_check(not d.time.paused, "Resume resumes")
	_touch(1, thr, true)
	await _wait(240)
	_touch(1, thr, false)
	await _wait(4)
	_check(not t.rewind_offered(), "Rewind stays hidden while nothing has gone wrong")
	var side := d.car.global_basis.x
	d.car.linear_velocity = side * 20.0
	await _wait(3)
	_check(t.rewind_offered(), "a spin offers Rewind")
	var pill := _rect("rewind_pill")
	_touch(3, pill.get_center(), true)
	await _wait(30)
	_check(d.time.rewinding, "holding the Rewind pill rewinds")
	_touch(3, pill.get_center(), false)
	await _wait(10)
	_check(not d.time.rewinding and d.time.frozen, "letting go freezes until throttle")
	_check(t.rewind_offered(), "Rewind stays offered while frozen")
	_touch(1, thr, true)
	await _wait(10)
	_touch(1, thr, false)
	await _wait(5)
	_check(not d.time.frozen and not d.time.paused, "throttle resumes after rewind")
	await create_timer(0.3).timeout
	await _tap(_rect("pause").get_center())
	await _wait(10)
	_touch(3, _rect("tile:rewind").get_center(), true)
	await _wait(30)
	_check(d.time.rewinding and not t.sheet_open(), "holding the Rewind tile rewinds from the pause sheet")
	_touch(3, _rect("tile:rewind").get_center(), false)
	await _wait(10)
	_touch(1, thr, true)
	await _wait(10)
	_touch(1, thr, false)
	await _wait(5)
	await create_timer(0.3).timeout
	await _tap(_rect("pause").get_center())
	await _wait(10)
	await _tap(_rect("tile:modes").get_center())
	_check(t.submenu == "modes", "the Modes tile opens the mode list")
	await _tap(_rect("item:race").get_center())
	await _wait(10)
	_check(d.race.in_race() and t.submenu == "", "Start race starts a race")
	Input.emulate_mouse_from_touch = false
	_touch(6, brk, true)
	await _wait(6)
	await create_timer(0.3).timeout
	await _tap(_rect("pause").get_center())
	await _wait(6)
	_check(d.time.paused, "Pause answers a second finger while the brake is held")
	await _tap(_rect("resume").get_center())
	await create_timer(0.4).timeout
	_check(not d.time.paused, "Resume answers a second finger while the brake is held")
	_touch(6, brk, false)
	await _wait(4)
	Input.emulate_mouse_from_touch = true
	await create_timer(0.3).timeout
	await _tap(_rect("pause").get_center())
	await _wait(10)
	await _tap(_rect("tile:menu").get_center())
	await _wait(10)
	_check(d.menu.active and not t.visible, "the Main menu tile opens the front end")
	_check(d.receiver.throttle == 0.0 and d.receiver.buttons == 0, "nothing is held while the menu is open")
	print("touch_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
