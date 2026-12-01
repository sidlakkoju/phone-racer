extends SceneTree

var drive: DriveScene
var out_dir := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out_dir + "/" + name + ".png")


func _place(i: int, back: float) -> void:
	var t := drive.track
	var k := posmod(i, t.points.size())
	var tan: Vector3 = t.tangents[k]
	var p: Vector3 = t.points[k] - tan * back
	var y := t.surface_height(p.x, p.z) + 0.7
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, y, p.z)))
	drive.camera.snap()


func _go() -> void:
	await _wait(10)
	drive.hud.visible = false
	drive.pairing.visible = false
	var spots := {"compression": 30, "crest": 47, "banked_corner": 158, "valley": 380}
	if OS.get_environment("SPOTS") == "hairpin":
		spots = {"hairpin_entry": 592, "hairpin_apex": 603, "hairpin_exit": 612}
	for name in spots:
		_place(spots[name], 0.0)
		await _wait(40)
		await _shot(name)
	if OS.get_environment("SPOTS") == "hairpin":
		var top := Camera3D.new()
		drive.add_child(top)
		var hp: Vector3 = drive.track.points[606]
		top.position = hp + Vector3(-18, 26, 22)
		top.look_at(hp, Vector3.UP)
		top.make_current()
		await _wait(5)
		await _shot("hairpin_overhead")
		quit()
		return
	var cam := Camera3D.new()
	drive.add_child(cam)
	var c := drive.track.bounds.get_center()
	cam.position = Vector3(c.x - 120, 230, c.y + 420)
	cam.look_at(Vector3(c.x, 10, c.y), Vector3.UP)
	cam.far = 4000
	cam.make_current()
	await _wait(5)
	await _shot("aerial")
	cam.position = Vector3(c.x - 420, 60, c.y + 160)
	cam.look_at(Vector3(c.x + 60, 15, c.y - 20), Vector3.UP)
	await _wait(5)
	await _shot("low_aerial")
	quit()
