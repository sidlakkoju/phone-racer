extends SceneTree
## Exercise real renderer resources and quality switches, including a wet
## start in the normal game. Run on desktop with PHONE_RACER_PORT=0,
## PHONE_RACER_NO_SAVE=1 and --rendering-method forward_plus.

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	drive.carried_settings.lighting = 3
	drive.carried_settings.graphics = 3
	drive.carried_settings.opponents = 3
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _settle() -> void:
	for i in 6:
		await RenderingServer.frame_post_draw


func _run() -> void:
	await _settle()
	if drive._desktop == null:
		push_error("Desktop test requires Forward+ and Default or Max")
		quit(1)
		return
	var car := drive.car
	var light := drive.lighting()
	var road := drive.track.surfaces.road_material
	var original: Dictionary = drive._desktop.previous
	_check(light.world_env.environment != light.env, "Storm sky is isolated from the portable preset")
	_check(light.sun.layers == Graphics.SUN_LAYER, "The main sun can be culled from the rear feed")
	_check(car.get_node("TireSpray").layers == Graphics.WEATHER_LAYER, "The reflected body excludes the wake")
	_check(road.get_shader_parameter("reflection") != null and road.get_shader_parameter("wheel_paths") != null, "Reflections and water paths are bound")
	_check(drive.track.wet and not drive.has_node("WetGrip"), "Desktop uses the shared wet track")
	drive.goto("race")
	await _settle()
	_check(drive.drizzle.wakes.size() == 3, "Opponents get independent spray histories")
	drive.watch(1)
	var watched := drive.watched_car()
	var ride = drive._desktop.ride
	var initial := watched.speed
	watched.speed = 55.0
	ride._process(1.0 / 60.0)
	ride._process(1.0 / 60.0)
	_check(watched != car and ride.shutter.exposure > 0.2, "Shutter follows the moving spectator target")
	watched.speed = 0.0
	ride._process(1.0 / 60.0)
	_check(ride.shutter.exposure == 0.0, "Stopped spectator target stays sharp")
	watched.speed = initial
	drive.watch_own()
	drive.set_graphics(2)
	await _settle()
	_check(drive.drizzle.wakes.size() == 3 and drive.has_node("PuddleReflection"), "Tier change keeps a single set of wet passes")
	drive.set_lighting(0)
	await _settle()
	_check(not drive.has_node("PuddleReflection") and not car.has_node("TireTracks"), "Dry weather releases wet viewports and paths")
	_check(not car.has_node("TireSpray") and drive.drizzle == null, "Dry weather clears spray and falling water")
	for competitor: Competitor in drive.race.competitors:
		_check(not competitor.car.has_node("TireSpray"), "No stale spray after weather switch")
	drive.set_lighting(3)
	await _settle()
	drive.set_graphics(0)
	await _settle()
	_check(drive._desktop == null and light.world_env.environment == light.env, "Low restores the original environment")
	_check(light.sun.layers == 1, "Low restores the sun layer")
	_check(drive.camera.compositor == original.compositor and drive.camera.height == original.height, "Low restores the camera")
	_check(car.get_node("TireSpray").portable and not drive.has_node("Ride"), "Low returns to the small player wake")
	_check(drive.drizzle.wakes.size() == 3 and drive.drizzle.wakes[0].portable, "Low keeps light opponent wakes")
	drive.set_graphics(3)
	await _settle()
	_check(not car.get_node("TireSpray").portable and drive.drizzle.wakes.size() == 3, "Max restores full spray")
	drive.goto("track")
	drive.set_lighting(1)
	await _settle()
	_check(drive.drizzle == null and not car.has_node("TireTracks"), "Leaving a race releases its wet passes")
	print("Desktop scene failures ", failures)
	quit(1 if failures else 0)
