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


func _run(name: String, index: int, speed: float) -> void:
	var t := drive.track
	var k := posmod(index, t.points.size())
	var tan: Vector3 = t.tangents[k]
	var p: Vector3 = t.points[k]
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, t.surface_height(p.x, p.z) + 0.55, p.z)))
	drive.car.linear_velocity = tan * speed
	for w in drive.car.wheels:
		w.spin = speed / w.radius
	drive.car.gear = mini(4 if speed > 30 else 2, drive.car.tuning.gear_ratios.size())
	drive.camera.snap()
	await _wait(12)
	print("%s speed %.1f m/s" % [name, drive.car.speed])
	await _shot(name)


func _go() -> void:
	await _wait(10)
	drive.hud.visible = false
	await _run("line_fast", 205, 48.0)
	await _run("line_slow", 205, 18.0)
	await _run("line_straight", 640, 30.0)
	quit()
