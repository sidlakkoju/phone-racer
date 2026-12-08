class_name TuningPanel
extends MenuDraw

const MAX_SIZE := Vector2(1320, 820)
const MARGIN := Vector2(48, 36)
const HEADER_H := 82.0
const FOOTER_H := 38.0
const RAIL_W := 252.0
const CAT_H := 58.0
const PANE_HEAD_H := 50.0
const ROW_H := 60.0
const SUB_H := 32.0
const STEP_W := 30.0
const VALUE_W := 132.0
const CHIP_W := 100.0
const AMBER := Color(1.0, 0.76, 0.28)
const AMBER_TINT := Color(1.0, 0.76, 0.28, 0.08)
const BG := Color(0.03, 0.035, 0.05, 0.95)
const KEYS := "↑↓ select   ←→ adjust (⇧ ×10, ⌥ ×0.1)   Tab or [ ] section   ⌫ reset row   ⏎ save   Esc close"


class RowList extends MenuDraw:
	var host: TuningPanel

	func _draw() -> void:
		host._draw_list(self)

	func _gui_input(event: InputEvent) -> void:
		if host._list_input(self, event):
			accept_event()
			return
		super._gui_input(event)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = Vector2(-1, -1)


var schema: TuningSchema
var category := 0
var selected := 0
var status := ""
var confirming := false

var _scroll := 0.0
var _drag := -1
var _tracks: Array = []
var _list: RowList


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_list = RowList.new()
	_list.name = "Rows"
	_list.host = self
	_list.clip_contents = true
	_list.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_list)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		confirming = false
		_drag = -1
	elif what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2(-1, -1)


func _has_point(point: Vector2) -> bool:
	return panel_rect().has_point(point)


func panel_rect() -> Rect2:
	var s := Vector2(minf(size.x - MARGIN.x * 2.0, MAX_SIZE.x), minf(size.y - MARGIN.y * 2.0, MAX_SIZE.y))
	return Rect2(((size - s) * 0.5).floor(), s)


func _list_rect() -> Rect2:
	var r := panel_rect()
	var top := r.position.y + HEADER_H + PANE_HEAD_H
	return Rect2(Vector2(r.position.x + RAIL_W, top), Vector2(r.size.x - RAIL_W, r.end.y - FOOTER_H - top))


func _categories() -> Array:
	return schema.categories() if schema != null else []


func _category_name() -> String:
	var cats := _categories()
	if cats.is_empty():
		return ""
	category = clampi(category, 0, cats.size() - 1)
	return cats[category]


func _rows() -> Array:
	var c := _category_name()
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
	category = _categories().find(schema.category(i))
	selected = schema.rows_in(schema.category(i)).find(i)
	_scroll = 0.0
	_reveal()


func set_category(index: int) -> void:
	var count := _categories().size()
	if count == 0:
		return
	category = posmod(index, count)
	selected = 0
	_scroll = 0.0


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
		items.append({"row": i, "pos": k, "y": y, "h": ROW_H})
		y += ROW_H
	items.append({"end": true, "y": y + 6.0, "h": 0.0})
	return items


func _content_height(items: Array) -> float:
	return float(items[-1]["y"]) if not items.is_empty() else 0.0


func _clamp_scroll(items: Array) -> void:
	_scroll = clampf(_scroll, 0.0, maxf(_content_height(items) - _list_rect().size.y, 0.0))


func _reveal() -> void:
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
				selected = wrapi(selected - 1, 0, count)
				_reveal()
		KEY_DOWN:
			if count > 0:
				selected = wrapi(selected + 1, 0, count)
				_reveal()
		KEY_LEFT, KEY_RIGHT:
			var row := selected_row()
			if row >= 0:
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
	if row >= 0:
		schema.reset(row)
		status = ""


func _reset_section() -> void:
	schema.reset_category(_category_name())
	status = ""


func _reset_all() -> void:
	schema.reset_all()
	confirming = false
	status = "Everything back to default (not saved)"


func _process(_delta: float) -> void:
	if not visible:
		return
	var lr := _list_rect()
	_list.position = lr.position
	_list.size = lr.size
	_list.visible = not confirming
	_clamp_scroll(_layout())
	queue_redraw()
	_list.queue_redraw()


