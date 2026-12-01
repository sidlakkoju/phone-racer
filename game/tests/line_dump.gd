extends SceneTree

var out_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _arr(a) -> Array:
	var out := []
	for x in a:
		out.append(x)
	return out


func _write(name: String, data: Dictionary) -> void:
	var f := FileAccess.open(out_dir.path_join(name), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "", false, true))
	f.close()
	print("wrote %s" % out_dir.path_join(name))


func _dump_line(line: RacingLine) -> Dictionary:
	var d := {}
	d["signature"] = line.signature()
	d["n"] = line.n
	d["length"] = line.length
	d["wmax"] = line.wmax
	d["edge_margin"] = line.edge_margin
	d["curb_reach"] = line.curb_reach
	d["lambda_used"] = line.lambda_used
	d["lap_time"] = line.lap_time
	d["stations"] = line.stations
	d["wmax_at"] = _arr(line.wmax_at)
	d["s_at"] = _arr(line.s_at)
	d["seg"] = _arr(line.seg)
	var px := []
	var pz := []
	var sx := []
	var sz := []
	var tx := []
	var tz := []
	for i in line.n:
		px.append(line.pts[i].x)
		pz.append(line.pts[i].y)
		sx.append(line.side2[i].x)
		sz.append(line.side2[i].y)
		tx.append(line.tan2[i].x)
		tz.append(line.tan2[i].y)
	d["pts_x"] = px
	d["pts_y"] = pz
	d["side_x"] = sx
	d["side_y"] = sz
	d["tan_x"] = tx
	d["tan_y"] = tz
	d["line_d"] = _arr(line.line_d)
	d["line_kappa"] = _arr(line.line_kappa)
	d["line_v"] = _arr(line.line_v)
	d["line_t"] = _arr(line.line_t)
	d["apexes"] = _arr(line.apexes)
	d["zone_of"] = _arr(line.zone_of)
	var lv := []
	var lt := []
	var ld := []
	var lo := []
	var sl := []
	for j in line.lane_v.size():
		lv.append(_arr(line.lane_v[j]))
		lt.append(_arr(line.lane_t[j]))
		ld.append(_arr(line.lane_d[j]))
		lo.append(_arr(line.lane_ok[j]))
		sl.append(_arr(line.station_loss[j]))
	d["lane_v"] = lv
	d["lane_t"] = lt
	d["lane_d"] = ld
	d["lane_ok"] = lo
	d["station_loss"] = sl
	var probes := []
	for k in 40:
		var s := line.length * (float(k) / 40.0) + 0.37 * k - 3.0
		var p := line.point(line.index_at(s), 1.3 - 0.07 * k)
		var p3 := Vector3(p.x + 0.4, 0.5, p.y - 0.25)
		var idx := line.locate(p3, -1)
		probes.append({
			"s": s,
			"index_at": line.index_at(s),
			"sample_v": line.sample(line.line_v, s),
			"sample_d": line.sample(line.line_d, s),
			"time_at": line.time_at(s),
			"s_after": line.s_after(s, 1.7 + 0.3 * k),
			"ds": line.ds(s, line.length * 0.9 - s),
			"px": p3.x,
			"pz": p3.z,
			"locate": idx,
			"s_of": line.s_of(p3, idx),
			"d_of": line.d_of(p3, idx),
		})
	d["probes"] = probes
	return d


