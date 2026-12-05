extends SceneTree

const SETTLE_FRAMES := 60
const SHOT_FRAMES := 40

var drive: DriveScene
var out_dir := ""
var only := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/env/surfaces/latest")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	if OS.get_environment("RES") != "":
		var wh := OS.get_environment("RES").split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir + "/" + name + ".png")
	print("shot %s" % name)


func _s_of(i: int) -> float:
	return drive.track.surfaces.s_at[posmod(i, drive.track.points.size())]


func _frame(s: float) -> Array:
	var t := drive.track
	var n := t.points.size()
	var s_at: PackedFloat32Array = t.surfaces.s_at
	var u := fposmod(s, s_at[n])
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if s_at[mid] <= u:
			lo = mid
		else:
			hi = mid
	var f := clampf((u - s_at[lo]) / maxf(s_at[lo + 1] - s_at[lo], 0.001), 0.0, 1.0)
	var p := t.points[lo].lerp(t.points[(lo + 1) % n], f)
	var tan := t.tangents[lo].lerp(t.tangents[(lo + 1) % n], f).normalized()
	return [p, tan, tan.cross(Vector3.UP).normalized()]


func _world(s: float, lateral: float, up: float) -> Vector3:
	var fr := _frame(s)
	var p: Vector3 = fr[0] + (fr[2] as Vector3) * lateral
	return Vector3(p.x, drive.track.surface_height(p.x, p.z) + up, p.z)


func _place(s: float, lateral: float, reverse: bool) -> void:
	var fr := _frame(s)
	var tan: Vector3 = fr[1]
	if reverse:
		tan = -tan
	var p: Vector3 = fr[0] + (fr[2] as Vector3) * lateral
	var y := drive.track.surface_height(p.x, p.z) + 0.7
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, y, p.z)))
	drive.car.hold = true
	drive.camera.snap()


