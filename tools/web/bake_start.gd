extends SceneTree
## Build the stock circuit and the two opening models' geometry once in
## build/web-game. web_textures.py discards these resources on the next sync.


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var track := RaceTrack.new()
	var source := NativeTrack.new()
	var cps := PackedVector2Array(RaceTrack.CONTROL_POINTS)
	source.build_elevated(cps, track.origin_offset, RaceTrack.ELEVATION_SEED)
	var bake := Resource.new()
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
		push_error("The web circuit didn't round-trip")
		quit(1)
		return
	for index in CarCatalog.LINEUP:
		var def := CarCatalog.get_car(index).duplicate() as CarDefinition
		if def.model_file == "":
			continue
		def.detailed_model_path = ""
		var path := def.model_file.get_basename() + "_geometry.res"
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
	print("bake_start: verified circuit and baked car geometry")
	quit()
