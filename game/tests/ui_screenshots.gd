extends SceneTree

var drive: DriveScene
var out_dir := ""
var tag := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	tag = OS.get_environment("TAG")
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _wait(3)
	await RenderingServer.frame_post_draw
	var path := "%s/%s_%s.png" % [out_dir, tag, name]
	get_root().get_texture().get_image().save_png(path)
	print("saved ", path, " visible ", get_root().get_visible_rect().size)


func _place(index: int, speed: float) -> void:
	var t := drive.track
	var k := posmod(index, t.points.size())
	var tan: Vector3 = t.tangents[k]
	var p: Vector3 = t.points[k]
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, t.surface_height(p.x, p.z) + 0.55, p.z)))
	drive.car.linear_velocity = tan * speed
	for w in drive.car.wheels:
		w.spin = speed / Car.WHEEL_RADIUS
	drive.car.gear = 6 if speed > 40 else 2
	drive.camera.snap()


func _message(text: String) -> void:
	drive.ai_tuner.set("_message", text)
	drive.ai_tuner.set("_message_left", 1000.0)


func _phone(on: bool) -> void:
	var r := drive.receiver
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.connected = on
	r.peer_address = "fe80::1c2b:3d4e:5f60:7182%en0 port 47801" if on else ""
	r.lost = 12345
	r.ignored = 6789
	r.last_packet_age_usec = 12345 if on else -1


func _hold(mode: String, seconds: float) -> void:
	drive.ai_tuner.process_mode = Node.PROCESS_MODE_DISABLED
	_message("AI adapting to your car… 45% (paused during the race)")
	if mode == "pause":
		drive.time.pause()
	await create_timer(seconds, true).timeout
	quit()


func _go() -> void:
	await _wait(20)
	if OS.get_environment("HOLD") != "":
		await _hold(OS.get_environment("HOLD"), float(OS.get_environment("HOLD_SECONDS")))
		return
	drive.ai_tuner.process_mode = Node.PROCESS_MODE_DISABLED
	_place(640, 62.0)
	drive.last_lap = 83.456
	drive.best_lap = 81.234
	_message("AI kept its previous tune (verification laps were not clean)")
	await _wait(6)
	await _shot("free_details")

	_phone(true)
	drive.hud.show_details = false
	drive.hud.minimap_overview = true
	_message("AI tuned for your car (Alien 78.12 s)")
	_place(640, 62.0)
	await _wait(6)
	await _shot("free_phone")

	drive.tuning_panel.visible = true
	var rows: Array = drive.schema.rows
	for i in rows.size():
		if rows[i][2] == "downforce_front":
			drive.tuning_panel.selected = i
	drive.tuning_panel.status = "Save failed: car, shaper, race, haptics, audio"
	await _wait(6)
	await _shot("tuning_downforce")
	for i in rows.size():
		if rows[i][2] == "overrun_crackle":
			drive.tuning_panel.selected = i
	await _wait(6)
	await _shot("tuning_end")
	drive.tuning_panel.visible = false
	drive.tuning_panel.status = ""

	_phone(false)
	drive.hud.minimap_overview = false
	drive.race.settings.opponents = 11.0
	drive.race.settings.ai_level = 3.75
	drive.goto("race")
	await _wait(30)
	_message("AI adapting to your car… 45% (paused during the race)")
	await _shot("race_countdown")
	for i in 400:
		await process_frame
		if drive.race.state == RaceDirector.State.RACING and drive.race.race_clock > 4.0:
			break
	await _shot("race_running")

	paused = true
	var order := drive.race.standings()
	for i in order.size():
		var c: Competitor = order[i]
		c.finished = true
		c.finish_time = 245.678 + i * 3.21
		c.best_lap = 80.123 + i * 0.5
		c.position = i + 1
	await _wait(6)
	await _shot("race_results")
	paused = false

	drive.goto("track")
	_place(640, 40.0)
	await _wait(120)
	drive.time.pause()
	await _wait(6)
	await _shot("paused")
	drive.time.frozen = true
	await _wait(6)
	await _shot("rewound")
	drive.time.resume()
	await _wait(4)
	quit()
