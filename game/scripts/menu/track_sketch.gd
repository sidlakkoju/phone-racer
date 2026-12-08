class_name TrackSketch
extends MenuDraw

## The front end's drawing screen: draw one loop with the mouse or a finger, see the
## cleaned circuit over it with its crossings marked, pick a length and a name, and
## save it to the track list (UserTracks).

const MARGIN := MenuUi.MARGIN
const HEADER := 84.0
const FOOTER := 120.0
const MIN_STEP := 4.0
const GRID := 48.0
const HINT := "Drag to draw   1 2 3 length   Del clear   Enter save   Esc back"

var drive: DriveScene
var stroke := PackedVector2Array()
## The cleaned circuit fitted over the drawing, in screen pixels.
var cleaned := PackedVector2Array()
var crossing_marks: Array = []
var length_index := 1
var drawing := false
var message := ""
var error := false
var result := {}

var _name_edit: LineEdit
var _shown := false
var _touch_mouse := true
var _remote_scale := 1.0
var _remote_offset := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_touch_mouse = ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	_name_edit = MenuUi.name_field()
	_name_edit.placeholder_text = "Track name"
	_name_edit.text_submitted.connect(func(_t: String) -> void: save())
	add_child(_name_edit)


func menu() -> FrontEnd:
	return drive.menu


func _process(_delta: float) -> void:
	var show := menu().active and menu().screen == FrontEnd.DRAW and not drive.settings_panel.visible
	if show and not _shown:
		begin()
	if not show and _shown:
		_name_edit.release_focus()
	_shown = show
	visible = show
	if visible:
		_name_edit.position = Vector2(_name_x(), size.y - 88.0)
		_name_edit.size = Vector2(_name_w(), 56)
		queue_redraw()


## A fresh page each time the screen opens.
func begin() -> void:
	clear()
	_name_edit.text = UserTracks.next_name()


func clear() -> void:
	stroke.clear()
	cleaned.clear()
	crossing_marks.clear()
	result = {}
	drawing = false
	message = ""
	error = false


func set_length(i: int) -> void:
	length_index = clampi(i, 0, UserTracks.LENGTHS.size() - 1)
	if stroke.size() >= UserTracks.MIN_STROKE:
		clean()


func length() -> float:
	return UserTracks.LENGTHS[length_index]


func canvas() -> Rect2:
	return Rect2(Vector2(0, HEADER), Vector2(size.x, size.y - HEADER - FOOTER))


## Cleans the drawing and fits the result over it.
func clean() -> void:
	cleaned.clear()
	crossing_marks.clear()
	result = UserTracks.analyse(UserTracks.quantise(stroke), length())
	if not result["ok"]:
		message = result["error"]
		error = true
		return
	var world: PackedVector2Array = result["outline"]
	var src := _bounds(stroke)
	var dst := _bounds(world)
	var k := minf(src.size.x / maxf(dst.size.x, 1.0), src.size.y / maxf(dst.size.y, 1.0))
	var off := src.get_center() - dst.get_center() * k
	for p in world:
		cleaned.append(p * k + off)
	for m: Array in result["crossings"]:
		crossing_marks.append([Vector2(m[0], m[1]) * k + off, int(m[2])])
	var bridges := crossing_marks.filter(func(m: Array) -> bool: return m[1] == 0).size()
	var tunnels := crossing_marks.size() - bridges
	var parts := PackedStringArray(["%.1f km" % (float(result["length"]) / 1000.0)])
	if crossing_marks.is_empty():
		parts.append("no crossings")
	else:
		if bridges > 0:
			parts.append("%d bridge%s" % [bridges, "" if bridges == 1 else "s"])
		if tunnels > 0:
			parts.append("%d tunnel%s" % [tunnels, "" if tunnels == 1 else "s"])
	message = "  ·  ".join(parts)
	error = false


func save() -> void:
	_save()


func _save() -> Dictionary:
	if result.is_empty() or not result.get("ok", false):
		_flash("Draw a loop first" if stroke.is_empty() else message)
		return {"error": message}
	var rec := menu().save_drawing(stroke, length(), _name_edit.text)
	if rec.has("error"):
		_flash(String(rec["error"]))
		return rec
	_name_edit.release_focus()
	return rec


func save_as(track_name: String) -> Dictionary:
	if track_name.strip_edges() != "":
		_name_edit.text = track_name
	return _save()


