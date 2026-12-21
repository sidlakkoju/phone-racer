extends SceneTree
## Run tools/dlss/run.sh native --windowed --resolution 1920x1080 --fixed-fps 60
## --script res://tools/desktop/graphics_panel_test.gd on an RTX GPU with 2× support.

const GraphicsPanel := preload("graphics_panel.gd")
const BOTH := GraphicsPanel.SR | GraphicsPanel.FG

var drive: DriveScene
var panel: GraphicsPanel
var counter_drawn := false
var failures := 0
var shots := OS.get_environment("DLSS_SHOTS")


func _initialize() -> void:
	if not ClassDB.class_has_method(&"RenderingDevice", &"racer_dlss_status") or DisplayServer.get_name() == "headless":
		push_error("Requires a window and the experimental DLSS player")
		quit(1)
		return
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	drive.carried_settings = RaceSettings.new()
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _frames(count := 24, shot := "") -> void:
	for i in count:
		await RenderingServer.frame_post_draw
	if not shot.is_empty() and not shots.is_empty():
		var path := shots.path_join(shot + ".png")
		_check(root.get_texture().get_image().save_png(path) == OK, "Saved " + path)


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		root.push_input(e, true)


func _step(row: int, arrow: Key) -> void:
	var direction := KEY_DOWN if row > panel.focus else KEY_UP
	for i in absi(row - panel.focus):
		_key(direction)
	_key(arrow)


func _click_graphics() -> void:
	for hit: Array in drive.settings_panel._hits:
		if hit[2] == "link:Graphics":
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.position = (hit[0] as Rect2).get_center()
				e.pressed = down
				root.push_input(e, true)
			return
	_check(false, "Graphics link in Settings")


# Verify dispatch and presentation, not just the selected options.
func _mode(label: String, flags: int, native := false) -> void:
	var status: Dictionary = ClassDB.class_call_static(&"RenderingDevice", &"racer_dlss_status")
	var vp := drive.view_3d()
	_check(vp.size == DisplayServer.window_get_size(), label + " output matches the window")
	var scale := 1.0 if native else 2.0 / 3.0
	_check(status.requested == flags and status.active == flags, "%s NGX %s" % [label, status])
	_check(is_equal_approx(vp.scaling_3d_scale, scale) and vp.use_taa == native and
			(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2) != native, label + " viewport")
	if Graphics.path_traced():
		var internal: Vector2i = drive._desktop.rays.effect.last_size
		var expected := Vector2(DisplayServer.window_get_size()) * scale
		_check(Vector2(internal).distance_to(expected) < 1.5, "%s internal size %s" % [label, internal])


func _pause_for_graphics() -> void:
	drive.time.pause()
	await _frames(4)
	_check(not panel.counter.is_visible_in_tree(), "FPS counter hides on pause")
	_check(panel.counter.samples == null, "Paused frames excluded from FPS history")
	drive.pause_menu.choose("settings")
	await _frames(4)
	_key(KEY_ENTER)
	await _frames(12)
	_check(panel.visible and drive.time.paused, "Graphics opens during pause")


func _resume() -> void:
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await _frames(4)
	_check(drive.pause_menu.visible, "Back to pause menu")
	drive.pause_menu.choose("resume")
	await _frames(32)
	_check(not drive.time.paused and drive.place == "track", "Free Drive resumes")


