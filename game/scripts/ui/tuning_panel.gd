class_name TuningPanel
extends MenuDraw

const TOP := 40.0
const TAP_SLOP := 12.0


class Overlay extends MenuDraw:
	var host: TuningPanel

	func _draw() -> void:
		host._draw_confirm(self)

	func _notification(what: int) -> void:
		super._notification(what)
		if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
			springs.snap("confirm", 0.0)


var schema: TuningSchema
var category := 0
var selected := 0
var status := ""
var confirming := false

const FOOTER := 148.0
var drawer := false
var _sections := true
var _dragging := false
var _track := Rect2()
var _grab := Rect2()
var _garage: GarageSetup
var _overlay: Overlay


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_overlay = Overlay.new()
	_overlay.name = "Confirm"
	_overlay.host = self
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)


func open_garage(room: Showroom) -> void:
	drawer = false
	_sections = true
	_garage = GarageSetup.new(room, schema)
	room.inspection.begin()
	status = ""
	visible = true
	select_field("downforce_rear")
	room.inspection.overview(false)


func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if is_visible_in_tree():
			springs.snap("open", 0.0)
		else:
			if _garage != null:
				_garage.room.inspection.reset()
				_garage = null
				category = 0
				selected = 0
			confirming = false
			_dragging = false
			_grab = Rect2()
	elif what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2(-1, -1)


func _has_point(point: Vector2) -> bool:
	return _garage != null or panel_rect().has_point(point)


func panel_rect() -> Rect2:
	return Rect2(Vector2(MARGIN, TOP), Vector2(maxf(size.x - MARGIN * 2.0, 0.0), maxf(size.y - TOP - 24.0, 0.0)))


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
	if _garage != null:
		_garage.room.inspection.focus(self)


func set_category(index: int) -> void:
	var count := _categories().size()
	if count == 0:
		return
	category = posmod(index, count)
	selected = 0
	if _garage != null:
		_garage.room.inspection.focus(self)


func _select(pos: int) -> void:
	selected = pos
	if _garage != null:
		_garage.room.inspection.focus(self)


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
			if drawer:
				drawer = false
			else:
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


func _update(_delta: float) -> void:
	if not visible:
		return
	_overlay.visible = confirming
	_overlay.position = Vector2.ZERO
	_overlay.size = size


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


func _draw_confirm(c: MenuDraw) -> void:
	c._begin()
	var k := c.spring("confirm", 1.0, 16.0, 0.75)
	c._fade = clampf(k, 0.0, 1.0)
	# The overlay is a child of the inset panel. Cover the whole viewport.
	c.draw_rect(screen_rect(), c.a(Color(0, 0, 0, 0.55)))
	c._fade = 1.0
	c.hit(Rect2(Vector2.ZERO, c.size), func() -> void: pass)
	var w := 560.0
	var h := 250.0 if touch_ui() else 290.0
	var box := Rect2((c.size - Vector2(w, h)) * 0.5, Vector2(w, h))
	c.layer(k, Vector2(0, (1.0 - k) * 18.0), 0.96 + 0.04 * k, box.get_center())
	c.panel(box, 0.8)
	c.italic(box.position + Vector2(36, 66), "Reset everything?", 32)
	Graphite.text(c, box.position + Vector2(36, 106), "Every setting in every section goes back to its default.", Graphite.title(600), 18, c.a(Graphite.MUTED), w - 72)
	Graphite.text(c, box.position + Vector2(36, 132), "Nothing is written to disk until you save.", Graphite.title(600), 18, c.a(Graphite.MUTED), w - 72)
	var bw := (w - 72 - 14) * 0.5
	c.button(Rect2(box.position + Vector2(36, 168), Vector2(bw, 56)), "CANCEL", func() -> void: confirming = false, false, true, "confirm_cancel")
	c.warn_button(Rect2(box.position + Vector2(50 + bw, 168), Vector2(bw, 56)), "Reset all", _reset_all, "confirm_reset")
	if not touch_ui():
		c.caps(Vector2(box.position.x + 36, box.end.y - 26), "⏎ reset   esc cancel", DIM, 13)
	c.end_layer()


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
	if _garage != null and not confirming and _garage.pointer(self, event):
		accept_event()
		return
	super._gui_input(event)


func _set_from_x(x: float) -> void:
	var i := selected_row()
	if i < 0 or not _track.has_area():
		return
	var lo := schema.min_value(i)
	var hi := schema.max_value(i)
	var t := clampf((x - _track.position.x) / maxf(_track.size.x, 1.0), 0.0, 1.0)
	var v := lo + t * (hi - lo)
	v = clampf(lo + snappedf(v - lo, schema.step(i)), lo, hi)
	if not is_equal_approx(v, schema.value(i)):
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


func drawer_width() -> float:
	return size.x * 0.30 if drawer else 0.0


func _open_section(j: int) -> void:
	_sections = false
	set_category(j)


