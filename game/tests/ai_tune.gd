extends SceneTree

var KNOTS := 28
var EVAL_LAPS := 1
var OFF_PENALTY := 1.0
const SPIN_SLIP := 25.0
const LEVEL_SWEEP := [0.72, 0.76, 0.80, 0.84, 0.88, 0.92, 0.95, 0.98, 1.0]
const LEVEL_GAPS := [0.15, 0.10, 0.06, 0.03, 0.0]

var world: Node3D
var track: RaceTrack
var base: RacingLine
var director: RaceDirector
var limits: CarLimits
var rng := RandomNumberGenerator.new()

var pop := 12
var elite := 4
var generations := 30
var apexes := 0
var dims := 0
var mean := PackedFloat32Array()
var sigma := PackedFloat32Array()
var lo := PackedFloat32Array()
var hi := PackedFloat32Array()
var best_fit := INF
var best_genome := PackedFloat32Array()
var best_lap := 0.0
var out_path := ""
var log_path := ""
var gen := 0

var genomes: Array[PackedFloat32Array] = []
var cars: Array[Car] = []
var comps: Array[Competitor] = []
var lines: Array[RacingLine] = []
var spins := PackedInt32Array()
var spinning := PackedByteArray()
var done := PackedByteArray()
var eval_time := 0.0
var running := false
var mode := "tune"
var verify_runs := 0


func _env(key: String, fallback: String) -> String:
	var v := OS.get_environment(key)
	return v if v != "" else fallback


func _initialize() -> void:
	_setup.call_deferred()


func _setup() -> void:
	rng.seed = int(_env("SEED", "1"))
	pop = int(_env("POP", "12"))
	elite = int(_env("ELITE", "4"))
	generations = int(_env("GENS", "30"))
	out_path = _env("OUT", "res://ai/track_tune.tres")
	log_path = _env("LOG", "")
	mode = _env("MODE", "tune")
	EVAL_LAPS = int(_env("EVAL_LAPS", "1"))
	OFF_PENALTY = float(_env("OFF_PENALTY", "1.0"))
	KNOTS = int(_env("KNOTS", "28"))
	world = Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	track = RaceTrack.new()
	world.add_child(track)
	director = RaceDirector.new()
	director.track = track
	director.settings = RaceSettings.new()
	director.draft_enabled = false
	world.add_child(director)
	get_root().add_child(world)
	await process_frame
	limits = CarLimits.new(CarTuning.new())
	base = RacingLine.new(track, limits)
	base.build()
	director.line = base
	apexes = base.apexes.size()
	dims = KNOTS + apexes * 2 + 7
	mean.resize(dims)
	sigma.resize(dims)
	lo.resize(dims)
	hi.resize(dims)
	for i in KNOTS:
		_set_dim(i, 0.0, 0.7, -3.0, 3.0)
	for a in apexes:
		_set_dim(KNOTS + a, 1.0, 0.03, 0.85, 1.15)
		_set_dim(KNOTS + apexes + a, 1.0, 0.05, 0.8, 1.25)
	var g := KNOTS + apexes * 2
	_set_dim(g, 0.99, 0.02, 0.85, 1.08)
	_set_dim(g + 1, 1.0, 0.03, 0.85, 1.2)
	_set_dim(g + 2, 2.6, 0.25, 1.6, 3.6)
	_set_dim(g + 3, 0.12, 0.03, 0.0, 0.3)
	_set_dim(g + 4, 1.0, 0.1, 0.7, 1.6)
	_set_dim(g + 5, 1.05, 0.05, 0.9, 1.4)
	_set_dim(g + 6, 0.95, 0.02, 0.85, 1.02)
	var start := _env("START", "")
	if start != "" and ResourceLoader.exists(start):
		_seed_from(load(start))
	if mode == "verify":
		genomes = [mean.duplicate()]
		pop = 1
	if mode == "levels":
		genomes.clear()
		for f in LEVEL_SWEEP:
			var x := mean.duplicate()
			var gi := KNOTS + apexes * 2
			x[gi] = mean[gi] * f
			x[gi + 1] = mean[gi + 1] * f
			genomes.append(x)
		pop = genomes.size()
	_log("track %s  base model lap %.3f  apexes %d  dims %d  pop %d" % [str(base.length), base.lap_time, apexes, dims, pop])
	_start_generation()


