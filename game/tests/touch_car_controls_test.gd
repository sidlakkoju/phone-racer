extends SceneTree

var failures := 0


func drive() -> DriveScene:
	return DriveScene.current


func cc() -> CarControls:
	return drive().car_controls


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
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
	return p * Vector2(get_root().size) / cc().size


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
	e.relative = Vector2.ZERO
	Input.parse_input_event(e)


func _tap(p: Vector2) -> void:
	_touch(9, p, true)
	await _wait(3)
	_touch(9, p, false)
	await _wait(3)


func _wait_for(cond: Callable, seconds: float) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > until:
			return false
		await process_frame
	return true


func _visible_part(area := Rect2()) -> Array:
	var c := cc()
	var cam := c.camera()
	for id: String in c.picker.controls():
		var at := cam.unproject_position(c.picker.anchor(id, cam))
		if area.has_area() and not area.has_point(at):
			continue
		if c.picker.pick_hit(cam, at).get("control") == id:
			return [id, at]
	return []


func _button(key: String) -> Vector2:
	return (cc().buttons[key] as Rect2).get_center()


func _other_option(id: String) -> String:
	var act := cc().car.model().actuators
	for o: String in CarActuators.CONTROLS[id]["options"]:
		if o != act.get_control(id):
			return o
	return ""


func _go() -> void:
	await _wait(10)
	Input.emulate_mouse_from_touch = false
	var d := drive()
	d.menu.set_value("car", "roadster")
	_check(await _wait_for(func() -> bool: return cc().picker != null and d.showroom.display != null and d.showroom.display.definition.id == "roadster", 20.0), "the menu's Roadster can be worked")
	await _wait(30)
	var part := _visible_part()
	_check(not part.is_empty(), "a part of the menu car is in view")
	if part.is_empty():
		_finish()
		return
	var id: String = part[0]
	var at: Vector2 = part[1]
	_touch(0, at, true)
	await _wait(4)
	_check(cc().hover_id == id, "a finger on the %s lights it" % id)
	_touch(0, at, false)
	await _wait(4)
	_check(cc().hover_id == "" and cc().open_id == id, "lifting it shows the %s card" % id)
	await _wait(10)
	var act := cc().car.model().actuators
	var key := "toggle" if id in CarControls.BINARY else _other_option(id)
	var before := act.get_control(id)
	await _tap(_button(key))
	await _wait(4)
	_check(act.get_control(id) != before, "tapping %s on the card works the %s (%s -> %s)" % [key, id, before, act.get_control(id)])
	await _tap(Vector2(cc().size.x * 0.5, 30.0))
	await _wait(4)
	_check(cc().open_id == "", "a tap off the car puts the card away")
	var yaw := d.showroom.display.global_rotation.y
	_touch(0, at, true)
	await _wait(3)
	for i in 8:
		_drag(0, at + Vector2(12.0 * (i + 1), 0.0))
		await _wait(2)
	_check(cc().hover_id == "", "dragging over a part doesn't keep it lit")
	_touch(0, at + Vector2(96.0, 0.0), false)
	await _wait(4)
	_check(cc().open_id == "", "dragging over the car shows no card")
	_check(not is_equal_approx(d.showroom.display.global_rotation.y, yaw), "dragging over the car turns it")
	await _drive_checks()
	_finish()


func _drive_checks() -> void:
	var d := drive()
	Input.emulate_mouse_from_touch = true
	d.menu.set_value("mode", "free")
	d.menu.start()
	_check(await _wait_for(func() -> bool: return not d.menu.active and d.touch.visible and d.car.visible, 40.0), "driving the Roadster with the touch controls")
	Input.emulate_mouse_from_touch = false
	await create_timer(1.5).timeout
	var t := d.touch
	_check(cc().picker == null, "no part cards while driving")
	var mode := d.camera.mode
	var on_car := d.camera.unproject_position(d.car.global_position + Vector3(0, 0.8, 0))
	await _tap(on_car)
	await _wait(5)
	await create_timer(0.4).timeout
	_check(d.camera.mode != mode and cc().open_id == "", "tapping the car while driving changes the camera (%s)" % d.camera.mode_name())
	d.camera.set_mode(ChaseCamera.COCKPIT)
	await create_timer(0.4).timeout
	await _tap(t._r("pause").get_center())
	await _wait(10)
	_check(t.sheet_open() and not t.inspecting(), "Pause opens the pause sheet")
	await _tap(t._r("look").get_center())
	await _wait(10)
	_check(t.inspecting() and d.time.paused, "Look around puts the sheet away and stays paused")
	_check(d.camera.mode == ChaseCamera.CHASE, "looking around from the cockpit moves out to the chase camera")
	_check(await _wait_for(func() -> bool: return cc().picker != null, 5.0), "the car's parts can be worked while looking around")
	await create_timer(0.6).timeout
	var part := _visible_part()
	_check(not part.is_empty(), "a part of the car is in view")
	if part.is_empty():
		return
	var id: String = part[0]
	var at: Vector2 = part[1]
	await _tap(at)
	await _wait(5)
	_check(cc().open_id == id, "tapping the %s shows its card" % id)
	var act := cc().car.model().actuators
	var key := "toggle" if id in CarControls.BINARY else _other_option(id)
	var before := act.get_control(id)
	await _tap(_button(key))
	await _wait(4)
	_check(act.get_control(id) != before, "tapping %s on the card works the %s (%s -> %s)" % [key, id, before, act.get_control(id)])
	_check(d.time.paused, "still paused")
	act.set_control("door_l", "open")
	var door := act.state("door_l")
	await create_timer(0.8).timeout
	_check(act.state("door_l") > door + 0.2, "parts move while paused (door %.2f -> %.2f)" % [door, act.state("door_l")])
	var yaw := d.camera.orbit_yaw
	var from := Vector2(cc().size.x * 0.3, cc().size.y * 0.3)
	_touch(0, from, true)
	await _wait(3)
	for i in 10:
		_drag(0, from + Vector2(20.0 * (i + 1), 0.0))
		await _wait(2)
	_touch(0, from + Vector2(200.0, 0.0), false)
	await _wait(6)
	_check(d.camera.orbiting and not is_equal_approx(d.camera.orbit_yaw, yaw), "dragging orbits the camera around the car")
	_check(cc().open_id == id, "dragging leaves the card open")
	await _tap(Vector2(cc().size.x * 0.5, cc().size.y * 0.12))
	await _wait(5)
	_check(cc().open_id == "", "a tap off the car puts the card away")
	await _tap(t._r("done").get_center())
	await _wait(10)
	_check(t.sheet_open() and not t.inspecting(), "Done brings the pause sheet back")
	_check(d.camera.mode == ChaseCamera.COCKPIT, "and the cockpit camera")
	await _tap(t._r("resume").get_center())
	await _wait(10)
	await create_timer(0.4).timeout
	_check(not d.time.paused and cc().picker == null, "Resume drives on with no card")


func _finish() -> void:
	print("touch car controls: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
