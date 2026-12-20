extends SceneTree
## Vulkan Path, GFX_AA=fsr2 GFX_SCALE=0.6666667, --fixed-fps 60, windowed.
## Change only GFX_DLSS between runs. Check the engine log to identify the
## active upscaler. DLSS_SHOTS optionally names an existing output directory.

var drive: DriveScene
var failures := 0
var shots := OS.get_environment("DLSS_SHOTS")


func _initialize() -> void:
	if not Graphics.path_traced():
		push_error("Requires GFX_TIER=path, Vulkan and hardware ray queries")
		quit(1)
		return
	seed(241)
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("gt3rs")
	drive.carried_settings.graphics = Graphics.tier_index()
	drive.carried_settings.lighting = 3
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


func _capture(label: String) -> Image:
	var image := root.get_texture().get_image()
	if not shots.is_empty():
		var path := shots.path_join(label + ".png")
		_check(image.save_png(path) == OK, "Saved " + path)
	return image


func _size(label: String, image: Image, scaled := true) -> void:
	var vp := drive.view_3d()
	var output := image.get_size()
	var internal: Vector2i = drive._desktop.rays.effect.last_size
	var expected := Vector2(output) * (2.0 / 3.0 if scaled else 1.0)
	print(label, " internal=", internal, " output=", output, " mode=", vp.scaling_3d_mode)
	_check(output == DisplayServer.window_get_size() and Vector2(internal).distance_to(expected) < 1.5,
			label + " resolved at the requested dimensions")


# Measure temporal instability at fixed regions in the 1080p scene. The
# parked wheel should retain its detail even when the camera jitter changes.
func _change(a: Image, b: Image, area: Rect2i) -> float:
	var delta := 0.0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			delta += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
	return 255.0 * delta / area.get_area()


func _burst(label: String, area: Rect2i) -> Color:
	await _frames(24)
	var image := _capture(label + "-0")
	_size(label, image)
	var previous := image
	var change := 0.0
	for i in range(1, 4):
		await _frames(1)
		var current := _capture(label + "-" + str(i))
		if image.get_size() == Vector2i(1920, 1080):
			change += _change(previous, current, area)
		previous = current
	if image.get_size() == Vector2i(1920, 1080):
		print(label, " mean absolute luminance change / 255: ", change / 3.0)
		_check(change / 3.0 < 4.0, label + " retains stable temporal detail")
	image.resize(1, 1, Image.INTERPOLATE_LANCZOS)
	return image.get_pixel(0, 0)


func _run() -> void:
	drive.get_node("UI").hide()
	drive.line_view.hide()
	drive.set_physics_process(false)
	drive.goto("race")
	drive.race.set_physics_process(false)
	await _frames(12)
	var vp := drive.view_3d()
	_check(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and not vp.use_taa, "Temporal upscale selected")
	var car := drive.car
	var other: Car = drive._marking_cars()[1]
	var xf := drive.track.start_transform()
	car.reset_to(xf)
	car.hold = true
	car.set_paint(Color("#eab80a"))
	other.reset_to(xf.translated_local(Vector3(2.35, 0, -19.5)))
	other.hold = true
	other.set_paint(Color("#4279a6"))
	await _frames(30)
	drive.time.pause()
	xf = car.global_transform
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.near = 0.045
	camera.fov = 26.0
	camera.global_position = xf * Vector3(2.03, 0.35, -4.56)
	camera.look_at(xf * Vector3(0.75, 0, -0.81))
	camera.current = true
	var yellow := await _burst("rim", Rect2i(886, 452, 112, 352))
	car.set_paint(Color("#1020ef"))
	await _frames(16)
	var sample := _capture("repaint")
	sample.resize(1, 1, Image.INTERPOLATE_LANCZOS)
	var blue := sample.get_pixel(0, 0)
	_check(yellow.r > blue.r + 0.02 and blue.b > yellow.b + 0.02, "Resolved frame follows the paint change")
	camera.fov = 31.0
	camera.global_position = xf * Vector3(0, 1.36, 3.89)
	camera.look_at(xf * Vector3(0, 0.63, 0.07))
	await _burst("traffic", Rect2i(1072, 198, 184, 116))
	_check(camera.is_position_in_frustum(other.global_position), "Distant car inside frame")

	drive.time.resume()
	drive.camera.current = true
	camera.free()
	for c in drive.race.competitors:
		c.driver = null
	drive.goto("track")
	drive.race.settings.car = CarCatalog.index_of("roadster")
	drive._refresh_car()
	drive.camera.set_mode(ChaseCamera.COCKPIT)
	var start := car.global_position
	car.linear_velocity = -car.global_basis.z * 31.0
	for w in car.wheels:
		w.spin = 31.0 / w.radius
	await _frames(26)
	var distance := start.distance_to(car.global_position)
	print("Motion ", distance, " m, speed ", car.linear_velocity.length(), " m/s")
	_check(car.definition.id == "roadster" and drive.track.wet and drive.camera.is_inside() and distance > 5.0, "Roadster moving in wet cockpit")
	var wet := _capture("cockpit")
	_size("cockpit", wet)
	drive.camera.set_mode(ChaseCamera.CHASE)
	drive.set_lighting(0)
	var target := Vector2i(1440, 810) if wet.get_width() > 1440 else Vector2i(1152, 648)
	# Resize the actual root viewport as well as the OS window. With XWayland
	# the server can acknowledge a resize before the viewport has seen it.
	root.mode = Window.MODE_WINDOWED
	root.size = target
	for i in 90:
		if root.size == target and DisplayServer.window_get_size() == target:
			break
		if i == 30:
			root.size = target
		await _frames(1)
	await _frames(24)
	var dry := _capture("chase")
	_check(not drive.track.wet and dry.get_size() == target, "Resized and returned to dry chase")
	_size("resized", dry)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0
	await _frames(12)
	_size("native", _capture("native"), false)
	print("Upscale scene failures ", failures)
	quit(1 if failures else 0)
