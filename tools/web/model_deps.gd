extends SceneTree
## Run in the imported web copy. Use exactly the same UID resolution, traversal
## and load order as PacedLoad, before the export recompresses each scene.


func _init() -> void:
	var models := {}
	for i in CarCatalog.LINEUP:
		for path in CarCatalog.get_car(i).model_paths():
			if ResourceLoader.exists(path):
				models[path] = PacedLoad._dependencies(path, {})
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(models)):
		printerr("model_deps: can't write the web model dependencies")
		quit(1)
		return
	quit()
