class_name PauseMenu
extends MenuDraw

const WIDTH := 460.0

var drive: DriveScene
var focus := 0
var _was_visible := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func items() -> Array:
	return [
		["resume", "Resume"],
		["restart", _restart_title()],
		["settings", "Settings"],
		["menu", "Main menu"],
	]


func _restart_title() -> String:
	match drive.place:
		"race":
			return "Restart race"
		"solo":
			return "Restart hot lap"
		"hotlap", "hotlap_level":
			return "Restart AI hot lap"
	return "Back to start"


func wanted() -> bool:
	var t := drive.time
	return t != null and t.paused and not t.rewinding and not t.frozen and not drive.menu.active and not drive.settings_panel.visible and not drive.tuning_panel.visible


func _process(_delta: float) -> void:
	visible = wanted()
	if visible and not _was_visible:
		focus = 0
	_was_visible = visible
	if visible:
		queue_redraw()


func choose(id: String) -> void:
	match id:
		"resume":
			drive.time.resume()
		"restart":
			drive.goto(drive.place)
		"settings":
			drive.settings_panel.open()
		"menu":
			drive.menu.open("car")


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed():
		return
	var key := event as InputEventKey
	var list := items()
	match key.physical_keycode:
		KEY_UP:
			focus = posmod(focus - 1, list.size())
		KEY_DOWN:
			focus = posmod(focus + 1, list.size())
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if key.is_echo():
				return
			choose(list[focus][0])
		_:
			return
	get_viewport().set_input_as_handled()


func _draw() -> void:
	_begin()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	var list := items()
	var h := 104.0 + list.size() * 60.0 + 34.0
	var r := Rect2(Vector2(size.x * 0.5 - WIDTH * 0.5, size.y * 0.5 - h * 0.5), Vector2(WIDTH, h))
	hit(Rect2(Vector2.ZERO, size), func() -> void: pass)
	panel(r, Color(0.03, 0.035, 0.05, 0.9))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 4)), ACCENT)
	label(r.position + Vector2(28, 58), "PAUSED", 32, TEXT, 850)
	var y := r.position.y + 92.0
	for i in list.size():
		var rr := Rect2(Vector2(r.position.x + 24, y), Vector2(WIDTH - 48, 50))
		var over := hit(rr, choose.bind(list[i][0]))
		var on := i == focus
		draw_rect(rr, ROW_ON if on or over else ROW)
		if on:
			draw_rect(Rect2(rr.position, Vector2(4, rr.size.y)), ACCENT)
		label(rr.position + Vector2(20, 32), list[i][1], 19, TEXT if on or over else DIM, 800)
		y += 60.0
	label(Vector2(r.position.x + 28, r.end.y - 18), "↑↓ select   Enter choose   P or Esc resume", 13, FAINT)
