extends MenuDraw
## Desktop only. Read presentation state back from the window and the renderer.
## The launcher picks the initial configuration, changes here apply immediately.

enum { DISPLAY, RESOLUTION, VSYNC, LIMIT, COUNTER, PRESET, UPSCALING, GENERATION, BACK }
const SR := 1
const FG := 2
const TITLES := ["Display mode", "Resolution", "VSync", "Frame limit", "FPS counter", "Quality", "Upscaling", "Frame generation"]
const PITCH := 56.0
const PANEL := Vector2(1136, 750)

# Keep the user's choice across track changes without saving to disk.
static var _show_counter := false
var counter := preload("fps_counter.gd").new()
var drive: DriveScene
var focus := DISPLAY
var _player := ClassDB.class_has_method(&"RenderingDevice", &"racer_dlss_status")
var _tiers := []
var _limits := [0, 60, 90, 120, 144, 165]
var _limit_labels := []


func _init(scene: DriveScene) -> void:
	super()
	drive = scene


func _ready() -> void:
	# A packaged player on unsupported hardware still offers preset/native.
	if _player and not _status().available:
		_player = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()
	counter.name = "FpsCounter"
	counter.drive = drive
	counter.presentation_status = _status
	drive.hud.add_child(counter)
	counter.set_enabled(_show_counter)
	# Keep custom --max-fps values selectable throughout an A/B comparison.
	if Engine.max_fps not in _limits:
		_limits.append(Engine.max_fps)
		_limits.sort()
	for limit in _limits:
		_limit_labels.append("NO CAP" if limit == 0 else str(limit))
	for index in Graphics.tier_count():
		var tier := Graphics.tier_name(index)
		_tiers.append("ULTRA RT" if tier == "rt" else tier.to_upper())


func open() -> void:
	focus = DISPLAY
	springs.snap("open", 0.0)
	show()


func _status() -> Dictionary:
	if _player:
		return ClassDB.class_call_static(&"RenderingDevice", &"racer_dlss_status")
	return {"available": 0, "requested": 0, "active": 0}


func _fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


func _resolution_list() -> Array[Vector2i]:
	var screen := DisplayServer.screen_get_usable_rect(get_window().current_screen)
	var sizes: Array[Vector2i] = [get_window().size]
	# Include the display's own aspect ratio alongside standard 16:9 sizes.
	var monitor := DisplayServer.screen_get_size(get_window().current_screen)
	for h in [540, 720, 900, 1080, 1440, 1800, 2160]:
		for aspect in [16.0 / 9.0, float(monitor.x) / monitor.y]:
			var candidate := Vector2i(2 * roundi(h * aspect / 2), h)
			if candidate.x <= screen.size.x and candidate.y <= screen.size.y and candidate not in sizes:
				sizes.append(candidate)
	sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x * a.y < b.x * b.y)
	return sizes


func _choices(row_id: int, state: Dictionary) -> Array:
	match row_id:
		DISPLAY:
			return ["WINDOWED", "FULLSCREEN"]
		VSYNC, COUNTER:
			return ["OFF", "ON"]
		LIMIT:
			return _limit_labels
		PRESET:
			return _tiers
		UPSCALING:
			if not _player:
				return ["PRESET", "NATIVE"]
			return ["NATIVE TAA", "FSR 2", "DLSS QUALITY"] if state.available & SR else ["NATIVE TAA", "FSR 2"]
		GENERATION:
			if state.available & FG and _selected(UPSCALING, state) != 0:
				return ["OFF", "2×"]
	return []


func _selected(row_id: int, state: Dictionary) -> int:
	match row_id:
		DISPLAY:
			return int(_fullscreen())
		VSYNC:
			return int(DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED)
		LIMIT:
			return _limits.find(Engine.max_fps)
		COUNTER:
			return int(_show_counter)
		PRESET:
			return drive.menu.graphics_index()
		UPSCALING:
			if not _player:
				return int(drive.menu.settings().native_resolution)
			if drive.view_3d().scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2:
				return 0
			return 2 if state.requested & state.available & SR else 1
		GENERATION:
			return int(bool(state.requested & FG))
	return 0


