class_name TuningPanel
extends MenuDraw

const TOP := 40.0
const BAR_H := 50.0
const TAP_SLOP := 12.0
const BODY_TOP := 122.0
const FOOT := 64.0
const RAIL_W := 300.0
const LIST_W := 470.0
const GAP := 20.0
const CAT_PITCH := 55.0
const ROW_PITCH_T := 46.0
const ROW_H_T := 40.0
const SUB_H := 36.0
const HERO := 150
const CHANGED_INK := Color(1.0, 0.81, 0.36)
const KEYS := "↑↓ select   ←→ adjust (⇧ ×10, ⌥ ×0.1)   ⇥ or [ ] section   ⌫ reset row   ⏎ save   esc close"


class Overlay extends MenuDraw:
	var host: TuningPanel

	func _draw() -> void:
		host._draw_confirm(self)

	func _notification(what: int) -> void:
		super._notification(what)
		if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
			springs.snap("confirm", 0.0)


class RowList extends MenuDraw:
	var host: TuningPanel

	func _draw() -> void:
		host._draw_list(self)

	func _gui_input(event: InputEvent) -> void:
		if host._list_input(event):
			accept_event()
			return
		super._gui_input(event)

	func _notification(what: int) -> void:
		super._notification(what)
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = Vector2(-1, -1)


var _touch_at := Vector2.ZERO
var _touch_moved := 0.0
var _touch_down := false
var schema: TuningSchema
var category := 0
var selected := 0
var status := ""
var confirming := false

var _scroll := 0.0
var _dragging := false
var _track := Rect2()
var _grab := Rect2()
var _garage: GarageSetup
var _list: RowList
var _overlay: Overlay


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_list = RowList.new()
	_list.name = "Rows"
	_list.host = self
	_list.clip_contents = true
	_list.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_list)
	_overlay = Overlay.new()
	_overlay.name = "Confirm"
	_overlay.host = self
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)


func open_garage(room: Showroom) -> void:
	_garage = GarageSetup.new(room, schema)
	status = ""
	visible = true
	_list.visible = false
	select_field("downforce_rear")


func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if is_visible_in_tree():
			springs.snap("open", 0.0)
		else:
			if _garage != null:
				_garage = null
				category = 0
				selected = 0
				_list.visible = true
			confirming = false
			_dragging = false
			_touch_down = false
			_grab = Rect2()
			_dim_hud(1.0)
	elif what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2(-1, -1)


func _has_point(point: Vector2) -> bool:
	return _garage != null or panel_rect().has_point(point)


func panel_rect() -> Rect2:
	return Rect2(Vector2(MARGIN, TOP), Vector2(maxf(size.x - MARGIN * 2.0, 0.0), maxf(size.y - TOP - 24.0, 0.0)))


func _body_h() -> float:
	return maxf(size.y - BODY_TOP - FOOT, 200.0)


func _rail_rect() -> Rect2:
	return Rect2(Vector2(MARGIN, BODY_TOP), Vector2(RAIL_W, _body_h()))


func _list_panel() -> Rect2:
	return Rect2(Vector2(size.x - MARGIN - LIST_W, BODY_TOP), Vector2(LIST_W, _body_h()))


func _list_rect() -> Rect2:
	return _list_panel().grow(-8.0)


func _editor_rect() -> Rect2:
	var x0 := MARGIN + RAIL_W + GAP
	var x1 := size.x - MARGIN - LIST_W - GAP
	return Rect2(Vector2(x0, BODY_TOP), Vector2(maxf(x1 - x0, 280.0), 0.0))


func _categories() -> Array:
	if _garage != null:
		return _garage.groups.keys()
	return schema.categories() if schema != null else []


func _category_name() -> String:
	var cats := _categories()
	if cats.is_empty():
		return ""
	category = clampi(category, 0, cats.size() - 1)
	return cats[category]


func _rows() -> Array:
	var c := _category_name()
	if _garage != null:
		return _garage.groups.get(c, [])
	return schema.rows_in(c) if c != "" else []


func selected_row() -> int:
	var rows := _rows()
	if rows.is_empty():
		return -1
	selected = clampi(selected, 0, rows.size() - 1)
	return rows[selected]


func select_field(field_name: String) -> void:
	var i := schema.find_row(field_name)
	if i < 0:
		return
	category = _garage.section_of(i) if _garage != null else _categories().find(schema.category(i))
	selected = _rows().find(i)
	_scroll = 0.0
	_reveal()


func set_category(index: int) -> void:
	var count := _categories().size()
	if count == 0:
		return
	category = posmod(index, count)
	selected = 0
	_scroll = 0.0
	_list.springs.forget("pill")


