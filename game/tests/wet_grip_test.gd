extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/wet_grip_test.gd
## Compare the same car, setup and start straight. Keep ABS, TC, fans and
## active aero at their normal settings in both runs.

const SPEED := 100.0 / 3.6
const RAIN := 3
var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("RAIN_GRIP", "")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	drive.carried_settings.lighting = RAIN
	drive.carried_settings.opponents = 2
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	await process_frame
	drive.set_physics_process(false)
	_check(drive.track.wet, "Saved Rain starts with wet pavement")
	for index in CarCatalog.LINEUP:
		drive.race.settings.car = index
		drive._refresh_car()
		drive.goto("track")
		var setup := drive.car.tuning
		var grip := setup.tire_grip
		drive.set_lighting(0)
		var dry := await _brake()
		drive.set_lighting(RAIN)
		var wet := await _brake()
		print("%s 100 km/h to rest, dry %.2f m, rain %.2f m" % [setup.car_id, dry, wet])
		_check(wet > dry * 1.07 and wet < dry * 1.5, setup.car_id + " wet braking distance increases within bounds")
		_check(drive.car.tuning == setup and setup.tire_grip == grip, "Setup and base tire grip unchanged")
	drive.race.settings.car = CarCatalog.index_of("roadster")
	drive._refresh_car()
	await _sessions()
	drive.queue_free()
	await process_frame
	quit(1 if failures else 0)


func _brake() -> float:
	var car := drive.car
	car.input_brake = 0.0
	car.reset_to(drive.track.start_transform())
	for tick in 240:
		await physics_frame
	var start := car.global_position
	car.linear_velocity = -car.global_basis.z * SPEED
	for wheel in car.wheels:
		wheel.spin = SPEED / wheel.radius
	car.input_brake = 1.0
	for tick in 720:
		await physics_frame
		if car.linear_velocity.length() < 0.2:
			car.input_brake = 0.0
			return start.distance_to(car.global_position)
	_check(false, "Stopped within six seconds")
	return INF


func _sessions() -> void:
	var race := drive.race
	var car := drive.car
	drive.set_lighting(0)
	var dry := race.line.lap_time
	var setup := car.tuning.tire_grip
	drive.set_lighting(RAIN)
	var wet := race.line.lap_time
	for mode in ["solo", "runway", "playground", "track", "hotlap", "race"]:
		drive.goto(mode)
		await physics_frame
		await physics_frame
		_check(car._inputs[11] == 1.0 and race.line.lap_time > dry, mode + " has wet tires and a slower speed profile")
		_check(race.native.model_lap() == wet and is_equal_approx(race.line.limits.mu_lat, setup * 0.82 * CarLimits.LAT_FACTOR),
				"AI reserve never reduces the player's line or cornering limit")
		for ai in race.ai_cars():
			_check(ai._inputs[11] == 1.0 and ai.tuning.tire_grip == setup, mode + " AI gets one wet penalty")
	_check(race.ai_cars().size() == 2 and race.tune != null and is_equal_approx(race.tune.tire_grip, setup * 0.82),
			"The grid uses a wet grip table entry")
	var leader := race.ai_cars()[0]
	var snapshot := race.capture_state()
	race.save_state(90000)
	drive.set_lighting(1)
	var live_dry := race.line.lap_time
	race.restore_state(90000, snapshot)
	await physics_frame
	await physics_frame
	_check(race.ai_cars()[0] == leader and race.native.model_lap() == live_dry and leader._inputs[11] == 0.0,
			"Weather changes and rewind preserve the grid and current grip")
	drive.set_lighting(RAIN)
	_check(race.line.lap_time > live_dry, "Live opponents replan for rain")
	var ghost := race.start_time_trial(car.tuning)
	await physics_frame
	await physics_frame
	_check(ghost != null and ghost.car._inputs[11] == 1.0 and ghost.car.tuning.tire_grip == setup and race.native.model_lap() == wet,
			"Time trial ghost follows the same wet circuit")
	drive.goto("track")
	drive.set_lighting(2)
	_check(not drive.track.wet and is_equal_approx(race.line.lap_time, dry), "Night restores dry limits")
	OS.set_environment("RAIN_GRIP", "dry")
	drive.set_lighting(RAIN)
	_check(not drive.track.wet and drive.car._rain, "Dry comparison keeps the storm visuals")
