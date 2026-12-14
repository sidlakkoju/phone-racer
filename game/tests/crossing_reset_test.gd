extends SceneTree

## Exercise the same reset as R and the phone on both roads of a crossing.
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/crossing_reset_test.gd

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	if OS.get_environment("SKETCH_TRACK") == "":
		RaceTrack.sketch_stroke = preload("res://tests/user_tracks_test.gd").figure_eight()
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _run() -> void:
	var track := drive.track
	_check(not track.crossings.is_empty(), "expected a crossing")
	for k in range(0, track.crossings.size(), 5):
		for level in [0, 1]:
			var i := int(track.crossings[k + level])
			var side := track.tangents[i].cross(Vector3.UP).normalized()
			var basis := Basis.looking_at(track.tangents[i])
			for offset: float in [-10.0, -4.5, 0.0, 4.5, 10.0]:
				var p := track.points[i] + side * offset + Vector3.UP * (0.7 + track.bank[i] * offset)
				drive.car.reset_to(Transform3D(basis, p))
				drive._track_index = i
				drive._reset_car()
				var expected := p if absf(offset) <= RaceTrack.HALF_WIDTH else track.points[i] + Vector3.UP * 0.7
				_check(drive.car.global_position.distance_to(expected) < 0.15, "free reset at %d, offset %.1f" % [i, offset])

			# A stale progress hint on the other level must not override the car's height.
			var other := int(track.crossings[k + 1 - level])
			var centre := track.points[i] + Vector3.UP * 0.7
			var reset := track.reset_transform(centre, basis, other)
			_check(reset.origin.distance_to(centre) < 0.15, "stale progress at %d" % i)

			# Let the last shoulder recovery settle against the actual collision mesh.
			for frame in 85:
				await physics_frame
			_check(drive.car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded), "all wheels grounded at %d" % i)
			_check(track.nearest(drive.car.global_position, -1) == i, "car settles on road %d" % i)

			# Start fresh so a teleport between stacked roads cannot carry the
			# previous competitor's progress hint into the next case.
			drive.race.settings.opponents = 0
			drive.goto("race")
			drive.car.reset_to(Transform3D(basis, track.points[i] + Vector3.UP * 0.7))
			drive.race._physics_process(1.0 / 120.0)
			drive._reset_car()
			var pos := drive.car.global_position
			var j := track.nearest(pos, -1)
			var lat := track.lateral_offset(pos, j)
			var height := track.points[j].y + track.bank[j] * lat + 0.7
			_check(drive.race.player.resets == 1 and absi(j - i) <= 1, "race rescue stays on road %d" % i)
			_check(absf(pos.y - height) < 0.15 and absf(lat) <= RaceTrack.HALF_WIDTH, "race rescue on asphalt at %d" % i)
			drive.race.end_race()
	print("crossing_reset_test: %d failures" % failures)
	quit(1 if failures else 0)