func _select(pos: int) -> void:
	selected = pos
	_reveal()


func _layout() -> Array:
	var rows := _rows()
	var items: Array = []
	var groups := {}
	for i: int in rows:
		groups[schema.group(i)] = true
	var y := 6.0
	var last_group := ""
	for k in rows.size():
		var i: int = rows[k]
		if groups.size() > 1 and schema.group(i) != last_group:
			items.append({"sub": schema.group(i), "y": y, "h": SUB_H})
			y += SUB_H
		last_group = schema.group(i)
		items.append({"row": i, "pos": k, "y": y, "h": ROW_PITCH_T})
		y += ROW_PITCH_T
	items.append({"end": true, "y": y + 6.0, "h": 0.0})
	return items


func _content_height(items: Array) -> float:
	return float(items[-1]["y"]) if not items.is_empty() else 0.0


func _clamp_scroll(items: Array) -> void:
	_scroll = clampf(_scroll, 0.0, maxf(_content_height(items) - _list_rect().size.y, 0.0))


func _reveal() -> void:
	if _garage != null:
		return
	var items := _layout()
	var view_h := _list_rect().size.y
	for k in items.size():
		var item: Dictionary = items[k]
		if item.get("pos", -1) != selected:
			continue
		var top := float(item["y"])
		if k > 0 and items[k - 1].has("sub"):
			top = float(items[k - 1]["y"])
		var bottom := float(item["y"]) + float(item["h"])
		if top < _scroll:
			_scroll = top - 6.0
		elif bottom > _scroll + view_h:
			_scroll = bottom - view_h + 6.0
	_clamp_scroll(items)


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or schema == null:
		return
	var key := event as InputEventKey
	if confirming:
		match key.physical_keycode:
			KEY_ENTER, KEY_KP_ENTER:
				_reset_all()
			KEY_ESCAPE:
				confirming = false
		get_viewport().set_input_as_handled()
		return
	var count := _rows().size()
	match key.physical_keycode:
		KEY_UP:
			if count > 0:
				_select(wrapi(selected - 1, 0, count))
		KEY_DOWN:
			if count > 0:
				_select(wrapi(selected + 1, 0, count))
		KEY_LEFT, KEY_RIGHT:
			var row := selected_row()
			if row >= 0 and not _fixed_shift(row):
				var scale := 10.0 if key.shift_pressed else (0.1 if key.alt_pressed else 1.0)
				schema.nudge(row, -1.0 if key.physical_keycode == KEY_LEFT else 1.0, scale)
				status = ""
		KEY_TAB:
			set_category(category + (-1 if key.shift_pressed else 1))
		KEY_BRACKETLEFT:
			set_category(category - 1)
		KEY_BRACKETRIGHT:
			set_category(category + 1)
		KEY_BACKSPACE, KEY_DELETE:
			_reset_row(selected_row())
		KEY_ENTER, KEY_KP_ENTER:
			_save()
		KEY_ESCAPE:
			visible = false
		_:
			return
	get_viewport().set_input_as_handled()


func _save() -> void:
	status = schema.save()


func _reset_row(row: int) -> void:
	if row >= 0 and not _fixed_shift(row):
		schema.reset(row)
		status = ""


func _reset_section() -> void:
	for row: int in _rows():
		_reset_row(row)
	status = ""


func _reset_all() -> void:
	for row in schema.rows.size():
		_reset_row(row)
	confirming = false
	status = "Everything back to default (not saved)"


func _dim_hud(alpha: float) -> void:
	var hud := get_parent().get_node_or_null("Hud") as CanvasItem if get_parent() != null else null
	if hud != null:
		hud.modulate.a = alpha


func _update(_delta: float) -> void:
	if not visible:
		return
	_overlay.visible = confirming
	_overlay.position = Vector2.ZERO
	_overlay.size = size
	if _garage != null:
		return
	var lr := _list_rect()
	var k := springs.peek("open", 1.0)
	_dim_hud(clampf(1.0 - k, 0.0, 1.0))
	_list.position = lr.position + Vector2(0, (1.0 - k) * 22.0)
	_list.size = lr.size
	_list.modulate.a = clampf(k, 0.0, 1.0)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE if confirming else Control.MOUSE_FILTER_STOP
	_clamp_scroll(_layout())
	_list.queue_redraw()


func _total_changed() -> int:
	var total := 0
	for c: String in schema.categories():
		total += schema.changed_count(c)
	return total


