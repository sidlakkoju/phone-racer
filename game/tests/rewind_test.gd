extends SceneTree

var drive: DriveScene
var ticks := 0
var phase := "start"
var recorded := {}
var hold_ticks := 0
var replay_end := 0
var errors := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _poses() -> Array:
	var out := []
	out.append(drive.car.global_transform.origin)
	for c in drive.race.ai_cars():
		out.append(c.global_transform.origin)
	out.append(drive.race.race_clock)
	return out


func _diff(a: Array, b: Array) -> float:
	var worst := 0.0
	for i in mini(a.size(), b.size()) - 1:
		worst = maxf(worst, (a[i] as Vector3).distance_to(b[i]))
	return worst


func _check_scrub() -> void:
	var time := drive.time
	var a := time.displayed_frame()
	var b := a + TimeControl.STRIDE
	var newest := time.frame - time.frame % TimeControl.STRIDE
	var t := (time.playhead - a) / TimeControl.STRIDE
	var poses := _poses()
	if t <= 0.0 or t >= 1.0 or time._history.back()["frame"] != b:
		print("FAIL expected one interpolation sample ahead of the playhead")
		errors += 1
	for i in poses.size() - 1:
		var expected := (recorded[a][i] as Vector3).lerp(recorded[b][i], t)
		if expected.distance_to(poses[i]) > 0.001:
			print("FAIL car %d lost its interpolated position" % i)
			errors += 1
	for car in time._cars():
		if car._core.flight_telemetry(b, -1).is_empty() or not car._core.flight_telemetry(b + TimeControl.STRIDE, -1).is_empty():
			print("FAIL native car history did not follow the playhead")
			errors += 1
	if drive.car._core.flight_telemetry(-1, newest).heights.size() != 1:
		print("FAIL lost the live HUD sample in case a restart cancels rewind")
		errors += 1
	if drive.race.native.load_state(newest):
		print("FAIL native race history still contains the abandoned future")
		errors += 1


func _physics_process(_delta: float) -> bool:
	ticks += 1
	var time := drive.time
	match phase:
		"start":
			if ticks == 5:
				drive.goto("race")
				phase = "run"
		"run":
			var f := time.frame + 1
			if f >= 1200:
				recorded[f] = _poses()
			if f >= 1800:
				phase = "rewind"
				time.hold_rewind = true
				hold_ticks = 0
		"rewind":
			hold_ticks += 1
			if not paused:
				print("FAIL tree not paused while rewinding")
				errors += 1
			if hold_ticks == 30:
				_check_scrub()
			if hold_ticks == 240:
				time.hold_rewind = false
				phase = "release"
		"release":
			var f := time.frame + 1
			if not time.frozen:
				print("FAIL not frozen after rewind")
				errors += 1
			var want: Array = recorded.get(f, [])
			var d := _diff(_poses(), want) if not want.is_empty() else -1.0
			print("REWOUND to frame %d (%.2f s back), history %.1f s, pose error %.6f m, clock %.3f vs %.3f" % [f, (1800 - f) / 120.0, time.history_seconds(), d, drive.race.race_clock, want[-1] if not want.is_empty() else -1.0])
			if d < 0.0 or d > 0.001:
				errors += 1
			time.resume()
			replay_end = 1800
			phase = "replay"
		"replay":
			var f := time.frame + 1
			if f == replay_end:
				var d := _diff(_poses(), recorded[f])
				print("REPLAY to frame %d: max divergence from original %.4f m" % [f, d])
				if d > 0.001:
					errors += 1
				time.pause()
				phase = "paused"
				hold_ticks = 0
		"paused":
			hold_ticks += 1
			if hold_ticks == 60:
				var moved := _diff(_poses(), recorded[replay_end])
				print("PAUSED 0.5 s: frame %d, cars moved %.4f m" % [time.frame, moved])
				if moved > 0.001:
					errors += 1
				time.resume()
				print("RESULT %s" % ("ok" if errors == 0 else "%d errors" % errors))
				quit(1 if errors > 0 else 0)
	return false
