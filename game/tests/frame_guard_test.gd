extends SceneTree

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _go() -> void:
	for i in 5:
		await process_frame
	var d := DriveScene.current
	d.set_graphics(Graphics.TIERS.find("default"))
	var top: float = Graphics.settings.scale
	var g := FrameGuard.new()
	g.viewport = get_root()
	g.drive = d
	get_root().add_child(g)
	g.observe(45.0)
	_check(is_equal_approx(g.cut, FrameGuard.STEP), "one slow second lowers the scale one step")
	for i in int(ceil((top - FrameGuard.MIN_SCALE) / FrameGuard.STEP - 0.001)) - 1:
		g.observe(45.0)
	_check(is_equal_approx(top - g.cut, FrameGuard.MIN_SCALE), "the scale stops at %.2f" % FrameGuard.MIN_SCALE)
	_check(Graphics.tier == "default", "the tier holds until the scale is used up")
	for i in FrameGuard.STEP_DOWN_AFTER:
		g.observe(45.0)
	_check(Graphics.tier == "medium" and g.tier_drops == 1, "still under 60 at the lowest scale steps down to medium")
	_check(g.cut == 0.0, "a tier step starts from the new tier's own scale")
	g.observe(45.0)
	_check(Graphics.tier == "medium" and g.cut == 0.0, "the guard waits for the new tier to settle")
	g._settle = 0.0
	for i in 4:
		g.observe(45.0)
	for i in 20:
		g.observe(60.0)
	_check(g.cut < 0.2, "steady 60 fps gives the scale back (cut %.2f)" % g.cut)
	d.set_graphics(0)
	g.cut = 0.0
	for i in 20:
		g.observe(30.0)
	_check(Graphics.tier == "low", "the guard never goes below the low tier")
	d.set_frame_rate(60)
	_check(Engine.max_fps == 60, "the 60 fps setting caps the frame rate")
	d.set_frame_rate(120)
	_check(Engine.max_fps == 0, "the 120 fps setting lifts the cap")
	_check(Graphics.mobile_default_frame_rate("high") == 120 and Graphics.mobile_default_frame_rate("mid") == 60, "high-end phones default to 120, others to 60")
	_web_ladder(d)
	_web_jitter()
	_web_density()
	_web_post()
	print("frame_guard_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _web_ladder(d: DriveScene) -> void:
	d.set_graphics(Graphics.TIERS.find("default"))
	var sun := d.lighting().sun
	var shadows_on := sun.shadow_enabled
	var mode := sun.directional_shadow_mode
	var g := FrameGuard.new()
	g.web = true
	g.viewport = get_root()
	g.drive = d
	get_root().add_child(g)
	g.set_level(0)
	var top: float = Graphics.settings.scale
	g.observe_web(0.1)
	_check(g.level == 0, "web: a few slow frames in a second change nothing")
	Graphics.settings.aa = "msaa"
	g.observe_web(0.5)
	_check(g.level == 1 and Graphics.guard_msaa and is_equal_approx(Graphics.guard_scale, 1.0) and get_root().msaa_3d == Viewport.MSAA_2X, "web: the first slow second draws 4x MSAA at 2x, at full resolution")
	for i in 2:
		g.observe_web(0.5)
	_check(g.level == 3 and Graphics.guard_msaa and is_equal_approx(Graphics.guard_scale, 0.8), "web: two more take the 3D resolution to 80%")
	_check(is_equal_approx(get_root().scaling_3d_scale, top), "web: the guard never scales the 3D in the renderer (View3D's size is the one upscale)")
	_check(sun.shadow_enabled == shadows_on and sun.directional_shadow_mode == mode, "web: the sun's shadow is kept while the resolution drops")
	g.observe_web(0.5)
	g.observe_web(0.5)
	var last := FrameGuard.auto_levels() - 1
	_check(g.level == last and is_equal_approx(Graphics.guard_scale, 0.7) and sun.shadow_enabled == shadows_on and sun.directional_shadow_mode == mode, "web: the guard stops at 70% and never changes the shadow on its own (that would compile shaders mid-drive)")
	d.set_graphics(Graphics.TIERS.find("medium"))
	_check(is_equal_approx(Graphics.guard_scale, 0.7) and Graphics.guard_msaa, "web: changing the graphics tier keeps the guard's cuts")
	d.set_graphics(Graphics.TIERS.find("default"))
	for i in 7:
		g.observe_web(0.0)
	_check(g.level == last, "web: a level isn't given back before eight good seconds")
	g.observe_web(0.0)
	_check(g.level == last - 1, "web: eight good seconds give a level back")
	g.observe_web(0.5)
	_check(g.level == last, "web: slow again right after takes it away again")
	for i in 15:
		g.observe_web(0.0)
	_check(g.level == last, "web: after a relapse the guard waits longer before trying again")
	g.observe_web(0.0)
	_check(g.level == last - 1, "web: ...sixteen good seconds")
	g.set_level(FrameGuard.auto_levels())
	_check(sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL and sun.directional_shadow_max_distance <= FrameGuard.WEB_SHADOW_NEAR, "web: the level set by hand after it draws the shadow near the camera in one map")
	g.set_level(FrameGuard.levels() - 1)
	_check(not sun.shadow_enabled, "web: and the last one has no sun shadow")
	Graphics.settings.aa = "msaa"
	g.set_level(0)
	_check(sun.shadow_enabled == shadows_on and sun.directional_shadow_mode == mode and is_equal_approx(get_root().scaling_3d_scale, top), "web: level 0 restores everything")
	_check(not Graphics.guard_msaa and is_equal_approx(Graphics.guard_scale, 1.0) and get_root().msaa_3d == Viewport.MSAA_4X, "web: ...including 4x MSAA and full resolution")
	Graphics.settings.aa = Graphics.table(Graphics.tier).aa
	get_root().msaa_3d = Viewport.MSAA_DISABLED
	g.queue_free()


## Frames on time but a millisecond or two late (a 120 Hz screen drawing every
## second frame) aren't slow; frames that miss a vsync are.
func _web_jitter() -> void:
	var g := FrameGuard.new()
	g.web = true
	g.viewport = get_root()
	get_root().add_child(g)
	g.set_level(0)
	for second in 5:
		g._settle = 0.0
		for i in 60:
			g._process(0.0185 if i % 3 == 0 else 0.0158)
	_check(g.level == 0, "web: on-time frames with 120 Hz jitter don't lower the resolution")
	for second in 2:
		g._settle = 0.0
		for i in 60:
			g._process(0.025 if i % 2 == 0 else 0.0167)
	_check(g.level > 0, "web: frames that miss a vsync on a 120 Hz screen do")
	g.set_level(0)
	g.queue_free()


func _web_density() -> void:
	var hd := Vector2i(1920, 1080)
	var dense := Vector2i(2500, 1405)
	var old := Graphics.WEB_MAX_PIXEL_RATIO / 2.5
	var full := Graphics.web_density(dense, 2.5, false, 1.0, false)
	_check(is_equal_approx(pow(full / old, 2.0), 2.0), "web: high density can use twice as many scene pixels")
	_check(is_equal_approx(Graphics.web_density(hd, 1.0, false, 1.0, false), 1.0), "web: never supersample a 1x canvas")
	_check(is_equal_approx(Graphics.web_density(hd, 2.0, false, 1.0, false), 1.0), "web: a 2x laptop can reach native resolution")
	_check(is_equal_approx(Graphics.web_density(dense, 2.5, false, 1.0, true), old), "web: first desktop cut removes extra pixels")
	_check(is_equal_approx(Graphics.web_density(dense, 2.5, false, 0.7, true), old * 0.7), "web: desktop minimum is unchanged")
	_check(is_equal_approx(Graphics.web_density(hd, 2.0, true, 1.0, false), 1.0), "web: a 2x phone draws at its full canvas resolution")
	var phone := Vector2i(2556, 1008)
	var sharp := Graphics.web_density(phone, 3.0, true, 1.0, false)
	_check(is_equal_approx(sharp * sharp * phone.x * phone.y, Graphics.WEB_TOUCH_DETAIL_PIXELS), "web: a 3x phone uses the 1080p area budget")
	var previous := 1.0
	for step: Array in FrameGuard.WEB_TOUCH_STEPS:
		var density := Graphics.web_density(phone, 3.0, true, step[1], step[0])
		_check(density < previous and density >= sharp * 0.75 and density * 3.0 >= 2.0, "web: phone guard keeps at least two samples per CSS pixel on an 852x336 screen")
		previous = density
	_check(is_equal_approx(Graphics.web_density(hd * 2, 2.0, true, 1.0, false), 0.5), "web: tablets respect the phone pixel budget")
	_check(is_equal_approx(Graphics.web_density(hd * 3, 3.0, false, 1.0, false), 2.0 / 3.0), "web: a 6K canvas caps the extra detail at 4K")


# Exercise the web viewport arrangement on a headless desktop build.
func _web_post() -> void:
	var view := View3D.new()
	if view._post == null:
		view.remove_child(view.viewport)
		# The dummy renderer cannot compile the web shader's texture samplers.
		var saved := View3D._post_shader
		View3D._post_shader = Shader.new()
		View3D._post_shader.code = "shader_type canvas_item; uniform bool blur; uniform bool fxaa;"
		view._build_post()
		View3D._post_shader = saved
	get_root().add_child(view)
	view._blur_on = true
	view._apply_post()
	_check(view._rect.material == view._post_rect.material and view._rect.texture == view.viewport.get_texture(), "web: native resolution runs the shader on the final picture")
	_check(view._post.size == View3D.POST_IDLE, "web: no full-size intermediate at native resolution")
	view.set_output(0.75)
	_check(view._rect.material == null and view._rect.texture == view._post.get_texture(), "web: lower resolution applies the shader before upscaling")
	_check(view._post.size == view.viewport.size and view._post.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "web: intermediate matches the rendered pixels")
	view.set_output(1.0)
	_check(view._rect.material != null and view._post.size == View3D.POST_IDLE, "web: recovery releases the intermediate again")
	view._blur_on = false
	view._apply_post()
	_check(view._rect.material == null and view._rect.texture == view.viewport.get_texture(), "web: disabling effects removes the shader")
	view.free()
