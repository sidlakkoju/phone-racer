extends SceneTree
## Bake the stock circuit and opening models for web and iOS. The web copy
## uses its base models while iOS includes the detailed models.


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	DirAccess.make_dir_recursive_absolute(RaceTrack.BAKED.get_base_dir())
	var ios := "--ios" in OS.get_cmdline_user_args()
	var track := RaceTrack.new()
	track.track_id = "circuit"
	track.prepare()
	var source := track.native
	var cps := track.control_points
	var bake := Resource.new()
	if ios:
		# Headless placement uses the same catalogue as the game. Store the
		# model names for parallel loading, leaving placement to the game.
		track.finish()
		var models := {}
		if track.furniture != null:
			for item: Array in track.furniture.items:
				models[item[0]] = true
		bake.set_meta("models", models.keys())
	bake.set_meta("points", cps)
	bake.set_meta("offset", track.origin_offset)
	bake.set_meta("seed", RaceTrack.ELEVATION_SEED)
	bake.set_meta("elevation", source.bake_elevation())
	var err := ResourceSaver.save(bake, RaceTrack.BAKED, ResourceSaver.FLAG_COMPRESS)
	# Round-trip every sample, including the grade, bank and terrain mask.
	track.native = NativeTrack.new()
	var valid := err == OK and track.restore_circuit(cps) > 0 and track.native.bake_elevation() == source.bake_elevation()
	track.free()
	if not valid:
		push_error("The stock circuit didn't round-trip")
		quit(1)
		return
	for index in CarCatalog.LINEUP:
		var def := CarCatalog.get_car(index).duplicate() as CarDefinition
		if def.model_file != "":
			def.detailed_model_path = ""
		var path := def.geometry_path()
		if path == "":
			continue
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		var car := Car.new()
		car.definition = def
		car.tuning = def.factory_tuning.duplicate()
		root.add_child(car)
		var mesh := CarModel.Shadow.body_mesh(CarModel.Shadow.body_points(car.model()))
		var data := Resource.new()
		data.set_meta("shadow", mesh)
		data.set_meta("shape", CarHull.shape_for(def, car.tuning))
		data.set_meta("key", CarHull.bake_key(def, car.tuning))
		if ios:
			data.set_meta("pick_shapes", _pick_shapes(car))
		car.free()
		if mesh == null or ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot bake " + def.id)
			quit(1)
			return
		var saved := def.baked_geometry()
		if saved == null or saved.get_meta("key") != data.get_meta("key") or saved.get_meta("shape").points != data.get_meta("shape").points:
			push_error("The baked hull didn't round-trip for " + def.id)
			quit(1)
			return
		if ios and not _same_shapes(data.get_meta("pick_shapes"), saved.get_meta("pick_shapes", {})):
			push_error("The pick shapes didn't round-trip for " + def.id)
			quit(1)
			return
	print("bake_start: verified circuit and baked car geometry")
	quit()


func _pick_shapes(car: Car) -> Dictionary:
	var shapes := {}
	# The wheels live alongside the model. Include hidden parts too, since
	# their visibility can change between the showroom and the cockpit.
	for mi: MeshInstance3D in car.model().get_parent().find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.mesh.resource_path == "" or shapes.has(mi.mesh.resource_path):
			continue
		shapes[mi.mesh.resource_path] = mi.mesh.create_trimesh_shape()
	return shapes


func _same_shapes(original: Dictionary, saved: Dictionary) -> bool:
	if original.is_empty() or original.size() != saved.size():
		return false
	for path: String in original:
		if saved.get(path) == null or original[path].get_faces() != saved[path].get_faces():
			return false
	return true
