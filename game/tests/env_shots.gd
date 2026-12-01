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
	quit()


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
