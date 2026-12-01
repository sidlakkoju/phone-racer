class_name TuningPanel
extends Control

const VISIBLE_ROWS := 20
const ROW_H := 34.0
const WIDTH := 560.0
const GROUP_SIZE := 16
const NAME_SIZE := 19
const MIN_SIZE := 12
const BOTTOM_CLEARANCE := 132.0
const HELP := "↑↓ select   ←→ adjust (⇧ ×10, ⌥ ×0.1)   ⌫ default   ⏎ save"

var schema: TuningSchema
var selected := 0
var status := ""

var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or schema == null:
		return
	var key := event as InputEventKey
	var count := schema.rows.size()
	match key.physical_keycode:
		KEY_UP:
			selected = wrapi(selected - 1, 0, count)
		KEY_DOWN:
			selected = wrapi(selected + 1, 0, count)
		KEY_LEFT, KEY_RIGHT:
			var scale := 10.0 if key.shift_pressed else (0.1 if key.alt_pressed else 1.0)
			schema.nudge(selected, -1.0 if key.physical_keycode == KEY_LEFT else 1.0, scale)
			status = ""
		KEY_BACKSPACE:
			schema.reset(selected)
			status = ""
		KEY_ENTER, KEY_KP_ENTER:
			status = schema.save()
		_:
			return
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if schema == null:
		return
	var rows := schema.rows
	var width := minf(WIDTH, size.x - 48.0)
	var visible_rows := clampi(int((size.y - BOTTOM_CLEARANCE - 24.0 - 120.0) / ROW_H), 4, VISIBLE_ROWS)
	var r := Rect2(Vector2(size.x - width - 24, 24), Vector2(width, 120 + visible_rows * ROW_H))
	var inner := width - 40.0
	draw_rect(r, Color(0.05, 0.06, 0.08, 0.9))
	draw_string(_font, r.position + Vector2(20, 36), "Tuning", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
	var help_size := _fit_size(HELP, 16, inner)
	draw_string(_font, r.position + Vector2(20, 64), _fit(HELP, help_size, inner), HORIZONTAL_ALIGNMENT_LEFT, -1, help_size, Color(0.62, 0.65, 0.7))
	var group_w := 0.0
	for row: Array in rows:
		group_w = maxf(group_w, _width(row[0], GROUP_SIZE))
	group_w = minf(group_w, inner * 0.4)
	var name_x := r.position.x + 20 + group_w + 16
	var first := clampi(selected - visible_rows / 2, 0, maxi(rows.size() - visible_rows, 0))
	var last_group := ""
	for i in range(first, mini(first + visible_rows, rows.size())):
		var row: Array = rows[i]
		var y := r.position.y + 100 + (i - first) * ROW_H
		if i == selected:
			draw_rect(Rect2(Vector2(r.position.x + 10, y - 24), Vector2(width - 20, ROW_H)), Color(0.42, 0.66, 1.0, 0.28))
		if row[0] != last_group or i == first:
			var group: String = row[0]
			var gs := _fit_size(group, GROUP_SIZE, group_w)
			draw_string(_font, Vector2(r.position.x + 20, y), _fit(group, gs, group_w), HORIZONTAL_ALIGNMENT_LEFT, -1, gs, Color(0.42, 0.66, 1.0))
			last_group = row[0]
		var value := schema.value(i)
		var changed := not is_equal_approx(value, schema.default_value(i))
		var color := Color(1, 0.85, 0.4) if changed else Color(0.88, 0.9, 0.93)
		var text := ("on" if value > 0.5 else "off") if schema.is_toggle(i) else _format(value, float(row[3]))
		var value_w := _width(text, NAME_SIZE)
		draw_string(_font, Vector2(r.end.x - 20 - value_w, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, color)
		var label: String = row[2]
		var label_w := r.end.x - 20 - value_w - 12 - name_x
		var ls := _fit_size(label, NAME_SIZE, label_w)
		draw_string(_font, Vector2(name_x, y), _fit(label, ls, label_w), HORIZONTAL_ALIGNMENT_LEFT, -1, ls, color)
	if status != "":
		draw_string(_font, Vector2(r.position.x + 20, r.end.y - 12), _fit(status, 17, inner), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.35, 0.85, 0.5))


func _width(s: String, font_size: int) -> float:
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func _fit_size(s: String, font_size: int, max_w: float) -> int:
	var fs := font_size
	while fs > MIN_SIZE and _width(s, fs) > max_w:
		fs -= 1
	return fs


func _fit(s: String, font_size: int, max_w: float) -> String:
	if _width(s, font_size) <= max_w:
		return s
	var cut := s
	while cut.length() > 1 and _width(cut + "…", font_size) > max_w:
		cut = cut.left(-1)
	return cut.strip_edges(false, true) + "…"


static func _format(value: float, step: float) -> String:
	if step >= 1.0:
		return "%d" % roundi(value)
	if step >= 0.05:
		return "%.2f" % value
	return "%.3f" % value