func _run() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("../logs/parity").simplify_path()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var track := RaceTrack.new()
	get_root().add_child(track)
	await process_frame
	var tr := {}
	tr["n"] = track.points.size()
	tr["length"] = track.length
	tr["hash"] = RaceTrack.CONTROL_POINTS.hash()
	var px := []
	var py := []
	var pz := []
	var tx := []
	var ty := []
	var tz := []
	for i in track.points.size():
		px.append(track.points[i].x)
		py.append(track.points[i].y)
		pz.append(track.points[i].z)
		tx.append(track.tangents[i].x)
		ty.append(track.tangents[i].y)
		tz.append(track.tangents[i].z)
	tr["px"] = px
	tr["py"] = py
	tr["pz"] = pz
	tr["tx"] = tx
	tr["ty"] = ty
	tr["tz"] = tz
	tr["curvature"] = _arr(track.curvature)
	tr["curbed"] = _arr(track.curbed)
	_write("line_track.json", tr)

	var limits := CarLimits.new(CarTuning.new())
	var lim := {}
	lim["top_speed"] = limits.top_speed
	lim["mu_lat"] = limits.mu_lat
	lim["mu_brake"] = limits.mu_brake
	lim["downforce_k"] = limits.downforce_k
	lim["drag_k"] = limits.drag_k
	lim["rolling"] = limits.rolling
	lim["brake_full"] = limits.brake_full
	var acc := []
	var brk := []
	var lat := []
	var cs := []
	for i in 250:
		var v := i * 0.37
		acc.append(limits.accel(v))
		brk.append(limits.braking(v))
		lat.append(limits.lateral(v))
		cs.append(limits.corner_speed(0.0004 * i - 0.05, 0.9 + 0.001 * i))
	lim["accel"] = acc
	lim["braking"] = brk
	lim["lateral"] = lat
	lim["corner_speed"] = cs
	_write("line_limits.json", lim)

	var line := RacingLine.new(track, limits)
	line.build()
	var base := _dump_line(line)
	var centre := PackedFloat32Array()
	centre.resize(line.n)
	base["centre_lap"] = line.lap_time_for(centre)
	var knots := PackedFloat32Array()
	for k in 28:
		knots.append(sin(k * 0.9) * 2.5)
	base["expand"] = _arr(line.expand(knots, line.n / 28))
	base["knot_cost"] = line._knot_cost(knots, line.n / 28, 0.002)
	var sm := PackedFloat32Array()
	sm.resize(line.n)
	var t0 := Time.get_ticks_msec()
	for h: int in [48, 32, 20, 12, 7, 4, 2]:
		line._smooth(sm, h, 400 if h > 4 else 200)
	base["smoothed"] = _arr(sm)
	base["smooth_ms"] = Time.get_ticks_msec() - t0
	_write("line_base.json", base)

	var tune: TrackTune = load("res://ai/track_tune.tres")
	var tuned_line := RacingLine.new(track, limits)
	tuned_line.build()
	tuned_line.set_margins(tune.edge_margin, tune.curb_reach)
	tuned_line.line_d = tune.line_offsets.duplicate()
	tuned_line.refresh()
	var tuned := _dump_line(tuned_line)
	tuned["load_for_ok"] = TrackTune.load_for(tuned_line, "classic") != null
	_write("line_tuned.json", tuned)

	var sk := {}
	var skills := []
	for lvl: float in [0.5, 1.0, 1.3, 2.0, 2.5, 3.0, 3.75, 4.0, 4.6, 5.0, 5.5]:
		for spread: float in [0.0, -0.03, 0.04]:
			for use_tune in [false, true]:
				var s := AiSkill.make(lvl, spread, tune if use_tune else null)
				skills.append({"lvl": lvl, "spread": spread, "tune": use_tune, "level": s.level, "level_value": s.level_value, "mu": s.mu, "brake": s.brake, "accel": s.accel, "noise": s.noise, "mistakes": s.mistakes, "steer_rate": s.steer_rate, "omega": s.omega, "aggression": s.aggression, "defend": s.defend, "replan": s.replan, "slip_ok": s.slip_ok, "kr": s.kr, "front_alpha": s.front_alpha, "edge_grip": s.edge_grip})
	sk["skills"] = skills
	var names := []
	var refs := []
	var factors := []
	for lvl: float in [0.5, 1.0, 1.004, 1.3, 2.5, 3.0, 3.75, 4.49, 4.5, 5.0, 6.0]:
		names.append(AiSkill.level_name(lvl))
		refs.append([AiSkill.reference_lap(lvl), tune.reference_lap(lvl)])
		factors.append(tune.level_factor(lvl))
	sk["names"] = names
	sk["refs"] = refs
	sk["factors"] = factors
	var sug := []
	for lap: float in [75.0, 68.9, 67.0, 65.9, 64.2, 62.0, 61.7, 60.5, 59.9, 58.0]:
		sug.append([AiSkill.suggest(lap), AiSkill.suggest(lap, tune.reference_laps)])
	sk["suggest"] = sug
	_write("line_skill.json", sk)

	var copy: TrackTune = tune.duplicate()
	copy.mu = 0.1 + 0.2
	copy.kr = 1.0
	copy.brake = 1.0
	copy.omega = 0.0
	copy.edge_grip = 1e-7
	ResourceSaver.save(copy, out_dir.path_join("tune_format.tres"))

	if OS.get_environment("DUMP_SOLVE") != "":
		var t1 := Time.get_ticks_msec()
		var solved := line.solve(0.002)
		_write("line_solve.json", {"line_d": _arr(solved), "ms": Time.get_ticks_msec() - t1, "lap": line.lap_time_for(solved)})
	quit()
