extends SceneTree

var drive: DriveScene
var out_dir := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/env/specials")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_environment("WINDOWED") == "":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	drive.get_node("UI").visible = false
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out_dir + "/" + name + ".png")
	print("shot ", name)


func _cam(pos: Vector3, look: Vector3, fov: float) -> Camera3D:
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.position = pos
	cam.look_at(look, Vector3.UP)
	cam.fov = fov
	cam.far = 4000.0
	cam.make_current()
	return cam


func _go() -> void:
	await _wait(60)
	var f := drive.track.furniture
	drive.line_view.visible = false
	drive.race.settings.opponents = 5.0
	drive.goto("race")
	var g := f.frame_at(0.0)
	var gp: Vector3 = g[0]
	var cam := _cam(gp - (g[1] as Vector3) * 22.0 + Vector3(0, 2.0, 0), gp + Vector3(0, 5.6, 0), 40.0)
	var seen := {}
	while drive.race.state == RaceDirector.State.COUNTDOWN or not seen.has("go"):
		await process_frame
		var lit := drive.race.start_lights()
		var key := "go" if drive.race.state == RaceDirector.State.RACING else str(lit)
		if not seen.has(key) and (key == "go" or lit in [0, 2, 5]):
			seen[key] = true
			await _wait(2)
			print("lights %s hud %d gantry %d" % [key, drive.race.start_lights(), f.lit_count])
			await _shot("start_lights_" + key)
		if drive.race.state == RaceDirector.State.RACING and seen.has("go"):
			break
	drive.goto("track")
	cam.queue_free()
	if not f.marshal_panels.is_empty():
		var m: Array = f.marshal_panels[0]
		var xf: Transform3D = m[1]
		var i := drive.track.nearest(xf.origin, -1)
		var side := drive.track.tangents[i].cross(Vector3.UP).normalized()
		var lat := drive.track.lateral_offset(xf.origin, i)
		var p := drive.track.points[i] + side * signf(lat) * (RaceTrack.HALF_WIDTH + 2.0)
		drive.car.reset_to(Transform3D(Basis.looking_at(drive.track.tangents[i], Vector3.UP), Vector3(p.x, drive.track.surface_height(p.x, p.z) + 0.6, p.z)))
		drive.car.hold = true
		var c2 := _cam(xf * Vector3(-6.0, 3.0, 7.0), xf * Vector3(1.6, 1.8, 0.0), 40.0)
		await _wait(40)
		await _shot("marshal_yellow")
		drive.goto("track")
		await _wait(40)
		await _shot("marshal_green")
		c2.queue_free()
	for preset in [0, 1]:
		drive.set_lighting(preset)
		var fl := Transform3D()
		for it: Array in f.items:
			if it[0] == "floodlight":
				fl = it[2]
				break
		var c3 := _cam(fl * Vector3(8.0, 18.0, 40.0), fl * Vector3(0.0, 31.0, 0.0), 30.0)
		await _wait(30)
		await _shot("floodlight_%d" % preset)
		c3.queue_free()
	drive.set_lighting(0)
	var fxf := Transform3D()
	for it: Array in f.items:
		if it[0] == "flag_pole":
			fxf = it[2]
			break
	var c4 := _cam(fxf * Vector3(1.2, 5.5, 9.0), fxf * Vector3(1.2, 6.9, 0.0), 35.0)
	await _wait(30)
	await _shot("flag_a")
	await _wait(17)
	await _shot("flag_b")
	c4.queue_free()
	quit()