func _draw() -> void:
	_begin()
	if schema == null:
		return
	var k := spring("open", 1.0, 15.0, 0.75)
	_fade = clampf(k, 0.0, 1.0)
	if _garage != null:
		_live = not confirming
		_draw_garage()
		return
	draw_rect(screen_rect(), a(Color(0, 0, 0, 0.32)))
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 150)), a(Color(0, 0, 0, 0.18)))
	_fade = 1.0
	hit(Rect2(Vector2.ZERO, size), func() -> void: pass)
	layer(k, Vector2(0, (1.0 - k) * 22.0), 0.985 + 0.015 * k, size * 0.5, not confirming)
	_draw_bar()
	_draw_rail(_rail_rect())
	panel(_list_panel())
	_draw_editor(_editor_rect())
	_draw_footer()
	end_layer()


func _draw_bar() -> void:
	var y := TOP
	heading(Vector2(MARGIN, y + 35), "Tuning", 30)
	var x := MARGIN + heading_width("Tuning", 30) + 18
	var car := schema.car_name()
	if car != "":
		caps(Vector2(x, y + 32), car, Graphite.SOFT, 14)
		x += Graphite.width(Graphite.caps(), car.to_upper(), 14) + 18
	var total := _total_changed()
	var parts: PackedStringArray = []
	if total > 0:
		parts.append("%d changed" % total)
	if schema.unsaved:
		parts.append("not saved")
	if parts.is_empty():
		caps(Vector2(x, y + 32), "Everything at default", FAINT, 14)
	else:
		caps(Vector2(x, y + 32), " · ".join(parts), ACCENT, 14)
	var close := Vector2(size.x - MARGIN - BAR_H * 0.5, y + BAR_H * 0.5)
	var cr := Rect2(close - Vector2(BAR_H, BAR_H) * 0.5, Vector2(BAR_H, BAR_H))
	var over := hit(cr, func() -> void: visible = false, "close")
	var s := press("close")
	panel(_scaled(cr, s), Graphite.GLASS_SOFT, BAR_H * 0.5)
	if over:
		draw_circle(close, BAR_H * 0.5 * s, a(Color(1, 1, 1, 0.08)), true, -1.0, true)
	label_c(close + Vector2(0, 7), "✕", 20, TEXT, 700)
	var save := Rect2(Vector2(cr.position.x - 12 - 150, y), Vector2(150, BAR_H))
	button(save, "Save ⏎", _save, true, not confirming, "save")
	var reset := Rect2(Vector2(save.position.x - 12 - 160, y), Vector2(160, BAR_H))
	button(reset, "Reset all", func() -> void: confirming = true, false, not confirming and total > 0, "reset_all")


func _draw_rail(r: Rect2) -> void:
	panel(r)
	var cats := _categories()
	var items: Array = []
	for c: String in cats:
		var n := schema.changed_count(c)
		items.append([c.to_upper(), str(n) if n > 0 else "", true, ACCENT])
	caps(r.position + Vector2(PAD + 16, 34), "Sections", DIM, 13)
	select_list("cat", r.position.x + PAD - 4, r.position.y + 52, r.size.x - PAD * 2.0 + 8, items, category, set_category)
	var c := _category_name()
	var sub := r.position.y + 52 + cats.size() * ROW_PITCH + 18
	var rs := Rect2(Vector2(r.position.x + PAD, r.end.y - PAD - 46), Vector2(r.size.x - PAD * 2.0, 46))
	if sub + 60 < rs.position.y:
		var count := schema.rows_in(c).size()
		data_row(r.position.x + PAD + 16, r.end.x - PAD - 16, sub + 20, "SETTINGS", str(count), TEXT, 14)
		var n := schema.changed_count(c)
		data_row(r.position.x + PAD + 16, r.end.x - PAD - 16, sub + 48, "CHANGED", str(n), ACCENT if n > 0 else DIM, 14)
	button(rs, "Reset section", _reset_section, false, schema.changed_count(c) > 0 and not confirming, "reset_section")


