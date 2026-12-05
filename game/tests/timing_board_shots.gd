extends SceneTree

const FAST := 3.0

var drive: DriveScene
var board: TimingBoard
var out_dir := ""
var only := ""
var cruise := false
var cruise_s := 0.0
var cruise_lap := 0


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/timing")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	var res := OS.get_environment("RES") if OS.get_environment("RES") != "" else "1920x1080"
	var wh := res.split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _wait_until(cond: Callable, limit: float) -> bool:
	var start := Time.get_ticks_msec()
	while not cond.call():
		await process_frame
		if (Time.get_ticks_msec() - start) / 1000.0 > limit:
			return false
	return true


func _shot(name: String) -> void:
	if only != "" and not name.contains(only):
		return
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir + "/" + name + ".png")
	print("shot %s  %s" % [name, " | ".join(board.lines())])


func _face() -> Vector3:
	return board.global_transform * TimingBoard.FACE_CENTRE


func _normal() -> Vector3:
	var x := -board.global_transform.basis.x
	return Vector3(x.x, 0.0, x.z).normalized()


func _free(name: String, back: float, down: float, side: float, fov: float) -> void:
	var cam := Camera3D.new()
	drive.add_child(cam)
	var right := _normal().cross(Vector3.UP).normalized()
	cam.global_position = _face() + _normal() * back - Vector3.UP * down + right * side
	cam.look_at(_face(), Vector3.UP)
	cam.fov = fov
	cam.far = 6000.0
	cam.make_current()
	var ts := Engine.time_scale
	Engine.time_scale = 1.0
	drive.get_node("UI").visible = false
	await _wait(4)
	await _shot(name)
	drive.get_node("UI").visible = true
	Engine.time_scale = ts
	drive.camera.make_current()
	cam.queue_free()


func _far(name: String, s: float, fov: float) -> void:
	var t := drive.track
	var i := posmod(t.nearest(_face(), -1) - int(s / RaceTrack.SAMPLE_SPACING), t.points.size())
	var side := (t.tangents[i] as Vector3).cross(Vector3.UP).normalized()
	var p: Vector3 = t.points[i] - side * 3.0
	p.y = t.surface_height(p.x, p.z) + 1.6
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.global_position = p
	cam.look_at(_face(), Vector3.UP)
	cam.fov = fov
	cam.far = 6000.0
	cam.make_current()
	var ts := Engine.time_scale
	Engine.time_scale = 1.0
	drive.get_node("UI").visible = false
	await _wait(4)
	await _shot(name)
	drive.get_node("UI").visible = true
	Engine.time_scale = ts
	drive.camera.make_current()
	cam.queue_free()


func _chase(name: String) -> void:
	var cam := get_root().get_camera_3d()
	print("chase %s camera %.0f m from the board" % [name, cam.global_position.distance_to(_face()) if cam != null else -1.0])
	var ts := Engine.time_scale
	Engine.time_scale = 1.0
	await _wait(3)
	await _shot(name)
	Engine.time_scale = ts


func _near_line(c: Competitor, before: float, lap: int) -> bool:
	if c.crossings < lap or c.car == null:
		return false
	return _ahead(c.car, before)


func _ahead(car: Car, before: float) -> bool:
	var to := _face() - car.global_position
	to.y = 0.0
	return to.length() < before and to.length() > before - 50.0 and to.dot(-car.global_transform.basis.z) > 0.0


func _go() -> void:
	await _wait(90)
	drive.get_node("UI/Pairing").visible = false
	drive.line_view.visible = false
	board = drive.track.furniture.get_node("TimingBoard") as TimingBoard
	drive.camera.set_mode(ChaseCamera.CHASE)
	if OS.get_environment("HOTLAP_ONLY") == "1":
		await _hot_lap()
		Engine.time_scale = 1.0
		quit()
		return
	if OS.get_environment("PRACTICE_ONLY") == "1":
		await _practice()
		Engine.time_scale = 1.0
		quit()
		return
	await _race()
	if OS.get_environment("QUICK") != "1" and OS.get_environment("RACE_ONLY") != "1":
		await _hot_lap()
		await _practice()
	Engine.time_scale = 1.0
	quit()


