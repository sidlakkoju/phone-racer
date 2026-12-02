extends SceneTree

const SETTLE_FRAMES := 60
const SHOT_FRAMES := 45

var drive: DriveScene
var out_dir := ""
var only := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/env/latest")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	if OS.get_environment("WINDOWED") == "":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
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
	print("shot %s %dx%d" % [name, img.get_width(), img.get_height()])


func _place(i: int, back: float, lateral: float) -> void:
	var t := drive.track
	var k := posmod(i, t.points.size())
	var tan: Vector3 = t.tangents[k]
	var side := tan.cross(Vector3.UP).normalized()
	var p: Vector3 = t.points[k] - tan * back + side * lateral
	var y := t.surface_height(p.x, p.z) + 0.7
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, y, p.z)))
	drive.car.hold = true
	drive.camera.snap()


func _preset(i: int) -> void:
	if drive.has_method("set_lighting"):
		drive.set_lighting(i)


func _spots() -> Array:
	var n := drive.track.points.size()
	return [
		["start_chase", n - 30, ChaseCamera.CHASE, 0.0],
		["hairpin_chase", 586, ChaseCamera.CHASE, -1.5],
		["banked_chase", 150, ChaseCamera.CHASE, 0.0],
		["crest_chase", 42, ChaseCamera.CHASE, 0.0],
		["cockpit", n - 40, ChaseCamera.COCKPIT, 0.0],
	]


func _go() -> void:
	await _wait(SETTLE_FRAMES)
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	drive.line_view.visible = false
	for preset in [0, 1]:
		var prefix := "" if preset == 0 else "golden_"
		_preset(preset)
		for spot: Array in _spots():
			var name: String = prefix + spot[0]
			if only != "" and not name.contains(only):
				continue
			drive.camera.set_mode(spot[2])
			_place(spot[1], 0.0, spot[3])
			await _wait(SHOT_FRAMES)
			await _shot(name)
		if only == "" or (prefix + "overhead").contains(only):
			await _overhead(prefix + "overhead")
		if only == "" or (prefix + "cockpit_zoom").contains(only):
			await _cockpit_zoom(prefix + "cockpit_zoom")
		if only == "" or (prefix + "car_closeup").contains(only):
			await _closeup(prefix + "car_closeup")
		if only == "" or (prefix + "skyline").contains(only):
			await _skyline(prefix + "skyline")
		for spot: Array in _furniture_spots():
			var name: String = prefix + spot[0]
			if only != "" and not name.contains(only):
				continue
			await _free_shot(name, spot[1], spot[2], spot[3])
	quit()


func _frame(s: float, lateral: float, up: float) -> Vector3:
	var f := drive.track.furniture
	if f == null:
		return Vector3.ZERO
	var fr := f.frame_at(s)
	var p: Vector3 = fr[0] + (fr[2] as Vector3) * lateral
	return Vector3(p.x, drive.track.surface_height(p.x, p.z) + up, p.z)


func _board_s(asset: String) -> float:
	var f := drive.track.furniture
	for it: Array in f.board_items:
		if it[0] == asset:
			var o: Vector3 = (it[2] as Transform3D).origin
			return f.s_at[drive.track.nearest(o, -1)]
	return 0.0


