extends SceneTree

const SPIN_SLIP := 25.0

var director: RaceDirector
var ghost: Competitor
var laps := 3
var spins := 0
var spinning := false
var sim_time := 0.0
var limit := 0.0
var started_usec := 0


func _env(key: String, fallback: String) -> String:
	var v := OS.get_environment(key)
	return v if v != "" else fallback


func _initialize() -> void:
	_setup.call_deferred()


func _setup() -> void:
	laps = int(_env("LAPS", "3"))
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	var track := RaceTrack.new()
	world.add_child(track)
	director = RaceDirector.new()
	director.track = track
	director.settings = RaceSettings.new()
	director.seed_value = int(_env("SEED", "1"))
	world.add_child(director)
	get_root().add_child(world)
	await process_frame
	var tuning := CarTuning.new()
	if _env("GRIP", "") != "":
		tuning.tire_grip = float(_env("GRIP", "1.15"))
	ghost = director.start_hot_lap(tuning, 5.0)
	if director.tune != null:
		print("grip %.2f -> tune for grip %.3f  mu %.3f  brake %.3f  alien ref %.2f" % [tuning.tire_grip, director.tune.tire_grip, director.tune.mu, director.tune.brake, director.tune.reference_lap(5.0)])
	limit = (director.line.lap_time * 1.15 * 1.35 + 4.0) * laps
	print("time trial: model lap %.3f  tune %s  native model %.3f" % [director.line.lap_time, "yes" if director.tune != null else "no", director.native.model_lap()])
	started_usec = Time.get_ticks_usec()


func _physics_process(delta: float) -> bool:
	if ghost == null:
		return false
	sim_time += delta
	var car := ghost.car
	var slipping := absf(car.body_slip) > deg_to_rad(SPIN_SLIP) and car.linear_velocity.length() > 8.0
	if slipping and not spinning:
		spins += 1
	spinning = slipping
	if ghost.lap_times.size() >= laps or sim_time > limit:
		var parts := []
		for lt in ghost.lap_times:
			parts.append("%.3f" % lt)
		var wall := (Time.get_ticks_usec() - started_usec) / 1e6
		print("SOLO laps [%s] off %d spins %d (native %d) resets %d  sim %.0f s in %.1f s wall" % [", ".join(parts), ghost.off_track_count, spins, ghost.spins, ghost.resets, sim_time, wall])
		quit()
		return true
	return false
