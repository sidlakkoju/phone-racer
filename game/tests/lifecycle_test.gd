extends SceneTree

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _go() -> void:
	await _wait(30)
	var d := DriveScene.current
	var t := d.touch
	var th := t._r("throttle_zone")
	var e := InputEventScreenTouch.new()
	e.index = 1
	e.position = th.get_center() * Vector2(get_root().size) / t.size
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(5)
	_check(d.receiver.throttle > 0.0, "throttle held before the app loses focus")
	get_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(d.receiver.throttle == 0.0, "losing focus immediately releases the held throttle")
	await _wait(5)
	_check(d.time.paused, "losing focus pauses the race")
	get_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await _wait(5)
	_check(d.time.paused and t.sheet_open(), "the game stays paused with the pause sheet on return")
	d.menu.open("car")
	await _wait(5)
	get_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _wait(5)
	_check(d.menu.active and not d.time.paused, "losing focus in the menu leaves the menu as it was")
	print("lifecycle_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
