extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tools/rain/grip_test.gd
## Brake twice from the same point on Monkey Raceway, then check race isolation.

const Grip := preload("grip.gd")
const SPEED := 100.0 / 3.6
var drive: DriveScene
var grip: Grip
var failed := false


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	grip = Grip.new()
	grip.enabled = false
	grip.start(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	failed = failed or not ok


func _run() -> void:
	await process_frame
	drive.set_physics_process(false)
	var original := drive.car.tuning.tire_grip
	var controls := drive.car.model().actuators
	# Compare on equal footing by disabling suction on the dry run too.
	controls.set_control("fans", "off")
	var dry := await _brake()
	controls.set_control("fans", "auto")
	grip.enabled = true
	var wet := await _brake()
	print("100 km/h to rest, dry %.2f m, wet %.2f m" % [dry, wet])
	_check(wet > dry * 1.08 and wet < dry * 1.6, "Wet braking distance is longer and bounded")
	_check(grip._wet.source != null and drive.car.tuning.tire_grip == original, "Car setup stays unchanged")
	_check(controls.fan_level() == 0.0, "Free drive runs without suction")
	drive.race.settings.opponents = 0
	drive.goto("race")
	await physics_frame
	await physics_frame
	_check(grip._wet.source == null and drive.race.built_grip == original, "Race uses the stock setup")
	_check(controls.get_control("fans") == "auto", "Automatic fans restored for the grid")
	quit(1 if failed else 0)


func _brake() -> float:
	var car := drive.car
	car.input_brake = 0.0
	car.reset_to(drive.track.start_transform())
	for tick in 300:
		await physics_frame
	_check(car.model().actuators.fan_level() == 0.0, "No suction at brake onset")
	var start := car.global_position
	car.linear_velocity = -car.global_basis.z * SPEED
	for wheel in car.wheels:
		wheel.spin = SPEED / wheel.radius
	car.input_brake = 1.0
	var low := 1.0
	var high := 0.0
	for tick in 720:
		await physics_frame
		for v in grip.wheel_water:
			low = minf(low, v)
			high = maxf(high, v)
		if car.linear_velocity.length() < 0.2:
			_check(low >= 0 and high <= 1 and high - low > 0.2, "Wet patches vary along the straight")
			return start.distance_to(car.global_position)
	_check(false, "Roadster stopped within six seconds")
	return INF
