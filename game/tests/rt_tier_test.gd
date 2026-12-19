extends SceneTree
## Run headless for fallback, or on Vulkan with GFX_TIER=rt or GFX_TIER=path
## to exercise the desktop compositor when switching between traced presets.

var failures := 0
var drive: DriveScene


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	# Give an explicit override a conflicting save to prove it takes effect.
	drive.carried_settings.graphics = 0 if Graphics.env("GFX_TIER") in ["rt", "path"] else 5
	drive.carried_settings.lighting = 3
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	var top := Graphics.tier_count() - 1
	var rt := top == 5
	var base := 2 if Graphics.mobile() else 3
	_check(Graphics.TIERS == ["low", "medium", "default", "max"], "Existing save and controller indices stay fixed")
	_check(Graphics.tier_name(4) == "rt" and Graphics.tier_name(5) == "path", "Path follows the existing Ultra RT index")
	if DisplayServer.get_name() == "headless" or Graphics.web() or Graphics.mobile() or Engine.get_version_info().hex < 0x040800:
		_check(top == base, "Unsupported renderer keeps its existing highest tier")
	var override := Graphics.env("GFX_TIER")
	if not Graphics.env_tier_set() or override in ["rt", "path"]:
		var expected := mini(4, top) if override == "rt" else top
		_check(Graphics.tier_index() == expected and drive.menu.graphics_index() == expected, "Saved Path or tier override respects the device limit")
		_check(Graphics.path_traced() == (expected == 5), "Only Path enables path tracing at startup")
	drive.menu.set_value("graphics", base)
	await process_frame
	var previous := drive._desktop
	_check(not Graphics.ray_traced() and not Graphics.path_traced(), "Existing tiers stay on the original renderer")
	drive.menu.set_value("graphics", 4)
	await process_frame
	_check(Graphics.tier_index() == mini(4, top) and Graphics.ray_traced() == rt and Graphics.settings.rt == rt and not Graphics.path_traced(), "Ultra RT stays separate from Path")
	_check(Graphics.tier == Graphics.TIERS[base] and drive.menu.state().graphics == base, "Base quality and phone catalog stay in sync")
	if rt:
		_check(not is_instance_valid(previous) and drive._desktop != null and drive._desktop.rays != null, "Ultra RT replaces the desktop passes")
	previous = drive._desktop
	drive.menu.set_value("graphics", 5)
	await process_frame
	_check(Graphics.tier_index() == top and Graphics.ray_traced() == rt and Graphics.settings.rt == rt and Graphics.path_traced() == rt, "Path follows the ray query capability gate")
	_check(Graphics.tier == Graphics.TIERS[base] and drive.menu.state().graphics == base, "Path keeps the phone catalog in bounds")
	if rt:
		_check(not is_instance_valid(previous) and drive._desktop.rays != null, "Path replaces the Ultra RT compositor")
		previous = drive._desktop
		drive.settings_panel._act("graphics", -1)
		await process_frame
		_check(not is_instance_valid(previous) and drive._desktop.rays != null and Graphics.ray_traced() and not Graphics.path_traced(), "Ultra RT replaces the Path compositor")
		previous = drive._desktop
		drive.settings_panel._act("graphics", -1)
		await process_frame
		_check(not Graphics.ray_traced() and not is_instance_valid(previous) and drive._desktop.rays == null, "Returning to Max releases Ultra RT")
		drive.settings_panel._act("graphics", 1)
		await process_frame
		_check(Graphics.ray_traced() and not Graphics.path_traced(), "Ultra RT can be reselected from Max")
		drive.settings_panel._act("graphics", 1)
		await process_frame
		_check(Graphics.path_traced(), "Path can be reselected from Ultra RT")
	else:
		_check(not Graphics.use_tier("path") and not Graphics.use_tier("rt"), "Unavailable tier names keep the highest supported tier active")
	drive.settings_panel._act("graphics", 1)
	_check(Graphics.tier == "low" and not Graphics.ray_traced() and not Graphics.path_traced() and drive._desktop == null, "Cycling past the last tier restores Low")
	print("rt_tier_test: %d failures" % failures)
	quit(1 if failures else 0)