func _draw_editor(r: Rect2) -> void:
	var row := selected_row()
	if row < 0:
		return
	var x0 := r.position.x + 32
	var x1 := r.end.x - 32
	var toggle := schema.is_toggle(row)
	var changed := schema.changed(row)
	var help_lines := _wrap(schema.help(row), Graphite.title(600), 19, x1 - x0)
	var h := 52.0 + 40.0 + HERO * 0.82 + 36.0 + 60.0 + 28.0 + help_lines.size() * 26.0 + 30.0
	var card := Rect2(r.position, Vector2(r.size.x, spring("card_h", h, 18.0, 0.85)))
	panel(card)
	var y := card.position.y + 52
	caps(Vector2(x0, y - 16), schema.group(row), FAINT, 12)
	heading(Vector2(x0, y + 22), schema.label(row), 32, TEXT, x1 - x0 - 150)
	y += 40.0 + HERO * 0.82
	var value := schema.display(row).to_upper() if toggle else schema.display(row)
	var lo := schema.min_value(row)
	var hi := schema.max_value(row)
	var span := maxf(hi - lo, 1e-9)
	var t := clampf((schema.value(row) - lo) / span, 0.0, 1.0)
	var ts := t if _dragging else spring("t:%d" % row, t, 18.0, 0.7)
	if _dragging:
		springs.snap("t:%d" % row, t)
	var trail := spring("trail:%d" % row, t, 9.0, 0.9)
	var lean := 0.0 if toggle else clampf((t - trail) * 0.9, -0.16, 0.16)
	var grow := spring("grow", 1.06 if _dragging else 1.0, 20.0, 0.5)
	var hw := Graphite.hero_width(value, HERO) * grow
	draw_set_transform_matrix(_xf * Transform2D(0.0, Vector2(grow, grow), lean, Vector2(x0, y)))
	Graphite.hero(self, Vector2.ZERO, value, HERO, _fade)
	if changed:
		Graphite.text(self, Vector2.ZERO, value, Graphite.display(), HERO, a(CHANGED_INK))
	draw_set_transform_matrix(_xf)
	var unit := schema.unit(row)
	if unit != "":
		label(Vector2(x0 + hw + 14, y - 12), unit, 22, DIM, 700)
	var chip_k := spring("chip:%d" % row, 1.0 if changed else 0.0, 16.0, 0.6)
	if chip_k > 0.02:
		var dt := "↺  " + schema.format_value(row, schema.default_value(row))
		var cw := text_width(dt, 16, 700) + 30
		var chip := Rect2(Vector2(x1 - cw, card.position.y + 30), Vector2(cw, 36))
		var over := hit(chip, _reset_row.bind(row), "chip") and changed
		var cs := chip_k * press("chip")
		var rr := _scaled(chip, cs)
		if over:
			pill(rr, Color(ACCENT, 0.16))
		Graphite.outline(self, rr, a(ACCENT, chip_k), rr.size.y * 0.5, 1.6)
		label_c(Vector2(rr.get_center().x, rr.get_center().y + 6), dt, 16, Color(ACCENT, chip_k), 700)
	y += 36.0
	if toggle:
		var seg := Rect2(Vector2(x0, y), Vector2(minf(320.0, x1 - x0), 52))
		segmented("toggle:%d" % row, seg, ["OFF", "ON"], 1 if schema.value(row) > 0.5 else 0, _set_toggle.bind(row), [TEXT, GOOD], 16)
		_track = Rect2()
		_grab = Rect2()
	else:
		var cy := y + 26
		round_button(Vector2(x0 + 24, cy), 24, "‹", _step.bind(row, -1.0), "less", schema.value(row) > lo + schema.step(row) * 0.01)
		round_button(Vector2(x1 - 24, cy), 24, "›", _step.bind(row, 1.0), "more", schema.value(row) < hi - schema.step(row) * 0.01)
		_track = Rect2(Vector2(x0 + 24 + 24 + 24, cy - 3), Vector2((x1 - 72) - (x0 + 72), 6))
		_grab = _track.grow_individual(16, 22, 16, 22)
		_draw_slider(row, ts, lo, hi, span)
	y += 60.0
	var def_w := Graphite.width(Graphite.caps(), "DEFAULT ", 13)
	caps(Vector2(x0, y + 8), "Default", FAINT, 13)
	label(Vector2(x0 + def_w, y + 8), "%s %s" % [schema.format_value(row, schema.default_value(row)), unit], 13, FAINT, 700)
	y += 28.0
	var ty := y + 22
	for line: String in help_lines:
		if ty > card.end.y - 12.0:
			break
		Graphite.text(self, Vector2(x0, ty), line, Graphite.title(600), 19, a(Graphite.MUTED))
		ty += 26.0


func _draw_slider(row: int, ts: float, lo: float, hi: float, span: float) -> void:
	var tr := _track
	Graphite.dotted_bar(self, Rect2(tr.position.x, tr.position.y - 2, tr.size.x, tr.size.y + 4), a(Color(1, 1, 1, 0.38)), 14.0, 2.0)
	var zero := clampf((0.0 - lo) / span, 0.0, 1.0) if lo < 0.0 and hi > 0.0 else 0.0
	var ax := tr.position.x + tr.size.x * minf(zero, ts)
	var bx := tr.position.x + tr.size.x * maxf(zero, ts)
	pill(Rect2(Vector2(ax, tr.position.y), Vector2(maxf(bx - ax, 0.0), tr.size.y)), TEXT)
	var d := clampf((schema.default_value(row) - lo) / span, 0.0, 1.0)
	var dx := tr.position.x + tr.size.x * d
	draw_rect(Rect2(Vector2(dx - 1.5, tr.get_center().y - 16), Vector2(3, 32)), a(ACCENT))
	var over := _grab.has_point(hover) and not confirming
	var knob := Vector2(tr.position.x + tr.size.x * ts, tr.get_center().y)
	var kr := 17.0 * spring("knob", 1.25 if _dragging else (1.08 if over else 1.0), 20.0, 0.5)
	draw_circle(knob + Vector2(0, 4), kr + 2.0, a(Color(0, 0, 0, 0.35)), true, -1.0, true)
	draw_circle(knob, kr, a(TEXT), true, -1.0, true)


