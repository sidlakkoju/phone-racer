extends SceneTree
## Run at 1600x900 or 1920x1080 on Vulkan with GFX_TIER=rt. A second car
## outside the shot must appear in the door. The color test also catches
## shaders that compile successfully but fail to traverse the TLAS.

var failures := 0
var drive: DriveScene


func _initialize() -> void:
	if not Graphics.ray_traced():
		push_error("Requires GFX_TIER=rt, Vulkan and hardware ray queries")
		quit(1)
		return
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	drive.carried_settings.graphics = 4
	drive.carried_settings.lighting = 0
	drive.carried_settings.opponents = 1
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


func _door() -> Color:
	await _frames(24)
	var image := root.get_texture().get_image()
	var rect := Rect2i(image.get_width() * 24 / 100, image.get_height() * 45 / 100,
			image.get_width() * 32 / 100, image.get_height() * 11 / 100)
	var sample := image.get_region(rect)
	sample.resize(1, 1, Image.INTERPOLATE_LANCZOS)
	var c := sample.get_pixel(0, 0)
	print("Door color ", c)
	return c


func _run() -> void:
	drive.get_node("UI").hide()
	drive.line_view.hide()
	drive.set_physics_process(false)
	drive.goto("race")
	drive.race.set_physics_process(false)
	drive.set_lighting(0)
	await _frames(12)
	var car := drive.car
	var other: Car = drive._marking_cars()[1]
	var track := drive.track
	var xf := Transform3D(Basis.looking_at(track.tangents[10]), track.points[10] + Vector3.UP * 0.67)
	car.reset_to(xf)
	car.hold = true
	car.set_paint(Color("#050505"))
	other.reset_to(xf.translated_local(Vector3(3.21, 0.0, -2.35)))
	other.hold = true
	other.set_paint(Color("#ed1610"))
	await _frames(30)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.near = 0.045
	camera.fov = 25.0
	camera.global_position = car.global_transform * Vector3(2.9, 0.31, 1.85)
	camera.look_at(car.global_transform * Vector3(0.88, 0.19, -0.19))
	camera.current = true
	_check(not camera.is_position_in_frustum(other.global_position), "Other car outside view")
	var red := await _door()
	other.set_paint(Color("#1020ef"))
	var blue := await _door()
	_check(red.r > blue.r + 0.03 and blue.b > red.b + 0.03, "Off-screen paint changes the reflected color")
	var effect = drive._desktop.rays.effect
	_check(effect.ready and effect.frame_count >= 48, "Hardware queries ran on both camera paths")
	var grid_size: int = effect.geometry.instances.size()
	drive.camera.current = true
	camera.free()
	drive.race.end_race()
	drive.set_lighting(3)
	drive.camera.set_mode(ChaseCamera.COCKPIT)
	await _frames(10)
	_check(effect.geometry.instances.size() < grid_size, "Retired competitors leave the ray scene")
	_check(effect.light[7] == 1.0 and effect.light[10] == 1.0, "Rain and cockpit state reach the compositor")
	for id in ["gt3rs", "classic", "roadster"]:
		drive.race.settings.car = CarCatalog.index_of(id)
		drive._refresh_car()
		await _frames(8)
		_check(effect.ready and effect.geometry.instances.size() > effect.geometry.fixed_count, id + " swaps in live geometry")
	drive.set_graphics(3)
	await _frames(4)
	_check(not effect.ready and not effect.geometry.tlas.is_valid(), "Returning to Max frees the ray scene")
	print("RT scene failures ", failures)
	quit(1 if failures else 0)
