extends SceneTree

var failures := 0


func drive() -> DriveScene:
	return DriveScene.current


func cc() -> CarControls:
	return drive().car_controls


func _initialize() -> void:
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
		if c.picker.pick(cam, at) == id:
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
	_check(await _wait_for(func() -> bool: return not d.menu.active and d.touch.visible and d.car.visible and cc().picker != null, 40.0), "driving the Roadster with the touch controls")
	Input.emulate_mouse_from_touch = false
	await create_timer(1.5).timeout
	var t := d.touch
	var part := _visible_part(t._r("center"))
	_check(not part.is_empty(), "a part of the driven car is in the middle of the screen")
	if part.is_empty():
		return
	var id: String = part[0]
	var at: Vector2 = part[1]
	var mode := d.camera.mode
	await _tap(at)
	await _wait(5)
	await create_timer(0.4).timeout
	_check(cc().open_id == id, "tapping the %s while driving shows its card" % id)
	_check(d.camera.mode == mode, "tapping a part doesn't change the camera")
	await _wait(5)
	var act := cc().car.model().actuators
	var key := "toggle" if id in CarControls.BINARY else _other_option(id)
	var before := act.get_control(id)
	var b := _button(key)
	await _tap(b)
	await _wait(4)
	_check(act.get_control(id) != before, "tapping %s on the card works the %s (%s -> %s)" % [key, id, before, act.get_control(id)])
	_check(d.receiver.throttle == 0.0 and d.receiver.brake == 0.0, "the card's buttons don't press a pedal")
	var sky := Vector2(t._r("center").get_center().x, cc().size.y * 0.2)
	await _tap(sky)
	await _wait(5)
	await create_timer(0.4).timeout
	_check(cc().open_id == "" and d.camera.mode == mode, "a tap in the middle off the car puts the card away first")
	await _tap(sky)
	await _wait(5)
	await create_timer(0.4).timeout
	_check(d.camera.mode != mode, "the next tap changes the camera (%s)" % d.camera.mode_name())
	d.camera.mode = mode
	await create_timer(0.5).timeout
	part = _visible_part(t._r("center"))
	if part.is_empty():
		_check(false, "the part is back in view")
		return
	await _tap(part[1])
	await _wait(5)
	_check(cc().open_id != "", "the card shows again")
	var thr := Vector2(cc().size.x * 0.85, cc().size.y * 0.8)
	_touch(1, thr, true)
	await create_timer(1.5).timeout
	_check(cc().open_id == "", "the throttle puts the card away")
	_touch(1, thr, false)
	await _wait(5)


func _finish() -> void:
	print("touch car controls: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
