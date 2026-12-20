extends SceneTree

var director: RaceDirector
var mode := "race"
var max_time := 600.0
var sim_time := 0.0
var overtakes := 0
var last_positions := {}
var err_max := {}
var err_sq := {}
var err_n := {}
var slip_max := {}
var started_usec := 0
var verbose := false
var pending := {}
var battle_time := {}
var race_time := 0.0
var bot_hits := 0
var ai_fault := 0
var bot_fault := 0
var side_hits := 0
var off_seen := {}
var pair_seen := {}
var last_steer := {}
var last_dir := {}
var reversals := 0
var rec_lap := -1
var rec_rows := PackedStringArray()
var rec_t0 := 0.0
var late_passes := 0
var spins := 0
var spinning := {}
var bot_company := 0.0
var bot_time := 0.0
var last_contacts := {}
var last_walls := {}


func _initialize() -> void:
	_setup.call_deferred()


func _env(key: String, fallback: String) -> String:
	var v := OS.get_environment(key)
	return v if v != "" else fallback


func _setup() -> void:
	mode = _env("MODE", "race")
	verbose = _env("VERBOSE", "0") == "1"
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	var track := RaceTrack.new()
	# This harness creates no DriveScene to apply weather.
	track.wet = _env("RAIN", "0") == "1" and _env("RAIN_GRIP", "") != "dry"
	world.add_child(track)
	director = RaceDirector.new()
	director.track = track
	director.settings = RaceSettings.new()
	world.add_child(director)
	get_root().add_child(world)
	await process_frame
	director.settings.ai_level = float(_env("LEVEL", "3"))
	director.settings.laps = float(_env("LAPS", "3"))
	director.settings.opponents = float(_env("CARS", "1" if mode == "solo" else "7"))
	director.seed_value = int(_env("SEED", "1"))
	director.bot_level = int(_env("BOT", "0"))
	max_time = float(_env("MAX_TIME", "900"))
	# CAR picks the car the field drives (its factory tuning); the default is the GT3 RS.
	var def := CarCatalog.find(_env("CAR", "gt3rs"))
	director.start_race(null, def.factory_tuning.duplicate() if def != null else null)
	print("car %s" % director.competitors[0].car.tuning.car_id if not director.competitors.is_empty() else "")
	print("track %.0f m  model lap %.2f s  level %s  cars %d  laps %d" % [director.line.length, director.line.lap_time, AiSkill.level_name(director.level), director.competitors.size(), director.laps])
	started_usec = Time.get_ticks_usec()