func _draw() -> void:
	_begin()
	if schema == null:
		return
	var r := panel_rect()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.3))
	hit(r, func() -> void: pass)
	panel(r, BG)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 5)), ACCENT)
	_draw_header(r)
	var body := Rect2(r.position + Vector2(0, HEADER_H), Vector2(r.size.x, r.size.y - HEADER_H - FOOTER_H))
	_draw_rail(Rect2(body.position, Vector2(RAIL_W, body.size.y)))
	var pane := Rect2(Vector2(body.position.x + RAIL_W, body.position.y), Vector2(body.size.x - RAIL_W, body.size.y))
	if confirming:
		_draw_confirm(pane)
	else:
		_draw_pane_head(pane)
	draw_line(Vector2(r.position.x, r.end.y - FOOTER_H), Vector2(r.end.x, r.end.y - FOOTER_H), Color(1, 1, 1, 0.08), 1.0)
	var keys_w := r.size.x - 48.0
	if status != "":
		var failed := status.begins_with("Save failed")
		label_r(Vector2(r.end.x - 24, r.end.y - 14), status, 14, ACCENT if failed else GOOD, 700)
		keys_w -= text_width(status, 14, 700) + 24.0
	label(Vector2(r.position.x + 24, r.end.y - 14), _fit(KEYS, 13, keys_w), 13, FAINT)


func _draw_header(r: Rect2) -> void:
	var title := "TUNING"
	label(r.position + Vector2(24, 44), title, 26, TEXT, 850)
	var car := schema.car_name()
	if car != "":
		label(r.position + Vector2(24 + text_width(title, 26, 850) + 14, 44), car, 15, DIM, 600)
	var total := 0
	for c: String in _categories():
		total += schema.changed_count(c)
	var summary := "Everything at default"
	if total > 0:
		summary = "%d changed" % total
	if schema.unsaved:
		summary += ", not saved"
	label(r.position + Vector2(24, 68), summary, 14, AMBER if total > 0 or schema.unsaved else DIM, 700)
	var y := r.position.y + 22.0
	var close := Rect2(Vector2(r.end.x - 24 - 40, y), Vector2(40, 40))
	var save := Rect2(Vector2(close.position.x - 12 - 128, y), Vector2(128, 40))
	var reset := Rect2(Vector2(save.position.x - 10 - 134, y), Vector2(134, 40))
	button(reset, "RESET ALL", func() -> void: confirming = true, false, not confirming)
	button(save, "SAVE  ⏎", _save, true, not confirming)
	button(close, "✕", func() -> void: visible = false)
	draw_line(Vector2(r.position.x, r.position.y + HEADER_H), Vector2(r.end.x, r.position.y + HEADER_H), Color(1, 1, 1, 0.08), 1.0)


func _draw_rail(rail: Rect2) -> void:
	draw_rect(rail, Color(0, 0, 0, 0.22))
	var cats := _categories()
	var y := rail.position.y + 12.0
	for k in cats.size():
		var c: String = cats[k]
		var rr := Rect2(Vector2(rail.position.x + 12, y), Vector2(rail.size.x - 24, CAT_H - 6))
		if rr.end.y > rail.end.y:
			break
		var over := hit(rr, set_category.bind(k)) and not confirming
		var on := k == category
		draw_rect(rr, ROW_ON if on else (ROW if over else Color(0, 0, 0, 0)))
		if on:
			draw_rect(Rect2(rr.position, Vector2(4, rr.size.y)), ACCENT)
		var changed := schema.changed_count(c)
		var badge_w := 0.0
		if changed > 0:
			var text := str(changed)
			badge_w = maxf(text_width(text, 12, 800) + 14.0, 24.0)
			var badge := Rect2(Vector2(rr.end.x - 10 - badge_w, rr.get_center().y - 11), Vector2(badge_w, 22))
			draw_rect(badge, AMBER)
			label_c(Vector2(badge.get_center().x, badge.get_center().y + 5), text, 12, Color(0.1, 0.08, 0.02), 800)
		var text_w := rr.size.x - 34.0 - badge_w
		label(Vector2(rr.position.x + 18, rr.position.y + 22), _fit(c, 16, text_w, 800), 16, TEXT if on else DIM, 800)
		label(Vector2(rr.position.x + 18, rr.position.y + 40), _fit(_subtitle(c), 12, text_w), 12, FAINT)
		y += CAT_H


func _subtitle(c: String) -> String:
	var names: PackedStringArray = []
	for i: int in schema.rows_in(c):
		var g := schema.group(i)
		if not names.has(g):
			names.append(g)
	if names.size() <= 1:
		return "%d settings" % schema.rows_in(c).size()
	return ", ".join(names)


func _draw_pane_head(pane: Rect2) -> void:
	var c := _category_name()
	if c == "":
		return
	var count := schema.rows_in(c).size()
	var n := schema.changed_count(c)
	var head := "%s  ·  %d %s" % [c.to_upper(), count, "SETTING" if count == 1 else "SETTINGS"]
	label(Vector2(pane.position.x + 28, pane.position.y + 32), head, 15, TEXT, 850)
	var reset := Rect2(Vector2(pane.end.x - 24 - 132, pane.position.y + 12), Vector2(132, 30))
	button(reset, "Reset section", _reset_section, false, n > 0)
	if n > 0:
		label_r(Vector2(reset.position.x - 14, pane.position.y + 32), "%d changed" % n, 13, AMBER, 700)
	if _scroll > 0.5:
		var lr := _list_rect()
		draw_rect(Rect2(lr.position, Vector2(lr.size.x, 1)), Color(1, 1, 1, 0.1))


