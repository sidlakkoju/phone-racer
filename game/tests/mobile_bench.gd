extends Node

const METRICS := ["frame", "script", "physics", "render_cpu", "setup", "draws", "prims"]

var drive: DriveScene
var steps: Array = []
var step_i := -1
var step_t := 0.0
var step_name := ""
var m := {}
var last_usec := 0
var first_frame := false
var menu_seen := false
var done := false
var metal_rays := OS.get_environment("BENCH_METAL_RAYS")
var _ray_frames := 0
var guard_on := OS.get_environment("BENCH_GUARD") == "1"
var seconds := 20.0
var warmup := 10.0
var spike_ms := 25.0
var _file: FileAccess
var _first: Stamp
var _last: Stamp
var _phys_first: Stamp
var _phys_usec := 0
var _sub := 0
var _sub_t := 0.0
var _sub_max := 0.0
var _sub_n := 0


class Stamp extends Node:
	var at := 0
	var phys_at := 0
	var phys_sink: Callable
	var proc_sink: Callable

	func _process(_d: float) -> void:
		at = Time.get_ticks_usec()
		if proc_sink.is_valid():
			proc_sink.call(at)

	func _physics_process(_d: float) -> void:
		phys_at = Time.get_ticks_usec()
		if phys_sink.is_valid():
			phys_sink.call(phys_at)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_log("BOOT bench node ready at %d ms" % Time.get_ticks_msec())
	if OS.get_environment("BENCH_SECONDS") != "":
		seconds = OS.get_environment("BENCH_SECONDS").to_float()
	if OS.get_environment("BENCH_WARMUP") != "":
		warmup = OS.get_environment("BENCH_WARMUP").to_float()
	var plan := OS.get_environment("BENCH")
	if plan == "":
		plan = "menu_idle,cars,lights,race,race_lights"
	for s in plan.split(",", false):
		steps.append(s)
	drive = DriveScene.current
	if OS.get_environment("BENCH_WIPE") == "1":
		_wipe()
	_first = Stamp.new()
	_first.process_mode = Node.PROCESS_MODE_ALWAYS
	_first.process_priority = -1000000
	_first.process_physics_priority = -1000000
	_last = Stamp.new()
	_last.process_mode = Node.PROCESS_MODE_ALWAYS
	_last.process_priority = 1000000
	_last.process_physics_priority = 1000000
	_last.phys_sink = _on_physics_end
	_last.proc_sink = _on_process_end
	get_tree().root.add_child.call_deferred(_first)
	get_tree().root.add_child.call_deferred(_last)
	RenderingServer.viewport_set_measure_render_time(get_tree().root.get_viewport_rid(), true)
	_reset()
	_log("DEVICE %s %s class %s tier %s bptc %s astc %s cores %d mem %d MB env %s" % [OS.get_model_name(), OS.get_name(), Graphics.device_class(), Graphics.tier, RenderingServer.has_os_feature("bptc"), RenderingServer.has_os_feature("astc"), OS.get_processor_count(), int(OS.get_memory_info().get("physical", 0)) / 1048576, _env_summary()])


func _env_summary() -> String:
	var out := []
	for k in ["GFX_TIER", "GFX_SET", "GFX_ON", "GFX_OFF", "GFX_SCALE", "GFX_AA", "BENCH_OPP", "BENCH_CAMERA", "BENCH_LIGHTING", "BENCH_METAL_RAYS", "BENCH_FPS", "BENCH_DISPLAY", "BENCH_OUTPUT"]:
		if OS.get_environment(k) != "":
			out.append("%s=%s" % [k, OS.get_environment(k)])
	return " ".join(out)


var _script_usec := 0
var _display_set := false
var _thermal := PackedInt32Array()


func _on_process_end(at: int) -> void:
	_script_usec = at - _first.at


func _on_physics_end(at: int) -> void:
	_phys_usec += at - _first.phys_at


func _log(s: String) -> void:
	print("BENCH ", s)
	if _file == null:
		_file = FileAccess.open("user://%s.log" % OS.get_environment("BENCH_LOG"), FileAccess.WRITE)
	if _file != null:
		_file.store_line("BENCH %s" % s)
		_file.flush()


func _current() -> DriveScene:
	if is_instance_valid(drive) and drive.is_inside_tree():
		return drive
	drive = DriveScene.current
	return drive if is_instance_valid(drive) and drive.is_inside_tree() else null