func _race() -> void:
	var r := drive.race
	r.settings.opponents = 7.0
	r.settings.laps = 3.0
	r.settings.ai_level = 3.0
	r.bot_level = 3
	drive.set_physics_process(false)
	drive.goto("race")
	await _wait_until(func() -> bool: return r.start_lights() >= 2, 20.0)
	await _chase("race_grid_chase")
	await _free("race_grid_board", 26.0, 6.8, -2.0, 22.0)
	await _free("board_closeup", 3.2, 0.6, 0.6, 50.0)
	if OS.get_environment("QUICK") == "1":
		return
	Engine.time_scale = FAST
	var me := r.player
	for lap in [1, 2]:
		var ok := await _wait_until(func() -> bool: return me != null and _near_line(me, 45.0, lap), 240.0)
		if not ok:
			print("lap %d approach not reached" % lap)
			continue
		await _chase("race_lap%d_chase" % (lap + 1))
		await _free("race_lap%d_board" % (lap + 1), 30.0, 6.5, 1.5, 20.0)
	var leader_seen := await _wait_until(func() -> bool: return r.standings()[0].finished, 300.0)
	if leader_seen:
		await _wait(30)
		await _free("race_finish_board", 30.0, 6.5, 1.5, 20.0)
	await _wait_until(func() -> bool: return r.state == RaceDirector.State.DONE, 200.0)
	await _free("race_done_board", 30.0, 6.5, 1.5, 20.0)
	await _far("race_far_150m", 150.0, 40.0)
	await _far("race_far_300m", 300.0, 30.0)
	Engine.time_scale = 1.0


func _hot_lap() -> void:
	drive.set_physics_process(true)
	drive.start_hot_lap(5.0)
	await _wait(10)
	Engine.time_scale = FAST
	var r := drive.race
	var ok := await _wait_until(func() -> bool: return not r.competitors.is_empty() and r.competitors[0].lap_times.size() >= 2 and _near_line(r.competitors[0], 50.0, 2), 400.0)
	if ok:
		await _chase("hotlap_chase")
		await _free("hotlap_board", 30.0, 6.5, 1.5, 20.0)
	Engine.time_scale = 1.0


func _practice() -> void:
	drive.goto("track")
	await _wait(10)
	drive.car.freeze = true
	cruise_s = drive.race.line.length - 200.0
	cruise_lap = 0
	cruise = true
	Engine.time_scale = 4.0
	var ok := await _wait_until(func() -> bool: return board.model.get("recent", []).size() >= 3 and cruise_s > len_half() and cruise_s < len_half() + 60.0, 1200.0)
	Engine.time_scale = 1.0
	if ok:
		await _chase("practice_mid_lap")
		await _free("practice_board_mid", 30.0, 6.5, 1.5, 20.0)
	ok = await _wait_until(func() -> bool: return _ahead(drive.car, 45.0), 600.0)
	if ok:
		await _chase("practice_chase")
		await _free("practice_board", 30.0, 6.5, 1.5, 20.0)
	cruise = false
	drive.car.freeze = false


func _physics_process(delta: float) -> bool:
	if not cruise:
		return false
	var t := drive.track
	var len := drive.race.line.length
	var v := 27.0 * (1.0 + 0.02 * sin(cruise_lap * 2.3 + 1.0)) + 5.0 * sin(cruise_s / len * TAU * 3.0)
	cruise_s += v * delta
	if cruise_s >= len:
		cruise_s -= len
		cruise_lap += 1
	var n := t.points.size()
	var f := cruise_s / len * n
	var i := int(f) % n
	var j := (i + 1) % n
	var p := t.points[i].lerp(t.points[j], f - floorf(f))
	var tan: Vector3 = t.tangents[i]
	drive.car.global_transform = Transform3D(Basis.looking_at(tan, Vector3.UP), p + Vector3(0, 0.62, 0))
	return false


func len_half() -> float:
	return drive.race.line.length * 0.5