func _run() -> void:
	await _frames(30)
	_key(KEY_TAB)
	await _frames(36, "settings")
	var settings := drive.settings_panel
	_check(settings.visible, "Tab opens Settings")
	_click_graphics()
	await _frames(36, "graphics-native")
	panel = settings.graphics_panel as GraphicsPanel
	_check(panel != null and panel.visible, "Click opens Graphics")
	if not panel or not panel.visible:
		quit(1)
		return

	_mode("Native TAA", 0, true)
	_check(panel._selected(GraphicsPanel.COUNTER, panel._status()) == 0, "FPS counter defaults off")
	_step(GraphicsPanel.COUNTER, KEY_RIGHT)
	await _frames(36, "fps-settings")
	_check(panel._selected(GraphicsPanel.COUNTER, panel._status()) == 1, "FPS counter enabled")
	_check(not panel.counter.is_visible_in_tree(), "FPS counter stays hidden in settings")

	var sync := DisplayServer.window_get_vsync_mode()
	_step(GraphicsPanel.VSYNC, KEY_LEFT)
	await _frames()
	_check(DisplayServer.window_get_vsync_mode() != sync, "VSync switches")
	_step(GraphicsPanel.VSYNC, KEY_RIGHT)
	var cap := Engine.max_fps
	_step(GraphicsPanel.LIMIT, KEY_RIGHT)
	_check(Engine.max_fps != cap, "FPS cap changes")
	_step(GraphicsPanel.LIMIT, KEY_LEFT)

	_step(GraphicsPanel.UPSCALING, KEY_LEFT)
	await _frames(36, "graphics-dlss")
	_mode("DLSS Quality", GraphicsPanel.SR)
	_step(GraphicsPanel.GENERATION, KEY_RIGHT)
	await _frames(36, "graphics-2x")
	_mode("DLSS + 2×", BOTH)
	_step(GraphicsPanel.UPSCALING, KEY_LEFT)
	await _frames(36, "graphics-fsr2-2x")
	_mode("FSR 2 + 2×", GraphicsPanel.FG)
	_step(GraphicsPanel.UPSCALING, KEY_LEFT)
	await _frames()
	_mode("Native clears generation", 0, true)
	_step(GraphicsPanel.UPSCALING, KEY_LEFT)
	_step(GraphicsPanel.GENERATION, KEY_RIGHT)
	await _frames()
	_mode("DLSS + 2× restored", BOTH)

	var size := DisplayServer.window_get_size()
	_step(GraphicsPanel.RESOLUTION, KEY_LEFT)
	await _frames()
	var smaller := DisplayServer.window_get_size()
	_check(smaller.x * smaller.y < size.x * size.y, "Fewer output pixels")
	_mode("After resize", BOTH)
	_step(GraphicsPanel.RESOLUTION, KEY_RIGHT)
	await _frames()
	_check(DisplayServer.window_get_size() == size, "Original resolution restored")
	var preset := Graphics.tier_index()
	_step(GraphicsPanel.PRESET, KEY_LEFT)
	await _frames()
	_check(Graphics.tier_index() != preset, "Quality preset changes")
	_mode("After preset change", BOTH)
	_step(GraphicsPanel.PRESET, KEY_RIGHT)
	_step(GraphicsPanel.GENERATION, KEY_LEFT)
	await _frames()
	_mode("Generation disabled independently", GraphicsPanel.SR)

	_key(KEY_ESCAPE)
	await _frames(3)
	_check(settings.visible and not panel.visible, "Esc returns to Settings")
	_key(KEY_ESCAPE)
	await _frames(3)
	_check(not settings.visible and drive.menu.screen == "car", "Esc returns to the car")
	_check(not panel.counter.is_visible_in_tree(), "FPS counter stays hidden in the car menu")

	panel.counter.draw.connect(func() -> void: counter_drawn = true, CONNECT_ONE_SHOT)
	drive.menu.set_value("mode", "free")
	drive.menu.start()
	await _frames(60)
	_check(counter_drawn and panel.counter.is_visible_in_tree(), "FPS counter draws in Free Drive")
	_check(panel.counter.samples != null and panel.counter.samples.output == 0, "No FG OUT with generation off")
	await _pause_for_graphics()
	_step(GraphicsPanel.GENERATION, KEY_RIGHT)
	await _frames()
	_mode("Paused with generation", BOTH)
	_step(GraphicsPanel.DISPLAY, KEY_RIGHT)
	await _frames(50, "graphics-fullscreen")
	_check(panel._fullscreen(), "Fullscreen while paused")
	_mode("Fullscreen", BOTH)
	await _resume()
	_mode("Driving after resume", BOTH)
	await _frames(120, "fps-driving")
	var rates = panel.counter.samples
	_check(rates != null and rates.output > rates.fps * 1.75 and rates.output < rates.fps * 2.25,
			"Vulkan counts both images of each pair during steady driving")
	_check(panel.counter.is_visible_in_tree(), "FPS counter returns after fullscreen and 2×")
	await _pause_for_graphics()
	_step(GraphicsPanel.COUNTER, KEY_LEFT)
	_check(panel._selected(GraphicsPanel.COUNTER, panel._status()) == 0, "FPS counter disabled")
	await _resume()
	await _frames(8, "fps-off")
	_check(not panel.counter.is_visible_in_tree(), "FPS counter stays off on resume")
	_check(not panel.counter.is_processing(), "No timing work with the counter off")
	print("Graphics panel failures ", failures)
	quit(1 if failures else 0)
