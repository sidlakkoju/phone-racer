class_name MenuUi
extends MenuDraw

const MARGIN := 40.0
const TOP := 104.0
const BOTTOM := 116.0
const LEFT_W := 470.0
const STEP_TITLES := {"car": "CAR", "track": "TRACK", "mode": "MODE"}
const HINT := "↑↓ select   ←→ change   Enter next   Esc back   Tab settings"

static var _infos := {}

var drive: DriveScene
var focus := 0
var _dragging := false
var _drag_moved := 0.0
var _toast := ""
var _toast_t := 0.0
var _screen_seen := ""
var _panel_h := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func menu() -> FrontEnd:
	return drive.menu


func rows() -> Array:
	match menu().screen:
		"car":
			return ["car", "paint"]
		"track":
			return ["track", "lighting"]
		"mode":
			if menu().mode() == "race":
				return ["mode", "ai_level", "opponents", "laps", "graphics"]
			return ["mode", "graphics"]
	return []


func _process(delta: float) -> void:
	visible = menu().active and not drive.settings_panel.visible and not drive.tuning_panel.visible
	if menu().screen != _screen_seen:
		_screen_seen = menu().screen
		focus = 0
	focus = clampi(focus, 0, maxi(rows().size() - 1, 0))
	_toast_t -= delta
	if visible:
		queue_redraw()


func toast(s: String) -> void:
	_toast = s
	_toast_t = 2.2


func _change(key: String, dir: int) -> void:
	menu().step(key, dir)


func _pick(key: String, value: Variant) -> void:
	var list := rows()
	if list.has(key):
		focus = list.find(key)
	if key == "car" and not CarCatalog.available(int(value)):
		toast("%s is coming soon" % CarCatalog.get_car(int(value)).name_shown())
		return
	if key == "mode" and not String(value) in menu().modes():
		toast("%s needs the %s" % [FrontEnd.MODE_NAMES[value], "playground" if value == "topspeed" else "circuit"])
		return
	menu().set_value(key, value)


func _unhandled_key_input(event: InputEvent) -> void:
	if not menu().active or not event.is_pressed():
		return
	var key := event as InputEventKey
	if drive.tuning_panel.visible:
		if key.physical_keycode in [KEY_ESCAPE, KEY_TAB]:
			drive.tuning_panel.visible = false
			get_viewport().set_input_as_handled()
		return
	if drive.settings_panel.visible:
		return
	var list := rows()
	match key.physical_keycode:
		KEY_UP:
			focus = posmod(focus - 1, list.size())
		KEY_DOWN:
			focus = posmod(focus + 1, list.size())
		KEY_LEFT, KEY_A:
			_change(list[focus], -1)
		KEY_RIGHT, KEY_D:
			_change(list[focus], 1)
		KEY_ENTER, KEY_KP_ENTER:
			if not key.is_echo():
				menu().next()
		KEY_ESCAPE, KEY_BACKSPACE:
			if not key.is_echo():
				menu().back()
		KEY_TAB:
			if not key.is_echo():
				drive.settings_panel.open()
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				hover = mb.position
				if click_at(mb.position):
					accept_event()
					return
				_dragging = true
				_drag_moved = 0.0
			else:
				_dragging = false
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			drive.showroom.zoom_by(0.94)
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			drive.showroom.zoom_by(1.06)
			accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		if _dragging and menu().screen == "car":
			drive.showroom.spin_by(mm.relative.x)
			_drag_moved += absf(mm.relative.x)
		accept_event()


func _draw() -> void:
	_begin()
	var m := menu()
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 84)), Color(0, 0, 0, 0.38))
	draw_rect(Rect2(Vector2(0, size.y - 120), Vector2(size.x, 120)), Color(0, 0, 0, 0.3))
	_top_bar()
	var left := Rect2(Vector2(MARGIN, TOP), Vector2(LEFT_W, size.y - TOP - BOTTOM))
	match m.screen:
		"car":
			_car_step(left)
		"track":
			_track_step(left)
		"mode":
			_mode_step(left)
	_bottom_bar()
	if _toast_t > 0.0 and _toast != "":
		var w := text_width(_toast, 17, 700) + 48.0
		var r := Rect2(Vector2(size.x * 0.5 - w * 0.5, size.y - 190), Vector2(w, 46))
		panel(r, Color(0.03, 0.035, 0.05, 0.92))
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
		label_c(Vector2(r.get_center().x, r.get_center().y + 6), _toast, 17, TEXT, 700)


