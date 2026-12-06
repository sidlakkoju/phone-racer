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
var pass_gpu := {}
var pass_cpu := {}
var pass_order: Array[String] = []
var profiled := 0
var stamps: Array[Stamp] = []
var cpu_proc := PackedFloat32Array()
var cpu_phys := PackedFloat32Array()
var phys_mon := PackedFloat32Array()
var frame_log: FileAccess
var log_hint := -1


class Stamp extends Node:
	var at := 0
	var phys_at := 0
	var first: Stamp
	var sink: Callable

	func _process(_d: float) -> void:
		at = Time.get_ticks_usec()

	func _physics_process(_d: float) -> void:
		phys_at = Time.get_ticks_usec()
		if first != null:
			sink.call((phys_at - first.phys_at) / 1000.0)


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
	drive.open_menu = 0
	get_root().add_child(drive)
	if OS.get_environment("CPUPROBE") == "1":
		for k in 2:
			var st := Stamp.new()
			st.process_priority = -1000000 if k == 0 else 1000000
			st.process_physics_priority = -1000000 if k == 0 else 1000000
			if k == 1:
				st.first = stamps[0]
				st.sink = _phys_sample
			get_root().add_child(st)
			stamps.append(st)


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
				if OS.get_environment("CAR").is_valid_int():
					drive.race.settings.car = OS.get_environment("CAR").to_float()
					drive._refresh_car()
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
				if OS.get_environment("ABLATE") != "":
					_ablate(OS.get_environment("ABLATE").split(",", false))
				if OS.get_environment("PROFILE") == "1" and EngineDebugger.is_active():
					EngineDebugger.profiler_enable("visual", true)
		"measure":
			samples.append(frame_ms)
			var vp := get_root().get_viewport_rid()
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
			proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			phys_mon.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			_collect_passes()
			if OS.get_environment("FRAMELOG") != "":
				if frame_log == null:
					frame_log = FileAccess.open(OS.get_environment("FRAMELOG"), FileAccess.WRITE)
					frame_log.store_line("t,frame_ms,point,draws")
				var cam := get_root().get_camera_3d()
				log_hint = drive.track.nearest(cam.global_position if cam != null else drive.car.global_position, log_hint)
				frame_log.store_line("%.3f,%.3f,%d,%d" % [phase_t, frame_ms, log_hint, int(draws[draws.size() - 1])])
			if stamps.size() == 2:
				cpu_proc.append((stamps[1].at - stamps[0].at) / 1000.0)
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
	print("BREAKDOWN physics monitor avg %.2f ms" % _avg(phys_mon))
	print("BREAKDOWN render cpu %.2f ms  process %.2f ms  physics %.2f ms  draws %.0f  prims %.0f" % [_avg(cpu), _avg(proc), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, _avg(draws), _avg(prims)])
	var pv := drive.planner_view
	if pv.visible:
		print("OVERLAY following %s builds %d avg %.2f ms max %.2f ms" % [pv.competitor.name if pv.competitor != null else "-", pv.builds, pv.build_total_usec / 1000.0 / maxf(pv.builds, 1), pv.build_max_usec / 1000.0])
	_report_passes()
	if stamps.size() == 2:
		print("CPUPROBE node _process %.2f ms/frame  physics step %.2f ms/step  %.2f steps/frame" % [_avg(cpu_proc), _avg(cpu_phys), float(cpu_phys.size()) / maxf(samples.size(), 1)])
	print("RACEFPS cars %d frames %d  avg %.1f fps  1%%-low %.1f fps  worst %.1f fps  under100 %d  under120 %d (%.1f%%)" % [cars, samples.size(), 1000.0 / mean, 1000.0 / p99, 1000.0 / worst, under100, under120, 100.0 * under120 / samples.size()])


func _ablate(keys: PackedStringArray) -> void:
	var flat := Shader.new()
	flat.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(0.3); ROUGHNESS = 0.8; }"
	var flat_mat := StandardMaterial3D.new()
	flat_mat.albedo_color = Color(0.3, 0.3, 0.3)
	var done := {}
	for n in get_root().find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		var in_car := false
		var in_furn := false
		var a := gi.get_parent()
		while a != null:
			if a is Car:
				in_car = true
			if a is TrackFurniture:
				in_furn = true
			a = a.get_parent()
		if in_car and "hidecars" in keys:
			gi.visible = false
			continue
		if in_furn and "hidefurniture" in keys:
			gi.visible = false
			continue
		if in_car and "car" in keys:
			gi.material_override = flat_mat
			continue
		if gi is TyreMarks and "hidetyre" in keys:
			gi.visible = false
			continue
		var mats: Array[Material] = [gi.material_override]
		var mi := gi as MeshInstance3D
		if mi != null and mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(i))
				mats.append(mi.mesh.surface_get_material(i))
		var mmi := gi as MultiMeshInstance3D
		if mmi != null and mmi.multimesh != null and mmi.multimesh.mesh != null:
			for i in mmi.multimesh.mesh.get_surface_count():
				mats.append(mmi.multimesh.mesh.surface_get_material(i))
		for m in mats:
			var sm := m as ShaderMaterial
			if sm == null or sm.shader == null or done.has(sm):
				continue
			var path := sm.shader.resource_path.get_file().get_basename()
			for k in keys:
				var kv := k.split("=")
				if path == kv[0]:
					done[sm] = true
					sm.shader = flat if kv.size() == 1 else load(kv[1])
	print("ABLATE %s: %d shader materials flattened" % [",".join(keys), done.size()])


func _collect_passes() -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return
	var n := rd.get_captured_timestamps_count()
	if n < 2:
		return
	profiled += 1
	for i in n - 1:
		var key := rd.get_captured_timestamp_name(i)
		var g := (rd.get_captured_timestamp_gpu_time(i + 1) - rd.get_captured_timestamp_gpu_time(i)) / 1000.0
		var c := (rd.get_captured_timestamp_cpu_time(i + 1) - rd.get_captured_timestamp_cpu_time(i)) / 1000.0
		if not pass_gpu.has(key):
			pass_gpu[key] = 0.0
			pass_cpu[key] = 0.0
			pass_order.append(key)
		pass_gpu[key] += g
		pass_cpu[key] += c


func _report_passes() -> void:
	if profiled == 0:
		return
	var gt := 0.0
	for key in pass_order:
		gt += pass_gpu[key] / profiled
	print("PASSES %d frames, gpu sum %.2f ms" % [profiled, gt])
	for key in pass_order:
		var g: float = pass_gpu[key] / profiled
		var c: float = pass_cpu[key] / profiled
		if g >= 0.02 or c >= 0.05:
			print("PASS %-44s gpu %6.3f ms  cpu %6.3f ms" % [key, g, c])


func _phys_sample(ms: float) -> void:
	if phase == "measure":
		cpu_phys.append(ms)


func _avg(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(a.size(), 1)
