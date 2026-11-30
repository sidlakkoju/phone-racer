extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var track := RaceTrack.new()
	get_root().add_child(track)
	await process_frame
	var tightest := 0.0
	var tight_at := 0
	for i in track.curvature.size():
		if absf(track.curvature[i]) > tightest:
			tightest = absf(track.curvature[i])
			tight_at = i
	var radius := 1.0 / maxf(tightest, 1e-4)
	print("tightest centre-line radius %.1f m at sample %d%s" % [radius, tight_at, "  WARNING: tighter than 1.5x the half-width, the road folds over itself" if radius < RaceTrack.HALF_WIDTH * 1.5 else ""])
	var limits := CarLimits.new(CarTuning.new())
	var line := RacingLine.new(track, limits)
	print("track length %.1f m, %d samples, top speed %.1f km/h" % [line.length, line.n, limits.top_speed * 3.6])
	var centre := PackedFloat32Array()
	centre.resize(line.n)
	print("centre line lap %.3f s" % line.lap_time_for(centre))
	var best := INF
	var best_d := PackedFloat32Array()
	var best_lam := 0.0
	var lams := [0.0]
	for lam: float in lams:
		var t0 := Time.get_ticks_msec()
		var d := line.solve(lam)
		var lap := line.lap_time_for(d)
		print("lambda %.3f  lap %.3f s  solve %d ms" % [lam, lap, Time.get_ticks_msec() - t0])
		if lap < best:
			best = lap
			best_d = d
			best_lam = lam
	line.line_d = best_d
	line.lambda_used = best_lam
	line.refresh()
	var v_min := INF
	var v_max := 0.0
	for v in line.line_v:
		v_min = minf(v_min, v)
		v_max = maxf(v_max, v)
	print("best lambda %.3f  lap %.3f s  min %.0f km/h  max %.0f km/h" % [best_lam, line.lap_time, v_min * 3.6, v_max * 3.6])
	var mx := 0.0
	for x in line.line_d:
		mx = maxf(mx, absf(x))
	print("max |d| %.2f  apexes %d" % [mx, line.apexes.size()])
	print("save: %s" % ("ok" if line.save_cache() == OK else "failed"))
	quit()
