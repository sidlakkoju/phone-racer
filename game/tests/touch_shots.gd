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
	drive().set_lighting(1)
	await _wait(30)
	await _shot("menu_car")
	drive().menu.set_screen("track")
	await _wait(40)
	await _shot("menu_track")
	drive().menu.set_screen("mode")
	drive().menu.set_value("mode", "race")
	drive().menu.set_value("opponents", 7)
	await _wait(40)
	await _shot("menu_mode")
	drive().settings_panel.open()
	await _wait(30)
	await _shot("settings")
	drive().settings_panel.close()
	drive().goto("track")
	await _wait(90)
	await _shot("drive_first_run")
	var t := touch()
	var w := t.size.x
	var h := t.size.y
	var track := _rect("throttle_track")
	var thr := Vector2(w * 0.8, track.position.y)
	_touch(1, thr, true)
	await _wait(150)
	var half := Vector2(thr.x, track.get_center().y)
	_drag(1, half)
	await _wait(20)
	await _shot("drive_throttle")
	_touch(1, half, false)
	var brk := Vector2(w * 0.18, track.position.y + track.size.y * 0.25)
	_touch(2, brk, true)
	await _wait(12)
	await _shot("drive_brake")
	_touch(2, brk, false)
	await _wait(30)
	await _tap(Vector2(w * 0.5, h * 0.5))
	await _wait(12)
	await _shot("drive_camera_toast")
	await _tap(Vector2(w * 0.5, h * 0.5))
	await _wait(4)
	await _tap(Vector2(w * 0.5, h * 0.5))
	await _wait(4)
	await _tap(Vector2(w * 0.5, h * 0.5))
	await _wait(4)
	await _tap(Vector2(w * 0.5, h * 0.5))
	await _wait(40)
	_touch(1, thr, true)
	await _wait(120)
	_touch(1, thr, false)
	drive().car.linear_velocity = drive().car.global_basis.x * 18.0
	await _wait(30)
	await _shot("drive_rewind_offer")
	await _tap(_rect("pause").get_center())
	await _wait(40)
	await _shot("paused")
	await _tap(_rect("tile:modes").get_center())
	await _wait(20)
	await _shot("paused_modes")
	await _tap(_rect("item:race").get_center())
	await _wait(40)
	await _shot("race_countdown")
	for i in 900:
		await process_frame
		if drive().race.state == RaceDirector.State.RACING and drive().race.race_clock > 3.0:
			break
	_touch(1, thr, true)
	await _wait(200)
	await _shot("race_running")
	_touch(1, thr, false)
	print("touch state: throttle %.2f brake %.2f buttons %d paused %s" % [touch().throttle, touch().brake, touch().buttons, drive().time.paused])
	quit()