func _set_dim(i: int, m: float, s: float, a: float, b: float) -> void:
	mean[i] = m
	sigma[i] = s
	lo[i] = a
	hi[i] = b


func _seed_from(t: TrackTune) -> void:
	if t == null or t.line_offsets.size() != base.n:
		return
	if OS.get_environment("LINE_EDGE") == "":
		base.set_margins(t.edge_margin, t.curb_reach)
	base.line_d = t.line_offsets.duplicate()
	base.refresh()
	for i in KNOTS:
		mean[i] = 0.0
	for a in mini(apexes, t.corner_speed.size()):
		mean[KNOTS + a] = t.corner_speed[a]
		mean[KNOTS + apexes + a] = t.corner_brake[a]
	var g := KNOTS + apexes * 2
	mean[g] = t.mu
	mean[g + 1] = t.brake
	mean[g + 2] = t.omega
	mean[g + 3] = t.kr
	mean[g + 4] = t.slip_ok
	mean[g + 5] = t.front_alpha if t.front_alpha > 0.0 else 1.05
	mean[g + 6] = t.edge_grip if t.edge_grip > 0.0 else 0.95
	for i in dims:
		sigma[i] *= 0.5


func _log(text: String) -> void:
	print(text)
	if log_path != "":
		var f := FileAccess.open(log_path, FileAccess.READ_WRITE if FileAccess.file_exists(log_path) else FileAccess.WRITE)
		f.seek_end()
		f.store_line(text)
		f.close()


func _sample() -> PackedFloat32Array:
	var x := PackedFloat32Array()
	x.resize(dims)
	for i in dims:
		x[i] = clampf(mean[i] + rng.randfn(0.0, 1.0) * sigma[i], lo[i], hi[i])
	return x


func _line_for(x: PackedFloat32Array) -> RacingLine:
	var knots := PackedFloat32Array()
	knots.resize(KNOTS)
	for i in KNOTS:
		knots[i] = x[i]
	var shift := base.expand(knots, base.n / KNOTS)
	var l := RacingLine.new(track, limits)
	l.set_margins(base.edge_margin, base.curb_reach)
	var d := PackedFloat32Array()
	d.resize(base.n)
	for i in base.n:
		d[i] = clampf(base.line_d[i] + shift[i] * (base.n / KNOTS) / (base.n / KNOTS), -base.wmax_at[i], base.wmax_at[i])
	l.line_d = d
	l.refresh()
	return l


func _skill_for(x: PackedFloat32Array) -> AiSkill:
	var s := AiSkill.make(5.0)
	var g := KNOTS + apexes * 2
	s.mu = x[g]
	s.brake = x[g + 1]
	s.omega = x[g + 2]
	s.kr = x[g + 3]
	s.slip_ok = x[g + 4]
	s.front_alpha = x[g + 5]
	s.edge_grip = x[g + 6]
	s.noise = float(_env("NOISE", "0.0"))
	s.mistakes = 0.0
	s.racecraft = false
	s.follows = false
	s.corner_speed = x.slice(KNOTS, KNOTS + apexes)
	s.corner_brake = x.slice(KNOTS + apexes, KNOTS + apexes * 2)
	return s


