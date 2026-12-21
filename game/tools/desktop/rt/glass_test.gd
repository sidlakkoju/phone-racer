extends SceneTree
## Vulkan regression for the sliver of fence reflected across the rear side
## window. Run at 1600x900 with GFX_TIER=path GFX_AA=fsr2 GFX_SCALE=0.6666667.

var drive: DriveScene


func _initialize() -> void:
	if not Graphics.path_traced():
		push_error("Glass test requires hardware path tracing and a 1600x900 window")
		quit(1)
		return
	seed(241)
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("gt3rs")
	drive.carried_settings.graphics = Graphics.tier_index()
	drive.carried_settings.lighting = 0
	drive.carried_settings.opponents = 1
	root.add_child(drive)
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _run() -> void:
	drive.get_node("UI").hide()
	drive.line_view.hide()
	drive.set_physics_process(false)
	drive.goto("race")
	drive.race.set_physics_process(false)
	await _frames(10)
	var car := drive.car
	car.reset_to(drive.track.start_transform())
	car.hold = true
	car.set_paint(car.definition.paint(0))
	await _frames(30)
	drive.time.pause()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.near = 0.045
	camera.current = true
	camera.fov = 21.0
	camera.global_position = car.global_transform * Vector3(3.7, 0.12, 2.36)
	camera.look_at(car.global_transform * Vector3(0.44, 0.6, 1.30))
	await _frames(28)
	if root.get_texture().get_size() != Vector2(1600, 900):
		push_error("Expected a 1600x900 framebuffer")
		quit(1)
		return
	var frames: Array[Image] = []
	for i in 10:
		await _frames(1)
		frames.append(root.get_texture().get_image().get_region(Rect2i(634, 375, 421, 140)))
	# Follow the slanted upper window seal. A few subpixel edges vary with
	# jitter. Count isolated jumps over the whole burst, not the average.
	var jumps := 0
	var samples := 0
	var total := 0.0
	for x in 421:
		var top := roundi(260.0 - 0.242 * (x + 634))
		for y in range(top, top + 26):
			var low := 1.0
			var high := 0.0
			for frame in frames:
				var light := frame.get_pixel(x, y).get_luminance()
				low = minf(low, light)
				high = maxf(high, light)
			if high - low > 40.0 / 255.0:
				jumps += 1
			samples += 1
			total += high
	var effect = drive._desktop.rays.effect
	var ok: bool = effect.ready and effect.frame_count >= 30 and total > samples * 0.12 and jumps < samples * 0.02
	print("PASS " if ok else "FAIL ", "GT3 glass, large luminance swings at ", jumps, " of ", samples, " pixels")
	drive.time.resume()
	drive.camera.current = true
	await _frames(3)
	quit(0 if ok else 1)