func _spots() -> Array:
	var t := drive.track
	var n := t.points.size()
	var pad: PackedFloat64Array = t.native.paddock()
	var ps := pad[0] if pad.size() >= 10 else -1.0
	var spots := []
	spots.append(["chase_kerb_end_tarmac", "chase", _s_of(298), -1.0, false])
	spots.append(["top_kerb_end_tarmac", "free", _world(_s_of(305), 9.0, 22.0), _world(_s_of(305), 9.0, 0.0), 50.0])
	spots.append(["top_kerb_end_hairpin", "free", _world(_s_of(622), 6.0, 24.0), _world(_s_of(622), 6.0, 0.0), 50.0])
	spots.append(["chase_gravel_t1", "chase", _s_of(132), -2.0, false])
	spots.append(["chase_gravel_exit", "chase", _s_of(205), 0.5, false])
	spots.append(["low_gravel_edge", "free", _world(_s_of(150), 4.0, 1.6), _world(_s_of(166), 14.0, 0.0), 55.0])
	spots.append(["top_gravel_t1_end", "free", _world(_s_of(232), 22.0, 45.0), _world(_s_of(232), 18.0, 0.0), 60.0])
	spots.append(["top_gravel_t1_start", "free", _world(_s_of(100), 16.0, 40.0), _world(_s_of(100), 14.0, 0.0), 60.0])
	spots.append(["close_gravel", "free", _world(_s_of(160), 11.0, 1.4), _world(_s_of(163), 15.0, 0.0), 55.0])
	spots.append(["gravel_1m", "free", _world(_s_of(160), 12.0, 0.9), _world(_s_of(161), 13.2, 0.0), 50.0])
	spots.append(["top_gravel_close", "free", _world(_s_of(170), 15.0, 9.0), _world(_s_of(170), 14.0, 0.0), 55.0])
	spots.append(["chase_hairpin_kerbs", "chase", _s_of(586), -1.5, false])
	spots.append(["chase_runoff", "chase", _s_of(598), 10.0, false])
	spots.append(["chase_esses_kerbs", "chase", _s_of(272), 0.0, false])
	spots.append(["kerb_closeup", "free", _world(_s_of(262), -4.0, 1.3), _world(_s_of(268), -7.5, 0.0), 55.0])
	spots.append(["asphalt_closeup", "free", _world(_s_of(40), -2.0, 1.4), _world(_s_of(46), 1.0, 0.0), 60.0])
	spots.append(["chase_start", "chase", _s_of(n - 30), 0.0, false])
	spots.append(["chase_pit_entry", "chase", -205.0, 0.0, false])
	spots.append(["chase_pit_entry_close", "chase", -160.0, ps * 1.5, false])
	spots.append(["chase_pit_entry_road", "chase", -140.0, ps * 9.5, false])
	spots.append(["chase_pit_exit", "chase", 60.0, ps * 14.5, false])
	spots.append(["chase_pit_exit_merge", "chase", 115.0, ps * 7.0, false])
	spots.append(["chase_pit_exit_track", "chase", 70.0, -ps * 1.0, false])
	spots.append(["top_pit_entry", "free", _world(-150.0, ps * 10.0, 75.0), _world(-128.0, ps * 10.0, 0.0), 60.0])
	spots.append(["top_pit_exit", "free", _world(100.0, ps * 10.0, 75.0), _world(122.0, ps * 10.0, 0.0), 60.0])
	spots.append(["top_pit_complex", "free", _world(-30.0, ps * 10.0, 260.0), _world(-20.0, ps * 10.0, 0.0), 60.0])
	spots.append(["low_pit_entry_gore", "free", _world(-178.0, ps * 3.0, 2.2), _world(-115.0, ps * 10.0, 0.0), 55.0])
	spots.append(["low_pit_exit_gore", "free", _world(160.0, ps * 4.0, 2.4), _world(95.0, ps * 10.0, 0.0), 55.0])
	if pad.size() >= 17:
		spots.append(["pit_lane_car", "free", _world(pad[2] - 4.0, ps * (pad[6] + 2.5), 1.1), _world(pad[2] + 30.0, ps * (pad[6] + 10.0), 0.0), 60.0])
		spots.append(["pit_box_close", "free", _world(pad[2] + 25.0, ps * (pad[6] + 3.0), 2.2), _world(pad[2] + 33.0, ps * (pad[6] + 11.0), 0.0), 60.0])
		spots.append(["low_gore_entry_close", "free", _world(pad[13] - 34.0, ps * 4.5, 1.2), _world(pad[13] - 4.0, ps * 8.0, 0.0), 55.0])
	return spots


func _go() -> void:
	await _wait(SETTLE_FRAMES)
	var guard := 0
	while guard < 1200 and (drive.race == null or drive.race.line == null or drive.race.line.line_d.size() == 0):
		await process_frame
		guard += 1
	print("line ready after %d frames" % guard)
	if OS.get_environment("DEBUG_LINE") == "1":
		var img: Image = drive.track.surfaces.data_image
		for i in [0, 40, 120, 300, 650]:
			print("line %d: %s" % [i, img.get_pixel(i, 0)])
	if OS.get_environment("NO_MARKS") == "1" and drive.track.surfaces.marks != null:
		drive.track.surfaces.marks.visible = false
	await _wait(5)
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	drive.line_view.visible = false
	var preset := int(OS.get_environment("PRESET")) if OS.get_environment("PRESET") != "" else 0
	if drive.has_method("set_lighting"):
		drive.set_lighting(preset)
	for spot: Array in _spots():
		var name: String = spot[0]
		if only != "" and not only.split(",").has(name) and not name.contains(only):
			continue
		if spot[1] == "chase":
			drive.camera.set_mode(ChaseCamera.CHASE)
			_place(spot[2], spot[3], spot[4])
			await _wait(SHOT_FRAMES)
			await _shot(name)
		else:
			await _free(name, spot[2], spot[3], spot[4])
	quit()


func _free(name: String, pos: Vector3, look: Vector3, fov: float) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	_place(0.0, 0.0, false)
	drive.car.visible = false
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.position = pos
	var up := Vector3.UP if absf((look - pos).normalized().y) < 0.99 else Vector3.FORWARD
	cam.look_at(look, up)
	cam.fov = fov
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	drive.car.visible = true
	cam.queue_free()
