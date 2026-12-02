extends SceneTree

const SETTLE := 4.0

var drive: DriveScene
var t := 0.0
var phase := "settle"
var samples := PackedFloat32Array()
var last_usec := 0
var phase_t := 0.0
var measure := 40.0
var shots_dir := ""
var gpu := PackedFloat32Array()
var cpu := PackedFloat32Array()
var draws := PackedFloat32Array()
var proc := PackedFloat32Array()
var prims := PackedFloat32Array()


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if OS.get_environment("WINDOWED") == "":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if OS.get_environment("RES") != "":
		var wh := OS.get_environment("RES").split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	measure = float(OS.get_environment("SECONDS")) if OS.get_environment("SECONDS") != "" else 40.0
	shots_dir = OS.get_environment("SHOTS")
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _process(delta: float) -> bool:
	t += delta
	var now := Time.get_ticks_usec()
	var frame_ms := (now - last_usec) / 1000.0 if last_usec > 0 else 0.0
	last_usec = now
	phase_t += delta
	match phase:
		"settle":
			if t > SETTLE:
				drive.race.settings.opponents = 11.0
				drive.race.settings.laps = 5.0
				drive.race.settings.ai_level = 3.0
				drive.race.bot_level = 3
				drive.set_physics_process(false)
				drive.line_view.visible = true
				drive.goto("race")
				if OS.get_environment("OVERLAY") == "1":
					drive.show_planner(true)
				if OS.get_environment("WATCH").is_valid_int():
					drive.watch(OS.get_environment("WATCH").to_int())
				if OS.get_environment("LIGHTING").is_valid_int():
					drive.set_lighting(OS.get_environment("LIGHTING").to_int())
				if OS.get_environment("CAMERA").is_valid_int():
					drive.camera.set_mode(OS.get_environment("CAMERA").to_int())
				phase = "start"
				phase_t = 0.0
		"start":
			if phase_t > 14.0:
				var size := get_root().get_visible_rect().size
				print("render %dx%d window %s screen %s scale %.2f mode %d" % [size.x, size.y, DisplayServer.window_get_size(), DisplayServer.screen_get_size(), get_root().scaling_3d_scale, get_root().scaling_3d_mode])
				phase = "measure"
				phase_t = 0.0
				RenderingServer.viewport_set_measure_render_time(get_root().get_viewport_rid(), true)
		"measure":
			samples.append(frame_ms)
			var vp := get_root().get_viewport_rid()
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
			proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			if frame_ms > 30.0:
				print("SPIKE %.1f ms at t=%.2f gpu %.1f" % [frame_ms, phase_t, gpu[gpu.size() - 1]])
			if shots_dir != "" and absf(phase_t - 10.0) < delta * 0.5:
				get_root().get_texture().get_image().save_png(shots_dir + "/race_mid.png")
			if phase_t > measure:
				_report()
				quit()
	return false


func _report() -> void:
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for v in samples:
		total += v
	var mean := total / samples.size()
	var p99 := sorted[int(sorted.size() * 0.99)]
	var worst := sorted[sorted.size() - 1]
	var under100 := 0
	var under120 := 0
	for v in samples:
		if v > 10.0:
			under100 += 1
		if v > 1000.0 / 120.0:
			under120 += 1
	var gs := gpu.duplicate()
	gs.sort()
	if _avg(gpu) > 0.0:
		print("GPU avg %.2f ms  p99 %.2f ms  max %.2f ms  (%.0f / %.0f fps if GPU-bound)" % [_avg(gpu), gs[int(gs.size() * 0.99)], gs[gs.size() - 1], 1000.0 / maxf(_avg(gpu), 0.01), 1000.0 / maxf(gs[int(gs.size() * 0.99)], 0.01)])
	var cars := drive.race.competitors.size()
	print("BREAKDOWN render cpu %.2f ms  process %.2f ms  physics %.2f ms  draws %.0f  prims %.0f" % [_avg(cpu), _avg(proc), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, _avg(draws), _avg(prims)])
	var pv := drive.planner_view
	if pv.visible:
		print("OVERLAY following %s builds %d avg %.2f ms max %.2f ms" % [pv.competitor.name if pv.competitor != null else "-", pv.builds, pv.build_total_usec / 1000.0 / maxf(pv.builds, 1), pv.build_max_usec / 1000.0])
	print("RACEFPS cars %d frames %d  avg %.1f fps  1%%-low %.1f fps  worst %.1f fps  under100 %d  under120 %d (%.1f%%)" % [cars, samples.size(), 1000.0 / mean, 1000.0 / p99, 1000.0 / worst, under100, under120, 100.0 * under120 / samples.size()])


func _avg(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(a.size(), 1)
