extends SceneTree
## Compare the incremental search with the full GDScript calculation, including
## rejected trials, edits near the start line, and both sides of the loop.

var failures := 0


func _initialize() -> void:
	var track := RaceTrack.new()
	track.control_points = PackedVector2Array(RaceTrack.CONTROL_POINTS)
	track._sample()
	for i in CarCatalog.count():
		var car := CarCatalog.get_car(i)
		var line := RacingLine.new(track, CarLimits.new(car.factory_tuning))
		line.set_margins(1.3, 0.25)
		for radius in [15.0, 40.0]:
			var v := line.limits.corner_speed(1.0 / radius, 1.0)
			_check(is_equal_approx(v * v / radius, line.limits.lateral(v)), "%s takes a %d m corner at its grip limit" % [car.id, radius])
		var search := NativeLineSearch.new()
		search.setup(line.pts, line.side2, line.wmax_at, line.seg, line.limits)
		var d := PackedFloat32Array()
		d.resize(line.n)
		for h in [48, 7, 2]:
			var smoothed := search.smooth(d, h, 8)
			line._smooth(d, h, 8)
			_check(smoothed == d, "%s smoothing stride %d" % [car.id, h])
		for c in [0, 6, 7, 19, 25, line.n / 2, line.n - 14, line.n - 1]:
			for offset in [1.0, -1.0, 0.0]:
				var trial := d.duplicate()
				for k in range(-8, 9):
					var j := posmod(c + k, line.n)
					trial[j] += offset * (1.0 + cos(PI * k / 8.0)) * 0.5
				var expected := line.lap_time_for(trial)
				_check(search.lap_time(trial) == expected, "%s trial at %d offset %d" % [car.id, c, offset])
				_check(search.lap_time(trial) == expected, "unchanged trial")
		# Follow a moving window through a lap, accepting some trials and
		# reverting the rest. This exercises both directions of propagation.
		for c in range(0, line.n, 17):
			var trial := d.duplicate()
			trial[c] += 0.35 * sin(c)
			_check(search.lap_time(trial) == line.lap_time_for(trial), "%s moving edit at %d" % [car.id, c])
			if c % 3 != 0:
				d = trial
	track.free()
	print("line_search_test: %d failures" % failures)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL ", what)
		failures += 1
