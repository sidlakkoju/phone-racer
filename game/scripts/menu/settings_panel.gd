class_name SettingsPanel
extends MenuDraw

const ROWS := ["graphics", "lighting", "tuning", "back"]
const WIDTH := 520.0

var drive: DriveScene
var focus := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open() -> void:
	focus = 0
	visible = true


func close() -> void:
	visible = false


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _act(row: String, dir: int) -> void:
	match row:
		"graphics":
			drive.menu.set_value("graphics", posmod(drive.menu.graphics_index() + dir, Graphics.TIERS.size()))
		"lighting":
			drive.menu.set_value("lighting", posmod(drive.menu.lighting_index() + dir, Lighting.count()))
		"tuning":
			if dir == 0:
				close()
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
			focus = posmod(focus - 1, ROWS.size())
		KEY_DOWN:
			focus = posmod(focus + 1, ROWS.size())
		KEY_LEFT:
			_act(ROWS[focus], -1)
		KEY_RIGHT:
			_act(ROWS[focus], 1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_act(ROWS[focus], 0 if ROWS[focus] in ["tuning", "back"] else 1)
		KEY_ESCAPE, KEY_TAB:
			close()
		_:
			if not key.is_echo():
				return
	get_viewport().set_input_as_handled()


func _draw() -> void:
	_begin()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
	var h := 96.0 + ROWS.size() * 62.0 + 30.0
	var r := Rect2(Vector2(size.x * 0.5 - WIDTH * 0.5, size.y * 0.5 - h * 0.5), Vector2(WIDTH, h))
	hit(Rect2(Vector2.ZERO, size), func() -> void: pass)
	panel(r, Color(0.03, 0.035, 0.05, 0.92))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 4)), ACCENT)
	label(r.position + Vector2(28, 56), "SETTINGS", 30, TEXT, 850)
	var y := r.position.y + 90.0
	for i in ROWS.size():
		var row: String = ROWS[i]
		var rr := Rect2(Vector2(r.position.x + 24, y), Vector2(WIDTH - 48, 52))
		var on := focus == i
		var set_focus := func() -> void: focus = i
		match row:
			"graphics":
				stepper(rr, "Graphics", String(Graphics.TIERS[drive.menu.graphics_index()]).capitalize(), on, _act.bind(row, -1), _act.bind(row, 1), set_focus)
			"lighting":
				stepper(rr, "Lighting", Lighting.preset_title(drive.menu.lighting_index()), on, _act.bind(row, -1), _act.bind(row, 1), set_focus)
			"tuning":
				_link(rr, "Advanced tuning", "Car setup, steering and race sliders", on, _act.bind(row, 0))
			"back":
				_link(rr, "Back", "", on, _act.bind(row, 0))
		y += 62.0
	label(Vector2(r.position.x + 28, r.end.y - 16), "↑↓ select   ←→ change   Enter open   Esc close", 13, FAINT)


func _link(r: Rect2, title: String, detail: String, focused: bool, action: Callable) -> void:
	var over := hit(r, action)
	draw_rect(r, ROW_ON if focused or over else ROW)
	if focused:
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
	caps(Vector2(r.position.x + 18, r.get_center().y + 5), title, TEXT if focused else DIM, 13)
	if detail != "":
		label_r(Vector2(r.end.x - 40, r.get_center().y + 5), detail, 13, FAINT)
	label_c(Vector2(r.end.x - 20, r.get_center().y + 7), "›", 22, ACCENT if focused or over else DIM, 700)