func _top_bar() -> void:
	draw_rect(Rect2(Vector2(MARGIN, 30), Vector2(10, 30)), ACCENT)
	label(Vector2(MARGIN + 22, 56), "PHONE RACER", 26, TEXT, 850)
	var steps := FrontEnd.SCREENS
	var w := 176.0
	var x0 := size.x * 0.5 - w * steps.size() * 0.5
	var at := steps.find(menu().screen)
	for i in steps.size():
		var r := Rect2(Vector2(x0 + i * w, 22), Vector2(w, 50))
		var over := hit(r, menu().set_screen.bind(steps[i]))
		var col := TEXT if i == at else (DIM if over or i < at else FAINT)
		var title := "%02d  %s" % [i + 1, STEP_TITLES[steps[i]]]
		label_c(Vector2(r.get_center().x, 52), title, 17, col, 800)
		if i == at:
			draw_rect(Rect2(Vector2(r.get_center().x - 40, 66), Vector2(80, 3)), ACCENT)
		if i < steps.size() - 1:
			draw_rect(Rect2(Vector2(r.end.x - 1, 40), Vector2(1, 16)), FAINT)
	var sr := Rect2(Vector2(size.x - MARGIN - 150, 24), Vector2(150, 40))
	button(sr, "SETTINGS", drive.settings_panel.open)
	var linked := drive.receiver.connected
	var status := "PHONE CONNECTED" if linked else "NO PHONE"
	var tx := sr.position.x - 24 - text_width(status, 13, 700)
	draw_circle(Vector2(tx - 14, 44), 5.0, GOOD if linked else FAINT)
	caps(Vector2(tx, 49), status, TEXT if linked else DIM, 13)


func _bottom_bar() -> void:
	var m := menu()
	var y := size.y - 88.0
	if m.screen != "car":
		button(Rect2(Vector2(MARGIN, y), Vector2(170, 56)), "‹  BACK", m.back)
	var nr := Rect2(Vector2(size.x - MARGIN - 300, y), Vector2(300, 56))
	var text := "NEXT: TRACK  ›"
	if m.screen == "track":
		text = "NEXT: MODE  ›"
	elif m.screen == "mode":
		text = "START %s  ›" % String(FrontEnd.MODE_NAMES[m.mode()]).to_upper()
	button(nr, text, m.next, true)
	var hint := HINT + ("   drag to spin" if m.screen == "car" else "")
	label_c(Vector2(size.x * 0.5, y + 34), hint, 13, DIM, 500)


func _section(r: Rect2, y: float, title: String, row: String) -> float:
	var focused := rows().find(row) == focus
	if focused:
		draw_rect(Rect2(Vector2(r.position.x + 24, y - 12), Vector2(3, 14)), ACCENT)
	caps(Vector2(r.position.x + (34 if focused else 24), y), title, TEXT if focused else DIM, 13)
	return y + 18.0


func _left_panel(r: Rect2) -> void:
	panel(Rect2(r.position, Vector2(r.size.x, minf(float(_panel_h.get(menu().screen, r.size.y)), r.size.y))))


func _fit_panel(r: Rect2, y: float) -> void:
	_panel_h[menu().screen] = y - r.position.y + 14.0


func _card(r: Rect2, title: String, detail: String, selected: bool, enabled: bool, action: Callable, tag := "") -> void:
	var over := hit(r, action)
	draw_rect(r, ROW_ON if selected else (Color(1, 1, 1, 0.09) if over else ROW))
	if selected:
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
	var tcol := TEXT if enabled else FAINT
	label(r.position + Vector2(20, 31), title, 21, tcol, 800, r.size.x - 40)
	label(r.position + Vector2(20, 54), detail, 14, DIM if enabled else FAINT, 500, r.size.x - 40)
	if tag != "":
		var tw := text_width(tag.to_upper(), 11, 700) + 16
		var tr := Rect2(Vector2(r.end.x - tw - 14, r.position.y + 14), Vector2(tw, 22))
		draw_rect(tr, Color(1, 1, 1, 0.06))
		draw_rect(tr, ACCENT if enabled else FAINT, false, 1.0)
		caps(tr.position + Vector2(8, 15), tag, ACCENT if enabled else DIM, 11)
	if selected and enabled:
		label_r(Vector2(r.end.x - 18, r.get_center().y + 8), "●", 14, ACCENT)