func _draw_footer() -> void:
	var y := size.y - 30.0
	var x := MARGIN + 16
	var right := size.x - MARGIN - 16
	if status != "":
		var failed := status.begins_with("Save failed")
		var col := Graphite.RED if failed else GOOD
		var st := Graphite.fit(status.to_upper(), Graphite.mono(700), 13, LIST_W - 30)
		var sw := Graphite.width(Graphite.mono(700), st, 13)
		draw_circle(Vector2(right - sw - 14, y - 5), 4.5, a(col), true, -1.0, true)
		label(Vector2(right - sw, y), st, 13, col, 700)
		right -= sw + 40
	if not touch_ui():
		caps(Vector2(x, y), Graphite.fit(KEYS.to_upper(), Graphite.caps(), 12, right - x), Color(1, 1, 1, 0.55), 12)


func _draw_confirm(c: MenuDraw) -> void:
	c._begin()
	var k := c.spring("confirm", 1.0, 16.0, 0.75)
	c._fade = clampf(k, 0.0, 1.0)
	c.scrim(0.45)
	c._fade = 1.0
	c.hit(Rect2(Vector2.ZERO, c.size), func() -> void: pass)
	var w := 560.0
	var box := Rect2(Vector2(c.size.x * 0.5 - w * 0.5, c.size.y * 0.5 - 130), Vector2(w, 260))
	c.layer(k, Vector2(0, (1.0 - k) * 18.0), 0.96 + 0.04 * k, box.get_center())
	c.pill(Rect2(box.position + Vector2(0, 14), box.size), Color(0, 0, 0, 0.3), PANEL_R)
	c.pill(box, Color(0.075, 0.075, 0.08, 0.97), PANEL_R)
	Graphite.outline(c, box, c.a(Graphite.HAIRLINE), PANEL_R, 1.0)
	c.heading(box.position + Vector2(36, 66), "Reset everything?", 32)
	Graphite.text(c, box.position + Vector2(36, 106), "Every setting in every section goes back to its default.", Graphite.title(600), 18, c.a(Graphite.MUTED), w - 72)
	Graphite.text(c, box.position + Vector2(36, 132), "Nothing is written to disk until you save.", Graphite.title(600), 18, c.a(Graphite.MUTED), w - 72)
	var bw := (w - 72 - 14) * 0.5
	var cancel := Rect2(box.position + Vector2(36, 168), Vector2(bw, 56))
	var over := c.hit(cancel, func() -> void: confirming = false, "confirm_cancel")
	var cr := c._scaled(cancel, c.press("confirm_cancel"))
	c.pill(cr, Color(1, 1, 1, 0.18 if over else 0.12))
	c.caps_c(Vector2(cr.get_center().x, cr.get_center().y + 6), "Cancel", TEXT, 17)
	c.warn_button(Rect2(box.position + Vector2(50 + bw, 168), Vector2(bw, 56)), "Reset all", _reset_all, "confirm_reset")
	c.caps(Vector2(box.position.x + 36, box.end.y + 34), "⏎ reset   esc cancel", Color(1, 1, 1, 0.55), 13)
	c.end_layer()


func _draw_list(c: MenuDraw) -> void:
	c._begin()
	if schema == null:
		return
	var w := c.size.x
	var items := _layout()
	var sel_y := 0.0
	for item: Dictionary in items:
		if item.get("pos", -1) == selected:
			sel_y = float(item["y"])
	var py := c.spring("pill", sel_y) - _scroll
	if not _rows().is_empty():
		c.pill(Rect2(Vector2(4, py), Vector2(w - 8, ROW_H_T)), TEXT)
	for item: Dictionary in items:
		var y := float(item["y"]) - _scroll
		var h := float(item["h"])
		if y + h < 0.0 or y > c.size.y:
			continue
		if item.has("sub"):
			c.caps(Vector2(22, y + 24), String(item["sub"]), DIM, 12)
		elif item.has("row"):
			var on := clampf(1.0 - absf(py - y) / ROW_PITCH_T, 0.0, 1.0)
			_draw_row(c, int(item["row"]), int(item["pos"]), Rect2(Vector2(4, y), Vector2(w - 8, ROW_H_T)), on)


