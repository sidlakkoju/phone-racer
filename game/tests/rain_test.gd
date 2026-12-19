extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/rain_test.gd

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	preload("res://scripts/rain/driver.gd").prewarm()
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	for i in 5:
		await physics_frame
	var car := drive.car
	_check(Lighting.content_paths(3) == Lighting.content_paths(1), "Rain reuses the Golden sky pack")
	preload("res://scripts/drive/boot_ios.gd").prewarm_rain()
	var prepared := Graphics._variants.size()
	drive.set_lighting(3)
	_check(Graphics._variants.size() == prepared, "First Rain switch reuses the shaders prepared at startup")
	# Headless runs may finish before CarAudio is ready. Exercise the real bank
	# and decoder directly so an empty platform decoder can't silently pass.
	var audio := drive.audio.get_node("RainAudio")
	for i in 3:
		audio._prepare()
	_check(audio.spray.size() == 2 and audio.spray[0].stream.get_length() > 0.0, "Spray decodes for both sides")
	_check(audio.roof != null and audio.roof.stream.get_length() > 0.0, "Roof rain decodes")
	_check(audio.blade != null and audio.blade.stream.get_length() > 0.0, "Wiper decodes")
	var helmet: Mesh
	for id: String in ["gt3rs", "classic", "roadster"]:
		drive.race.settings.car = CarCatalog.index_of(id)
		drive._refresh_car()
		await process_frame
		var def := CarCatalog.find(id)
		var tuning := car.tuning
		var original := car.model()
		var wheels := car.wheels[0].spinner.get_child_count()
		_check(car.definition == def and drive.camera.has_cockpit(), id + " keeps the catalog definition")
		_check(drive.lighting().preset.key == "rain" and not drive.has_node("WetGrip"), "Rain is cosmetic")
		var spray := car.get_node("TireSpray") as MultiMeshInstance3D
		_check(drive.audio.has_node("RainAudio"), "Wet audio follows the lighting")
		_check(spray.multimesh.instance_count == 24, "Portable tire spray stays in one small batch")
		if id == "classic":
			_check(def.driver_eye == Vector3.ZERO and car.has_node("Visuals/Classic"), "Classic private cabin")
		else:
			var shell := original.scene
			_check(shell.has_node("Pilot") and shell.has_node("Windscreen") and not shell.has_node("RearMonitor"), id + " single-view cabin")
			var pilot := shell.get_node("Pilot")
			if helmet == null:
				helmet = pilot.helmet.mesh
			else:
				_check(helmet == pilot.helmet.mesh, "Both drivers share helmet geometry")
			if id == "gt3rs" and shell.has_node("glass_headlights"):
				_check(car._lights._drl == [shell.get_node("light_head")], "GT3 uses the model's projectors")
		drive.camera.set_mode(ChaseCamera.COCKPIT)
		await process_frame
		drive.set_lighting(0)
		await process_frame
		_check(car.tuning == tuning and car.model() == original, "Dry switch preserves tuning and model")
		_check(not car.has_node("TireSpray") and not drive.audio.has_node("RainAudio"), "Dry switch clears the wake and audio")
		if id == "classic":
			_check(not drive.camera.has_cockpit() and not car.has_node("Visuals/Classic"), "Classic restores original body")
		else:
			_check(not original.scene.has_node("Pilot") and not original.scene.has_node("Windscreen"), "Dry cabin restored")
		drive.set_lighting(3)
		_check(wheels == car.wheels[0].spinner.get_child_count(), "No duplicated wheel trim")
	drive.queue_free()
	await process_frame
	quit(1 if failures else 0)