func _process(delta: float) -> void:
	if done:
		return
	var now := Time.get_ticks_usec()
	var frame_ms := (now - last_usec) / 1000.0 if last_usec > 0 else 0.0
	last_usec = now
	if not first_frame:
		first_frame = true
		_log("BOOT first frame at %d ms" % Time.get_ticks_msec())
	var d := _current()
	if step_name != "":
		var vp := get_tree().root.get_viewport_rid()
		m.frame.append(frame_ms)
		if d != null and d.track.surfaces != null and d.track.surfaces._metal_rays:
			_ray_frames += 1
		m.script.append(_script_usec / 1000.0)
		m.physics.append(_phys_usec / 1000.0)
		m.render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		m.setup.append(RenderingServer.get_frame_setup_time_cpu())
		m.draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		m.prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		if frame_ms > spike_ms:
			_log("SPIKE %s %.1f ms at %.2f s" % [step_name, frame_ms, step_t])
	_phys_usec = 0
	if d == null:
		return
	if not menu_seen and d.menu != null and d.menu.active:
		menu_seen = true
		_log("BOOT menu active at %d ms" % Time.get_ticks_msec())

	var g := d.get_node_or_null("FrameGuard")
	if g != null and not guard_on and g.is_processing():
		g.set_process(false)
		Graphics.view.scaling_3d_scale = Graphics.settings.scale
	if not guard_on:
		Engine.max_fps = OS.get_environment("BENCH_FPS").to_int() if OS.get_environment("BENCH_FPS") != "" else 0
		if (OS.get_environment("BENCH_DISPLAY").is_valid_int() or OS.get_environment("BENCH_OUTPUT") != "") and not _display_set:
			_display_set = true
			if OS.get_environment("BENCH_OUTPUT") != "":
				var root := get_tree().root
				root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
				root.content_scale_factor = float(root.content_scale_size.y) / (float(DisplayServer.window_get_size().y) * OS.get_environment("BENCH_OUTPUT").to_float())
				_log("OUTPUT %s viewport %s" % [OS.get_environment("BENCH_OUTPUT"), root.size])
			if OS.get_environment("BENCH_DISPLAY").is_valid_int():
				_log("DISPLAY rate %s set %s" % [OS.get_environment("BENCH_DISPLAY"), NativeDevice.set_display_rate(OS.get_environment("BENCH_DISPLAY").to_int())])
	_pipelines(delta)
	step_t += delta
	_run(d)


func _thermal_now() -> int:
	return NativeDevice.thermal_state() if ClassDB.class_exists("NativeDevice") else -1


func _reset() -> void:
	_ray_frames = 0
	_thermal = PackedInt32Array([_thermal_now()])
	for k in METRICS:
		m[k] = PackedFloat32Array()


func _begin(name: String) -> void:
	_report()
	step_name = name
	step_t = 0.0
	_reset()


func _next() -> void:
	step_i += 1
	if step_i >= steps.size():
		_report()
		step_name = ""
		_log("DONE at %d ms" % Time.get_ticks_msec())
		done = true
		get_tree().quit()
		return
	_begin(steps[step_i])
	_log("STEP %s" % step_name)


func _run(d: DriveScene) -> void:
	if step_i < 0:
		if menu_seen and step_t > 3.0:
			if metal_rays in ["0", "1"]:
				_log("METAL available %s requested %s" % [d.metal_rays_available(), metal_rays])
				d.set_metal_rays(metal_rays == "1")
			if OS.get_environment("BENCH_LIGHTING").is_valid_int():
				d.set_lighting(OS.get_environment("BENCH_LIGHTING").to_int())
			if OS.get_environment("BENCH_CAR").is_valid_int():
				d.menu.set_value("car", OS.get_environment("BENCH_CAR").to_int())
			_next()
		return
	match step_name:
		"menu_idle":
			if step_t > seconds * 0.5:
				_next()
		"cars":
			_cycle(d, "car", CarCatalog.count() * 2, 3.0)
		"lights":
			_cycle(d, "lighting", Lighting.count() * 2, 4.0)
		"tracks":
			_tracks(d)
		"race", "race_lights":
			_race(d)
		_:
			_next()