func _start_generation() -> void:
	for c in cars:
		c.queue_free()
	for c in comps:
		if c.driver != null:
			c.driver.queue_free()
	cars.clear()
	comps.clear()
	lines.clear()
	if (mode != "verify" and mode != "levels") or genomes.is_empty():
		genomes.clear()
		if gen == 0 and mode == "tune":
			genomes.append(mean.duplicate())
		while genomes.size() < pop:
			genomes.append(_sample())
	director.competitors.clear()
	var start_s := base.length - 70.0
	var idx := base.index_at(start_s)
	var t2 := base.tan2[idx]
	var exact: TrackTune = null
	if mode != "tune" and _env("START", "") != "":
		exact = load(_env("START", ""))
	for k in genomes.size():
		var x: PackedFloat32Array = genomes[k]
		var l := _line_for(x)
		if exact != null and exact.line_offsets.size() == base.n:
			l.line_d = exact.line_offsets
			l.refresh()
		lines.append(l)
		var car := Car.new()
		car.tuning = CarTuning.new()
		car.track = track
		world.add_child(car)
		car.collision_mask = Car.GROUND_LAYER
		car.collision_layer = 0
		var p2 := l.point(idx, l.line_d[idx])
		car.reset_to(Transform3D(Basis.looking_at(Vector3(t2.x, 0, t2.y), Vector3.UP), Vector3(p2.x, 0.7, p2.y)))
		var v0 := l.line_v[idx] * 0.85
		car.linear_velocity = Vector3(t2.x, 0, t2.y) * v0
		for w in car.wheels:
			w.spin = v0 / Car.WHEEL_RADIUS
		car.gear = 4
		cars.append(car)
		var c := Competitor.new()
		c.name = "G%d" % k
		c.car = car
		c.idx = idx
		c.s = start_s
		c.crossings = 0
		c.progress = start_s - base.length
		comps.append(c)
		director.competitors.append(c)
		var dr := AiDriver.new()
		world.add_child(dr)
		dr.setup(c, director, _skill_for(x), rng.randi(), l)
		c.driver = dr
	director._prev_s.clear()
	for c in comps:
		director._prev_s[c] = c.s
	director.state = RaceDirector.State.RACING
	director.racing = true
	director.race_clock = 100.0
	director.laps = 99
	director.finish_order.clear()
	spins.resize(genomes.size())
	spins.fill(0)
	spinning.resize(genomes.size())
	spinning.fill(0)
	done.resize(genomes.size())
	done.fill(0)
	eval_time = 0.0
	running = true


func _physics_process(delta: float) -> bool:
	if not running:
		return false
	eval_time += delta
	var all_done := true
	var limit := ((best_lap if best_lap > 0.0 else base.lap_time * 1.15) * 1.35 + 4.0) * EVAL_LAPS
	for k in cars.size():
		var c := comps[k]
		var slipping := absf(cars[k].body_slip) > deg_to_rad(SPIN_SLIP) and cars[k].linear_velocity.length() > 8.0
		if slipping and spinning[k] == 0:
			spins[k] += 1
		spinning[k] = 1 if slipping else 0
		if c.lap_times.size() >= EVAL_LAPS:
			done[k] = 1
		if done[k] == 0:
			all_done = false
	if all_done or eval_time > limit:
		running = false
		_finish_generation()
	return false


func _fitness(k: int) -> float:
	var c := comps[k]
	if c.lap_times.size() < EVAL_LAPS:
		return 999.0 + (c.progress / base.length) * -100.0
	var worst := 0.0
	for i in EVAL_LAPS:
		worst = maxf(worst, c.lap_times[i])
	return worst + OFF_PENALTY * c.off_track_count + 4.0 * spins[k] + 20.0 * c.resets


