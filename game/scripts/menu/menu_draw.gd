class_name MenuDraw
extends Control

const TEXT := Graphite.CREAM
const INK := Graphite.BLACK
const DIM := Graphite.DIM
const FAINT := Graphite.FAINT
const ACCENT := Graphite.AMBER
const GOOD := Graphite.GREEN
const MARGIN := 60.0
const ROW_H := 50.0
const ROW_PITCH := 55.0
const PAD := 18.0
const PILL_W := 16.0
const PILL_Z := 0.62
const LIGHT_PILL := [Color(1, 1, 1), Graphite.AMBER, Graphite.NIGHT, Color("#87cdeb")]
const LIGHT_NAMES := ["SUNNY", "GOLDEN", "NIGHT", "RAIN"]

var hover := Vector2(-1, -1)
var springs := Graphite.Springs.new()
var glass: Graphite.Glass
var _hits: Array = []
var _fade := 1.0
var _xf := Transform2D.IDENTITY
var _live := true
var _last_hover_key := ""
var _phone_chip := Rect2()
var _phone_rows: Array = []
var _phone_rows_at := -1000


func _init() -> void:
	glass = Graphite.Glass.new(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and glass != null:
		glass.release()


func _process(delta: float) -> void:
	springs.step(delta)
	_update(delta)
	if visible:
		queue_redraw()


func _update(_delta: float) -> void:
	pass


func touch_ui() -> bool:
	var d: DriveScene = get("drive")
	if d == null:
		d = DriveScene.current
	return d != null and d.receiver != null and d.receiver.local


func spring(key: String, target: float, omega := PILL_W, zeta := PILL_Z) -> float:
	return springs.value(key, target, omega, zeta)


func _begin() -> void:
	_hits.clear()
	glass.clear()
	Graphite.tune_glass(get_viewport())
	_fade = 1.0
	_xf = Transform2D.IDENTITY
	_live = true


func layer(alpha: float, offset: Vector2, scale_by := 1.0, pivot := Vector2.ZERO, live := true) -> void:
	_fade = clampf(alpha, 0.0, 1.0)
	_xf = Transform2D(0.0, Vector2(scale_by, scale_by), 0.0, pivot + offset - pivot * scale_by)
	_live = live
	draw_set_transform_matrix(_xf)


func end_layer() -> void:
	_fade = 1.0
	_xf = Transform2D.IDENTITY
	_live = true
	draw_set_transform_matrix(_xf)


func a(c: Color, k := 1.0) -> Color:
	return Color(c.r, c.g, c.b, c.a * _fade * k)


func hit(r: Rect2, action: Callable, key := "") -> bool:
	if not _live:
		return false
	var gr := Rect2(_xf * r.position, r.size * _xf.get_scale())
	_hits.append([gr, action, key])
	return gr.has_point(hover)


func click_at(p: Vector2) -> bool:
	for i in range(_hits.size() - 1, -1, -1):
		var h: Array = _hits[i]
		if (h[0] as Rect2).has_point(p):
			if String(h[2]) != "":
				springs.kick("press:" + String(h[2]), 0.9, 0.0)
			(h[1] as Callable).call()
			return true
	return false


func over_hit(p: Vector2) -> bool:
	for h: Array in _hits:
		if (h[0] as Rect2).has_point(p):
			return true
	return false


func press(key: String) -> float:
	return spring("press:" + key, 1.0, 22.0, 0.45)


func text_width(s: String, size: int, weight := 500) -> float:
	return Graphite.width(Graphite.mono(weight), s, size)


func label(pos: Vector2, s: String, size: int, color: Color, weight := 500, max_w := -1.0) -> void:
	var f := Graphite.mono(weight)
	Graphite.text(self, pos, Graphite.fit(s, f, size, max_w) if max_w > 0.0 else s, f, size, a(color))


func label_c(pos: Vector2, s: String, size: int, color: Color, weight := 500) -> void:
	Graphite.text_c(self, pos, s, Graphite.mono(weight), size, a(color))


func label_r(pos: Vector2, s: String, size: int, color: Color, weight := 500) -> void:
	Graphite.text_r(self, pos, s, Graphite.mono(weight), size, a(color))


func caps(pos: Vector2, s: String, color := DIM, size := 15) -> void:
	Graphite.text(self, pos, s.to_upper(), Graphite.caps(), size, a(color))


func caps_r(pos: Vector2, s: String, color := DIM, size := 15) -> void:
	Graphite.text_r(self, pos, s.to_upper(), Graphite.caps(), size, a(color))


func caps_c(pos: Vector2, s: String, color := DIM, size := 15) -> void:
	Graphite.text_c(self, pos, s.to_upper(), Graphite.caps(), size, a(color))


func heading(pos: Vector2, s: String, size: int, color := TEXT, max_w := -1.0) -> void:
	var f := Graphite.display()
	var text := s.to_upper()
	Graphite.text(self, pos, Graphite.fit(text, f, size, max_w) if max_w > 0.0 else text, f, size, a(color))


## Custom names, mixed-case units and explanatory messages use the text face.
func caption(pos: Vector2, s: String, size: int, max_w: float, color := TEXT) -> void:
	var f := Graphite.title()
	Graphite.text(self, pos, Graphite.fit(s, f, size, max_w), f, size, a(color))


func heading_width(s: String, size: int) -> float:
	return Graphite.width(Graphite.display(), s.to_upper(), size)


func panel(r: Rect2, tint := Graphite.GLASS) -> void:
	draw_rect(r, a(Color(INK, minf(0.98, tint + 0.23))))


func pill(r: Rect2, col: Color) -> void:
	Graphite.tape(self, r, a(col))


func headline(pos: Vector2, s: String, px: int, color := TEXT) -> void:
	Graphite.over_scene(self, pos, s.to_upper(), Graphite.display(), px, a(color))


func stamp(r: Rect2, text: String, px: int, bg := TEXT, fg := INK) -> void:
	pill(r, bg)
	var title := text.to_upper()
	var fs := Graphite.display_size(title, roundi(px * 0.89), r.size.x - 16.0)
	Graphite.text_c(self, r.get_center() + Vector2(0, fs * 0.36), title, Graphite.display(), fs, a(fg))


func wordmark(at: Vector2) -> void:
	headline(at + Vector2(-1, -2), "ROADSTER RACING", 33, Color.WHITE)


func screen_rect() -> Rect2:
	return Rect2(Vector2(-offset_left, -offset_top), size + Vector2(offset_left - offset_right, offset_top - offset_bottom))


func scrim(k := 0.45) -> void:
	draw_rect(screen_rect(), a(Color(0, 0, 0, k)))


func _scaled(r: Rect2, s: float) -> Rect2:
	return Rect2(r.get_center() - r.size * s * 0.5, r.size * s)


func button(r: Rect2, text: String, action: Callable, primary := false, enabled := true, key := "") -> void:
	var k := key if key != "" else text
	var over := enabled and hit(r, action, k)
	var rr := _scaled(r, press(k))
	var px := 26 if r.size.y >= 64 else (21 if r.size.y >= 50 else 17)
	if primary:
		pill(Rect2(rr.position + Vector2(0, 5), rr.size), INK)
		stamp(rr, text.to_upper(), px, (Color.WHITE if over else TEXT) if enabled else DIM)
	else:
		stamp(rr, text, px, Color("#383940") if over else Color("#24252a"), TEXT if enabled else FAINT)


func warn_button(r: Rect2, text: String, action: Callable, key := "") -> void:
	var k := key if key != "" else text
	var over := hit(r, action, k)
	var rr := _scaled(r, press(k))
	pill(Rect2(rr.position + Vector2(0, 5), rr.size), INK)
	stamp(rr, text.to_upper(), 21, ACCENT.lightened(0.12) if over else ACCENT)


func round_button(c: Vector2, radius: float, glyph: String, action: Callable, key: String, enabled := true) -> void:
	var r := Rect2(c - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	var over := enabled and hit(r, action, key)
	var s := press(key)
	pill(_scaled(r, s), Color(1, 1, 1, 0.2 if over else 0.12))
	Graphite.text_c(self, c + Vector2(0, 7), glyph, Graphite.mono(700), 20, a(TEXT if enabled else FAINT))


func stepper(r: Rect2, title: String, value: String, focused: bool, on_left: Callable, on_right: Callable, on_focus: Callable) -> void:
	hit(r, on_focus)
	var cy := r.get_center().y
	caps(Vector2(r.position.x + 16, cy + 6), title, TEXT if focused else DIM, 16)
	var right := Vector2(r.end.x - 16 - 20, cy)
	var left := Vector2(right.x - 20 - 132 - 20, cy)
	round_button(left, 20, "‹", on_left, "less:" + title)
	round_button(right, 20, "›", on_right, "more:" + title)
	label_c(Vector2((left.x + right.x) * 0.5, cy + 6), value.to_upper(), 17, TEXT, 700)


func row(r: Rect2, left: String, right: String, on: float, enabled := true, right_col := Color.TRANSPARENT, lead := 0.0) -> void:
	var cy := r.position.y + r.size.y * 0.5 + 6
	var weight := 700 if on > 0.5 else 500
	var col := row_color(on, enabled)
	var fl := Graphite.title(weight)
	var right_w := Graphite.width(fl, right, 17)
	var x := r.position.x + 20 + lead
	var max_left := r.end.x - x - 20.0 - right_w - 24.0
	var l := Graphite.fit(left, fl, 17, max_left)
	var lw := Graphite.width(fl, l, 17)
	Graphite.text(self, Vector2(x, cy), l, fl, 17, a(col))
	var rc := col if right_col.a <= 0.0 else right_col.lerp(Graphite.INK, on)
	Graphite.text(self, Vector2(r.end.x - 20 - right_w, cy), right, fl, 17, a(rc))
	if right != "":
		Graphite.leader(self, x + lw + 12, r.end.x - 20 - right_w - 12, cy - 1, a(Graphite.LEADER.lerp(Graphite.LEADER_ON, on)))


func row_color(on: float, enabled := true) -> Color:
	return (Color(0.902, 0.902, 0.902) if enabled else FAINT).lerp(Graphite.INK, on)


func data_row(x0: float, x1: float, y: float, key: String, value: String, value_col := TEXT, size := 16) -> void:
	var fk := Graphite.mono(500)
	var fv := Graphite.mono(700)
	var vw := Graphite.width(fv, value, size)
	var kw := Graphite.width(fk, key, size)
	var v := value
	if vw > x1 - x0 - kw - 24:
		v = Graphite.fit(value, fv, size, x1 - x0 - kw - 24)
		vw = Graphite.width(fv, v, size)
	Graphite.text(self, Vector2(x0, y), key, fk, size, a(DIM))
	Graphite.text(self, Vector2(x1 - vw, y), v, fv, size, a(value_col))
	Graphite.leader(self, x0 + kw + 12, x1 - vw - 12, y - 1, a(Graphite.LEADER))


func select_list(key: String, x: float, y: float, w: float, items: Array, selected: int, pick: Callable) -> float:
	var sel_y := spring(key, y + selected * ROW_PITCH)
	if selected >= 0:
		pill(Rect2(Vector2(x, sel_y), Vector2(w, ROW_H)), TEXT)
	for i in items.size():
		var it: Array = items[i]
		var r := Rect2(Vector2(x, y + i * ROW_PITCH), Vector2(w, ROW_H))
		var enabled: bool = it[2] if it.size() > 2 else true
		var over := hit(r, pick.bind(i), "%s:%d" % [key, i])
		var on := clampf(1.0 - absf(sel_y - r.position.y) / ROW_PITCH, 0.0, 1.0) if selected >= 0 else 0.0
		if over and i != selected:
			pill(r, Color(1, 1, 1, 0.07))
		var lead := 0.0
		var tex: Texture2D = it[4] if it.size() > 4 else null
		if tex != null:
			var slot := Rect2(Vector2(r.position.x + 14, r.position.y + 10), Vector2(104, r.size.y - 20))
			var fit := minf(slot.size.x / tex.get_width(), slot.size.y / tex.get_height())
			var ts := Vector2(tex.get_width(), tex.get_height()) * fit
			var tr := Rect2(Vector2(slot.get_center().x - ts.x * 0.5, slot.end.y - ts.y), ts)
			draw_texture_rect(tex, tr, false, a(Color(1, 1, 1, 1.0 if enabled else 0.4)))
			lead = slot.size.x + 6.0
		row(r, String(it[0]), String(it[1]), on, enabled, it[3] if it.size() > 3 else Color.TRANSPARENT, lead)
	return y + items.size() * ROW_PITCH


func segmented(key: String, r: Rect2, labels: Array, selected: int, pick: Callable, pill_cols := [], size := 15) -> void:
	pill(r, Color(INK, 0.9))
	var inner := r.grow(-4.0)
	var w := inner.size.x / labels.size()
	var px := clampf(spring(key, inner.position.x + selected * w), inner.position.x, inner.end.x - w)
	var col: Color = TEXT
	if not pill_cols.is_empty():
		var fr := clampf((px - inner.position.x) / w, 0.0, labels.size() - 1.0)
		var i0 := floori(fr)
		var i1 := mini(i0 + 1, labels.size() - 1)
		col = (pill_cols[i0] as Color).lerp(pill_cols[i1], fr - i0)
	pill(Rect2(Vector2(px, inner.position.y), Vector2(w, inner.size.y)), col)
	for i in labels.size():
		var cell := Rect2(Vector2(inner.position.x + i * w, inner.position.y), Vector2(w, inner.size.y))
		var over := hit(cell, pick.bind(i), "%s:%d" % [key, i])
		var on := clampf(1.0 - absf(px - cell.position.x) / w, 0.0, 1.0)
		var base := Color(0.81, 0.81, 0.81) if not over or i == selected else TEXT
		Graphite.text_c(self, Vector2(cell.get_center().x, cell.get_center().y + size * 0.36), String(labels[i]), Graphite.caps(), size, a(base.lerp(Graphite.INK, on)))


func top_bar(step: int, sub := "", back_action := Callable()) -> void:
	var d: DriveScene = get("drive")
	var y := 40.0
	var x := MARGIN
	if back_action.is_valid():
		_back_chevron(Rect2(x, y, 52, 52), back_action)
		x += 70.0
	else:
		wordmark(Vector2(x, y + 38))
		x += heading_width("ROADSTER RACING", 33) + 34.0
	if d != null and not d.receiver.local:
		_pair_chip(y, d.receiver.connected, x)
	var labels := ["Car", "Track" if sub == "" else sub, "Mode"]
	var first := maxf(size.x * 0.5 - 180.0, x + 164.0)
	var pitch := minf(142.0, (size.x - MARGIN - 160.0 - first) / labels.size())
	for i in labels.size():
		var r := Rect2(first + pitch * i, y - 5.0, pitch, 60.0)
		var over := hit(r, _pick_step.bind(i), "tabs:%d" % i)
		var tw := heading_width(labels[i], 22)
		var tx := r.get_center().x - tw * 0.5
		headline(Vector2(tx, y + 34), labels[i], 22, TEXT if i == step or over else Graphite.SOFT)
		if i == step:
			pill(Rect2(tx, y + 48, tw, 5), TEXT)
	var gear := Rect2(size.x - MARGIN - 145.0, y - 5, 145, 60)
	var hovered := hit(gear, _open_settings, "gear")
	headline(Vector2(gear.position.x + 18, y + 34), "Settings", 22, Color.WHITE if hovered else TEXT)


func _back_chevron(r: Rect2, action: Callable) -> void:
	var live := action.is_valid()
	var over := hit(r, action, "top_back") if live else false
	var s := press("top_back")
	var c := r.get_center()
	pill(_scaled(r, s), Color("#383940") if over else Color(INK, 0.88))
	var k := 7.0 * s
	draw_polyline(PackedVector2Array([c + Vector2(k * 0.45, -k), c + Vector2(-k * 0.55, 0), c + Vector2(k * 0.45, k)]), a(TEXT), 3.0, true)


func _pair_chip(y: float, linked: bool, tx: float) -> void:
	var chip_text := "Phone" if linked else "Pair phone"
	var chip := Rect2(Vector2(tx, y + 9), Vector2(Graphite.width(Graphite.caps(), chip_text.to_upper(), 13) + 46, 32))
	if not linked:
		var over := hit(chip, _toggle_pairing, "pair")
		var on := _pairing_open()
		pill(_scaled(chip, press("pair")), Color(1, 1, 1, 0.92 if on else (0.16 if over else 0.1)))
		draw_circle(Vector2(chip.position.x + 18, chip.get_center().y), 4.5, a(Graphite.INK if on else ACCENT), true, -1.0, true)
		caps(Vector2(chip.position.x + 31, chip.get_center().y + 5), chip_text, Graphite.INK if on else TEXT, 13)
	else:
		var over := hit(chip, _toggle_phone, "phone")
		var on := _phone_open()
		if on or over:
			pill(_scaled(chip, press("phone")), Color(1, 1, 1, 0.92 if on else 0.16))
		draw_circle(Vector2(chip.position.x + 18, chip.get_center().y), 4.5, a(Graphite.GREEN), true, -1.0, true)
		caps(Vector2(chip.position.x + 31, chip.get_center().y + 5), chip_text, Graphite.INK if on else (TEXT if over else Graphite.SOFT), 13)
	_phone_chip = chip


## Drawn last, so that a click outside the card closes it.
func _phone_card(receiver: PhoneReceiver) -> void:
	var open := _phone_open()
	var k := spring("phone_card", 1.0 if open else 0.0, 20.0, 0.78)
	if not open and k < 0.01:
		return
	if receiver.connected and Time.get_ticks_msec() - _phone_rows_at > 500:
		_phone_rows_at = Time.get_ticks_msec()
		_phone_rows = [["Connection", receiver.link_title()]]
		if receiver.link_title() == "Wi-Fi":
			_phone_rows.append(["Address", receiver.peer_ip])
		var delay: Dictionary = receiver.latencies().get(receiver.link, {})
		if not delay.is_empty():
			_phone_rows.append(["Input delay", "%.1f ms" % float(delay["p50"])])
	var r := Rect2(_phone_chip.position + Vector2(0, 44), Vector2(380, 156 + 34 * _phone_rows.size()))
	var pivot := Vector2(_phone_chip.get_center().x, r.position.y)
	layer(k, Vector2(0, (1.0 - k) * -10.0), lerpf(0.94, 1.0, k), pivot, open)
	hit(screen_rect(), _toggle_phone)
	hit(r, func() -> void: pass)
	panel(r, 0.75)
	Graphite.outline(self, r, a(Graphite.HAIRLINE), 0.0)
	heading(r.position + Vector2(24, 42), "iPhone connected", 22)
	var y := r.position.y + 78.0
	for entry: Array in _phone_rows:
		data_row(r.position.x + 24, r.end.x - 24, y, entry[0], entry[1])
		y += 34.0
	warn_button(Rect2(Vector2(r.position.x + 24, r.end.y - 76), Vector2(r.size.x - 48, 50)), "Disconnect", _disconnect_phone)
	end_layer()


func _phone_open() -> bool:
	return false


func _toggle_phone() -> void:
	pass


func _disconnect_phone() -> void:
	pass


func _pairing_open() -> bool:
	return false


func _toggle_pairing() -> void:
	pass


func _pick_step(i: int) -> void:
	var d: DriveScene = get("drive")
	if d != null:
		d.menu.set_screen(FrontEnd.SCREENS[i])


func _open_settings() -> void:
	var d: DriveScene = get("drive")
	if d != null:
		d.settings_panel.open()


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
