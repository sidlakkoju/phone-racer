extends SceneTree


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("OUT") if OS.get_environment("OUT") != "" else OS.get_user_data_dir().path_join("touch_shots")
	DirAccess.make_dir_recursive_absolute(dir)
	get_root().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("touch_overlay_shot: saved ", name)


func _go() -> void:
	for i in 8:
		await process_frame
	var t := DriveScene.current.touch
	await _shot("overlay")
	t.more_open = true
	for i in 6:
		await process_frame
	await _shot("overlay_tray")
	quit()
