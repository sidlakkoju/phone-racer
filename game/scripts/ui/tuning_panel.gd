class_name TuningPanel
extends Control

const VISIBLE_ROWS := 20
const ROW_H := 34.0
const WIDTH := 560.0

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
	var r := Rect2(Vector2(size.x - WIDTH - 24, 24), Vector2(WIDTH, 96 + VISIBLE_ROWS * ROW_H))
	draw_rect(r, Color(0.05, 0.06, 0.08, 0.9))
	draw_string(_font, r.position + Vector2(20, 36), "Tuning", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
	draw_string(_font, r.position + Vector2(20, 64), "↑↓ select   ←→ adjust (⇧ ×10, ⌥ ×0.1)   ⌫ default   ⏎ save", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.62, 0.65, 0.7))
	var first := clampi(selected - VISIBLE_ROWS / 2, 0, maxi(rows.size() - VISIBLE_ROWS, 0))
	var last_group := ""
	for i in range(first, mini(first + VISIBLE_ROWS, rows.size())):
		var row: Array = rows[i]
		var y := r.position.y + 100 + (i - first) * ROW_H
		if i == selected:
			draw_rect(Rect2(Vector2(r.position.x + 10, y - 24), Vector2(WIDTH - 20, ROW_H)), Color(0.42, 0.66, 1.0, 0.28))
		if row[0] != last_group or i == first:
			draw_string(_font, Vector2(r.position.x + 20, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.42, 0.66, 1.0))
			last_group = row[0]
		var value := schema.value(i)
		var changed := not is_equal_approx(value, schema.default_value(i))
		var color := Color(1, 0.85, 0.4) if changed else Color(0.88, 0.9, 0.93)
		draw_string(_font, Vector2(r.position.x + 140, y), row[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 19, color)
		var text := ("on" if value > 0.5 else "off") if schema.is_toggle(i) else _format(value, float(row[3]))
		draw_string(_font, Vector2(r.end.x - 150, y), text, HORIZONTAL_ALIGNMENT_RIGHT, 130, 19, color)
	if status != "":
		draw_string(_font, Vector2(r.position.x + 20, r.end.y - 12), status, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.35, 0.85, 0.5))


static func _format(value: float, step: float) -> String:
	if step >= 1.0:
		return "%d" % roundi(value)
	if step >= 0.05:
		return "%.2f" % value
	return "%.3f" % value
