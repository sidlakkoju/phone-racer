extends SceneTree

var drive: DriveScene
var cards: CarControls
var failures := 0


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + label)
	if not ok:
		failures += 1


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _click(at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = at
	root.push_input(move, true)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.pressed = down
		root.push_input(e, true)


func _choose(mode: String) -> void:
	if DisplayServer.get_name() == "headless":
		cards.set_control("aero", mode)
	elif cards.buttons.has(mode):
		_click(cards.buttons[mode].get_center())
	else:
		_check(false, "missing aero button " + mode)


func _wing(car: Car) -> Vector2:
	var flap := car.model().scene.find_child("wing_flap", true, false) as MeshInstance3D
	return cards.camera().unproject_position(flap.to_global(flap.get_aabb().get_center()))


func _run() -> void:
	await _wait(12)
	cards = drive.car_controls
	drive.menu.set_value("car", "gt3rs")
	await _wait(80)
	drive.race.settings.opponents = 3
	drive.goto("race")
	drive.camera.set_mode(ChaseCamera.CHASE)
	await _wait(50)
	cards.set_control("aero", "high")
	drive.watch(1)
	var a := drive.watched_car()
	# With four on the grid the player starts third. The second car's wing
	# is visible just ahead and to the right in the player's chase view.
	var b := drive.race.standings()[1].car
	await _wait(45)
	_check(cards.car == a and a.model().actuators.get_control("aero") == "auto", "watching an opponent leaves its automatic aero intact")
	_click(_wing(a))
	await _wait(30)
	_check(cards.open_id == "aero" and cards.car == a, "clicking the watched wing opens its card")
	_choose("brake")
	await _wait(50)
	_check(a.model().actuators.mode == "brake", "the watched car deploys its air brake")
	_check(b.model().actuators.get_control("aero") == "auto" and drive.car.model().actuators.get_control("aero") == "high" and CarControls.saved.aero == "high", "other racers and player preferences stay independent")
	drive.watch_own()
	await _wait(35)
	_check(cards.open_id == "" and cards.car == drive.car, "switching views closes the previous card")
	# Look at another car without changing the spectator target.
	_click(_wing(b))
	await _wait(35)
	_check(cards.open_id == "aero" and cards.car == b and drive.watched_car() == drive.car, "clicking another racer edits it without switching cameras")
	_choose("low")
	_check(a.model().actuators.get_control("aero") == "brake" and b.model().actuators.get_control("aero") == "low", "two racers keep distinct overrides")
	drive.goto("track")
	await _wait(5)
	_check(cards.open_id == "" and cards.car == drive.car, "removing the other racers clears their cards")
	drive.goto("hotlap")
	await _wait(150)
	var ghost := drive.watched_car()
	_check(not drive.car.visible and cards.car == ghost and cards.open_id == "", "the hot lap has a fresh target while the player is hidden")
	_click(_wing(ghost))
	await _wait(150)
	_check(cards.open_id == "aero" and cards.car == ghost, "the moving hot-lap wing opens a card that stays open")
	_choose("brake")
	await _wait(45)
	drive.time.pause()
	await _wait(4)
	_check(cards.open_id == "" and cards.picker == null, "the pause menu blocks part clicks")
	var desktop = drive._desktop
	if desktop != null and desktop.ride.shutter != null:
		_check(desktop.ride.shutter.exposure == 0.0, "paused spectator view stays sharp")
	drive.time.resume()
	await _wait(5)
	if desktop != null and desktop.ride.shutter != null:
		_check(desktop.ride.shutter.exposure > 0.0, "resuming restores motion blur")
	_check(ghost.model().actuators.mode == "brake" and CarControls.saved.aero == "high", "the hot-lap car uses its own wing override")
	drive.next_hot_lap()
	await _wait(5)
	_check(cards.open_id == "" and cards.car == drive.watched_car() and cards.car.model().actuators.get_control("aero") == "auto", "a new hot lap discards the previous car's edits")
	print("racer controls: %d failures" % failures)
	quit(1 if failures else 0)