func _furniture_spots() -> Array:
	var f := drive.track.furniture
	if f == null:
		return []
	var spots := []
	var far := -int(f.pit_side) if f.pit_side != 0.0 else 1
	spots.append(["start_gantry", _frame(-75.0, -1.5, 2.6), _frame(8.0, 1.0, 4.5), 62.0])
	var b300 := _board_s("braking_board_300")
	var b100 := _board_s("braking_board_100")
	spots.append(["braking_zone", _frame(b300 - 35.0, 2.0, 1.3), _frame(b100 + 30.0, 3.5, 1.0), 55.0])
	var apex: int = drive.race.line.apexes[0] if drive.race.line != null and drive.race.line.apexes.size() > 0 else 114
	var sa: float = f.s_at[apex]
	var out := 1.0 if drive.track.curvature[apex] > 0.0 else -1.0
	spots.append(["fast_corner", _frame(sa - 55.0, -out * 2.0, 1.8), _frame(sa + 5.0, out * 24.0, 0.5), 60.0])
	spots.append(["armco_run", _frame(250.0, -9.0, 1.1), _frame(330.0, -15.0, 0.5), 60.0])
	spots.append(["catch_fence", _frame(150.0, 0.0, 1.6), _frame(-40.0, far * 9.0, 2.5), 50.0])
	spots.append(["catch_fence_far", _frame(250.0, -3.0, 1.6), _frame(20.0, far * 9.0, 2.5), 30.0])
	var hp: float = f.s_at[586]
	var tp: float = f.s_at[606]
	spots.append(["turf_closeup", _frame(tp - 3.0, -4.6, 1.05), _frame(tp + 3.0, -8.6, 0.0), 60.0])
	spots.append(["turf_chase", _frame(hp - 22.0, 1.0, 2.2), _frame(hp + 10.0, 8.0, 0.0), 60.0])
	spots.append(["overhead_pits", _frame(-120.0, far * 60.0, 70.0), _frame(-10.0, -far * 15.0, 0.0), 55.0])
	_close(spots, "close_armco", "armco", 0.5, Vector3(-2.5, 1.0, 5.0), Vector3(3.0, 0.45, 0.0), 45.0)
	_close(spots, "close_armco_15m", "armco", 0.5, Vector3(-12.0, 1.3, 9.0), Vector3(4.0, 0.4, 0.0), 45.0)
	_close(spots, "close_armco_end", "armco_end", 0.0, Vector3(5.0, 1.0, 4.5), Vector3(1.0, 0.3, 0.0), 45.0)
	_close(spots, "close_tyre_wall", "tyre_wall", 0.5, Vector3(-2.0, 1.4, 5.0), Vector3(3.0, 0.5, 0.0), 45.0)
	_close(spots, "close_tyre_wall_15m", "tyre_wall", 0.5, Vector3(-11.0, 1.5, 10.0), Vector3(4.0, 0.5, 0.0), 45.0)
	_close(spots, "close_concrete_fence", "concrete_fence", 0.5, Vector3(-3.0, 1.3, 6.0), Vector3(4.0, 1.4, 0.0), 50.0)
	_close(spots, "close_sponsor_board", "sponsor_board", 0.0, Vector3(-2.0, 1.2, 6.0), Vector3(4.0, 0.7, 0.0), 45.0)
	_close(spots, "close_sponsor_back", "sponsor_board", 0.0, Vector3(7.5, 1.6, -4.0), Vector3(3.0, 0.6, 0.0), 45.0)
	_close(spots, "close_braking_board", "braking_board", 0.0, Vector3(-6.0, 1.3, 1.5), Vector3(0.0, 1.2, 0.0), 35.0)
	_close(spots, "close_marshal_post", "marshal_post", 0.0, Vector3(-3.5, 1.7, 6.0), Vector3(1.5, 1.4, -0.9), 45.0)
	_close(spots, "close_pit_building", "pit_building", 0.0, Vector3(4.0, 1.7, 11.0), Vector3(16.0, 3.2, 0.0), 55.0)
	_close(spots, "close_pit_building_20m", "pit_building", 0.0, Vector3(52.0, 1.7, 13.0), Vector3(72.0, 7.0, 0.0), 60.0)
	_close(spots, "close_pit_wall", "pit_wall", 0.0, Vector3(9.0, 1.8, -6.0), Vector3(3.5, 1.5, -1.0), 50.0)
	_close(spots, "pit_garages_straight", "pit_building", 0.0, Vector3(14.0, 1.2, 27.0), Vector3(40.0, 2.6, 0.0), 40.0)
	_close(spots, "pit_garages_straight_tele", "pit_building", 0.0, Vector3(-30.0, 1.2, 25.0), Vector3(40.0, 2.6, 0.0), 18.0)
	_close(spots, "close_grandstand", "grandstand", 0.0, Vector3(-6.0, 1.7, 12.0), Vector3(14.0, 7.0, -8.0), 60.0)
	_close(spots, "close_grandstand_seats", "grandstand", 0.0, Vector3(3.5, 7.5, 0.5), Vector3(9.0, 5.5, -6.0), 55.0)
	_close(spots, "close_gantry", "start_gantry", 0.0, Vector3(-14.0, 1.5, 3.0), Vector3(0.0, 6.0, 0.0), 50.0)
	_close(spots, "close_gantry_leg", "start_gantry", 0.0, Vector3(-5.0, 1.6, 4.0), Vector3(0.0, 2.5, 8.0), 50.0)
	_close(spots, "close_floodlight", "floodlight", 0.0, Vector3(-6.0, 1.7, 9.0), Vector3(0.0, 5.0, 0.0), 60.0)
	for d: float in [150.0, 250.0, 350.0]:
		_close(spots, "far_floodlight_%d" % int(d), "floodlight", 0.0, Vector3(d * 0.6, 3.0, d * 0.8), Vector3(0.0, 20.0, 0.0), 30.0)
	return spots


