extends SceneTree

const LIGHTS := ["sunny", "golden", "night"]

var drive: DriveScene
var panel: TuningPanel
var out_dir := ""


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	out_dir = OS.get_environment("OUT")
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("saved ", name)


func _frames(name: String, frames: int, step: Callable) -> void:
	for i in frames:
		step.call(i)
		await process_frame
		await _shot("seq_%s_%02d" % [name, i])


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	panel._unhandled_key_input(e)


func _go() -> void:
	await _wait(60)
	drive.ai_tuner.process_mode = Node.PROCESS_MODE_DISABLED
	panel = drive.tuning_panel
	drive.set_lighting(1)
	await _wait(30)
	await _frames("open", 24, func(i: int) -> void:
		if i == 0:
			panel.visible = true)
	await _wait(40)
	for li in LIGHTS.size():
		drive.set_lighting(li)
		await _wait(40)
		await _shot("open_%s" % LIGHTS[li])
	drive.set_lighting(1)
	await _wait(20)
	await _frames("select", 30, func(i: int) -> void:
		if i % 10 == 0:
			_key(KEY_DOWN))
	var row := drive.schema.find_row("max_steer_deg")
	panel.select_field("max_steer_deg")
	await _wait(30)
	await _frames("nudge", 30, func(i: int) -> void:
		if i < 12 and i % 3 == 0:
			drive.schema.nudge(row, 1.0, 10.0))
	await _wait(30)
	await _shot("changed")
	panel._dragging = true
	var lo := drive.schema.min_value(row)
	var hi := drive.schema.max_value(row)
	await _frames("drag", 40, func(i: int) -> void:
		var t := 0.5 - 0.45 * cos(i / 39.0 * TAU)
		if i == 30:
			panel._dragging = false
		elif i < 30:
			drive.schema.set_value(row, lo + snappedf((hi - lo) * t, drive.schema.step(row))))
	await _wait(30)
	panel.select_field("tc_enabled")
	await _wait(30)
	await _shot("switch")
	var tc := drive.schema.find_row("tc_enabled")
	await _frames("switch", 20, func(i: int) -> void:
		if i == 2:
			panel._set_toggle(0 if drive.schema.value(tc) > 0.5 else 1, tc))
	await _wait(30)
	await _frames("section", 24, func(i: int) -> void:
		if i == 0:
			_key(KEY_TAB))
	await _wait(30)
	panel.confirming = true
	await _wait(40)
	await _shot("dialog")
	panel.confirming = false
	drive.schema.reset_all()
	panel.status = ""
	panel.set_category(0)
	await _wait(30)
	quit()
