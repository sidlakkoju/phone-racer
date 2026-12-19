extends SceneTree
## Run headless for the fallback, or on Vulkan with GFX_TIER=rt to exercise
## the desktop compositor when switching between Max and Ultra RT.

var failures := 0
var drive: DriveScene


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	# Give an explicit RT override a conflicting save to prove it takes effect.
	drive.carried_settings.graphics = 0 if Graphics.env("GFX_TIER") == "rt" else 4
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
	var rt := top == 4
	var base := 2 if Graphics.mobile() else 3
	_check(Graphics.TIERS == ["low", "medium", "default", "max"], "Existing save and controller indices stay fixed")
	if DisplayServer.get_name() == "headless" or Graphics.web() or Graphics.mobile() or Engine.get_version_info().hex < 0x040800:
		_check(top == base, "Unsupported renderer keeps its existing highest tier")
	if not Graphics.env_tier_set() or Graphics.env("GFX_TIER") == "rt":
		_check(Graphics.tier_index() == top and drive.menu.graphics_index() == top, "Ultra RT saved setting or override selects the highest supported tier")
	drive.menu.set_value("graphics", base)
	await process_frame
	var previous := drive._desktop
	_check(not Graphics.ray_traced(), "Existing tiers stay on the original renderer")
	drive.menu.set_value("graphics", 4)
	await process_frame
	_check(Graphics.tier_index() == top and Graphics.ray_traced() == rt and Graphics.settings.rt == rt, "Selection and active renderer agree")
	_check(Graphics.tier == Graphics.TIERS[base] and drive.menu.state().graphics == base, "Base quality and phone catalog stay in sync")
	if rt:
		_check(not is_instance_valid(previous) and drive._desktop != null and drive._desktop.rays != null, "Ultra RT replaces the desktop passes")
		previous = drive._desktop
		drive.settings_panel._act("graphics", -1)
		await process_frame
		_check(not Graphics.ray_traced() and not is_instance_valid(previous) and drive._desktop.rays == null, "Returning to Max releases Ultra RT")
		drive.settings_panel._act("graphics", 1)
		await process_frame
		_check(Graphics.ray_traced(), "Ultra RT can be reselected from Max")
	drive.settings_panel._act("graphics", 1)
	_check(Graphics.tier == "low" and not Graphics.ray_traced() and drive._desktop == null, "Cycling past the last tier restores Low")
	print("rt_tier_test: %d failures" % failures)
	quit(1 if failures else 0)