func _draw_confirm(pane: Rect2) -> void:
	var w := minf(480.0, pane.size.x - 48.0)
	var box := Rect2(Vector2(pane.get_center().x - w * 0.5, pane.position.y + 70), Vector2(w, 196))
	hit(pane, func() -> void: pass)
	draw_rect(box, Color(1, 1, 1, 0.07))
	draw_rect(Rect2(box.position, Vector2(box.size.x, 3)), ACCENT)
	label(box.position + Vector2(24, 44), "Reset everything?", 22, TEXT, 850)
	label(box.position + Vector2(24, 74), _fit("Every setting in every section goes back to its default.", 14, w - 48), 14, DIM)
	label(box.position + Vector2(24, 96), _fit("Nothing is written to disk until you save.", 14, w - 48), 14, DIM)
	var bw := (w - 48 - 12) * 0.5
	button(Rect2(box.position + Vector2(24, 126), Vector2(bw, 44)), "Cancel", func() -> void: confirming = false)
	button(Rect2(box.position + Vector2(36 + bw, 126), Vector2(bw, 44)), "Reset all", _reset_all, true)
	label(Vector2(box.position.x + 24, box.end.y + 28), "⏎ reset   Esc cancel", 13, FAINT)


func _draw_list(c: MenuDraw) -> void:
	c._begin()
	_tracks.clear()
	if schema == null:
		return
	var w := c.size.x
	for item: Dictionary in _layout():
		var y := float(item["y"]) - _scroll
		var h := float(item["h"])
		if y + h < 0.0 or y > c.size.y:
			continue
		if item.has("sub"):
			c.caps(Vector2(28, y + 22), String(item["sub"]), ACCENT, 12)
		elif item.has("row"):
			_draw_row(c, int(item["row"]), int(item["pos"]), Rect2(Vector2(14, y), Vector2(w - 28, h - 6)))


func _draw_row(c: MenuDraw, i: int, pos: int, rr: Rect2) -> void:
	var on := pos == selected
	var changed := schema.changed(i)
	var over := c.hit(rr, func() -> void: selected = pos)
	var bg := ROW_ON if on else (Color(1, 1, 1, 0.09) if over else ROW)
	c.draw_rect(rr, bg)
	if changed:
		c.draw_rect(rr, AMBER_TINT)
		c.draw_rect(rr, Color(AMBER, 0.35), false, 1.0)
	if on:
		c.draw_rect(Rect2(rr.position, Vector2(4, rr.size.y)), ACCENT)
	var label_w := floorf(rr.size.x * 0.34)
	var chip := Rect2(Vector2(rr.end.x - 12 - CHIP_W, rr.get_center().y - 14), Vector2(CHIP_W, 28))
	var value_box := Rect2(Vector2(chip.position.x - 10 - VALUE_W, rr.position.y), Vector2(VALUE_W, rr.size.y))
	var control_x := rr.position.x + 18 + label_w + 12
	var control := Rect2(Vector2(control_x, rr.position.y), Vector2(value_box.position.x - 16 - control_x, rr.size.y))
	c.label(Vector2(rr.position.x + 18, rr.position.y + 23), _fit(schema.label(i), 16, label_w, 700), 16, AMBER if changed else TEXT, 700)
	c.label(Vector2(rr.position.x + 18, rr.position.y + 42), _fit(schema.help(i), 12, label_w), 12, DIM)
	if changed:
		var text := "↺  " + schema.format_value(i, schema.default_value(i))
		var chip_over := c.hit(chip, _reset_row.bind(i))
		c.draw_rect(chip, Color(AMBER, 0.32 if chip_over else 0.2))
		c.label_c(Vector2(chip.get_center().x, chip.get_center().y + 5), _fit(text, 13, CHIP_W - 12, 800), 13, AMBER, 800)
	var value := schema.display(i)
	var unit := schema.unit(i)
	var vw := c.text_width(value, 18, 800)
	var uw := c.text_width(unit, 12, 600) + 4.0 if unit != "" else 0.0
	var vx := value_box.end.x - vw - uw
	c.label(Vector2(vx, value_box.get_center().y + 6), value, 18, AMBER if changed else TEXT, 800)
	if unit != "":
		c.label(Vector2(vx + vw + 4.0, value_box.get_center().y + 6), unit, 12, DIM, 600)
	if schema.is_toggle(i):
		var sw := Rect2(Vector2(control.position.x, control.get_center().y - 14), Vector2(58, 28))
		var flip := func() -> void:
			selected = pos
			schema.nudge(i, 1.0)
			status = ""
		c.hit(sw, flip)
		var lit := schema.value(i) > 0.5
		c.draw_rect(sw, ACCENT if lit else Color(1, 1, 1, 0.16))
		var knob_x := sw.end.x - 14.0 if lit else sw.position.x + 14.0
		c.draw_circle(Vector2(knob_x, sw.get_center().y), 11.0, TEXT)
		return
	var cy := control.get_center().y
	var minus := Rect2(Vector2(control.position.x, cy - 14), Vector2(STEP_W, 28))
	var plus := Rect2(Vector2(control.end.x - STEP_W, cy - 14), Vector2(STEP_W, 28))
	c.button(minus, "−", _step.bind(i, pos, -1.0))
	c.button(plus, "+", _step.bind(i, pos, 1.0))
	var track := Rect2(Vector2(minus.end.x + 16, cy - 3), Vector2(plus.position.x - 16 - minus.end.x - 16, 6))
	_draw_slider(c, i, pos, track, on)