func _close(spots: Array, name: String, family: String, frac: float, pos: Vector3, look: Vector3, fov: float) -> void:
	var f := drive.track.furniture
	var found: Array = []
	for it: Array in f.items + f.board_items:
		if String(it[3]) == family or (String(it[3]) == "" and String(it[0]).begins_with(family)):
			found.append(it[2])
	if found.is_empty():
		return
	var xf: Transform3D = found[int(frac * (found.size() - 1))]
	xf = xf.orthonormalized()
	spots.append([name, xf * pos, xf * look, fov])


func _free_shot(name: String, pos: Vector3, look: Vector3, fov: float) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	_place(0, 0.0, 0.0)
	drive.car.visible = false
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.position = pos
	cam.look_at(look, Vector3.UP)
	cam.fov = fov
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	drive.car.visible = true
	cam.queue_free()


func _overhead(name: String) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	_place(600, 0.0, 0.0)
	await _wait(5)
	var cam := Camera3D.new()
	drive.add_child(cam)
	var hp: Vector3 = drive.track.points[600]
	cam.position = hp + Vector3(-60, 95, 80)
	cam.look_at(hp + Vector3(10, 0, -10), Vector3.UP)
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	cam.queue_free()


func _cockpit_zoom(name: String) -> void:
	drive.camera.set_mode(ChaseCamera.COCKPIT)
	_place(drive.track.points.size() - 40, 0.0, 0.0)
	await _wait(5)
	var cam := Camera3D.new()
	drive.add_child(cam)
	var p := drive.car.global_position + Vector3(0, 1.1, 0)
	var fwd := -drive.car.global_transform.basis.z
	cam.position = p
	cam.look_at(p + fwd * 100.0 + Vector3(0, 9, 0), Vector3.UP)
	cam.fov = 20.0
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	cam.queue_free()


func _skyline(name: String) -> void:
	_place(drive.track.points.size() - 30, 0.0, 0.0)
	var cam := Camera3D.new()
	drive.add_child(cam)
	var sun := _sun_dir()
	var p := drive.car.global_position + Vector3(0, 1.5, 0)
	var look := Vector3(sun.x, 0.0, sun.z).normalized()
	if look.length() < 0.1:
		look = Vector3.FORWARD
	cam.position = p
	cam.look_at(p + look * 100.0 + Vector3(0, 18, 0), Vector3.UP)
	cam.fov = 75.0
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	cam.queue_free()


func _closeup(name: String) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	_place(drive.track.points.size() - 30, 0.0, 0.0)
	await _wait(5)
	var cam := Camera3D.new()
	drive.add_child(cam)
	var xf := drive.car.global_transform
	var target := xf.origin + Vector3(0, 0.55, 0)
	cam.position = xf.origin + xf.basis.x * 3.6 - xf.basis.z * 3.4 + Vector3(0, 1.05, 0)
	cam.look_at(target, Vector3.UP)
	cam.fov = 45.0
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	cam.queue_free()


func _sun_dir() -> Vector3:
	for n in drive.get_node("ProvingGround").get_children():
		if n is DirectionalLight3D:
			return (n as DirectionalLight3D).global_transform.basis.z
	return Vector3.FORWARD