func _cycle(d: DriveScene, key: String, count: int, hold: float) -> void:
	_sub_t += get_process_delta_time()
	if m.frame.size() > 0:
		_sub_max = maxf(_sub_max, m.frame[m.frame.size() - 1])
	if _sub_t < hold:
		return
	if _sub > 0:
		_log("SWITCH %s -> %d worst frame %.1f ms over %.1f s" % [key, _sub_n, _sub_max, hold])
	if _sub >= count:
		_sub = 0
		_sub_t = 0.0
		_sub_max = 0.0
		_next()
		return
	var n := CarCatalog.count() if key == "car" else Lighting.count()
	_sub_n = (_sub + 1) % n
	var t0 := Time.get_ticks_usec()
	d.menu.set_value(key, _sub_n)
	_log("SET %s %d call %.1f ms" % [key, _sub_n, (Time.get_ticks_usec() - t0) / 1000.0])
	_sub += 1
	_sub_t = 0.0
	_sub_max = 0.0


func _tracks(d: DriveScene) -> void:
	var want := "playground" if _sub <= 1 else "circuit"
	if _sub == 0 or (_sub == 2 and _sub_t == 0.0):
		_sub = maxi(_sub, 1)
		_sub_t = Time.get_ticks_msec()
		d.menu.set_value("track", want)
		_log("SET track %s" % want)
		return
	if d.track_building() or d.menu.rebuilding() or d.built_track_id() != want:
		return
	_log("TRACK %s ready after %d ms" % [want, Time.get_ticks_msec() - int(_sub_t)])
	if _sub == 1:
		_sub = 2
		_sub_t = 0.0
		return
	_sub = 0
	_sub_t = 0.0
	_next()


func _race(d: DriveScene) -> void:
	if _sub == 0:
		_sub = 1
		d.race.settings.opponents = float(OS.get_environment("BENCH_OPP").to_int()) if OS.get_environment("BENCH_OPP") != "" else 11.0
		d.race.settings.laps = 5.0
		d.race.settings.mode = "race"
		d.set_physics_process(false)
		d.goto("race")
		if OS.get_environment("BENCH_CAMERA").is_valid_int():
			d.camera.set_mode(OS.get_environment("BENCH_CAMERA").to_int())
		_log("RACE started, %d cars" % d.race.competitors.size())
		if OS.get_environment("BENCH_FIX") != "":
			_fix(d, OS.get_environment("BENCH_FIX").split(",", false))
		return
	if _sub == 1:
		if step_t > warmup:
			if OS.get_environment("BENCH_WATCH") != "0":
				d.watch(1)
			_sub = 2
			_begin(step_name)
			_log("STEP %s measuring" % step_name)
		return
	if OS.get_environment("BENCH_SHOTS") != "":
		_shots(d)
	if step_name == "race_lights":
		var per := seconds / 3.0
		var want := int(step_t / per)
		if want < 3 and want != _sub_n:
			_sub_n = want
			var t0 := Time.get_ticks_usec()
			d.set_lighting(want)
			_log("SET lighting %d in race, call %.1f ms" % [want, (Time.get_ticks_usec() - t0) / 1000.0])
	if step_t > seconds:
		_sub = 0
		_sub_n = 0
		_next()


var _shot_i := 0
var _pipe_t := 0.0
var _pipe_last := [0, 0, 0, 0, 0]


func _wipe() -> void:
	var home := OS.get_user_data_dir().get_base_dir()
	var dirs := [OS.get_user_data_dir() + "/shader_cache", OS.get_user_data_dir() + "/vulkan"]
	for sub in DirAccess.get_directories_at(home + "/Library/Caches"):
		for inner in ["com.apple.metal", "com.apple.metalfe", "com.apple.gpuarchiver"]:
			dirs.append(home + "/Library/Caches/" + sub + "/" + inner)
	for d in dirs:
		_log("WIPE %s %s" % [d, _rm(d)])


func _rm(path: String) -> int:
	if not DirAccess.dir_exists_absolute(path):
		return 0
	var n := 0
	for f in DirAccess.get_files_at(path):
		if DirAccess.remove_absolute(path + "/" + f) == OK:
			n += 1
	for d in DirAccess.get_directories_at(path):
		n += _rm(path + "/" + d)
	DirAccess.remove_absolute(path)
	return n


func _pipelines(delta: float) -> void:
	_pipe_t += delta
	if _pipe_t < 1.0:
		return
	_pipe_t = 0.0
	var now := []
	for k in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		now.append(RenderingServer.get_rendering_info(k))
	var changed := false
	for i in 5:
		if now[i] != _pipe_last[i]:
			changed = true
	if changed:
		_log("PIPES t=%.1f %s canvas %d mesh %d surface %d draw %d spec %d" % [Time.get_ticks_msec() / 1000.0, step_name, now[0] - _pipe_last[0], now[1] - _pipe_last[1], now[2] - _pipe_last[2], now[3] - _pipe_last[3], now[4] - _pipe_last[4]])
	_pipe_last = now