func _draw_slider(c: MenuDraw, i: int, pos: int, track: Rect2, on: bool) -> void:
	var lo := schema.min_value(i)
	var hi := schema.max_value(i)
	var span := maxf(hi - lo, 1e-9)
	var t := clampf((schema.value(i) - lo) / span, 0.0, 1.0)
	var d := clampf((schema.default_value(i) - lo) / span, 0.0, 1.0)
	var grab := Rect2(track.position - Vector2(12, 16), track.size + Vector2(24, 32))
	_tracks.append([grab, track, i, pos])
	var over := grab.has_point(c.hover) or _drag == i
	c.draw_rect(track, Color(1, 1, 1, 0.12))
	var zero := clampf((0.0 - lo) / span, 0.0, 1.0) if lo < 0.0 and hi > 0.0 else 0.0
	var a := track.position.x + track.size.x * minf(zero, t)
	var b := track.position.x + track.size.x * maxf(zero, t)
	c.draw_rect(Rect2(Vector2(a, track.position.y), Vector2(b - a, track.size.y)), ACCENT if on or over else Color(ACCENT, 0.7))
	var dx := track.position.x + track.size.x * d
	c.draw_rect(Rect2(Vector2(dx - 1, track.position.y - 6), Vector2(2, track.size.y + 12)), Color(1, 1, 1, 0.6))
	var knob := Vector2(track.position.x + track.size.x * t, track.get_center().y)
	c.draw_circle(knob, 10.0 if on or over else 8.0, TEXT)
	if on:
		c.draw_circle(knob, 4.0, ACCENT)


func _step(i: int, pos: int, direction: float) -> void:
	selected = pos
	var scale := 10.0 if Input.is_key_pressed(KEY_SHIFT) else (0.1 if Input.is_key_pressed(KEY_ALT) else 1.0)
	schema.nudge(i, direction, scale)
	status = ""


func _set_from_x(entry: Array, x: float) -> void:
	var track: Rect2 = entry[1]
	var i: int = entry[2]
	var lo := schema.min_value(i)
	var hi := schema.max_value(i)
	var t := clampf((x - track.position.x) / maxf(track.size.x, 1.0), 0.0, 1.0)
	var v := lo + t * (hi - lo)
	v = clampf(lo + snappedf(v - lo, schema.step(i)), lo, hi)
	schema.set_value(i, v)
	status = ""


func _list_input(c: MenuDraw, event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_scroll += (-1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0) * 40.0 * maxf(mb.factor, 1.0)
				_clamp_scroll(_layout())
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if not mb.pressed:
			if _drag >= 0:
				_drag = -1
				return true
			return false
		for entry: Array in _tracks:
			if (entry[0] as Rect2).has_point(mb.position):
				_drag = entry[2]
				selected = entry[3]
				c.hover = mb.position
				_set_from_x(entry, mb.position.x)
				return true
		return false
	var mm := event as InputEventMouseMotion
	if mm != null and _drag >= 0:
		c.hover = mm.position
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_drag = -1
			return true
		for entry: Array in _tracks:
			if entry[2] == _drag:
				_set_from_x(entry, mm.position.x)
		return true
	return false


func _fit(s: String, font_size: int, max_w: float, weight := 500) -> String:
	if max_w <= 0.0:
		return ""
	if text_width(s, font_size, weight) <= max_w:
		return s
	var cut := s
	while cut.length() > 1 and text_width(cut + "…", font_size, weight) > max_w:
		cut = cut.left(-1)
	return cut.strip_edges(false, true) + "…"