func _car_step(r: Rect2) -> void:
	var m := menu()
	_left_panel(r)
	var y := _section(r, r.position.y + 34, "Car", "car")
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		var info := _info(def)
		var ok := CarCatalog.available(i)
		var cr := Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 70))
		_card(cr, def.name_shown(), info["detail"], i == m.car_index(), ok, _pick.bind("car", i), "" if ok else "Coming soon")
		y += 78.0
	y += 22.0
	var def := m.car_def()
	y = _section(r, y, "Paint  ·  %s" % def.paint_name(m.paint_index()), "paint")
	y += 10.0
	var per_row := 6
	var gap := (r.size.x - 40) / per_row
	for p in def.paints.size():
		var c := Vector2(r.position.x + 20 + gap * (p % per_row) + gap * 0.5, y + 24 + 56 * (p / per_row))
		var hr := Rect2(c - Vector2(24, 24), Vector2(48, 48))
		var over := hit(hr, _pick.bind("paint", p))
		if p == m.paint_index():
			draw_circle(c, 23.0, ACCENT)
			draw_circle(c, 20.0, Color(0.03, 0.035, 0.05))
		elif over:
			draw_circle(c, 22.0, Color(1, 1, 1, 0.35))
		draw_circle(c, 17.0, def.paints[p])
		draw_arc(c, 17.0, 0, TAU, 32, Color(1, 1, 1, 0.25), 1.0, true)
	_fit_panel(r, y + 56 * ceili(def.paints.size() / float(per_row)) + 4)
	var info := _info(def)
	var card := Rect2(Vector2(size.x - MARGIN - 420, size.y - BOTTOM - 196), Vector2(420, 196))
	panel(card)
	draw_rect(Rect2(card.position, Vector2(card.size.x, 3)), ACCENT)
	label(card.position + Vector2(24, 44), def.name_shown(), 26, TEXT, 850, card.size.x - 48)
	label(card.position + Vector2(24, 68), def.paint_name(m.paint_index()), 14, DIM)
	var stats: Dictionary = info["stats"]
	var keys := [["power", "Power"], ["weight", "Weight"], ["zero_100", "0–100 km/h"], ["top", "Top speed"]]
	for k in keys.size():
		var p := card.position + Vector2(24 + (k % 2) * 200, 112 + (k / 2) * 58)
		label(p, String(stats[keys[k][0]]), 24, TEXT, 800)
		caps(p + Vector2(0, 20), keys[k][1], DIM, 11)


func _track_step(r: Rect2) -> void:
	var m := menu()
	_left_panel(r)
	var y := _section(r, r.position.y + 34, "Track", "track")
	for i in TrackCatalog.count():
		var id := TrackCatalog.id_at(i)
		var cr := Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 70))
		_card(cr, TrackCatalog.display_name(id), TrackCatalog.detail(id, drive.track), id == m.track_id(), true, _pick.bind("track", id))
		y += 78.0
	y += 22.0
	y = _section(r, y, "Lighting", "lighting")
	y += 4.0
	for i in Lighting.count():
		var lr := Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 52))
		var over := hit(lr, _pick.bind("lighting", i))
		var on := i == m.lighting_index()
		draw_rect(lr, ROW_ON if on else (Color(1, 1, 1, 0.09) if over else ROW))
		if on:
			draw_rect(Rect2(lr.position, Vector2(4, lr.size.y)), ACCENT)
		label(lr.position + Vector2(20, 33), Lighting.preset_title(i), 18, TEXT if on else DIM, 700)
		if on:
			label_r(Vector2(lr.end.x - 18, lr.get_center().y + 8), "●", 14, ACCENT)
		y += 60.0
	_fit_panel(r, y)
	var card := Rect2(Vector2(size.x - MARGIN - 420, size.y - BOTTOM - 300), Vector2(420, 300))
	panel(card)
	draw_rect(Rect2(card.position, Vector2(card.size.x, 3)), ACCENT)
	var id := m.track_id()
	label(card.position + Vector2(24, 44), TrackCatalog.display_name(id), 26, TEXT, 850, card.size.x - 48)
	label(card.position + Vector2(24, 68), TrackCatalog.detail(id, drive.track), 14, DIM)
	var map := Rect2(card.position + Vector2(24, 88), card.size - Vector2(48, 108))
	_track_map(map)


func _track_map(r: Rect2) -> void:
	if menu().track_id() == "playground":
		_playground_map(r)
		return
	var track := drive.track
	var b := track.bounds.grow(-RaceTrack.VERGE_WIDTH + 6.0)
	var fit := minf(r.size.x / b.size.x, r.size.y / b.size.y)
	var off := r.get_center() - b.get_center() * fit
	var pts := PackedVector2Array()
	for i in range(0, track.points.size(), 2):
		var p := track.points[i]
		pts.append(off + Vector2(p.x, p.z) * fit)
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.18), 9.0, true)
	draw_polyline(pts, TEXT, 3.0, true)
	var s := track.points[0]
	var t := track.tangents[0]
	var sp := off + Vector2(s.x, s.z) * fit
	var nrm := Vector2(-t.z, t.x).normalized() * 9.0
	draw_line(sp - nrm, sp + nrm, ACCENT, 4.0)


