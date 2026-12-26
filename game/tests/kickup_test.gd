extends SceneTree

## Water and sand beyond the circuit, in the game: the car slows, floats and is brought
## back, throws up water and sand, leaves ruts, and none of it is there on the road.
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/kickup_test.gd

var drive: DriveScene
var car: Car
var land: NativeFrontier
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	failures += int(not ok)


func _wait(ticks: int) -> void:
	for i in ticks:
		await physics_frame


func _throttle(on: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_W
	e.keycode = KEY_W
	e.pressed = on
	Input.parse_input_event(e)


## Off the runway toward the sea, where the land is `y` metres high.
func _shore(y: float) -> Vector3:
	var p := Vector3(300, 0, -760)
	while land.height(p.x, p.z) > y:
		p.z -= 0.5
	return p


func _put(p: Vector3, heading: Vector3, speed: float) -> void:
	var h := land.height(p.x, p.z)
	var up := Vector3(land.height(p.x - 2.0, p.z) - land.height(p.x + 2.0, p.z), 4.0, land.height(p.x, p.z - 2.0) - land.height(p.x, p.z + 2.0)).normalized()
	var ahead := heading.slide(up).normalized()
	car.reset_to(Transform3D(Basis.looking_at(ahead, up), Vector3(p.x, h + 0.55, p.z)))
	car.linear_velocity = ahead * speed


func _run() -> void:
	car = drive.car
	await _wait(5)
	drive.goto("track")
	land = drive.track.frontier.native
	_throttle(true)
	await _wait(240)
	_check(car.kickup() == null and car.wheels.all(func(w: Car.Wheel) -> bool: return w.sand == 0.0 and w.depth == 0.0), "the circuit has no sand or water on it")

	# Dry sand.
	var marks := drive.track.surfaces.marks
	var before := marks._next
	_put(_shore(-3.0), Vector3.RIGHT, 2.0)
	await _wait(360)
	var w: Car.Wheel = car.wheels[3]
	_check(w.sand > 0.9 and w.damp < 0.1 and w.surface_kind == RaceTrack.Surface.SAND, "the upper beach is dry sand (%.2f, damp %.2f)" % [w.sand, w.damp])
	_check(w.spin * w.radius > car.speed + 2.0 and w.sunk > 0.03, "the tyres spin (%.1f m/s at %.1f) and dig in (%.3f m)" % [w.spin * w.radius, car.speed, w.sunk])
	var sand := car.kickup().thrown
	_check(sand > 40, "sand flies (%d)" % sand)
	_check(marks._next > before + 4, "ruts follow the tyres (%d)" % (marks._next - before))
	_check(drive.feedback.sand > 0.5 and drive.feedback.water == 0.0, "the sound and the phone hear about it")
	var dry := car.speed
	# Damp sand.
	_put(_shore(-9.1), Vector3.RIGHT, 2.0)
	await _wait(60)
	_check(car.wheels[3].damp > 0.7 or car.wheels[2].damp > 0.7, "sand by the water is damp (%.2f)" % car.wheels[3].damp)
	await _wait(300)
	_check(car.speed > dry * 1.3, "and holds better: %.1f m/s against %.1f" % [car.speed, dry])

	# Into the sea.
	var splashes := car.kickup().splashes
	_put(_shore(-9.0), Vector3.FORWARD, 25.0)
	var thrown := car.kickup().thrown
	await _wait(360)
	thrown = car.kickup().thrown - thrown
	_check(car.kickup().splashes > splashes and drive.feedback.splash_count == car.kickup().splashes, "a splash as it goes in")
	_check(thrown > 40, "water flies (%d)" % thrown)
	_check(car.linear_velocity.length() < 12.0 and car.afloat > 0.2, "the water stops it and lifts it: %.1f m/s, %.2f afloat" % [car.linear_velocity.length(), car.afloat])
	_check(car.global_basis.y.y > 0.8, "it floats the right way up (%.2f)" % car.global_basis.y.y)
	_check(drive.track.frontier.wake._live, "and leaves a wake")
	var back := [false]
	drive.guard.returned.connect(func() -> void: back[0] = true)
	for i in 1800:
		await physics_frame
		if back[0]:
			break
	_check(back[0], "then it is brought back")
	_check(car.afloat == 0.0 and not car.kickup().visible, "dry, with nothing left in the air")
	_throttle(false)
	print("kickup_test: %d failures" % failures)
	quit(1 if failures else 0)
