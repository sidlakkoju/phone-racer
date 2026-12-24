extends SceneTree
## PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 godot --path game --script res://tests/metal_scene_test.gd
## Also run with GFX_MOBILE=1 and --rendering-method mobile for the iOS shader path.
## Optional METAL_SHOTS points to an existing directory for paired frames.

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	drive.carried_settings.graphics = 0 if Graphics.mobile() else 2
	drive.carried_settings.lighting = 3
	drive.carried_settings.opponents = 1
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


func _shot(key: String) -> void:
	var folder := OS.get_environment("METAL_SHOTS")
	if folder != "":
		var image := root.get_texture().get_image()
		_check(image.save_jpg(folder.path_join(key + ".jpg"), 0.98) == OK, "Captured " + key)


func _read() -> Color:
	# Test-only readback from the native output. A valid texture or compute
	# pipeline alone cannot tell us if the rays actually reached a car.
	var image: Image = drive._metal_rays.texture.get_image()
	if image == null:
		return Color.TRANSPARENT
	image.resize(1, 1, Image.INTERPOLATE_LANCZOS)
	var value := image.get_pixel(0, 0)
	print("Metal average ", value)
	return value


func _run() -> void:
	if not drive.metal_rays_available():
		push_error("Use a Mac with Metal ray tracing support")
		quit(1)
		return
	_check(drive._metal_rays != null, "Supported hardware starts with tracing enabled")
	_check("metal_rays" in drive.settings_panel.rows(), "Ray tracing is available in Settings")
	if OS.get_environment("METAL_SHOTS") != "":
		drive.settings_panel.open()
		await _frames(45)
		_shot("settings")
		drive.settings_panel.close()
	drive.get_node("UI").hide()
	drive.line_view.hide()
	drive.set_physics_process(false)
	drive.goto("race")
	drive.race.set_physics_process(false)
	var car := drive.car
	var other: Car = drive._marking_cars()[1]
	var t := drive.track
	var xf := Transform3D(Basis.looking_at(t.tangents[10]), t.points[10] + Vector3.UP * 0.67)
	car.reset_to(xf)
	other.reset_to(xf.translated_local(Vector3(-3.1, 0.0, -1.5)))
	car.hold = true
	other.hold = true
	car.set_paint(Color.WHITE)
	other.set_paint(Color("#d01218"))
	var lens := Camera3D.new()
	root.add_child(lens)
	lens.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	lens.current = true
	lens.fov = 36.0
	lens.global_position = xf * Vector3(0.2, 0.36, 6.2)
	lens.look_at(xf * Vector3(-0.85, -0.16, -0.5))
	for on in [false, true]:
		drive.set_metal_rays(on)
		await _frames(12)
		if on:
			for i in 300:
				if drive._metal_rays.active:
					break
				await _frames(1)
			_check(drive._metal_rays.active, "Metal returned a frame")
			if not drive._metal_rays.active:
				quit(1)
				return
		for sky in [0, 1, 2, 3]:
			drive.set_lighting(sky)
			await _frames(14)
			_check(drive.track.surfaces._metal_rays == on, "Road shader matches the switch")
			_shot("%s-%s" % [drive.lighting().preset.key, "on" if on else "off"])
			if on and sky == 0:
				_check(_read().a > 0.0001, "Occlusion reaches the dry asphalt")
			if on and sky == 3:
				var wet := _read()
				_check(wet.a > 0.0001 and wet.r > 0.0001, "Reflected light reaches the puddles")
	other.reset_to(xf.translated_local(Vector3(0, 0, -100)))
	car.reset_to(xf.translated_local(Vector3(0, 0, -110)))
	await _frames(12)
	_check(_read().a < 0.00001, "Moving the cars away clears the texture")
	drive.set_metal_rays(false)
	await _frames(4)
	_check(drive._metal_rays == null and drive.track.surfaces.road_material.get_shader_parameter("metal_rays") == null, "Switching off releases the binding")
	print("Metal scene failures ", failures)
	quit(1 if failures else 0)
