class_name PauseMenu
extends MenuDraw

const WIDTH := 500.0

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
		["tune", "Tune"],
		["layout", "Edit layout"],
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
	return drive.roadster_console == null and t != null and t.paused and not t.rewinding and not t.frozen and not drive.menu.active and not drive.settings_panel.visible and not drive.tuning_panel.visible and not touch_ui() and not drive.hud_layout.visible


func _update(_delta: float) -> void:
	visible = wanted()
	if visible and not _was_visible:
		focus = 0
		springs.snap("open", 0.0)
	_was_visible = visible


func choose(id: String) -> void:
	match id:
		"resume":
			drive.time.resume()
		"restart":
			drive.goto(drive.place)
		"tune":
			drive.tuning_panel.visible = true
		"layout":
			drive.hud_layout.open()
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
	var k := spring("open", 1.0, 15.0, 0.75)
	_fade = clampf(k, 0.0, 1.0)
	scrim(0.35)
	_fade = 1.0
	var list := items()
	var pitch := 62.0
	var h := 100.0 + list.size() * pitch + (16.0 if touch_ui() else 52.0)
	var r := Rect2(Vector2(MARGIN, size.y * 0.5 - h * 0.5), Vector2(WIDTH, h))
	hit(Rect2(Vector2.ZERO, size), func() -> void: pass)
	layer(k, Vector2(0, (1.0 - k) * 22.0), 0.95 + 0.05 * k, r.get_center())
	Graphite.pill(self, r, a(TEXT), 10)
	Graphite.stripe(self, Rect2(r.position + Vector2(32, 36), Vector2(58, 23)), drive.menu.car_def().id, _fade)
	heading(r.position + Vector2(108, 64), "Paused", 44, INK)
	var y0 := r.position.y + 94.0
	var x := r.position.x + PAD
	var w := WIDTH - PAD * 2.0
	var fy := spring("focus", y0 + focus * pitch)
	pill(Rect2(Vector2(x, fy), Vector2(w, 54)), INK)
	for i in list.size():
		var rr := Rect2(Vector2(x, y0 + i * pitch), Vector2(w, 54))
		var over := hit(rr, choose.bind(list[i][0]), "pause:%s" % list[i][0])
		if over and focus != i:
			focus = i
		var on := clampf(1.0 - absf(fy - rr.position.y) / pitch, 0.0, 1.0)
		var col := INK.lerp(TEXT, on)
		caps(Vector2(rr.position.x + 20, rr.get_center().y + 7), list[i][1], col, 18)
		label_c(Vector2(rr.end.x - 26, rr.get_center().y + 7), "›", 22, col, 700)
	if not touch_ui():
		caps(Vector2(r.position.x + 32, r.end.y - 24), "↑↓ select   ⏎ choose   P or esc resume", Color(INK, 0.65), 13)
	end_layer()
