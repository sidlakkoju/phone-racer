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


func _run() -> void:
	for tick in 10:
		await physics_frame
	var car := drive.car
	var grip := drive.get_node("WetGrip")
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
			_check(shell.has_node("Windscreen") and shell.has_node("Pilot") and shell.has_node("RearMonitor"), id + " driver and glass")
			_check(not shell.has_node("Instruments") and not shell.has_node("TailScript"), "Clean dash and rear light")
		else:
			_check(false, id + " missing model")
		drive.race.settings.opponents = 2
		drive.goto("race")
		await _press(KEY_1 if key != KEY_1 else KEY_3)
		_check(car.definition.id == id and drive.race.in_race(), id + " race blocks swaps")
		_check(grip._wet.source == null, id + " race restores normal grip")
		for competitor: Competitor in drive.race.competitors:
			_check(competitor.car.has_node("TireSpray"), id + " grid car has spray")
			if id == "classic":
				_check(competitor.car.has_node("Visuals/Classic"), "Classic trim on grid")
		drive.goto("track")
	quit(1 if failed else 0)
