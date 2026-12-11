extends SceneTree
## Solves the racing line of the circuit and of a drawn figure-eight (with a bridge) twice:
## with the GDScript solver (RacingLine.solve) and with the native one the web build uses
## for a new drawn track (NativeLineSolver, paced as on the web). It prints how far apart
## the two lines are and their lap times on the game's own speed model, and fails if
## they differ by more than LAP_TOLERANCE or OFFSET_TOLERANCE.
##
##   PHONE_RACER_PORT=0 godot --headless --path . --script res://tests/native_line_test.gd

## Seconds a lap may differ by on the game's speed model.
const LAP_TOLERANCE := 0.05
## Metres the line may sit apart anywhere on the track.
const OFFSET_TOLERANCE := 0.25

var failures: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not ClassDB.class_exists("NativeLineSolver"):
		print("FAIL  the native library has no NativeLineSolver (run tools/build_native.sh)")
		quit(1)
		return
	await _compare("circuit", PackedVector2Array())
	await _compare("figure-eight", _eight())
	for f in failures:
		print("FAIL  ", f)
	print("RESULT native line test %s" % ("passed" if failures.is_empty() else "failed"))
	quit(0 if failures.is_empty() else 1)


func _compare(name: String, stroke: PackedVector2Array) -> void:
	RaceTrack.sketch_stroke = stroke
	RaceTrack.sketch_length = 2400.0
	var track := RaceTrack.new()
	track.prepare()
	var limits := CarLimits.new(CarTuning.new())
	var gd_line := RacingLine.new(track, limits)
	var t0 := Time.get_ticks_msec()
	var gd := gd_line.solve(RacingLine.DEFAULT_LAMBDA)
	var gd_ms := Time.get_ticks_msec() - t0
	var native_line := RacingLine.new(track, limits)
	var pacer := BuildPacer.new()
	t0 = Time.get_ticks_msec()
	var ok: bool = await native_line._solve_native(pacer)
	var native_ms := Time.get_ticks_msec() - t0
	var native := native_line._solved
	track.free()
	if not ok or native.size() != gd.size():
		failures.append("%s: the native solve gave %d offsets for %d points" % [name, native.size(), gd.size()])
		return
	var worst := 0.0
	var worst_at := 0
	var total := 0.0
	for i in gd.size():
		var e := absf(gd[i] - native[i])
		total += e
		if e > worst:
			worst = e
			worst_at = i
	var gd_lap := gd_line.lap_time_for(gd)
	var native_lap := gd_line.lap_time_for(native)
	print("%s: %d points; GDScript lap %.3f s (solve %d ms), native lap %.3f s (solve %d ms over %d frames, %.0f ms busy)" % [name, gd.size(), gd_lap, gd_ms, native_lap, native_ms, pacer.frames, pacer.busy_usec / 1000.0])
	print("%s: offsets differ by %.3f m at most (point %d), %.3f m on average" % [name, worst, worst_at, total / gd.size()])
	if absf(native_lap - gd_lap) > LAP_TOLERANCE:
		failures.append("%s: native lap %.3f s, GDScript %.3f s" % [name, native_lap, gd_lap])
	if worst > OFFSET_TOLERANCE:
		failures.append("%s: the lines sit %.3f m apart at point %d" % [name, worst, worst_at])


func _eight() -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 240:
		var t := TAU * k / 240.0
		out.append(Vector2(sin(t) * 400.0, sin(t) * cos(t) * 300.0))
	return out
