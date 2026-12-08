extends SceneTree

var out_dir := ""


func drive() -> DriveScene:
	return DriveScene.current


func touch() -> TouchControls:
	return drive().touch


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = OS.get_user_data_dir().path_join("touch_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var wh := OS.get_environment("SHOTS_WINDOW").split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])) if wh.size() == 2 else Vector2i(1748, 804))
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	get_root().add_child(d)
	_go.call_deferred()


func _wait(n: int) -> void:
	if Graphics.software_gl():
		n = maxi(n / 6, 2)
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("saved ", name)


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
	await _wait(2)
	_touch(9, p, false)
	await _wait(2)


func _rect(key: String) -> Rect2:
	return touch()._r(key)


func _go() -> void:
	await _wait(60)
	await _shot("menu_car")
	drive().menu.set_screen("track")
	await _wait(40)
	await _shot("menu_track")
	drive().menu.set_screen("mode")
	await _wait(40)
	await _shot("menu_mode")
	drive().settings_panel.open()
	await _wait(30)
	await _shot("settings")
	drive().settings_panel.close()
	drive().goto("track")
	await _wait(90)
	await _shot("drive_idle")
	var t := _rect("throttle")
	_touch(1, Vector2(t.get_center().x, t.position.y + t.size.y * 0.35), true)
	var b := _rect("brake")
	await _wait(60)
	await _shot("drive_throttle")
	_touch(1, Vector2.ZERO, false)
	_touch(2, Vector2(b.get_center().x, b.position.y + b.size.y * 0.6), true)
	await _wait(20)
	await _shot("drive_brake")
	_touch(2, Vector2.ZERO, false)
	var pad := _rect("look_pad")
	_touch(3, pad.get_center(), true)
	await _wait(4)
	var lock := _rect("lock")
	for i in 8:
		_drag(3, pad.get_center().lerp(Vector2(pad.get_center().x, lock.get_center().y), (i + 1) / 10.0))
		await _wait(2)
	await _shot("look_pull")
	_drag(3, lock.get_center())
	await _wait(4)
	_touch(3, lock.get_center(), false)
	await _wait(4)
	var area := _rect("view_area")
	_touch(4, area.get_center(), true)
	for i in 12:
		_drag(4, area.get_center() + Vector2(-16.0 * (i + 1), 0))
		await _wait(2)
	_touch(4, area.get_center(), false)
	await _wait(20)
	await _shot("look_locked")
	await _tap(pad.get_center())
	await _wait(20)
	await _tap(_rect("more").get_center())
	await _wait(30)
	await _shot("more_tray")
	await _tap(_rect("tile:race").get_center())
	await _wait(20)
	await _shot("more_race")
	await _tap(_rect("tray_close").get_center())
	await _wait(10)
	await _tap(_rect("pause").get_center())
	await _wait(40)
	await _shot("paused")
	print("touch state: throttle %.2f brake %.2f buttons %d paused %s" % [touch().throttle, touch().brake, touch().buttons, drive().time.paused])
	quit()