func _physics_process(delta: float) -> bool:
	if director == null or director.competitors.is_empty():
		return false
	sim_time += delta
	if director.racing:
		for c in director.competitors:
			var e := absf(c.driver.lateral_error) if c.driver else 0.0
			err_max[c] = maxf(err_max.get(c, 0.0), e)
			err_sq[c] = err_sq.get(c, 0.0) + e * e
			err_n[c] = err_n.get(c, 0) + 1
			slip_max[c] = maxf(slip_max.get(c, 0.0), absf(rad_to_deg(c.car.body_slip)) if c.car.speed > 8.0 else 0.0)
			var p: int = last_positions.get(c, c.position)
			if c.position < p and director.race_clock > 8.0:
				pending[c] = [c.position, director.race_clock]
			last_positions[c] = c.position
			if pending.has(c):
				var info: Array = pending[c]
				if c.position > info[0]:
					pending.erase(c)
				elif director.race_clock - info[1] > 3.0:
					overtakes += 1
					if c.crossings >= 2:
						late_passes += 1
					pending.erase(c)
			if _env("HITS", "0") == "1" and c.off_track and not off_seen.get(c, false):
				var near := ""
				for o in director.competitors:
					if o != c and absf(director.line.ds(c.s, o.s)) < 15.0:
						near += " %s(gap %.1f d %.1f)" % [o.name, director.line.ds(c.s, o.s), o.d]
				print("OFF t=%.1f %s s=%.0f d=%.1f v=%.0f tgt=%.0f lane=%d mistake=%s defend=%d near:%s" % [director.race_clock, c.name, c.s, c.d, c.car.speed * 3.6, c.driver.target_speed * 3.6, c.driver.plan_lane, str(c.driver.mistake_zone == director.line.zone_of[c.idx]), c.driver.defend_side, near])
			off_seen[c] = c.off_track
			if not c.finished:
				for o in director.competitors:
					if o != c and not o.finished:
						var gap := director.line.ds(c.s, o.s)
						if gap > 0.0 and gap < maxf(c.car.speed, 10.0) * 1.0:
							battle_time[c] = battle_time.get(c, 0.0) + delta
							break
			var seen: int = last_contacts.get(c, 0)
			while seen < c.car.contact_log.size():
				var other_car: Car = c.car.contact_log[seen]
				seen += 1
				var o := _competitor_of(other_car)
				if o == null or o.get_instance_id() < c.get_instance_id() or c.finished or o.finished:
					continue
				var pair := "%d-%d" % [c.get_instance_id(), o.get_instance_id()]
				if director.race_clock - float(pair_seen.get(pair, -10.0)) < 1.5:
					pair_seen[pair] = director.race_clock
					continue
				pair_seen[pair] = director.race_clock
				var gap := director.line.ds(c.s, o.s)
				var kind := "side"
				var at_fault := c
				if absf(gap) > 3.2:
					kind = "rear"
					var behind := c if gap > 0.0 else o
					var ahead := o if gap > 0.0 else c
					at_fault = behind if behind.v_s > ahead.v_s - 0.5 else ahead
				if kind == "side":
					side_hits += 1
					if _env("HITS", "0") == "1":
						print("SIDE t=%.1f %s(d %.1f vd %.2f ev %.0f) vs %s(d %.1f vd %.2f ev %.0f) s=%.0f gap=%.1f v=%.0f rel=%.1f" % [director.race_clock, c.name, c.d, c.v_d, c.driver.evading, o.name, o.d, o.v_d, o.driver.evading, c.s, gap, c.car.speed * 3.6, c.car.contact_speed])
				elif at_fault.is_player:
					bot_fault += 1
				else:
					ai_fault += 1
					if verbose or _env("HITS", "0") == "1":
						print("AI rear contact t=%.1f %s hit %s s=%.0f v=%.0f/%.0f" % [director.race_clock, at_fault.name, (o if at_fault == c else c).name, c.s, at_fault.car.speed * 3.6, (o if at_fault == c else c).car.speed * 3.6])
			last_contacts[c] = seen
			var st := c.car.input_steer
			var prev_st: float = last_steer.get(c, st)
			var dir := signf(st - prev_st) if absf(st - prev_st) > 0.002 else float(last_dir.get(c, 0.0))
			if dir != 0.0 and float(last_dir.get(c, 0.0)) != 0.0 and dir != float(last_dir.get(c, 0.0)) and absf(st) > 0.04:
				reversals += 1
			last_dir[c] = dir
			last_steer[c] = st
			var slipping := absf(c.car.body_slip) > deg_to_rad(20.0) and c.car.linear_velocity.length() > 8.0 and not c.finished
			if slipping and not spinning.get(c, false):
				spins += 1
				if _env("HITS", "0") == "1":
					var near := ""
					for o in director.competitors:
						if o != c and absf(director.line.ds(c.s, o.s)) < 20.0:
							near += " %s(gap %.1f d %.1f)" % [o.name, director.line.ds(c.s, o.s), o.d]
					print("SPIN t=%.1f %s s=%.0f d=%.1f v=%.0f tgt=%.0f draft=%.2f pass=%d evade=%.0f atk=%s near:%s" % [director.race_clock, c.name, c.s, c.d, c.car.speed * 3.6, c.driver.target_speed * 3.6 if c.driver else 0.0, c.car.draft, c.driver.pass_side if c.driver else 0, c.driver.evading if c.driver else 0.0, str(c.driver.attack_target != null) if c.driver else "-", near])
			spinning[c] = slipping
			if c.car.wall_hits > int(last_walls.get(c, 0)) and _env("HITS", "0") == "1":
				print("WALL t=%.1f %s s=%.0f d=%.1f v=%.0f resets=%d" % [director.race_clock, c.name, c.s, c.d, c.car.wall_speed * 3.6, c.resets])
			last_walls[c] = c.car.wall_hits
			if c.is_player and not c.finished:
				bot_time += delta
				for o in director.competitors:
					if o != c and absf(director.line.ds(c.s, o.s)) < 20.0:
						bot_company += delta
						break
		race_time += delta
	var rec := _env("RECORD", "")
	if rec != "" and director.racing:
		var c1: Competitor = director.competitors[0]
		if c1.crossings != rec_lap:
			if rec_lap == int(_env("RECORD_LAP", "2")) and rec_rows.size() > 0:
				var f := FileAccess.open(rec, FileAccess.WRITE)
				f.store_line("t,s,d,kmh,surface,steer,throttle,brake,slip")
				f.store_string("\n".join(rec_rows))
				f.close()
			rec_lap = c1.crossings
			rec_rows.clear()
			rec_t0 = director.race_clock
		var surf := 1.0
		for w in c1.car.wheels:
			if w.grounded:
				surf = minf(surf, w.surface)
		rec_rows.append("%.3f,%.2f,%.3f,%.2f,%.2f,%.3f,%.2f,%.2f,%.2f" % [director.race_clock - rec_t0, c1.s, c1.d, c1.car.speed * 3.6, surf, c1.car.input_steer, c1.car.input_throttle, c1.car.input_brake, rad_to_deg(c1.car.body_slip)])
	var trace := _env("TRACE", "")
	if trace != "" and director.racing:
		var c0: Competitor = director.competitors[0]
		for cc in director.competitors:
			if cc.name == _env("TRACE_NAME", c0.name):
				c0 = cc
		var rng_s := trace.split(",")
		if c0.s >= float(rng_s[0]) and c0.s <= float(rng_s[1]) and int(sim_time * 120.0) % 6 == 0:
			var car := c0.car
			var dr := c0.driver
			var rear := maxf(absf(rad_to_deg(car.wheels[2].slip_angle)), absf(rad_to_deg(car.wheels[3].slip_angle)))
			var front := maxf(absf(rad_to_deg(car.wheels[0].slip_angle)), absf(rad_to_deg(car.wheels[1].slip_angle)))
			print("lane=%d ld=%.2f s=%.0f d=%.2f pd=%.2f v=%.1f tgt=%.1f thr=%.2f brk=%.2f st=%.2f ang=%.1f slip=%.1f yaw=%.2f k=%.4f lk=%.4f fa=%.1f ra=%.1f g=%d" % [dr.plan_lane, director.line.sample(director.line.line_d, c0.s), c0.s, c0.d, dr.plan_at(AiDriver.Plan.D, c0.s, 0.0), car.speed * 3.6, dr.target_speed * 3.6, car.input_throttle, car.input_brake, car.input_steer, rad_to_deg(car.steer_angle), rad_to_deg(car.body_slip), car.angular_velocity.y, dr.plan_at(AiDriver.Plan.K, c0.s, 0.0), director.line.sample(director.line.line_kappa, c0.s), front, rear, car.gear])
	if _env("ATTACK", "0") == "1" and director.racing and int(sim_time * 120.0) % 60 == 0:
		for c in director.competitors:
			var dr := c.driver
			if dr and dr.attack_target:
				var o: Competitor = dr.attack_target
				print("ATK side=%d t=%.0f %s->%s gap=%.1f s=%.0f d=%.1f od=%.1f lane=%d pace=%.3f/%.3f v=%.0f/%.0f draft=%.2f" % [dr.pass_side, director.race_clock, c.name, o.name, director.line.ds(c.s, o.s), c.s, c.d, o.d, dr.plan_lane, dr.free_pace, o.pace, c.car.speed * 3.6, o.car.speed * 3.6, c.car.draft])
	if verbose and int(sim_time * 120.0) % 600 == 0:
		var parts := []
		for c in director.standings():
			parts.append("%s s=%.0f d=%.1f v=%.0f tgt=%.0f e=%.2f" % [c.name, c.s, c.d, c.car.speed * 3.6, (c.driver.target_speed * 3.6) if c.driver else 0.0, c.driver.lateral_error if c.driver else 0.0])
		print("t=%.0f  %s" % [director.race_clock, " | ".join(parts)])
	if director.state == RaceDirector.State.DONE or sim_time > max_time:
		_report()
		quit()
		return true
	return false


