extends SceneTree

var _returned := false


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _go() -> void:
	await _wait(10)
	var d := DriveScene.current
	var t := d.touch
	var e := InputEventScreenTouch.new()
	e.index = 1
	e.position = t._r("throttle_zone").get_center() * Vector2(get_root().size) / t.size
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(4)
	print("background_probe: driving, throttle %.2f, paused %s; switch away from the app now" % [d.receiver.throttle, d.time.paused])
	while not _returned:
		await process_frame
	await _wait(6)
	print("background_probe: back, paused %s, pause menu %s, throttle %.2f, buttons %d" % [d.time.paused, d.pause_menu.visible, d.receiver.throttle, d.receiver.buttons])
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(OS.get_user_data_dir().path_join("after_return.png"))
	print("background_probe: saved")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and DriveScene.current != null and DriveScene.current.time != null and DriveScene.current.time.paused:
		_returned = true
