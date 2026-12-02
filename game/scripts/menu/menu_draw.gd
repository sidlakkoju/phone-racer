class_name MenuDraw
extends Control

const ACCENT := Color(1.0, 0.231, 0.188)
const TEXT := Color(0.96, 0.97, 0.98)
const DIM := Color(0.62, 0.65, 0.7)
const FAINT := Color(0.42, 0.44, 0.48)
const PANEL := Color(0.035, 0.04, 0.055, 0.78)
const PANEL_SOFT := Color(0.035, 0.04, 0.055, 0.55)
const ROW := Color(1, 1, 1, 0.06)
const ROW_ON := Color(1, 1, 1, 0.13)
const GOOD := Color(0.35, 0.85, 0.5)
const FONTS := ["SF Pro Display", "SF Pro Text", "Helvetica Neue", "Helvetica", "Arial"]

static var _bold: Font
static var _heavy: Font
static var _regular: Font

var hover := Vector2(-1, -1)
var _hits: Array = []


static func font(weight: int) -> Font:
	if _regular == null:
		_regular = _system(500)
		_bold = _system(700)
		_heavy = _system(850)
	if weight >= 800:
		return _heavy
	if weight >= 600:
		return _bold
	return _regular


static func _system(weight: int) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(FONTS)
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f


func _begin() -> void:
	_hits.clear()


func hit(r: Rect2, action: Callable) -> bool:
	_hits.append([r, action])
	return r.has_point(hover)


func click_at(p: Vector2) -> bool:
	for i in range(_hits.size() - 1, -1, -1):
		var h: Array = _hits[i]
		if (h[0] as Rect2).has_point(p):
			(h[1] as Callable).call()
			return true
	return false


func over_hit(p: Vector2) -> bool:
	for h: Array in _hits:
		if (h[0] as Rect2).has_point(p):
			return true
	return false


func text_width(s: String, size: int, weight := 500) -> float:
	return font(weight).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func label(pos: Vector2, s: String, size: int, color: Color, weight := 500, max_w := -1.0) -> void:
	draw_string(font(weight), pos, s, HORIZONTAL_ALIGNMENT_LEFT, max_w, size, color, TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL)


func label_c(pos: Vector2, s: String, size: int, color: Color, weight := 500) -> void:
	label(pos - Vector2(text_width(s, size, weight) * 0.5, 0), s, size, color, weight)


func label_r(pos: Vector2, s: String, size: int, color: Color, weight := 500) -> void:
	label(pos - Vector2(text_width(s, size, weight), 0), s, size, color, weight)


func caps(pos: Vector2, s: String, color := DIM, size := 13) -> void:
	label(pos, s.to_upper(), size, color, 700)


func panel(r: Rect2, color := PANEL) -> void:
	draw_rect(r, color)


func button(r: Rect2, text: String, action: Callable, primary := false, enabled := true) -> void:
	var over := hit(r, action) and enabled
	var bg := ACCENT if primary else Color(1, 1, 1, 0.08)
	if not enabled:
		bg = Color(1, 1, 1, 0.04)
	elif over:
		bg = bg.lightened(0.12) if primary else Color(1, 1, 1, 0.16)
	draw_rect(r, bg)
	if not primary and enabled:
		draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)
	var size := 18 if r.size.y >= 48 else 15
	label_c(Vector2(r.get_center().x, r.get_center().y + size * 0.36), text, size, TEXT if enabled else FAINT, 800)


func stepper(r: Rect2, title: String, value: String, focused: bool, on_left: Callable, on_right: Callable, on_focus: Callable) -> void:
	hit(r, on_focus)
	draw_rect(r, ROW_ON if focused else ROW)
	if focused:
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
	caps(Vector2(r.position.x + 18, r.get_center().y + 5), title, TEXT if focused else DIM, 13)
	var arrow := 34.0
	var right := Rect2(Vector2(r.end.x - arrow - 6, r.position.y), Vector2(arrow, r.size.y))
	var left := Rect2(Vector2(r.end.x - arrow * 2 - 150, r.position.y), Vector2(arrow, r.size.y))
	var l_over := hit(left, on_left)
	var r_over := hit(right, on_right)
	label_c(Vector2(left.get_center().x, r.get_center().y + 7), "‹", 22, ACCENT if l_over else (TEXT if focused else DIM), 700)
	label_c(Vector2(right.get_center().x, r.get_center().y + 7), "›", 22, ACCENT if r_over else (TEXT if focused else DIM), 700)
	label_c(Vector2((left.end.x + right.position.x) * 0.5, r.get_center().y + 7), value, 18, TEXT, 700)


func _gui_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		hover = mb.position
		if click_at(mb.position):
			accept_event()