func _competitor_of(car: Car) -> Competitor:
	for c in director.competitors:
		if c.car == car:
			return c
	return null


func _report() -> void:
	var wall := (Time.get_ticks_usec() - started_usec) / 1e6
	var contacts := 0
	print("sim %.0f s in %.1f s wall (%.1fx)" % [sim_time, wall, sim_time / maxf(wall, 0.01)])
	print("%-3s %-8s %-6s %-8s %-8s %-8s %-5s %-5s %-5s %-6s %-6s %-6s" % ["pos", "name", "lvl", "best", "avg", "finish", "off", "reset", "hits", "errmx", "errrms", "slip"])
	for c in director.standings():
		contacts += c.car.contact_count
		var avg := 0.0
		for lt in c.lap_times:
			avg += lt
		avg = avg / c.lap_times.size() if c.lap_times.size() > 0 else -1.0
		var rms := sqrt(err_sq.get(c, 0.0) / maxf(err_n.get(c, 1), 1))
		var lvl := AiSkill.level_name(c.driver.skill.level) if c.driver else "-"
		if c.is_player:
			lvl = "bot" + str(c.driver.skill.level)
		print("%-3d %-8s %-6s %-8.2f %-8.2f %-8.2f %-5d %-5d %-5d %-6.2f %-6.2f %-6.1f" % [c.position, c.name, lvl, c.best_lap, avg, c.finish_time if c.finished else -1.0, c.off_track_count, c.resets, c.car.contact_count, err_max.get(c, 0.0), rms, slip_max.get(c, 0.0)])
	var battle := 0.0
	for c in director.competitors:
		battle += battle_time.get(c, 0.0)
	battle /= maxf(race_time * director.competitors.size(), 1.0)
	var first: Competitor = director.standings()[0]
	var last: Competitor = director.standings()[director.competitors.size() - 1]
	var spread := (last.finish_time - first.finish_time) if last.finished else -1.0
	var resets := 0
	var offs := 0
	var mistakes := 0
	var walls := 0
	var wall_speed := 0.0
	for c in director.competitors:
		walls += c.car.wall_hits
		wall_speed = maxf(wall_speed, c.car.wall_speed)
		mistakes += c.driver.mistakes_made if c.driver else 0
		resets += c.resets
		offs += c.off_track_count
	var order := director.standings()
	var n := order.size()
	var dsq := 0.0
	for c in order:
		dsq += pow(c.grid_slot + 1 - c.position, 2)
	var corr := 1.0 - 6.0 * dsq / (n * (n * n - 1)) if n > 2 else 0.0
	var tried := 0
	var done_p := 0
	var aborted := 0
	for c in director.competitors:
		if c.driver:
			tried += c.driver.passes_tried
			done_p += c.driver.passes_done
			aborted += c.driver.passes_aborted
	var by_pace := director.competitors.duplicate()
	by_pace.sort_custom(func(a: Competitor, b: Competitor) -> bool: return (a.driver.skill.mu if a.driver else 0.0) > (b.driver.skill.mu if b.driver else 0.0))
	var dp := 0.0
	for i in by_pace.size():
		dp += pow(i + 1 - by_pace[i].position, 2)
	var pace_corr := 1.0 - 6.0 * dp / (n * (n * n - 1)) if n > 2 else 0.0
	var laps_driven := 0
	for c in director.competitors:
		laps_driven += c.lap_times.size()
	print("METRICS pace_corr=%.2f reversals_per_lap=%.0f" % [pace_corr, reversals / maxf(laps_driven, 1)])
	print("EXTRA late_passes=%d corr=%.2f spins=%d bot_company=%.0f%% pass_tried=%d done=%d aborted=%d" % [late_passes, corr, spins, bot_company / maxf(bot_time, 0.01) * 100.0, tried, done_p, aborted])
	contacts = (ai_fault + bot_fault + side_hits) * 2
	print("WALLS hits=%d fastest=%.0f km/h" % [walls, wall_speed * 3.6])
	print("SUMMARY level=%s seed=%d contacts=%d ai_rear=%d bot_rear=%d side=%d overtakes=%d late=%d corr=%.2f spins=%d offs=%d resets=%d mistakes=%d battle=%.0f%% spread=%.1f" % [AiSkill.level_name(director.level), director.seed_value, contacts / 2, ai_fault, bot_fault, side_hits, overtakes, late_passes, corr, spins, offs, resets, mistakes, battle * 100.0, spread])