func _draw_row(c: MenuDraw, i: int, pos: int, rr: Rect2, on: float) -> void:
	var over := c.hit(rr, _select.bind(pos), "row:%d" % i)
	if over and pos != selected:
		c.pill(rr, Color(1, 1, 1, 0.07))
	var changed := schema.changed(i)
	var cy := rr.get_center().y
	if changed:
		c.draw_circle(Vector2(rr.position.x + 18, cy), 4.0, c.a(ACCENT), true, -1.0, true)
	var col := Graphite.SOFT.lerp(Graphite.INK, on)
	var fl := Graphite.caps(700 if on > 0.5 else 500)
	var fv := Graphite.mono(700)
	var unit := schema.unit(i)
	var value := schema.display(i).to_upper() if schema.is_toggle(i) else schema.display(i)
	var uw := Graphite.width(Graphite.mono(500), unit, 12) + 6.0 if unit != "" else 0.0
	var vw := Graphite.width(fv, value, 15)
	var right := rr.end.x - 16
	if unit != "":
		Graphite.text(c, Vector2(right - uw + 6.0, cy + 5), unit, Graphite.mono(500), 12, c.a(DIM.lerp(Color(0.3, 0.3, 0.3), on)))
	Graphite.text(c, Vector2(right - uw - vw, cy + 5), value, fv, 15, c.a(col if not changed or on > 0.5 else CHANGED_INK))
	var lx := rr.position.x + 32
	var max_l := right - uw - vw - 24 - lx
	var l := Graphite.fit(schema.label(i).to_upper(), fl, 14, max_l)
	var lw := Graphite.width(fl, l, 14)
	Graphite.text(c, Vector2(lx, cy + 5), l, fl, 14, c.a(col))
	Graphite.leader(c, lx + lw + 10, right - uw - vw - 10, cy + 4, c.a(Graphite.LEADER.lerp(Graphite.LEADER_ON, on)))


