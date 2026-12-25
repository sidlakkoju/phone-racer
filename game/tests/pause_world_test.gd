extends SceneTree

var drive: DriveScene
var failed := false


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	failed = failed or not ok


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _run() -> void:
	await _wait(5)
	drive.goto("track")
	var garage := drive.track.furniture.garages
	var approach := garage.bay(4, -12.0)
	approach.origin.y = drive.track.surface_height(approach.origin.x, approach.origin.z) + 0.7
	drive.car.reset_to(approach)
	var camera := drive.camera
	camera.set_mode(ChaseCamera.DYNAMIC_CHASE)
	drive.line_view.show()
	var parts := drive.car.model().actuators
	parts.set_control("wing", "high")
	await _wait(12)
	var door := garage.open[4]
	var wing := parts.state("wing")
	var angle := parts._fan_angle
	var world := drive.rig.world_time
	var marks := drive.track.surfaces.marks
	var age := marks._clock
	_check(door > 0.0 and door < 1.0 and wing > 0.0 and wing < 1.0, "Shutter and wing are mid-travel")
	drive.time.pause()
	await _wait(3)
	drive.touch.look_around()
	await _wait(3)
	var view := camera.global_transform
	var line := drive.line_view
	line._shown[line._idx] = Color.RED
	await _wait(20)
	_check(camera.global_transform.is_equal_approx(view), "Chase camera stops settling")
	camera.orbit_by(0.4, 0.1)
	drive.car_controls.set_control("door_l", "open")
	await _wait(20)
	_check(not camera.global_transform.is_equal_approx(view) and parts.state("door_l") > 0.0, "Orbit and selected parts still work")
	_check(parts.state("wing") == wing and parts._fan_angle == angle, "Unrelated car parts hold their pose")
	_check(line.blended(0) == Color.RED, "Racing line holds a mid-transition colour")
	_check(garage.open[4] == door and marks._clock == age, "Garage shutters and tyre marks stay frozen")
	_check(world > 0.0 and drive.rig.world_time == world, "Wind and marshal light clock stays frozen")
	drive.touch.end_look_around()
	drive.time.resume()
	await process_frame
	_check(is_equal_approx(drive.rig.world_time - world, drive.get_process_delta_time()), "World advances one frame without catching up")
	await _wait(4)
	_check(garage.open[4] > door and marks._clock > age and parts._fan_angle != angle and parts.state("wing") > wing, "Track and car animations resume")
	await _master_volume()
	drive.queue_free()
	await process_frame
	quit(1 if failed else 0)


func _car_bus() -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Car")))


func _master_volume() -> void:
	# The clips are rendered on threads, in real time.
	for i in 6000:
		if drive.audio.ready_to_play:
			break
		OS.delay_msec(5)
		await process_frame
	_check(drive.audio.ready_to_play, "Car audio starts")
	drive.audio.tuning.volume = 0.5
	await _wait(30)
	_check(is_equal_approx(_car_bus(), 0.5), "Master volume sets the car's loudness")
	drive.time.pause()
	await _wait(30)
	_check(_car_bus() < 0.001, "Pausing fades the car out")
	drive.audio.tuning.volume = 0.25
	drive.time.resume()
	await _wait(60)
	_check(is_equal_approx(_car_bus(), 0.25), "Resuming comes back at the Master volume, changed while paused")
	drive.time.pause()
	await _wait(30)
	drive.time.resume()
	await _wait(60)
	_check(is_equal_approx(_car_bus(), 0.25), "Pausing again leaves the Master volume alone")