func _draw_garage() -> void:
	var full := screen_rect()
	var right := size.x - MARGIN
	var w := drawer_width()
	var y := size.y - FOOTER
	draw_rect(Rect2(full.position, Vector2(full.size.x, 103 - full.position.y)), a(INK, 0.94))
	Graphite.stripe(self, Rect2(MARGIN, 33, 48, 38), schema.car.definition.id, _fade)
	heading(Vector2(MARGIN + 64, 68), "Tune", 44)
	Graphite.text(self, Vector2(MARGIN + 192, 62), schema.car_name(), Graphite.title(700), 24, a(TEXT))
	var message := status if status != "" else ("Unsaved" if schema.unsaved else "")
	Graphite.text_r(self, Vector2(right - 300, 60), message, Graphite.title(650), 19, a(ACCENT))
	button(Rect2(right - 118, 24, 118, 56), "Done", func() -> void: visible = false, false, true, "close")
	button(Rect2(right - 276, 24, 142, 56), "Save", _save, true, not confirming, "save")
	_garage.parts(self)
	if drawer:
		_garage_menu(w, y)
	draw_rect(Rect2(full.position.x, y, full.size.x, full.end.y - y), a(INK))
	button(Rect2(MARGIN, y + 39, 228, 68), "Hide settings" if drawer else "All settings", func() -> void: drawer = not drawer, false, true, "settings")
	_garage_editor(MARGIN + 268, right)


func _garage_menu(w: float, bottom: float) -> void:
	var row := selected_row()
	var fields := _rows()
	var cats := _categories()
	var tabs := {}
	var y := 103.0
	draw_rect(Rect2(screen_rect().position.x, y, w - screen_rect().position.x, bottom - y), a(TEXT))
	var x := 24.0
	if _sections:
		heading(Vector2(x + 12, y + 48), "All settings", 32, INK)
	else:
		hit(Rect2(0, y, w, 68), func() -> void: _sections = true, "sections")
		heading(Vector2(x + 12, y + 48), "←  " + _category_name(), 30, INK)
	y += 76
	if not _sections and _category_name() == "Feedback":
		for i: int in fields:
			var sub := schema.group(i)
			if not tabs.has(sub):
				tabs[sub] = []
			tabs[sub].append(i)
		fields = tabs[schema.group(row)]
		var tw := (w - x * 2) / tabs.size()
		var tx := x
		for sub: String in tabs:
			var tr := Rect2(tx, y, tw - 4, 44)
			hit(tr, select_field.bind(schema.field(tabs[sub][0])), "sub:" + sub)
			stamp(tr, GarageSetup.FEEDBACK.get(sub, sub), 18, INK if schema.group(row) == sub else Color("#deded8"), TEXT if schema.group(row) == sub else INK)
			tx += tw
		y += 49
	var count := cats.size() if _sections else fields.size()
	var pitch := minf((bottom - y - 78.0) / count, 66.0)
	var px := clampi(roundi(pitch * 0.46), 16, 23)
	for j in count:
		var r := Rect2(x, y, w - x * 2, pitch)
		var name: String
		var value: String
		var on: bool
		var over: bool
		if _sections:
			name = cats[j]
			var rows: Array = _garage.groups[name]
			value = ("*  " if rows.any(schema.changed) else "") + "%02d   →" % rows.size()
			over = hit(r, _open_section.bind(j), "section:" + name)
			on = j == category
		else:
			var f: int = fields[j]
			name = schema.label(f)
			value = _garage_value(f) + (" *" if schema.changed(f) else "")
			over = hit(r, select_field.bind(schema.field(f)), "field:" + schema.field(f))
			on = row == f
		var color := TEXT if on else INK
		if on or over:
			pill(r, INK if on else Color("#ebe6da"))
		var font := Graphite.title(800 if on else 600)
		var vw := Graphite.width(Graphite.title(700), value, px - 2)
		var baseline := r.get_center().y + px * 0.35
		Graphite.text(self, Vector2(x + 14, baseline), Graphite.fit(name, font, px, r.size.x - vw - 44), font, px, a(color))
		Graphite.text_r(self, Vector2(w - x - 14, baseline), value, Graphite.title(700), px - 2, a(color))
		y += pitch
	if _sections:
		button(Rect2(x, bottom - 64, w - 2*x, 50), "Reset all", func() -> void: confirming = true, false, _total_changed() > 0, "reset_all")
	else:
		button(Rect2(x, bottom - 64, w - 2*x, 50), "Reset section", _reset_section, false, true, "reset_section")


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
	var cy := size.y - FOOTER * 0.5
	var label_w := size.x * 0.22
	var value := _garage_value(row)
	var font := Graphite.title(800)
	var px := mini(29, int(29 * (label_w - 10) / maxf(1, Graphite.width(font, schema.label(row), 29))))
	Graphite.text(self, Vector2(x0, cy - 12), schema.label(row), font, px, a(TEXT))
	var lines := _wrap(schema.help(row), Graphite.title(550), 16, label_w - 16)
	for i in mini(3, lines.size()):
		Graphite.text(self, Vector2(x0, cy + 12 + i * 19), lines[i], Graphite.title(550), 16, a(Graphite.SOFT))
	Graphite.text_r(self, Vector2(x1 - 132, cy + 11), value, Graphite.title(800), 30, a(ACCENT))
	button(Rect2(x1 - 110, cy - 26, 110, 52), "Reset", _reset_row.bind(row), false, schema.changed(row), "reset")
	x0 += label_w
	x1 -= 164 + maxf(Graphite.width(Graphite.title(800), value, 30), 162)
	var w := x1 - x0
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
