extends SceneTree


func _initialize() -> void:
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	get_root().add_child(d)
	_go.call_deferred()


func _go() -> void:
	for i in 3:
		await process_frame
	var d := DriveScene.current
	var lighting := (d.menu.lighting_index() + 1) % Lighting.count()
	d.menu.set_value("lighting", lighting)
	d.menu._flush_save()
	var path := SavePath.of(RaceDirector.SETTINGS_PATH)
	print("save_probe: lighting %d saved to %s (exists %s)" % [lighting, ProjectSettings.globalize_path(path), FileAccess.file_exists(path)])
	quit()
