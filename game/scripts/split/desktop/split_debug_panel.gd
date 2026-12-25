class_name SplitDebugPanel
extends MenuDraw
## F4: forces what SplitDebug holds, to try layouts without phones, and shows each
## phone's connection. The drive keeps running.

const PLAYERS := ["PHONES", "1", "2", "3", "4"]
const ASPECTS := [0.0, 16.0 / 9.0, 16.0 / 10.0, 21.0 / 9.0, 32.0 / 9.0]
const ASPECT_NAMES := ["WINDOW", "16:9", "16:10", "21:9", "32:9"]
const DIRECTIONS := ["", SplitLayout.AUTO, SplitLayout.HORIZONTAL, SplitLayout.VERTICAL]
const DIRECTION_NAMES := ["SETTING", "AUTO", "HORIZ", "VERT"]
const TITLES := {"players": "Players", "aspect": "Aspect", "direction": "Split", "bots": "Bots drive"}
const W := 470.0
const PITCH := 40.0
const INFO_MSEC := 500

var drive: DriveScene
var focus := 0
var _info: Array = []
var _info_at := -INFO_MSEC


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func rows() -> Array:
	var list := ["players", "aspect", "direction", "bots", "reset"]
	if drive.race.in_race():
		list.append("restart")
	return list


func over(at: Vector2) -> bool:
	return visible and get_global_rect().has_point(at)


func selected(row_id: String) -> int:
	match row_id:
		"players":
			return SplitDebug.players
		"aspect":
			return maxi(ASPECTS.find(SplitDebug.aspect), 0)
		"direction":
			return maxi(DIRECTIONS.find(SplitDebug.direction), 0)
	return int(SplitDebug.bots)


func choose(i: int, row_id: String) -> void:
	focus = rows().find(row_id)
	match row_id:
		"players":
			SplitDebug.players = i
		"aspect":
			SplitDebug.aspect = ASPECTS[i]
		"direction":
			SplitDebug.direction = DIRECTIONS[i]
		"bots":
			SplitDebug.bots = i == 1
		"reset":
			SplitDebug.players = 0
			SplitDebug.aspect = 0.0
			SplitDebug.direction = ""
			SplitDebug.bots = false
		"restart":
			drive.goto(drive.place)


func _names(row_id: String) -> Array:
	return {"players": PLAYERS, "aspect": ASPECT_NAMES, "direction": DIRECTION_NAMES, "bots": ["OFF", "ON"]}.get(row_id, [])


func _step(dir: int) -> void:
	var row_id: String = rows()[focus]
	var n := _names(row_id).size()
	if n > 0:
		choose(posmod(selected(row_id) + dir, n), row_id)


# Before the drive, the menus and the car's own cards see the key.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.physical_keycode == KEY_F4:
		if not key.echo and drive.players.can_split():
			visible = not visible
	elif not visible or get_viewport().gui_get_focus_owner() != null:
		return
	else:
		match key.physical_keycode:
			KEY_UP:
				focus = posmod(focus - 1, rows().size())
			KEY_DOWN:
				focus = posmod(focus + 1, rows().size())
			KEY_LEFT:
				_step(-1)
			KEY_RIGHT:
				_step(1)
			KEY_ENTER, KEY_KP_ENTER:
				if not key.echo:
					if rows()[focus] in ["reset", "restart"]:
						choose(0, rows()[focus])
					else:
						_step(1)
			KEY_ESCAPE:
				visible = false
			_:
				return
	get_viewport().set_input_as_handled()


func _update(_delta: float) -> void:
	if not visible:
		return
	focus = mini(focus, rows().size() - 1)
	size = Vector2(W, 464.0 if drive.race.in_race() else 440.0)
	# Right in the menu, clear of the pairing card. Left in a drive, below the position.
	var area := get_parent_area_size()
	position = Vector2(area.x - W - MARGIN if drive.menu.active else 45.0, 136.0)
	if Time.get_ticks_msec() - _info_at >= INFO_MSEC:
		_info_at = Time.get_ticks_msec()
		_info = drive.players.list.map(func(p: LocalPlayer) -> Array: return describe(p.receiver))


## What is known about a seat's phone, in two lines.
static func describe(r: PhoneReceiver) -> Array:
	if not r.connected:
		return ["No phone", ""]
	var link := r.link_title()
	if link == "Wi-Fi" and r.peer_address != "":
		link += "  " + r.peer_address
	var facts := PackedStringArray()
	if r.last_packet_age_usec >= 0:
		facts.append("age %.1f ms" % (r.last_packet_age_usec / 1000.0))
	if r.received + r.lost > 0:
		facts.append("loss %.1f%%" % (100.0 * r.lost / (r.received + r.lost)))
	var delay: Dictionary = r.latencies().get(r.link, {})
	if not delay.is_empty():
		facts.append("p50 %.1f  p95 %.1f ms" % [delay["p50"], delay["p95"]])
	return [link, "   ".join(facts)]


func _draw() -> void:
	_begin()
	panel(Rect2(Vector2.ZERO, size), 0.65)
	heading(Vector2(20, 34), "Split screen debug", 20)
	caps_r(Vector2(W - 20, 32), "F4 close", DIM, 12)
	var y := 48.0
	for i in 4:
		var row_id: String = rows()[i]
		var r := Rect2(12, y, W - 24, 36)
		if focus == i:
			pill(r, Color(1, 1, 1, 0.09))
		hit(r, func() -> void: focus = i)
		caps(Vector2(20, y + 23), TITLES[row_id], TEXT if focus == i else DIM, 13)
		var names := _names(row_id)
		var w := 316.0 if names.size() > 2 else 130.0
		segmented(row_id, Rect2(r.end.x - w - 2, y + 2, w, 32), names, selected(row_id), choose.bind(row_id), [], 11)
		y += PITCH
	_action(Rect2(20, y + 4, 100, 32), "Reset", "reset")
	if drive.race.in_race():
		_action(Rect2(130, y + 4, 110, 32), "Restart", "restart")
		y += 24.0
		label(Vector2(20, y + 30), "Players join or leave at the next start", 13, ACCENT)
	y += 48.0
	draw_line(Vector2(20, y), Vector2(W - 20, y), a(Graphite.LEADER))
	var win := get_window().size
	label(Vector2(20, y + 22), "Window %d × %d   %.2f:1" % [win.x, win.y, float(win.x) / maxf(win.y, 1.0)], 13, Graphite.SOFT)
	y += 42.0
	for p in drive.players.list:
		var info: Array = _info[p.index] if p.index < _info.size() else ["", ""]
		draw_circle(Vector2(26, y - 1), 5.0, a(p.color()), true, -1.0, true)
		label(Vector2(40, y + 4), p.title(), 13, TEXT, 700)
		label(Vector2(122, y + 4), info[0], 13, Graphite.SOFT if p.receiver.connected else FAINT, 500, W - 142)
		label(Vector2(40, y + 20), info[1], 12, DIM, 500, W - 60)
		y += 36.0


func _action(r: Rect2, text: String, row_id: String) -> void:
	button(r, text, choose.bind(0, row_id))
	if rows()[focus] == row_id:
		draw_rect(r.grow(3.0), a(TEXT), false, 2.0)