func _finish_generation() -> void:
	var order := []
	for k in genomes.size():
		order.append([_fitness(k), k])
	order.sort_custom(func(a, b): return a[0] < b[0])
	var top: Array = order[0]
	var kbest: int = top[1]
	var lap := comps[kbest].lap_times[0] if comps[kbest].lap_times.size() > 0 else -1.0
	if mode == "levels":
		_calibrate_levels()
		quit()
		return
	if mode == "verify":
		var parts := []
		for k in genomes.size():
			parts.append("lap %.3f off %d spins %d resets %d" % [comps[k].lap_times[0] if comps[k].lap_times.size() > 0 else -1.0, comps[k].off_track_count, spins[k], comps[k].resets])
		_log("VERIFY " + ", ".join(parts))
		quit()
		return
	if top[0] < best_fit:
		best_fit = top[0]
		best_genome = genomes[kbest].duplicate()
		best_lap = lap
		_save(best_genome, lines[kbest], lap)
	var n_elite := mini(elite, order.size())
	var new_mean := PackedFloat32Array()
	new_mean.resize(dims)
	for e in n_elite:
		var x: PackedFloat32Array = genomes[order[e][1]]
		for i in dims:
			new_mean[i] += x[i] / n_elite
	for i in dims:
		var var_sum := 0.0
		for e in n_elite:
			var x: PackedFloat32Array = genomes[order[e][1]]
			var_sum += (x[i] - new_mean[i]) * (x[i] - new_mean[i])
		var sd := sqrt(var_sum / n_elite)
		mean[i] = lerpf(mean[i], new_mean[i], 0.7)
		sigma[i] = maxf(lerpf(sigma[i], sd, 0.5), (hi[i] - lo[i]) * 0.004)
	var fits := []
	for o in order:
		fits.append("%.2f" % o[0])
	var g := KNOTS + apexes * 2
	_log("gen %d  best %.3f (lap %.3f)  overall %.3f  mu %.3f brake %.3f omega %.2f kr %.3f slip %.2f  fits %s" % [gen, top[0], lap, best_fit, mean[g], mean[g + 1], mean[g + 2], mean[g + 3], mean[g + 4], " ".join(fits.slice(0, 6))])
	gen += 1
	if gen >= generations:
		quit()
		return
	_start_generation()


func _save(x: PackedFloat32Array, l: RacingLine, lap: float) -> void:
	var t := TrackTune.new()
	t.signature = base.signature()
	t.line_offsets = l.line_d
	t.corner_speed = x.slice(KNOTS, KNOTS + apexes)
	t.corner_brake = x.slice(KNOTS + apexes, KNOTS + apexes * 2)
	var g := KNOTS + apexes * 2
	t.mu = x[g]
	t.brake = x[g + 1]
	t.omega = x[g + 2]
	t.kr = x[g + 3]
	t.slip_ok = x[g + 4]
	t.front_alpha = x[g + 5]
	t.edge_grip = x[g + 6]
	t.best_lap = lap
	t.edge_margin = base.edge_margin
	t.curb_reach = base.curb_reach
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://ai"))
	ResourceSaver.save(t, out_path)


func _calibrate_levels() -> void:
	var fs := PackedFloat32Array()
	var laps := PackedFloat32Array()
	for k in genomes.size():
		var c := comps[k]
		var clean := c.lap_times.size() > 0 and spins[k] == 0 and c.resets == 0
		_log("LEVEL f=%.2f lap %.3f off %d spins %d" % [LEVEL_SWEEP[k], c.lap_times[0] if c.lap_times.size() > 0 else -1.0, c.off_track_count, spins[k]])
		if clean:
			fs.append(LEVEL_SWEEP[k])
			laps.append(c.lap_times[0])
	var start := _env("START", "")
	if start == "" or fs.size() < 3:
		_log("not enough clean laps to calibrate")
		return
	var t: TrackTune = load(start)
	var best := laps[laps.size() - 1]
	for i in laps.size():
		best = minf(best, laps[i])
	var factors := PackedFloat32Array()
	var refs := PackedFloat32Array()
	for gap: float in LEVEL_GAPS:
		var target := best * (1.0 + gap)
		var f := fs[fs.size() - 1]
		for i in range(fs.size() - 1):
			var a := laps[i]
			var b := laps[i + 1]
			if (target <= a and target >= b) or (target >= a and target <= b):
				f = lerpf(fs[i], fs[i + 1], (target - a) / (b - a) if absf(b - a) > 1e-4 else 0.0)
				break
			if target > laps[0]:
				f = fs[0] - (target - laps[0]) / maxf((laps[0] - laps[1]) / maxf(fs[1] - fs[0], 1e-3), 1e-3)
		factors.append(clampf(f, 0.5, 1.0))
		refs.append(target)
	t.level_factors = factors
	t.reference_laps = refs
	t.best_lap = best
	ResourceSaver.save(t, start)
	_log("CALIBRATED factors %s refs %s" % [str(factors), str(refs)])
