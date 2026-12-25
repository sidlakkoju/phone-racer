extends SceneTree

const OUT := "res://../logs/ai_view"

var drive: DriveScene
var t := 0.0
var phase_t := 0.0
var phase := "settle"
var shots := {}
var watch_count := 0
var pending := ""
var pending_t := 0.0
var build_max := 0
var build_total := 0
var build_n := 0
var last_builds := 0
var checks := 0
var check_fail := 0
var hot_t := 0.0


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _shot(name: String) -> void:
	var path := ProjectSettings.globalize_path(OUT + "/" + name + ".png")
	get_root().get_texture().get_image().save_png(path)
	shots[name] = true
	var c := drive.watched
	var dr := c.driver if c != null else null
	print("SHOT %s watching %s mode %s overlay %s intent %s" % [name, c.name if c != null else "own", drive.camera.mode_name(), drive.planner_view.visible, " | ".join(drive.hud._intent(c)) if c != null else "-"])
	if dr != null:
		print("   speed %.1f plan %.1f lane %d pass %d defend %d attack %s" % [c.car.speed * 3.6, dr.target_speed * 3.6, dr.plan_lane, dr.pass_side, dr.defend_side, dr.attack_target.name if dr.attack_target != null else "-"])
	_check_overlay(name)


func _check_overlay(name: String) -> void:
	var pv := drive.planner_view
	if not pv.visible or pv.data.is_empty():
		return
	var samples := int(pv.data[4])
	var parts := []
	for k in range(0, samples, maxi(samples / 8, 1)):
		var a := pv.accel_at_sample(k)
		var col := PlannerView.accel_colour(a)
		var hue := "red" if col.r > col.g + 0.2 else ("green" if col.g > col.r + 0.2 else "yellow")
		var ok := true
		if a < -6.0 and hue != "red":
			ok = false
		if a < 0.0 and hue == "green":
			ok = false
		if a > PlannerView.ACCEL_GREEN and hue != "green":
			ok = false
		checks += 1
		if not ok:
			check_fail += 1
		parts.append("k%d a=%+.1f %s%s" % [k, a, hue, "" if ok else " MISMATCH"])
	print("   OVERLAY %s: %s" % [name, ", ".join(parts)])


func _ahead_accel(lo: int, hi: int) -> float:
	var pv := drive.planner_view
	var samples := int(pv.data[4]) if pv.data.size() > 4 else 0
	var acc := 0.0
	var n := 0
	for k in range(lo, mini(hi, samples)):
		acc += pv.accel_at_sample(k)
		n += 1
	return acc / maxf(n, 1)


func _process(delta: float) -> bool:
	t += delta
	phase_t += delta
	var pv := drive.planner_view
	if pv != null and pv.builds != last_builds:
		last_builds = pv.builds
		build_max = maxi(build_max, pv.build_usec)
		build_total += pv.build_usec
		build_n += 1
	if pending != "":
		pending_t -= delta
		if pending_t <= 0.0:
			_shot(pending)
			pending = ""
		return false
	match phase:
		"settle":
			if t > 4.0:
				drive.race.settings.opponents = 11.0
				drive.race.settings.laps = 5.0
				drive.race.settings.ai_level = 3.0
				drive.race.bot_level = 3
				drive.set_physics_process(false)
				drive.goto("race")
				phase = "race"
				phase_t = 0.0
		"race":
			if phase_t > 16.0 and watch_count < 4:
				drive.watch(3 if watch_count == 0 else 4)
				drive.camera.set_mode(ChaseCamera.CHASE if watch_count % 2 == 0 else ChaseCamera.COCKPIT)
				pending = "spectate_%d_%s" % [watch_count, "chase" if watch_count % 2 == 0 else "cockpit"]
				pending_t = 1.5
				watch_count += 1
				phase_t = 13.0
			elif watch_count >= 4:
				drive.show_planner(true)
				drive.line_view.visible = false
				drive.camera.set_mode(ChaseCamera.OVERHEAD)
				phase = "hunt"
				phase_t = 0.0
		"hunt":
			_hunt()
			if phase_t > 150.0 or (shots.has("overlay_entry") and shots.has("overlay_exit") and shots.has("overlay_overtake") and shots.has("overlay_defend")):
				drive.camera.set_mode(ChaseCamera.CHASE)
				drive.goto("hotlap")
				phase = "hot"
				phase_t = 0.0
		"hot":
			if phase_t > 6.0 and not shots.has("hotlap_chase"):
				pending = "hotlap_chase"
				pending_t = 0.0
			elif phase_t > 9.0 and not shots.has("hotlap_cockpit"):
				drive.camera.set_mode(ChaseCamera.COCKPIT)
				pending = "hotlap_cockpit"
				pending_t = 1.0
			elif shots.has("hotlap_cockpit") and phase_t < 12.0:
				drive.camera.set_mode(ChaseCamera.OVERHEAD)
				Engine.physics_ticks_per_second = 480
				Engine.max_physics_steps_per_frame = 16
				Engine.time_scale = 4.0
			elif phase_t >= 12.0:
				var g: Competitor = drive.race.competitors[0]
				if g.lap_times.size() >= 2 and not shots.has("hotlap_delta"):
					var d := drive.hud._hot_lap_delta(g, drive.race)
					if not is_nan(d) and g.lap_start >= 0.0 and drive.race.race_clock - g.lap_start > 20.0:
						Engine.time_scale = 1.0
						Engine.physics_ticks_per_second = 120
						print("HOTLAP laps %s best %.3f delta %+.3f" % [g.lap_times, g.best_lap, d])
						pending = "hotlap_delta"
						pending_t = 0.5
				elif shots.has("hotlap_delta"):
					_report()
					quit()
					return true
				if phase_t > 220.0:
					print("HOTLAP timeout laps %s" % g.lap_times)
					_report()
					quit()
					return true
	return false


func _hunt() -> void:
	var pv := drive.planner_view
	var race := drive.race
	if not shots.has("overlay_overtake") or not shots.has("overlay_defend"):
		for c: Competitor in race.competitors:
			var dr := c.driver
			if dr == null or c.is_player:
				continue
			if not shots.has("overlay_overtake") and dr.attack_target != null and dr.pass_side != 0 and absf(c.d - dr.attack_target.d) > 1.0:
				_focus(c, "overlay_overtake")
				return
			if not shots.has("overlay_defend") and dr.defend_side != 0:
				_focus(c, "overlay_defend")
				return
	if pv.data.is_empty() or drive.watched == null or phase_t < 1.0:
		return
	var car := drive.watched.car
	var v := car.linear_velocity.length()
	if not shots.has("overlay_entry") and v > 40.0 and _ahead_accel(10, 30) < -7.0:
		_shot("overlay_entry")
		return
	if not shots.has("overlay_exit") and v > 15.0 and v < 40.0 and _ahead_accel(2, 20) > 3.0 and car.input_throttle > 0.5:
		_shot("overlay_exit")
		return
	if fmod(phase_t, 20.0) < 0.02:
		drive.watch(1)


func _focus(c: Competitor, name: String) -> void:
	drive._watch(c)
	drive.camera.set_mode(ChaseCamera.OVERHEAD)
	pending = name
	pending_t = 0.35


func _report() -> void:
	print("OVERLAY_BUILD builds %d avg %.2f ms max %.2f ms" % [build_n, build_total / 1000.0 / maxf(build_n, 1), build_max / 1000.0])
	print("OVERLAY_COLOUR checks %d mismatches %d" % [checks, check_fail])
	print("SHOTS %s" % [shots.keys()])
