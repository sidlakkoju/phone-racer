extends SceneTree

var failures := 0


class ErrorCount extends Logger:
	var normalized := 0

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if "must be normalized" in code + rationale:
			normalized += 1


func _initialize() -> void:
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	root.add_child(drive)
	_run.call_deferred(drive)


func _run(drive: DriveScene) -> void:
	await process_frame
	var camera := drive.camera
	_check(camera.mode == ChaseCamera.DYNAMIC_CHASE, "Dynamic Chase starts selected")
	var close_fov := camera.fov
	var close_distance := camera.global_position.distance_to(camera.target.global_position)
	for name in ["Chase", "Far chase", "Hood", "Cockpit", "Bumper", "Dynamic Chase"]:
		camera.cycle_mode()
		_check(camera.mode_name() == name, "cycle to " + name)
		if camera.mode == ChaseCamera.CHASE:
			_check(camera.fov > close_fov, "Chase has a wider lens")
			_check(camera.global_position.distance_to(camera.target.global_position) > close_distance, "Chase sits farther back")
	_check(is_equal_approx(camera.fov, close_fov), "cycling restores the original lens")
	drive.show_planner(true)
	camera.set_mode(ChaseCamera.BUMPER)
	camera.cycle_mode()
	_check(camera.mode == ChaseCamera.OVERHEAD, "planner adds Overhead")
	camera.cycle_mode()
	_check(camera.mode == ChaseCamera.DYNAMIC_CHASE, "Overhead cycles to Dynamic Chase")
	drive.show_planner(false)
	camera.set_mode(ChaseCamera.BUMPER)
	camera.reset_view()
	_check(camera.mode == ChaseCamera.DYNAMIC_CHASE, "reset returns to Dynamic Chase")
	await _settled(camera)
	quit(int(failures > 0))


## Following a car that points along an axis, the last of the lag is a denormal turn.
func _settled(camera: ChaseCamera) -> void:
	var errors := ErrorCount.new()
	OS.add_logger(errors)
	camera.target.freeze = true
	camera.target.linear_velocity = Vector3.ZERO
	camera.target.global_basis = Basis.IDENTITY
	# The pose the camera follows is interpolated between physics steps.
	for i in 4:
		await physics_frame
		await process_frame
	camera._up = Vector3.UP
	camera._dir = Vector3(3e-22, 0.0, -1.0)
	camera._process(1.0 / 60.0)
	_check(errors.normalized == 0, "a settled chase camera logs no errors")
	camera._dir = Vector3(0.1, 0.0, -1.0).normalized()
	for i in 120:
		camera._process(1.0 / 60.0)
	_check(camera._dir.is_equal_approx(Vector3.FORWARD), "the camera still swings in behind the car")
	OS.remove_logger(errors)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
	else:
		print("PASS ", label)
