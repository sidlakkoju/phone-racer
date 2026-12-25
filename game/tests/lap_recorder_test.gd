extends SceneTree
## A lap is saved only when the car has driven all of it since the start line.

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


# Moves the car along the track without driving it, from one distance to another.
func _travel(from: float, to: float) -> void:
	var line := drive.recorder.line
	var s := from
	while s < to:
		var at := wrapf(s, 0.0, line.length)
		var i := line.index_at(at)
		var p := line.pts[i] + line.tan2[i] * (at - line.s_at[i])
		drive.car.global_position = Vector3(p.x, 0.0, p.y)
		drive.recorder._physics_process(1.0 / 60.0)
		s += 1.0


func _run() -> void:
	await physics_frame
	await physics_frame
	drive.process_mode = Node.PROCESS_MODE_DISABLED
	var rec := drive.recorder
	var length := rec.line.length
	_travel(-30.0, length * 0.5)
	_check(rec._lap_start >= 0.0 and rec._rows.size() > 100, "a lap starts at the line")
	_travel(-30.0, 10.0)
	_check(rec._write_task < 0, "restarting half way round does not save a lap")
	_check(rec._lap_start >= 0.0, "the restarted lap starts at the line")
	var before := _saved()
	_travel(10.0, length + 5.0)
	_check(rec._write_task >= 0, "a whole lap is saved")
	rec._wait_for_save()
	for file in _saved():
		if file not in before:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(LapRecorder.OUT_DIR.path_join(file)))
	print("lap_recorder_test: %d failures" % failures)
	quit(int(failures > 0))


func _saved() -> PackedStringArray:
	return DirAccess.get_files_at(LapRecorder.OUT_DIR)