func load_stroke(points: PackedVector2Array, source: Vector2) -> void:
	if not _shown:
		begin()
		_shown = true
	clear()
	var c := canvas().grow(-24.0)
	_remote_scale = minf(c.size.x / maxf(source.x, 1.0), c.size.y / maxf(source.y, 1.0))
	_remote_offset = c.get_center() - source * 0.5 * _remote_scale
	for p in points:
		stroke.append(p * _remote_scale + _remote_offset)
	if stroke.size() < UserTracks.MIN_STROKE:
		clear()
		_flash("Draw a longer loop.")
		return
	clean()


func remote_result(source: Vector2, max_points: int) -> Dictionary:
	var to_phone := func(p: Vector2) -> Vector2: return (p - _remote_offset) / maxf(_remote_scale, 1e-6)
	var flat: Array = []
	var n := cleaned.size()
	var count := mini(n, max_points)
	for k in count:
		var q: Vector2 = to_phone.call(cleaned[int(float(k) * n / count)])
		flat.append(roundi(clampf(q.x, -source.x, source.x * 2.0)))
		flat.append(roundi(clampf(q.y, -source.y, source.y * 2.0)))
	var marks: Array = []
	for m: Array in crossing_marks:
		var q: Vector2 = to_phone.call(m[0])
		marks.append([roundi(q.x), roundi(q.y), int(m[1])])
	return {
		"ok": bool(result.get("ok", false)),
		"msg": message,
		"error": error,
		"len": length_index,
		"outline": flat,
		"cross": marks,
	}


func back() -> void:
	_name_edit.release_focus()
	menu().back()


func _flash(s: String) -> void:
	message = s
	error = true


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		hover = mb.position
		if mb.pressed:
			_name_edit.release_focus()
			if click_at(mb.position):
				accept_event()
				return
			if canvas().has_point(mb.position):
				_start_stroke(mb.position)
		elif drawing:
			_end_stroke()
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		if drawing:
			_extend(mm.position)
		accept_event()
		return
	if _touch_mouse:
		return
	var st := event as InputEventScreenTouch
	if st != null and st.index == 0:
		if st.pressed:
			if not click_at(st.position) and canvas().has_point(st.position):
				_start_stroke(st.position)
		elif drawing:
			_end_stroke()
		accept_event()
	var sd := event as InputEventScreenDrag
	if sd != null and sd.index == 0 and drawing:
		_extend(sd.position)
		accept_event()


func _start_stroke(p: Vector2) -> void:
	clear()
	drawing = true
	stroke.append(p)


func _extend(p: Vector2) -> void:
	var c := canvas()
	p = p.clamp(c.position, c.end)
	if stroke[stroke.size() - 1].distance_to(p) >= MIN_STEP:
		stroke.append(p)


func _end_stroke() -> void:
	drawing = false
	if stroke.size() < UserTracks.MIN_STROKE:
		clear()
		return
	clean()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed():
		return
	var key := event as InputEventKey
	var typing := _name_edit.has_focus()
	match key.physical_keycode:
		KEY_ESCAPE:
			if typing:
				_name_edit.release_focus()
			elif not key.is_echo():
				back()
		KEY_ENTER, KEY_KP_ENTER:
			if not key.is_echo():
				save()
		KEY_1, KEY_2, KEY_3:
			if not typing:
				set_length(key.physical_keycode - KEY_1)
		KEY_LEFT, KEY_RIGHT:
			if not typing:
				set_length(length_index + (1 if key.physical_keycode == KEY_RIGHT else -1))
		KEY_DELETE, KEY_BACKSPACE, KEY_C:
			if not typing and not key.is_echo():
				clear()
		KEY_N, KEY_TAB:
			if not typing:
				_name_edit.grab_focus()
				_name_edit.select_all()
		_:
			return
	get_viewport().set_input_as_handled()


static func _bounds(p: PackedVector2Array) -> Rect2:
	var r := Rect2(p[0], Vector2.ZERO)
	for q in p:
		r = r.expand(q)
	return r


func _name_x() -> float:
	return MARGIN + 186 + 150 + 28 + 360 + 16


func _name_w() -> float:
	return clampf(size.x - MARGIN - 260 - 24 - _name_x(), 160.0, 340.0)


