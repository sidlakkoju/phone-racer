extends SceneTree
## PHONE_RACER_PORT=0 tools/rain.sh onboard --headless --fixed-fps 120 --script res://tools/rain/lineup_test.gd
## Exercise the same key bindings used in free drive. Launches are isolated
## from the player's garage, including the Classic's temporary driver eye.

var drive: DriveScene
var failed := false


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.lighting = 3.0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	failed = failed or not ok


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	for tick in 5:
		await physics_frame


func _lamps(car: Car) -> void:
	var model := car.model()
	var face := model.scene.get_node_or_null("light_head") as MeshInstance3D
	var lights := car.get_node("Lights") as CarLights
	_check(face != null and lights._drl == [face], "GT3 uses the model optics without duplicate sprites")
	if face != null:
		var material := face.get_active_material(0) as ShaderMaterial
		_check(material != null and material.shader == preload("res://scripts/rain/gt3_lamps.gdshader"), "GT3 optic shader installed")


func _runoff(car: Car) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	await process_frame
	await process_frame
	var id := car.definition.id
	var shell := car.model().scene
	var blade := shell.get_node("Windscreen")
	var body := shell.get_node("body") as MeshInstance3D
	var beads: ShaderMaterial
	for i in body.mesh.get_surface_count():
		if body.mesh.surface_get_material(i).resource_name.begins_with("paint"):
			beads = body.get_active_material(i).next_pass
	var cover := shell.get_node("glass" if id == "roadster" else "glass_headlights") as MeshInstance3D
	var side := shell.find_child("glass_door_l", true, false) as MeshInstance3D
	var pane := side.get_active_material(0) as ShaderMaterial
	_check(beads != null and cover.get_active_material(0).next_pass == beads and blade.runoff.has(beads), id + " paint and cover share the rain pass")
	var cycle := Vector4(blade.age, blade.previous, blade.rain_time, blade.flow)
	_check(cycle.z > 0.0 and beads != null and pane != null and beads.get_shader_parameter("cycle") == cycle \
			and pane.get_shader_parameter("cycle") == cycle, id + " film paint and glass share the wiper clock")
	drive.camera.set_mode(ChaseCamera.COCKPIT)


func _run() -> void:
	for tick in 10:
		await physics_frame
	var car := drive.car
	var grip := drive.get_node("WetGrip")
	_check(not car._rain and not drive.audio.has_node("RainAudio"), "Desktop equipment replaces the saved Rain preset")
	for key in [KEY_2, KEY_3, KEY_1]:
		await _press(key)
		var id: String = ["roadster", "gt3rs", "classic"][key - KEY_1]
		_check(car.definition.id == id and car.tuning.car_id == id, id + " selected")
		_check(drive.camera.has_cockpit() and drive.camera.is_inside(), id + " retained cockpit")
		_check(grip._wet.source == car.tuning, id + " wet grip in free drive")
		_check(car.has_node("TireSpray"), id + " tire spray")
		if id == "classic":
			_check(car.has_node("Visuals/Classic") and CarCatalog.find(id).driver_eye == Vector3.ZERO, "Classic cabin isolated")
		elif car.model() != null:
			var shell := car.model().scene
			_check(shell.has_node("Windscreen") and shell.has_node("RearMonitor"), id + " glass and monitor")
			var pilot := shell.get_node_or_null("Pilot")
			var suited := OS.get_environment("RAIN_DRIVER") != "0" and (id == "gt3rs" or OS.get_environment("RAIN_PAINT") != "red")
			_check((pilot != null) == suited, id + " driver selection")
			if pilot != null:
				_check(not pilot.helmet.visible and pilot.arms.visible, id + " clear view from inside helmet")
			if id == "roadster":
				_check(not shell.has_node("CabinOutlets"), "Roadster dash has no raised grilles")
			elif id == "gt3rs":
				_lamps(car)
				for state in ["off", "on", "auto"]:
					car.model().actuators.set_control("headlights", state)
					await process_frame
					await process_frame
					_check(car._lights._shown == int(state != "off") and car._lights._drl[0].visible, "GT3 running lights with headlights " + state)
			_check(not shell.has_node("Instruments") and not shell.has_node("TailScript"), "Clean dash and rear light")
			await _runoff(car)
		else:
			_check(false, id + " missing model")
		drive.race.settings.opponents = 2
		drive.goto("race")
		await _press(KEY_1 if key != KEY_1 else KEY_3)
		_check(car.definition.id == id and drive.race.in_race(), id + " race blocks swaps")
		_check(grip._wet.source == null, id + " race restores normal grip")
		for competitor: Competitor in drive.race.competitors:
			_check(competitor.car.has_node("TireSpray"), id + " grid car has spray")
			if id == "gt3rs":
				_lamps(competitor.car)
				if competitor.car != car:
					var rain := competitor.car.model().paint_material.next_pass as ShaderMaterial
					_check(rain != null and rain.get_shader_parameter("cycle").z > 0.0, "GT3 grid paint runs without a wiper")
			if id == "classic":
				_check(competitor.car.has_node("Visuals/Classic"), "Classic trim on grid")
		drive.goto("track")
	drive.queue_free()
	await process_frame
	quit(1 if failed else 0)
