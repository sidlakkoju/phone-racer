class_name SettingsPanel
extends MenuDraw

const ROWS := ["graphics", "lighting", "units", "tuning", "back"]
const DESKTOP_ROWS := ["graphics", "native_resolution", "lighting", "units", "tuning", "back"]
const MOBILE_ROWS := ["graphics", "frame_rate", "lighting", "units", "tuning", "back"]
const RATES := [60, 120]
const WIDTH := 620.0

var drive: DriveScene
var focus := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func rows() -> Array:
	if Graphics.web():
		# The page can pace to 60 or 120 only on a fast display.
		var list: Array = (MOBILE_ROWS if WebPage.display_hz() > 90 else ROWS).duplicate()
		if MotionBlur.built():
			list.insert(list.find("lighting") + 1, "motion_blur")
		return list
	return MOBILE_ROWS if Graphics.mobile() else DESKTOP_ROWS


func open() -> void:
	focus = 0
	springs.snap("open", 0.0)
	visible = true


func close() -> void:
	visible = false


func _act(row: String, dir: int) -> void:
	match row:
		"graphics":
			drive.menu.set_value("graphics", posmod(drive.menu.graphics_index() + dir, Graphics.tier_count()))
		"lighting":
			drive.menu.set_value("lighting", posmod(drive.menu.lighting_index() + dir, Lighting.count()))
		"native_resolution":
			drive.menu.set_value("native_resolution", not drive.menu.settings().native_resolution)
		"frame_rate":
			drive.menu.set_value("frame_rate", RATES[posmod(_rate_index() + dir, RATES.size())])
		"units":
			drive.menu.step("units", dir)
		"motion_blur":
			drive.menu.set_value("motion_blur", 1 - drive.menu.motion_blur_index())
		"tuning":
			if dir == 0:
				close()
				if drive.menu.active:
					drive.open_menu_tuning()
				else:
					drive.tuning_panel.visible = true
		"back":
			if dir == 0:
				close()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed():
		return
	var key := event as InputEventKey
	match key.physical_keycode:
		KEY_UP:
			focus = posmod(focus - 1, rows().size())
		KEY_DOWN:
			focus = posmod(focus + 1, rows().size())
		KEY_LEFT:
			_act(rows()[focus], -1)
		KEY_RIGHT:
			_act(rows()[focus], 1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_act(rows()[focus], 0 if rows()[focus] in ["tuning", "back"] else 1)
		KEY_ESCAPE, KEY_TAB:
			close()
		_:
			if not key.is_echo():
				return
	get_viewport().set_input_as_handled()


func _draw() -> void:
	_begin()
	var k := spring("open", 1.0, 15.0, 0.75)
	_fade = clampf(k, 0.0, 1.0)
	scrim(0.45)
	_fade = 1.0
	hit(Rect2(Vector2.ZERO, size), func() -> void: pass)
	var pitch := 64.0
	var h := 96.0 + rows().size() * pitch + (20.0 if touch_ui() else 56.0)
	var r := Rect2(Vector2(size.x * 0.5 - WIDTH * 0.5, size.y * 0.5 - h * 0.5), Vector2(WIDTH, h))
	layer(k, Vector2(0, (1.0 - k) * 22.0), 0.95 + 0.05 * k, r.get_center())
	panel(r, 0.76)
	italic(r.position + Vector2(32, 62), "SETTINGS", 39, TEXT, 900)
	var y0 := r.position.y + 92.0
	var x := r.position.x + PAD
	var w := WIDTH - PAD * 2.0
	var fy := spring("focus", y0 + focus * pitch)
	var on_link := String(rows()[focus]) in ["tuning", "back"]
	var link_k := spring("focus_link", 1.0 if on_link else 0.0, 18.0, 0.9)
	pill(Rect2(Vector2(x, fy), Vector2(w, 54)), Color(1, 1, 1, lerpf(0.09, 1.0, link_k)))
	for i in rows().size():
		var row_key: String = rows()[i]
		var rr := Rect2(Vector2(x, y0 + i * pitch), Vector2(w, 54))
		var on := clampf(1.0 - absf(fy - rr.position.y) / pitch, 0.0, 1.0)
		var focused := focus == i
		match row_key:
			"graphics":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "Graphics", DIM.lerp(TEXT, on), 16)
				var labels := []
				for t: String in Graphics.TIERS.slice(0, Graphics.tier_count()):
					labels.append(t.to_upper())
				segmented("graphics", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), labels, drive.menu.graphics_index(), _set_row.bind("graphics", i), [], 13)
			"native_resolution":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "3D resolution", DIM.lerp(TEXT, on), 16)
				segmented("native_resolution", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), ["PRESET", "NATIVE"], int(drive.menu.settings().native_resolution), _set_row.bind("native_resolution", i), [], 13)
			"frame_rate":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "Frame rate", DIM.lerp(TEXT, on), 16)
				segmented("frame_rate", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), ["60 FPS", "120 FPS"], _rate_index(), _set_rate.bind(i), [], 13)
			"lighting":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "Lighting", DIM.lerp(TEXT, on), 16)
				segmented("lighting", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), LIGHT_NAMES, drive.menu.lighting_index(), _set_row.bind("lighting", i), LIGHT_PILL, 13)
			"units":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "Speed", DIM.lerp(TEXT, on), 16)
				segmented("units", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), SpeedUnits.NAMES, drive.menu.units_index(), _set_row.bind("units", i), [], 13)
			"motion_blur":
				hit(rr, func() -> void: focus = i)
				caps(Vector2(rr.position.x + 16, rr.get_center().y + 6), "Motion blur", DIM.lerp(TEXT, on), 16)
				segmented("motion_blur", Rect2(Vector2(rr.end.x - 360, rr.position.y + 3), Vector2(356, 48)), ["OFF", "ON"], drive.menu.motion_blur_index(), _set_row.bind("motion_blur", i), [], 13)
			"tuning":
				_link(rr, "Advanced tuning", "Car setup, steering and race sliders", on * link_k, focused, _act.bind(row_key, 0), i)
			"back":
				_link(rr, "Back", "", on * link_k, focused, _act.bind(row_key, 0), i)
	if not touch_ui():
		caps(Vector2(r.position.x + 32, r.end.y - 26), "↑↓ select   ←→ change   ⏎ open   esc close", Color(1, 1, 1, 0.55), 13)
	end_layer()


func _set_row(j: int, key: String, i: int) -> void:
	focus = i
	drive.menu.set_value(key, j)


func _link(r: Rect2, title: String, detail: String, on: float, _focused: bool, action: Callable, i: int) -> void:
	var over := hit(r, action, "link:%s" % title)
	if over and focus != i:
		focus = i
	var col := Color(0.9, 0.9, 0.9).lerp(Graphite.INK, on)
	caps(Vector2(r.position.x + 16, r.get_center().y + 6), title, col, 16)
	if detail != "":
		label_r(Vector2(r.end.x - 48, r.get_center().y + 6), detail, 14, Graphite.MUTED.lerp(Color(0.25, 0.25, 0.25), on))
	label_c(Vector2(r.end.x - 24, r.get_center().y + 7), "›", 22, col, 700)


func _rate_index() -> int:
	return 1 if roundi(drive.race.settings.frame_rate) >= 120 else 0


func _set_rate(j: int, i: int) -> void:
	focus = i
	drive.menu.set_value("frame_rate", RATES[j])
