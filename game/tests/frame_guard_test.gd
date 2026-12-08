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
	print("frame_guard_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