# The playground lot from above: its outline and each piece's footprint, with
# the start marked.
func _playground_map(r: Rect2) -> void:
	var half := Playground.PAD_SIZE * 0.5
	var fit := minf(r.size.x / Playground.PAD_SIZE.x, r.size.y / Playground.PAD_SIZE.y)
	var c := r.get_center()
	draw_rect(Rect2(c - half * fit, half * 2.0 * fit), Color(1, 1, 1, 0.18), false, 3.0)
	for entry in Playground.LAYOUT:
		var at: Vector3 = entry[1]
		var size: Vector2 = entry[3] if entry.size() > 3 else Vector2(8, 20)
		var rot := -deg_to_rad(float(entry[2]))
		var pts := PackedVector2Array()
		for k: Vector2 in [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, -1.0), Vector2(-0.5, -1.0), Vector2(-0.5, 0.0)]:
			pts.append(c + (Vector2(at.x, at.z) + (k * size).rotated(rot)) * fit)
		draw_colored_polygon(pts, Color(TEXT, 0.25))
		draw_polyline(pts, TEXT, 2.0, true)
	var s := Playground.SPAWN
	draw_circle(c + Vector2(s.x, s.z) * fit, 5.0, ACCENT)


func _mode_step(r: Rect2) -> void:
	var m := menu()
	_left_panel(r)
	var y := _section(r, r.position.y + 34, "Mode", "mode")
	for mode: String in FrontEnd.MODE_NAMES:
		var ok := mode in m.modes()
		var cr := Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 66))
		_card(cr, FrontEnd.MODE_NAMES[mode], FrontEnd.MODE_DETAILS[mode], mode == m.mode(), ok, _pick.bind("mode", mode), "" if ok else ("Playground only" if mode == "topspeed" else "Circuit only"))
		y += 74.0
	y += 18.0
	var s := m.settings()
	var list := rows()
	if m.mode() == "race":
		caps(Vector2(r.position.x + 24, y), "Race setup", DIM, 13)
		y += 12.0
		for key: String in ["ai_level", "opponents", "laps"]:
			var value := ""
			match key:
				"ai_level":
					value = AiSkill.level_name(s.ai_level)
				"opponents":
					value = str(int(s.opponents))
				"laps":
					value = str(int(s.laps))
			var title: String = {"ai_level": "AI level", "opponents": "Opponents", "laps": "Laps"}[key]
			_stepper_row(Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 50)), key, title, value, list)
			y += 56.0
		y += 12.0
	_stepper_row(Rect2(Vector2(r.position.x + 20, y), Vector2(r.size.x - 40, 50)), "graphics", "Graphics", String(Graphics.TIERS[m.graphics_index()]).capitalize(), list)
	_fit_panel(r, y + 56.0)
	var card := Rect2(Vector2(size.x - MARGIN - 420, size.y - BOTTOM - 190), Vector2(420, 190))
	panel(card)
	draw_rect(Rect2(card.position, Vector2(card.size.x, 3)), ACCENT)
	label(card.position + Vector2(24, 44), String(FrontEnd.MODE_NAMES[m.mode()]), 26, TEXT, 850)
	var def := m.car_def()
	var lines := [
		["Car", "%s · %s" % [def.name_shown(), def.paint_name(m.paint_index())]],
		["Track", TrackCatalog.display_name(m.track_id())],
		["Lighting", Lighting.preset_title(m.lighting_index())],
	]
	if m.mode() == "race":
		lines.append(["Field", "%d opponents · %s · %d laps" % [int(s.opponents), AiSkill.level_name(s.ai_level), int(s.laps)]])
	for i in lines.size():
		var p := card.position + Vector2(24, 80 + i * 26)
		caps(p, lines[i][0], DIM, 11)
		label(p + Vector2(96, 1), lines[i][1], 15, TEXT, 600, card.size.x - 140)


func _stepper_row(r: Rect2, key: String, title: String, value: String, list: Array) -> void:
	var idx := list.find(key)
	stepper(r, title, value, idx == focus, _change.bind(key, -1), _change.bind(key, 1), func() -> void: focus = idx)



static func _info(def: CarDefinition) -> Dictionary:
	if not _infos.has(def.id):
		_infos[def.id] = CarStats.describe(def)
	return _infos[def.id]
