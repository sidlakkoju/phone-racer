extends SceneTree
## Deterministic intervals for the desktop overlay, independent of render load.

const Counter := preload("fps_counter.gd")
var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	var s := Counter.Samples.new()
	_check(not s.record(0), "First timestamp starts the sample")
	for i in range(1, 51):
		s.record(i * 10_000)
	_check(s.fps == 100 and s.average == 100 and s.low == 0, "Short sample withholds the 1% low")

	# 50 more frames. One takes 50 ms instead of 10 ms.
	for i in range(51, 100):
		s.record(i * 10_000)
	s.record(1_040_000)
	_check(is_equal_approx(s.fps, 50.0 / 0.54), "Current FPS counts the latest refresh interval")
	_check(is_equal_approx(s.average, 100.0 / 1.04), "Average divides frames by total elapsed time")
	_check(s.low == 20, "A 50 ms frame is the p99 of 100 samples")

	# Another 100 frames include two 20 ms frames. The 99th percentile
	# is now 20 ms, even though the worst frame is still 50 ms.
	for start in [1_040_000, 1_550_000]:
		for i in range(1, 50):
			s.record(start + i * 10_000)
		s.record(start + 510_000)
	_check(s.low == 50, "Low matches the race benchmark percentile at 200 samples")
	for i in range(1, 1001):
		s.record(2_060_000 + i * 10_000)
	_check(s.fps == 100 and s.average == 100 and s.low == 100, "Older samples expire after ten seconds")
	s.record_output(0, 300, 100)
	_check(s.output == 0, "No output estimate without a complete interval")
	s.record_output(500_000, 383, 133)
	_check(s.output == 166 and s.fps == 100, "Output counts actual submissions separately from renders")
	s.record_output(1_100_000, 479, 180)
	_check(s.output == 160, "Output uses the measured interval")
	s.record_output(1_600_000, 530, 180)
	_check(s.output == 0, "Disabling generation clears output")
	s.record_output(2_100_000, 621, 221)
	_check(s.output == 182, "A skipped midpoint does not hide output for the interval")
	print("FPS counter failures ", failures)
	quit(1 if failures else 0)
