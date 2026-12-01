extends SceneTree

const SETTLE := 3.0
const BASELINE := 25.0
const TUNE_WAIT := 4.0
const TUNING := 45.0

var drive: DriveScene
var t := 0.0
var phase := "settle"
var samples := {"baseline": PackedFloat32Array(), "tuning": PackedFloat32Array()}
var last_usec := 0
var phase_t := 0.0
var finished_at := -1.0


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _physics_process(_delta: float) -> bool:
	if drive == null or drive.line_view == null or drive.line_view._pos.is_empty():
		return false
	drive.set_physics_process(false)
	var lv := drive.line_view
	var car := drive.car
	var n: int = lv._pos.size()
	var idx: int = maxi(lv._idx, 0)
	var target: Vector3 = lv._pos[(idx + 14) % n]
	var to := target - car.global_position
	var fwd := -car.global_transform.basis.z
	var err := atan2(fwd.cross(to).y, fwd.dot(to))
	car.input_steer = clampf(-err * 2.0, -1.0, 1.0)
	var shown: Color = lv.blended(0)
	var braking := shown.r > 0.9 and shown.g < 0.62
	car.input_throttle = 0.0 if braking else 1.0
	car.input_brake = 0.8 if braking else 0.0
	return false


func _process(delta: float) -> bool:
	t += delta
	var now := Time.get_ticks_usec()
	var frame_ms := (now - last_usec) / 1000.0 if last_usec > 0 else 0.0
	last_usec = now
	phase_t += delta
	if frame_ms > 8.0 and phase != "settle":
		print("SPIKE %.1f ms at %s t=%.2f tuner %s %s" % [frame_ms, phase, phase_t, "running" if drive.ai_tuner.running() else "idle", drive.ai_tuner.status_text()])
	match phase:
		"settle":
			if t > SETTLE:
				var size := get_root().get_visible_rect().size
				print("render %dx%d window %s screen %s vsync %d" % [size.x, size.y, DisplayServer.window_get_size(), DisplayServer.screen_get_size(), DisplayServer.window_get_vsync_mode()])
				phase = "baseline"
				phase_t = 0.0
		"baseline":
			samples["baseline"].append(frame_ms)
			if phase_t > BASELINE:
				drive.ai_tuner.budget = 0.5
				drive.car.tuning.peak_torque = 600.0
				drive.car.apply_tuning()
				phase = "wait"
				phase_t = 0.0
		"wait":
			if drive.ai_tuner.running():
				print("tuner started: %s" % drive.ai_tuner.status_text())
				phase = "tuning"
				phase_t = 0.0
			elif phase_t > TUNE_WAIT + 3.0:
				print("tuner did not start")
				quit(1)
		"tuning":
			samples["tuning"].append(frame_ms)
			if drive.ai_tuner.running():
				finished_at = -1.0
			elif finished_at < 0.0:
				finished_at = phase_t
				print("tuner finished after %.0fs: %s" % [phase_t, drive.ai_tuner.status_text()])
			if (finished_at >= 0.0 and phase_t > finished_at + 5.0) or phase_t > 400.0:
				_report()
				quit()
	return false


func _report() -> void:
	for key in ["baseline", "tuning"]:
		var s: PackedFloat32Array = samples[key]
		var sorted := s.duplicate()
		sorted.sort()
		var total := 0.0
		for v in s:
			total += v
		var mean := total / s.size()
		var p99 := sorted[int(sorted.size() * 0.99)]
		var worst := sorted[sorted.size() - 1]
		var under100 := 0
		for v in s:
			if v > 10.0:
				under100 += 1
		print("FPS %-9s frames %5d  avg %6.1f fps  1%%-low %6.1f fps  worst %6.1f fps  frames under 100 fps %d (%.2f%%)" % [key, s.size(), 1000.0 / mean, 1000.0 / p99, 1000.0 / worst, under100, 100.0 * under100 / s.size()])