func _draw() -> void:
	_begin()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.055, 0.062, 0.078))
	var c := canvas()
	var x := fmod(c.get_center().x, GRID)
	while x < size.x:
		draw_line(Vector2(x, c.position.y), Vector2(x, c.end.y), Color(1, 1, 1, 0.035), 1.0)
		x += GRID
	var y := c.position.y + fmod(c.size.y * 0.5, GRID)
	while y < c.end.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.035), 1.0)
		y += GRID
	if cleaned.size() > 1:
		var loop := cleaned.duplicate()
		loop.append(cleaned[0])
		draw_polyline(loop, Color(0, 0, 0, 0.45), 22.0, true)
		draw_polyline(loop, Color(0.36, 0.37, 0.4), 15.0, true)
		draw_polyline(loop, Color(1, 1, 1, 0.5), 1.5, true)
		var t := (cleaned[1] - cleaned[0]).normalized()
		var n := Vector2(-t.y, t.x) * 11.0
		draw_line(cleaned[0] - n, cleaned[0] + n, ACCENT, 5.0)
		for m: Array in crossing_marks:
			var col: Color = MenuUi.BRIDGE if m[1] == 0 else MenuUi.TUNNEL
			draw_circle(m[0], 13.0, Color(0, 0, 0, 0.5))
			draw_circle(m[0], 10.0, col)
			var tag := "BRIDGE" if m[1] == 0 else "TUNNEL"
			var p: Vector2 = m[0] + Vector2(16, -12)
			var tw := text_width(tag, 11, 700) + 12
			draw_rect(Rect2(p - Vector2(0, 14), Vector2(tw, 20)), Color(0.03, 0.035, 0.05, 0.85))
			caps(p + Vector2(6, 1), tag, col, 11)
	if stroke.size() > 1:
		draw_polyline(stroke, Color(0.96, 0.77, 0.26, 0.9 if cleaned.is_empty() else 0.6), 3.0, true)
	if stroke.is_empty():
		label_c(c.get_center() - Vector2(0, 10), "Draw one closed loop", 30, Color(TEXT, 0.55), 800)
		label_c(c.get_center() + Vector2(0, 24), "Where it crosses itself, one road goes over the other on a bridge or through a tunnel", 16, Color(DIM, 0.8), 500)
	_header()
	_status(c)
	_footer()


func _header() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, HEADER)), Color(0, 0, 0, 0.38))
	draw_rect(Rect2(Vector2(MARGIN, 30), Vector2(10, 30)), ACCENT)
	label(Vector2(MARGIN + 22, 56), "PHONE RACER", 26, TEXT, 850)
	label_c(Vector2(size.x * 0.5, 52), "02  TRACK  ·  DRAW", 17, TEXT, 800)
	draw_rect(Rect2(Vector2(size.x * 0.5 - 40, 66), Vector2(80, 3)), ACCENT)


func _status(c: Rect2) -> void:
	var r := Rect2(c.position + Vector2(MARGIN, 20), Vector2(440, 118))
	panel(r)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), ACCENT if not error else Color(1.0, 0.75, 0.2))
	caps(r.position + Vector2(22, 32), "New track", DIM, 12)
	var text := message
	if text == "":
		text = "Drawing…" if drawing else "Draw a loop on the grid"
	label(r.position + Vector2(22, 62), text, 18 if error else 20, Color(1.0, 0.8, 0.45) if error else TEXT, 800, r.size.x - 44)
	var ly := r.position.y + 96
	var lx := r.position.x + 22
	for item: Array in [[MenuUi.BRIDGE, "Bridge"], [MenuUi.TUNNEL, "Tunnel"], [ACCENT, "Start line"]]:
		draw_circle(Vector2(lx + 6, ly - 4), 6.0, item[0])
		caps(Vector2(lx + 18, ly), item[1], DIM, 11)
		lx += 30 + text_width(String(item[1]).to_upper(), 11, 700) + 16


func _footer() -> void:
	draw_rect(Rect2(Vector2(0, size.y - FOOTER), Vector2(size.x, FOOTER)), Color(0, 0, 0, 0.3))
	var y := size.y - 88.0
	button(Rect2(Vector2(MARGIN, y), Vector2(170, 56)), "‹  BACK", back)
	button(Rect2(Vector2(MARGIN + 186, y), Vector2(150, 56)), "CLEAR", clear, false, not stroke.is_empty())
	var sr := Rect2(Vector2(MARGIN + 186 + 150 + 28, y), Vector2(360, 56))
	var value := "%s · %.1f km" % [UserTracks.LENGTH_NAMES[length_index], length() / 1000.0]
	stepper(sr, "Length", value, true, set_length.bind(length_index - 1), set_length.bind(length_index + 1), func() -> void: pass)
	var ok: bool = result.get("ok", false)
	button(Rect2(Vector2(size.x - MARGIN - 260, y), Vector2(260, 56)), "SAVE TRACK  ›", save, true, ok)
	label_c(Vector2(size.x * 0.5, size.y - 102), HINT, 13, DIM, 500)
