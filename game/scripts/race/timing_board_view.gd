class_name TimingBoardView
extends Control

const AMBER := Color(1.0, 0.66, 0.04)
const WHITE := Color(0.96, 0.95, 0.9)
const GREEN := Color(0.2, 1.0, 0.32)
const RED := Color(1.0, 0.16, 0.1)
const DIM := Color(0.5, 0.48, 0.44)
const BLACK := Color(0.0, 0.0, 0.0)
const HEADER := 64.0
const ROW_H := 52.0
const ROWS := 6

static var _font: Font

var model := {}


static func font() -> Font:
	if _font != null:
		return _font
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["DIN Alternate", "DIN Condensed", "Arial Narrow", "Helvetica Neue", "Arial"])
	sys.font_weight = 700
	sys.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sys.hinting = TextServer.HINTING_LIGHT
	sys.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	var v := FontVariation.new()
	v.base_font = sys
	v.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
	_font = v
	return _font


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BLACK)
	match model.get("kind", ""):
		"race":
			_draw_race()
		"timing":
			_draw_timing()


func _text(pos: Vector2, s: String, px: int, col: Color) -> void:
	draw_string(font(), pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _text_r(right: Vector2, s: String, px: int, col: Color) -> void:
	var w := font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(font(), right - Vector2(w, 0.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _text_c(centre: Vector2, s: String, px: int, col: Color) -> void:
	var w := font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(font(), centre - Vector2(w * 0.5, 0.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _width(s: String, px: int) -> float:
	return font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _chequer(pos: Vector2, cols: int, rows: int, cell: float) -> void:
	for i in cols:
		for j in rows:
			draw_rect(Rect2(pos + Vector2(i, j) * cell, Vector2(cell, cell)), WHITE if (i + j) % 2 == 0 else Color(0.08, 0.08, 0.08))


func _header_rule() -> void:
	draw_rect(Rect2(0.0, HEADER, size.x, 3.0), AMBER * Color(0.55, 0.55, 0.55))


func _draw_race() -> void:
	var state: String = model.get("state", "")
	if state == "finish":
		_chequer(Vector2(20, 14), 6, 3, 12.0)
		_text(Vector2(106, 50), "FINISH", 42, WHITE)
	else:
		_text(Vector2(20, 50), "LAP", 42, AMBER)
		_text(Vector2(20 + _width("LAP ", 42), 50), "%d / %d" % [model.get("lap", 1), model.get("laps", 1)], 42, WHITE)
	if state == "grid":
		_text_c(Vector2(size.x * 0.5, 50), "GRID", 36, AMBER)
	elif state == "race" and int(model.get("lap", 1)) == int(model.get("laps", 1)):
		_text_c(Vector2(size.x * 0.5, 50), "FINAL LAP", 36, AMBER)
	_text_r(Vector2(size.x - 20, 50), model.get("clock", ""), 42, WHITE)
	_header_rule()
	draw_rect(Rect2(size.x * 0.5 - 1.5, HEADER + 10.0, 3.0, size.y - HEADER - 18.0), AMBER * Color(0.35, 0.35, 0.35))
	var rows: Array = model.get("rows", [])
	for i in mini(rows.size(), ROWS * 2):
		var r: Array = rows[i]
		var x0 := 0.0 if i < ROWS else size.x * 0.5
		var y := HEADER + 8.0 + ROW_H * (i % ROWS)
		var me: bool = r[3]
		var ink := BLACK if me else WHITE
		if me:
			draw_rect(Rect2(x0 + 78, y + 3, size.x * 0.5 - 92, ROW_H - 6), AMBER)
		_text_r(Vector2(x0 + 54, y + 40), "%d" % r[0], 38, WHITE)
		var team: Color = r[4]
		if team.get_luminance() < 0.25:
			team = team.lerp(WHITE, 0.45)
		draw_rect(Rect2(x0 + 64, y + 9, 7, ROW_H - 18), team)
		_text(Vector2(x0 + 88, y + 41), r[1], 40, ink)
		if r[5]:
			_chequer(Vector2(x0 + 182, y + 15), 4, 3, 7.0)
		var gap: String = r[2]
		var gap_col := ink if me else (GREEN if i == 0 else AMBER)
		_text_r(Vector2(x0 + size.x * 0.5 - 20, y + 40), gap, 36, gap_col)


func _draw_timing() -> void:
	_text(Vector2(20, 50), model.get("title", ""), 42, AMBER)
	var lap: int = model.get("lap", 0)
	if lap > 0:
		_text_r(Vector2(size.x - 20, 50), "LAP %d" % lap, 42, WHITE)
	_header_rule()
	var split := 612.0
	draw_rect(Rect2(split - 1.5, HEADER + 10.0, 3.0, size.y - HEADER - 18.0), AMBER * Color(0.35, 0.35, 0.35))
	_text(Vector2(20, 106), "LAP TIME", 28, DIM)
	_text(Vector2(14, 222), model.get("current", ""), 128, WHITE)
	var delta: String = model.get("delta", "")
	_text(Vector2(20, 280), "DELTA", 28, DIM)
	if delta != "":
		_text(Vector2(14, 362), delta, 84, GREEN if delta.begins_with("-") else RED)
	else:
		_text(Vector2(14, 362), "-.--", 84, DIM)
	var x := split + 22.0
	var right := size.x - 20.0
	_text(Vector2(x, 112), "LAST", 30, DIM)
	_text_r(Vector2(right, 112), model.get("last", ""), 42, WHITE)
	_text(Vector2(x, 164), "BEST", 30, DIM)
	_text_r(Vector2(right, 164), model.get("best", ""), 42, GREEN if model.get("has_best", false) else WHITE)
	draw_rect(Rect2(split + 12.0, 180.0, size.x - split - 24.0, 2.0), AMBER * Color(0.35, 0.35, 0.35))
	var recent: Array = model.get("recent", [])
	for i in recent.size():
		var r: Array = recent[i]
		var y := 222.0 + 44.0 * i
		_text(Vector2(x, y), "L%d" % r[0], 32, DIM)
		_text_r(Vector2(right, y), r[1], 36, GREEN if r[2] else WHITE)