func _fix(d: DriveScene, keys: PackedStringArray) -> void:
	var done := {}
	for c in d.find_children("*", "Car", true, false):
		for n in c.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			for i in mi.mesh.get_surface_count():
				var m := mi.get_active_material(i) as BaseMaterial3D
				if m == null or done.has(m):
					continue
				done[m] = true
				if "ccount" in keys and m.clearcoat_enabled:
					_log("CLEARCOAT %s on %s" % [m.resource_name, mi.name])
				if "nocc" in keys:
					m.clearcoat_enabled = false
				if "vcsrgb" in keys:
					m.vertex_color_is_srgb = not m.vertex_color_is_srgb
				if "touch" in keys:
					m.metallic = m.metallic
				for k in keys:
					if k.begins_with("paint=") and m.resource_name.to_lower().begins_with("paint"):
						var v := k.trim_prefix("paint=").split("/")
						m.clearcoat_enabled = false
						m.roughness = v[0].to_float()
						if v.size() > 1:
							m.metallic_specular = v[1].to_float()
				if "ccrough" in keys:
					m.clearcoat_roughness = 0.3
				if "nonormal" in keys:
					m.normal_enabled = false
				if "rough" in keys:
					m.roughness = maxf(m.roughness, 0.45)
				if "nometal" in keys:
					m.metallic = 0.0
				if "nospec" in keys:
					m.metallic_specular = 0.0
				if "noaniso" in keys:
					m.anisotropy_enabled = false
				if "nofilter" in keys:
					m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_log("FIX %s on %d materials" % [",".join(keys), done.size()])


func _shots(d: DriveScene) -> void:
	var times := OS.get_environment("BENCH_SHOTS").split(",", false)
	if _shot_i >= times.size():
		return
	var spec := times[_shot_i]
	var paused := spec.ends_with("p")
	var at := spec.trim_suffix("p").to_float()
	if paused and not get_tree().paused and step_t > at - 2.0:
		get_tree().paused = true
	if step_t < at:
		return
	var img := get_viewport().get_texture().get_image()
	var path := "user://%s_%s.png" % [OS.get_environment("BENCH_LOG"), spec]
	img.save_png(path)
	_log("SHOT %s %s %dx%d" % [spec, path, img.get_width(), img.get_height()])
	_shot_i += 1
	if paused and _shot_i < times.size() and not times[_shot_i].ends_with("p"):
		get_tree().paused = false


func _report() -> void:
	if step_name == "" or m.frame.size() < 2:
		return
	var frames: PackedFloat32Array = m.frame
	if metal_rays in ["0", "1"] or _ray_frames > 0:
		_log("METAL %s road bound %d/%d frames" % [step_name, _ray_frames, frames.size()])
	var sorted := frames.duplicate()
	sorted.sort()
	var mean := _avg(frames)
	var p50 := sorted[int(sorted.size() * 0.5)]
	var p99 := sorted[int(sorted.size() * 0.99)]
	var worst := sorted[sorted.size() - 1]
	var over := [0, 0, 0]
	for v in frames:
		if v > 1000.0 / 110.0:
			over[0] += 1
		if v > 1000.0 / 55.0:
			over[1] += 1
		if v > 50.0:
			over[2] += 1
	var vp := Graphics.view if Graphics.view != null else get_tree().root
	_log("RESULT %s frames %d avg %.1f fps p50 %.2f ms 1%%-low %.1f fps worst %.1f ms | >9ms %d >18ms %d >50ms %d | cpu script %.2f physics %.2f render %.2f (setup %.2f) ms | draws %.0f prims %.0fk | scale %.2f tier %s | vram %d MB tex %d MB | cap %d | thermal %s->%d" % [step_name, frames.size(), 1000.0 / mean, p50, 1000.0 / p99, worst, over[0], over[1], over[2], _avg(m.script), _avg(m.physics), _avg(m.render_cpu), _avg(m.setup), _avg(m.draws), _avg(m.prims) / 1000.0, vp.scaling_3d_scale, Graphics.tier, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576, int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)) / 1048576, Engine.max_fps, _thermal[0], _thermal_now()])


func _avg(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(a.size(), 1)
