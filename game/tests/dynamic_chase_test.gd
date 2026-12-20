extends SceneTree

var failures := 0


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
	quit(int(failures > 0))


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
	else:
		print("PASS ", label)
