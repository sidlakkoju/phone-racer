extends SceneTree

const LIGHTS := ["sunny", "golden", "night"]

var drive: DriveScene
var out_dir := ""


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	out_dir = OS.get_environment("OUT")
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("saved ", name)


func _sequence(name: String, frames: int, act: Callable) -> void:
	act.call()
	for i in frames:
		await _shot("seq_%s_%02d" % [name, i])
		await process_frame


func _phone() -> void:
	var r := drive.receiver
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.connected = true
	r.peer_address = "192.168.0.31 port 47801"
	r.last_packet_age_usec = 12345


func _place(index: int, speed: float, side := 0.0) -> void:
	var t := drive.track
	var k := posmod(index, t.points.size())
	var tan: Vector3 = t.tangents[k]
	var p: Vector3 = t.points[k] + tan.cross(Vector3.UP).normalized() * side
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, t.surface_height(p.x, p.z) + 0.55, p.z)))
	drive.car.linear_velocity = tan * speed
	for w in drive.car.wheels:
		w.spin = speed / w.radius
	_gear(5 if speed > 40 else 3)
	drive.camera.snap()


# The Roadster has one forward gear.
func _gear(want: int) -> void:
	drive.car.gear = mini(want, drive.car.tuning.gear_ratios.size())


func _until(cond: Callable, limit := 6000) -> void:
	for i in limit:
		await process_frame
		if cond.call():
			return


func _go() -> void:
	await _wait(30)
	drive.ai_tuner.process_mode = Node.PROCESS_MODE_DISABLED
	_phone()
	drive.hud.show_details = false
	drive.race.settings.opponents = 7.0
	drive.race.settings.laps = 3.0
	drive.race.settings.ai_level = 3.0
	drive.goto("track")
	drive.last_lap = 83.456
	drive.best_lap = 81.234
	for li in LIGHTS.size():
		drive.set_lighting(li)
		_place(640, 52.0)
		await _wait(90)
		await _shot("free_%s" % LIGHTS[li])
	drive.set_lighting(1)
	_place(300, 30.0)
	await _wait(30)
	await _sequence("gear", 24, _gear.bind(4))
	_place(640, 20.0, RaceTrack.HALF_WIDTH + 30.0)
	await _sequence("off_track", 30, func() -> void: pass)
	await _shot("off_track")
	drive.hud.show_details = true
	_place(640, 52.0)
	await _wait(60)
	await _shot("free_details")
	drive.hud.show_details = false
	drive.goto("race")
	await _until(func() -> bool: return drive.race.start_lights() >= 4)
	await _shot("race_lights")
	await _until(func() -> bool: return drive.race.state == RaceDirector.State.RACING)
	await _sequence("race_start", 60, func() -> void: pass)
	await _until(func() -> bool: return drive.race.race_clock > 8.0)
	for li in LIGHTS.size():
		drive.set_lighting(li)
		await _wait(60)
		await _shot("race_%s" % LIGHTS[li])
	drive.set_lighting(1)
	paused = true
	drive.race.player.crossings = drive.race.laps
	await _wait(20)
	await _shot("race_final_lap")
	var order := drive.race.standings()
	for i in order.size():
		var c: Competitor = order[i]
		c.finished = true
		c.finish_time = 245.678 + i * 3.21
		c.best_lap = 80.123 + i * 0.5
		c.position = i + 1
	await _wait(20)
	await _shot("race_results")
	paused = false
	drive.goto("track")
	_place(640, 40.0)
	await _wait(120)
	drive.time.pause()
	await _wait(10)
	drive.time.frozen = true
	await _wait(10)
	await _shot("rewound")
	drive.time.resume()
	await _wait(10)
	drive.goto("solo")
	await _wait(60)
	await _shot("hotlap_solo")
	drive.goto("runway")
	drive.best_top = 312.0 / 3.6
	await _wait(30)
	drive.car.linear_velocity = -drive.car.global_transform.basis.z * 70.0
	drive.run_top = 254.0 / 3.6
	await _wait(10)
	await _shot("topspeed")
	drive.goto("track")
	drive.goto("hotlap")
	Engine.time_scale = 4.0
	await _until(func() -> bool: return not is_nan(drive.hud._hot_lap_delta(drive.race.competitors[0], drive.race)), 20000)
	Engine.time_scale = 1.0
	await _wait(60)
	await _shot("hotlap_ai")
	quit()