func _list_input(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if mb != null and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if mb.pressed:
			_scroll += (-1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0) * 40.0 * maxf(mb.factor, 1.0)
			_clamp_scroll(_layout())
		return true
	return false


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		hover = mb.position
		if mb.pressed and not confirming and _grab.has_area() and _grab.has_point(mb.position):
			_dragging = true
			_set_from_x(mb.position.x)
			accept_event()
			return
		if not mb.pressed and _dragging:
			_dragging = false
			accept_event()
			return
	var mm := event as InputEventMouseMotion
	if mm != null and _dragging:
		hover = mm.position
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_dragging = false
		else:
			_set_from_x(mm.position.x)
		accept_event()
		return
	if _garage == null and touch_ui() and _touch_scroll(mb, mm):
		accept_event()
		return
	super._gui_input(event)


func _touch_scroll(mb: InputEventMouseButton, mm: InputEventMouseMotion) -> bool:
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			hover = mb.position
			_touch_at = mb.position
			_touch_moved = 0.0
			_touch_down = true
			return true
		if _touch_down:
			_touch_down = false
			if _touch_moved < TAP_SLOP:
				click_at(_touch_at)
			return true
	if mm != null and _touch_down:
		_touch_moved += mm.relative.length()
		if _touch_moved >= TAP_SLOP:
			_scroll -= mm.relative.y
			_clamp_scroll(_layout())
		return true
	return false


func _set_from_x(x: float) -> void:
	var i := selected_row()
	if i < 0 or not _track.has_area():
		return
	var lo := schema.min_value(i)
	var hi := schema.max_value(i)
	var t := clampf((x - _track.position.x) / maxf(_track.size.x, 1.0), 0.0, 1.0)
	var v := lo + t * (hi - lo)
	v = clampf(lo + snappedf(v - lo, schema.step(i)), lo, hi)
	schema.set_value(i, v)
	status = ""


func _step(i: int, direction: float) -> void:
	var scale := 10.0 if Input.is_key_pressed(KEY_SHIFT) else (0.1 if Input.is_key_pressed(KEY_ALT) else 1.0)
	schema.nudge(i, direction, scale)
	status = ""


func _set_toggle(v: int, i: int) -> void:
	schema.set_value(i, float(v))
	status = ""


func _wrap(s: String, font: Font, font_size: int, max_w: float) -> PackedStringArray:
	var lines: PackedStringArray = []
	var line := ""
	for word in s.split(" ", false):
		var next := word if line == "" else line + " " + word
		if Graphite.width(font, next, font_size) > max_w and line != "":
			lines.append(line)
			line = word
		else:
			line = next
	if line != "":
		lines.append(line)
	return lines


func _draw_garage() -> void:
	var full := screen_rect()
	var dark := a(Color(INK, 0.98))
	var clear := Color(INK, 0)
	var top := full.position.y
	var bottom := full.end.y
	var left := full.position.x
	var right := full.end.x
	var split := size.x * 0.34
	draw_polygon(PackedVector2Array([Vector2(left, top), Vector2(right, top), Vector2(right, 196), Vector2(left, 196)]), PackedColorArray([dark, dark, clear, clear]))
	draw_polygon(PackedVector2Array([Vector2(left, bottom), Vector2(right, bottom), Vector2(right, bottom - 325), Vector2(left, bottom - 325)]), PackedColorArray([dark, dark, clear, clear]))
	draw_colored_polygon(PackedVector2Array([Vector2(left, top), Vector2(split, top), Vector2(split - 32, bottom), Vector2(left, bottom)]), a(INK))
	wordmark(Vector2(MARGIN, 72))
	var end := size.x - MARGIN
	var start := split + 16.0
	var avail := end - start
	var save := Rect2(end - 276, 30, 142, 58)
	button(Rect2(end - 118, 30, 118, 58), "Done", func() -> void: visible = false, false, true, "close")
	button(save, "Save", _save, true, not confirming, "save")
	button(Rect2(save.position.x - 158, 30, 142, 58), "Reset all", func() -> void: confirming = true, false, _total_changed() > 0, "reset_all")
	var title := status if status != "" else schema.car_name().to_upper() + ("   /   Unsaved" if schema.unsaved else "")
	italic(Vector2(start, 68), Graphite.fit(title, Graphite.title(850), 24, avail - 460), 24, Graphite.RED if status.begins_with("Save failed") else TEXT, 850, 2)
	_garage.parts(self)
	_garage_menu(split - 58.0)
	_garage_editor(start, end)


func _garage_menu(end: float) -> void:
	var cats := _categories()
	var row := selected_row()
	if row < 0:
		return
	var fields := _rows()
	var tabs := {}
	if _category_name() == "Feedback":
		for i: int in fields:
			var sub := schema.group(i)
			if not tabs.has(sub):
				tabs[sub] = []
			tabs[sub].append(i)
		fields = tabs[schema.group(row)]
	var count := fields.size()
	var limit := 4 if count > 5 else 5
	var page := fields.find(row) / limit
	var start := page * limit
	var stop := mini(start + limit, count)
	var lines := cats.size() + stop - start + int(count > limit) + int(not tabs.is_empty())
	var y := 112.0
	var pitch := minf((size.y - y - 30.0) / lines, 68.0)
	var x := MARGIN
	var w := end - x
	var px := clampi(roundi(pitch * 0.47), 19, 26)
	var small := clampi(roundi(pitch * 0.405), 17, 22)
	for j in cats.size():
		var name: String = cats[j]
		var on := j == category
		var r := Rect2(x, y, w, pitch)
		var over := hit(r, set_category.bind(j), "section:" + name)
		if on:
			pill(Rect2(-offset_left - 12, y, end + offset_left + 12, pitch), TEXT)
		elif over:
			pill(r, Color(1, 1, 1, 0.12))
		var color := INK if on else TEXT
		var base := y + pitch * 0.5
		italic(Vector2(x, base + px * 0.36), name.to_upper() if on else name, px, color)
		var list: Array = _garage.groups[name]
		var changed := list.any(schema.changed)
		var badge := ("* " if changed else "") + "%02d" % list.size()
		Graphite.text_r(self, Vector2(end - 6, base + 7), badge, Graphite.display(), 23, a(color, 0.8))
		y += pitch
		if not on:
			draw_line(Vector2(x, y), Vector2(end, y), a(Color(1, 1, 1, 0.16)))
			continue
		if not tabs.is_empty():
			var tw := w / tabs.size()
			var tx := x
			for sub: String in tabs:
				var tr := Rect2(tx, y + 3, tw, pitch - 6)
				hit(tr, select_field.bind(schema.field(tabs[sub][0])), "sub:" + sub)
				stamp(tr, GarageSetup.FEEDBACK.get(sub, sub), 18, Color("#414145") if schema.group(row) == sub else INK, TEXT)
				tx += tw
			y += pitch
		for k in range(start, stop):
			var f: int = fields[k]
			var rr := Rect2(x, y, w, pitch)
			var hovered := hit(rr, select_field.bind(schema.field(f)), "field:" + schema.field(f))
			var col := TEXT if row == f or hovered else Graphite.SOFT
			if row == f:
				pill(Rect2(x, y + pitch * 0.3, 7, pitch * 0.4), TEXT)
			var val := _garage_value(f) + (" *" if schema.changed(f) else "")
			var vw := Graphite.width(Graphite.title(700), val, small)
			var pos := Vector2(x + 18, rr.get_center().y + small * 0.35)
			var font := Graphite.title(800 if row == f else 550)
			Graphite.text(self, pos, Graphite.fit(schema.label(f), font, small, w - vw - 36.0), font, small, a(col))
			Graphite.text_r(self, Vector2(end - 6, pos.y), val, Graphite.title(700), small, a(col))
			y += pitch
			draw_line(Vector2(x, y), Vector2(end, y), a(Color(1, 1, 1, 0.16)))
		if count > limit:
			var pages := ceili(count / float(limit))
			for dir in [-1, 1]:
				var next := posmod(page + dir, pages) * limit
				var ar := Rect2(x if dir < 0 else end - w * 0.25, y + 2, w * 0.25, pitch - 4)
				hit(ar, select_field.bind(schema.field(fields[next])), "page:%d" % dir)
				stamp(ar, "←" if dir < 0 else "→", 23, Color("#222327"), TEXT)
			label_c(Vector2(x + w * 0.5, y + pitch * 0.5 + 6), "%d–%d / %d" % [start + 1, stop, count], 16, TEXT)
			y += pitch


func _fixed_shift(row: int) -> bool:
	return _garage != null and schema.car.tuning.gear_ratios.size() == 1 and schema.field(row) in ["shift_up_rpm", "shift_down_rpm"]


func _garage_value(row: int) -> String:
	if _fixed_shift(row):
		return "Single speed"
	if schema.field(row) in ["rear_steer_low", "rear_steer_high"]:
		return "%.1f%%" % (schema.value(row) * schema.display_scale(row))
	var unit := schema.unit(row)
	var separator := "" if unit in ["", "°", "%", "×", ":1"] else " "
	return schema.display(row) + separator + unit


func _garage_editor(x0: float, x1: float) -> void:
	var row := selected_row()
	_grab = Rect2()
	_track = Rect2()
	if row < 0:
		return
	var w := x1 - x0
	var y := size.y - 160.0
	var value := _garage_value(row)
	var px := 50
	var f := Graphite.display()
	var vw := Graphite.width(f, value, px)
	Graphite.slant(self, Vector2(x1 - vw - 6, y), value, f, px, a(TEXT), _xf, 3)
	var fs := mini(38, int(38 * (w - vw - 32) / maxf(1.0, Graphite.width(Graphite.title(850), schema.label(row), 38))))
	italic(Vector2(x0, y), schema.label(row), fs, TEXT, 850, 3)
	var cy := y + 49.0
	if _fixed_shift(row):
		Graphite.text(self, Vector2(x0, cy + 8), "Shift points apply to cars with multiple gears.", Graphite.title(550), 22, a(TEXT))
		return
	if schema.is_toggle(row):
		segmented("garage_toggle", Rect2(x0, cy - 26, w, 52), ["OFF", "ON"], int(schema.value(row)), _set_toggle.bind(row))
	else:
		var lo := schema.min_value(row)
		var span := maxf(0.00001, schema.max_value(row) - lo)
		_track = Rect2(x0 + 94.0, cy - 5.0, w - 188.0, 10)
		_grab = _track.grow(24)
		var frac := clampf((schema.value(row) - lo) / span, 0.0, 1.0)
		pill(_track, Color("#535357"))
		pill(Rect2(_track.position, Vector2(_track.size.x * frac, 10)), TEXT)
		var dx := _track.position.x + _track.size.x * frac
		pill(Rect2(dx - 10, cy - 22, 20, 44), INK)
		pill(Rect2(dx - 7, cy - 19, 14, 38), Color.WHITE)
		button(Rect2(x0, cy - 26, 62, 52), "−", _step.bind(row, -1.0), false, true, "less")
		button(Rect2(x1 - 62, cy - 26, 62, 52), "+", _step.bind(row, 1.0), false, true, "more")
	var lines := _wrap(schema.help(row), Graphite.title(550), 21, w - 290)
	for i in mini(2, lines.size()):
		Graphite.text(self, Vector2(x0, y + 110 + i * 25), lines[i], Graphite.title(550), 21, a(TEXT))
	button(Rect2(x1 - 267, y + 89, 100, 48), "Reset", _reset_row.bind(row), false, schema.changed(row), "reset")
	button(Rect2(x1 - 154, y + 89, 154, 48), "Reset section", _reset_section, false, true, "reset_section")