func _step(row_id: int, direction: int) -> void:
	if row_id == RESOLUTION:
		if not _fullscreen():
			focus = RESOLUTION
			var sizes := _resolution_list()
			var window := get_window()
			var screen := DisplayServer.screen_get_usable_rect(window.current_screen)
			var target := sizes[posmod(sizes.find(window.size) + direction, sizes.size())]
			window.mode = Window.MODE_WINDOWED
			window.size = target
			window.position = screen.get_center() - target / 2
		return
	var state := _status()
	var labels := _choices(row_id, state)
	if not labels.is_empty():
		_select(posmod(_selected(row_id, state) + direction, labels.size()), row_id)


func _select(index: int, row_id: int) -> void:
	focus = row_id
	var state := _status()
	# Selecting the visible fallback acknowledges a failed request. Don't
	# carry unavailable features forward when the other toggle changes.
	var supported: int = state.requested & state.available
	var acknowledge: bool = row_id in [UPSCALING, GENERATION] and supported != state.requested
	if not acknowledge and index == _selected(row_id, state):
		return
	match row_id:
		DISPLAY:
			get_window().mode = Window.MODE_FULLSCREEN if index else Window.MODE_WINDOWED
		VSYNC:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if index else DisplayServer.VSYNC_DISABLED)
		LIMIT:
			Engine.max_fps = _limits[index]
		COUNTER:
			_show_counter = index == 1
			counter.set_enabled(_show_counter)
		PRESET:
			drive.menu.set_value("graphics", index)
		UPSCALING:
			if not _player:
				drive.menu.set_value("native_resolution", index)
				return
			# Both temporal upscalers supply the depth and motion used by 2×.
			var flags := supported & FG if index != 0 else 0
			if index == 2:
				flags |= SR
			ClassDB.class_call_static(&"RenderingDevice", &"racer_set_dlss", flags)
			Graphics.set_desktop_upscaling(drive.view_3d(), index != 0)
		GENERATION:
			var flags := (supported & SR) | (FG if index else 0)
			ClassDB.class_call_static(&"RenderingDevice", &"racer_set_dlss", flags)


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed():
		return
	var key := event as InputEventKey
	match key.physical_keycode:
		KEY_UP, KEY_DOWN:
			focus = posmod(focus + (1 if key.physical_keycode == KEY_DOWN else -1), BACK + 1)
		KEY_LEFT, KEY_RIGHT:
			if not key.is_echo():
				_step(focus, 1 if key.physical_keycode == KEY_RIGHT else -1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not key.is_echo():
				if focus == BACK:
					hide()
				else:
					_step(focus, 1)
		KEY_ESCAPE, KEY_TAB:
			hide()
		_:
			return
	get_viewport().set_input_as_handled()


func _pixels(v: Vector2i) -> String:
	return "%d × %d" % [v.x, v.y]


func _disabled_reason(state: Dictionary) -> String:
	if not _player:
		return "Requires the DLSS player"
	if not (state.available & FG):
		return "Unavailable on this device"
	return "Choose FSR 2 or DLSS first" if state.available & SR else "Choose FSR 2 first"


func _draw_options(r: Rect2, row_id: int, state: Dictionary) -> void:
	var title: String = TITLES[row_id]
	if row_id == UPSCALING and not _player:
		title = "3D resolution"
	if focus == row_id:
		pill(r, Color(1, 1, 1, 0.09))
		pill(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
	if row_id == RESOLUTION and not _fullscreen():
		stepper(r.grow_individual(0, 0, -117, 0), title, _pixels(get_window().size), focus == row_id,
			_step.bind(row_id, -1), _step.bind(row_id, 1), func() -> void: focus = row_id)
		return
	hit(r, func() -> void: focus = row_id)
	var left := Vector2(r.position.x + 16, r.get_center().y + 6)
	caps(left, title, TEXT if focus == row_id else DIM, 16)
	var choices := _choices(row_id, state)
	if choices.is_empty():
		var value := _pixels(get_window().size) + "   ·   Display native" if row_id == RESOLUTION else _disabled_reason(state)
		label_r(Vector2(r.end.x - 16, left.y), value, 15, DIM)
		return
	var w := 524 if row_id == PRESET or choices.size() > 6 else 452
	var control := Rect2(r.end.x - w - 4, r.position.y + 3, w, 46)
	segmented(title, control, choices, _selected(row_id, state), _select.bind(row_id), [], 13 if row_id == PRESET else 14)


func _hint() -> Array:
	match focus:
		DISPLAY, RESOLUTION:
			return ["Fullscreen uses the display's", "native size. Choose Windowed", "to change the output size."]
		VSYNC:
			return ["Sync presentation to your", "display. Recommended with", "2× frame generation."]
		LIMIT:
			return ["Caps rendered frames per", "second. Extra frames from", "2× are outside this limit."]
		COUNTER:
			return ["FPS, AVG and 1% low count", "renders. FG OUT counts all", "frames sent per second."]
		PRESET:
			return ["Controls lighting, shadows", "and scene detail. Higher", "quality costs more GPU time."]
		UPSCALING:
			if _player:
				return ["FSR 2 and DLSS Quality use", "the same input size. Native", "TAA uses every output pixel."]
			return ["Native renders the world at", "full size. Preset follows", "the selected quality level."]
		GENERATION:
			return ["With VSync, 2× limits FPS", "to half the refresh rate.", "Steering may feel slower."]
	return ["Changes apply immediately.", "Esc returns to Settings."]


func _readout(at: Vector2, state: Dictionary) -> void:
	var vp := drive.view_3d()
	var output := get_window().size
	var source := Vector2i(Vector2(vp.size) * vp.scaling_3d_scale)
	var temporal := vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2
	var method := "DLSS Quality" if state.active & SR else ("FSR 2" if temporal else "Native TAA")
	if not _player:
		method = "Native" if is_equal_approx(vp.scaling_3d_scale, 1.0) else "Preset"
	var generating := bool(state.active & FG)
	var x := at.x + 24
	var end := at.x + 310
	draw_rect(Rect2(at, Vector2(334, 506)), a(Color(1, 1, 1, 0.045)))
	caps(Vector2(x, at.y + 38), "Live output", TEXT, 16)
	var fps := str(roundi(Engine.get_frames_per_second()))
	heading(Vector2(x, at.y + 105), fps, 52)
	caps_r(Vector2(end, at.y + 103), "Rendered fps", DIM, 14)
	data_row(x, end, at.y + 147, "Render", _pixels(source), TEXT, 15)
	data_row(x, end, at.y + 180, "Output", _pixels(output), TEXT, 15)
	data_row(x, end, at.y + 213, "Scaling", method, ACCENT if state.requested & SR and not (state.active & SR) else TEXT, 15)
	data_row(x, end, at.y + 246, "Frame gen", "2× active" if generating else "Off", GOOD if generating else (ACCENT if state.requested & FG else TEXT), 15)
	draw_line(Vector2(x, at.y + 273), Vector2(end, at.y + 273), a(Graphite.LEADER))
	var title: String = TITLES[focus] if focus != BACK else "Settings"
	if focus == UPSCALING and not _player:
		title = "3D resolution"
	var text := _hint()
	if state.requested & ~state.available:
		text = ["Requested effect unavailable.", "Live output shows which", "effects are running."]
	elif state.requested != state.active:
		text = ["Requested effect inactive.", "Check live output after", "the next few frames."]
	caps(Vector2(x, at.y + 308), "Renderer" if state.requested != state.active else title, ACCENT, 14)
	for i in text.size():
		label(Vector2(x, at.y + 342 + i * 23), text[i], 15, Graphite.SOFT)


func _draw() -> void:
	_begin()
	scrim(0.40)
	var origin := (size - PANEL) * 0.5
	var k := spring("open", 1.0, 16.0, 0.85)
	layer(k, origin + Vector2(0, (1.0 - k) * 14))
	panel(Rect2(Vector2.ZERO, PANEL), 0.75)
	heading(Vector2(36, 65), "GRAPHICS", 39)
	caps_r(Vector2(PANEL.x - 36, 61), RenderingServer.get_video_adapter_name(), DIM, 15)
	var state := _status()
	caps(Vector2(42, 123), "Display", ACCENT, 15)
	caps(Vector2(42, 449), "Rendering", ACCENT, 15)
	for i in BACK:
		var y := 139.0 + PITCH * i + (46 if i >= PRESET else 0)
		_draw_options(Rect2(32, y, 700, 52), i, state)
	_readout(Vector2(766, 123), state)
	draw_line(Vector2(36, 650), Vector2(1100, 650), a(Graphite.LEADER))
	button(Rect2(40, 673, 152, 50), "BACK", hide, focus == BACK)
	caps_r(Vector2(1100, 702), "↑↓ select     ←→ change     esc back", DIM, 14)
	end_layer()
