class_name TouchControls
extends MenuDraw

const BUTTON_RESET := 1
const BUTTON_PAUSE := 2
const BUTTON_REWIND := 4
const BUTTON_CAMERA_RESET := 16
const BUTTON_ORBIT := 32
const BUTTON_GLANCE := 64
const BUTTON_NEXT_VIEW := 128
const BUTTON_LOOK_BACK := 256
const PULSE := 0.2
const PULSE_GAP := 0.05
const FULL_TRAVEL := 0.75
const REST_ZONE := 0.1
const RADIANS_PER_POINT := 0.009
const SLIDE_DEAD_ZONE := 14.0
const LOCK_DIRECTION := 1.2
const ZOOM_MIN := 0.125
const ZOOM_MAX := 8.0
const DRAG_START := 8.0
const PINCH_START := 0.06
const COLUMN := 118.0
const MIN_COLUMN := 92.0
const MIN_VIEW := 100.0
const GAP := 10.0
const PAD_H := 56.0
const BAR_H := 52.0
const TILE_H := 52.0
const LOCK_SIZE := 58.0
const ITEM_H := 44.0
const UI_HEIGHT := 720
const HUD_SCALE := 0.8
const BRAKE_COLS := [Color(1, 0.416, 0.361), Color(0.851, 0.157, 0.114)]
const THROTTLE_COLS := [Color(1, 0.835, 0.42), Color(1, 0.69, 0.0)]
const LOOK_BLUE := Color(0.184, 0.42, 1.0)
const TRAY := [
	["center", "CENTER"],
	["reset", "RESET CAR"],
	["race", "RACE"],
	["line", "LINE"],
	["watch", "WATCH"],
	["tune", "TUNE"],
	["settings", "SETTINGS"],
	["menu", "MAIN MENU"],
]

var drive: DriveScene
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var buttons := 0
var more_open := false
var submenu := ""

var _raw := 0.0
var _center := NAN
var _touches := {}
var _pulses := {}
var _clock := 0.0
var _active := false
var _l := {}
var _yaw := 0.0
var _pitch := 0.0
var _zoom := 1.0
var _held := false
var _glance := true
var _holding := false
var _locked := false
var _glancing := false
var _sliding := false
var _progress := 0.0
var _hold := -1
var _hold_start := Vector2.ZERO
var _hold_last := Vector2.ZERO
var _slide := 0
var _unlock := -1
var _view := {}
var _view_live := false
var _view_travel := 0.0
var _pending_move := Vector2.ZERO
var _pending_scale := 1.0
var _mouse_index := -1
var _pulse_fed := {}


static func apply_ui_scale(root: Window) -> void:
	var height := int(OS.get_environment("PHONE_RACER_UI_HEIGHT")) if OS.get_environment("PHONE_RACER_UI_HEIGHT").is_valid_int() else UI_HEIGHT
	root.content_scale_size = Vector2i(roundi(height * 16.0 / 9.0), height)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func active() -> bool:
	if drive == null or drive.menu == null:
		return false
	return not drive.menu.active and not drive.settings_panel.visible and not drive.tuning_panel.visible


func paused() -> bool:
	return drive != null and drive.time != null and drive.time.paused


func recenter() -> void:
	_center = _raw


func tilt_degrees() -> float:
	return rad_to_deg(steer)


func _update(delta: float) -> void:
	_clock += delta
	_read_tilt()
	var on := active()
	if on != _active:
		_active = on
		_release_all()
	visible = on
	if paused() and more_open:
		_close_tray()
	_l = _layout()
	_inset_hud(on)
	_inset_menus()
	_feed()


func _inset_menus() -> void:
	if drive == null or size.x <= 0.0:
		return
	var safe := _safe()
	var side := maxf(safe.position.x, size.x - safe.end.x)
	side = maxf(side - MenuDraw.MARGIN * 0.5, 0.0)
	for c: Control in [drive.menu_ui, drive.track_sketch, drive.pause_menu, drive.settings_panel, drive.tuning_panel]:
		if c != null and not is_equal_approx(c.offset_left, side):
			c.offset_left = side
			c.offset_right = -side


func _inset_hud(on: bool) -> void:
	var hud := drive.hud if drive != null else null
	if hud == null:
		return
	if not on or _l.is_empty():
		if hud.scale != Vector2.ONE:
			hud.scale = Vector2.ONE
			hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		return
	var gap := GAP * float(_l["u"])
	var left := _r("brake").end.x + gap - DriveHud.M * HUD_SCALE
	var right := _r("throttle").position.x - gap + DriveHud.M * HUD_SCALE
	var top := float(_l["bar_bottom"]) - DriveHud.TOP * HUD_SCALE
	hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud.scale = Vector2(HUD_SCALE, HUD_SCALE)
	hud.position = Vector2(left, top)
	hud.size = Vector2(right - left, size.y - top) / HUD_SCALE


func _read_tilt() -> void:
	var g := Input.get_gravity()
	if g.length_squared() < 0.01:
		return
	_raw = atan2(g.x, -g.y)
	if is_nan(_center):
		_center = roundf(_raw / (PI * 0.5)) * PI * 0.5
	steer = wrapf(_raw - _center, -PI, PI)


func _feed() -> void:
	var held := 0
	if _active:
		if _owned("rewind"):
			held |= BUTTON_REWIND
		if _owned("look_back"):
			held |= BUTTON_LOOK_BACK
		if _held:
			held |= BUTTON_ORBIT
			if _glance:
				held |= BUTTON_GLANCE
		for bit: int in _pulses:
			if _clock < float(_pulses[bit]) or not _pulse_fed.get(bit, true):
				held |= bit
				_pulse_fed[bit] = true
		throttle = _pedal("throttle")
		brake = _pedal("brake")
	else:
		throttle = 0.0
		brake = 0.0
	buttons = held
	if drive != null and drive.receiver != null:
		drive.receiver.feed(steer, throttle, brake, held, _yaw if _held else 0.0, _pitch if _held else 0.0, _zoom if _held else 1.0)


func _pulse(bit: int) -> void:
	var until := float(_pulses.get(bit, -1.0))
	if _clock >= until + PULSE_GAP:
		_pulses[bit] = _clock + PULSE
		_pulse_fed[bit] = false


func _owned(owner: String) -> bool:
	for t: Dictionary in _touches.values():
		if t["owner"] == owner:
			return true
	return false


func _pedal(owner: String) -> float:
	var h := size.y
	var bottom := h - h * REST_ZONE
	var top := h - h * FULL_TRAVEL
	var v := 0.0
	for t: Dictionary in _touches.values():
		if t["owner"] == owner:
			v = maxf(v, (bottom - (t["pos"] as Vector2).y) / (bottom - top))
	return clampf(v, 0.0, 1.0)


func _unit() -> float:
	var win := Vector2(DisplayServer.window_get_size())
	if win.y <= 0.0 or size.y <= 0.0:
		return 1.0
	var scale := DisplayServer.screen_get_scale()
	if scale <= 0.0:
		scale = 1.0
	return size.y / (win.y / scale)


func _safe() -> Rect2:
	var win := Vector2(DisplayServer.window_get_size())
	var full := Rect2(Vector2.ZERO, size)
	var fake := OS.get_environment("PHONE_RACER_SAFE_INSET")
	if fake.is_valid_float():
		var inset := fake.to_float() * _unit()
		return Rect2(Vector2(inset, 0.0), Vector2(size.x - inset * 2.0, size.y - inset * 0.34))
	if win.x <= 0.0:
		return full
	var area := DisplayServer.get_display_safe_area()
	if area.size.x <= 0 or area.size.y <= 0:
		return full
	var k := size / win
	var safe := Rect2(Vector2(area.position) * k, Vector2(area.size) * k)
	return safe.intersection(full)


func _layout() -> Dictionary:
	var s := size
	var u := _unit()
	var safe := _safe()
	var left := maxf(safe.position.x, 12.0 * u)
	var right := maxf(s.x - safe.end.x, 12.0 * u)
	var top := maxf(safe.position.y, 10.0 * u)
	var bottom := maxf(s.y - safe.end.y, 10.0 * u)
	var col := clampf(s.x / u * 0.14, MIN_COLUMN, COLUMN) * u
	var gap := GAP * u
	var l := {"u": u}
	l["look_back"] = Rect2(left, top, col, PAD_H * u)
	l["look_pad"] = Rect2(s.x - right - col, top, col, PAD_H * u)
	var strip_top := top + PAD_H * u + gap
	l["brake"] = Rect2(left, strip_top, col, s.y - bottom - strip_top)
	l["throttle"] = Rect2(s.x - right - col, strip_top, col, s.y - bottom - strip_top)
	l["brake_zone"] = Rect2(0, strip_top - gap * 0.5, left + col + gap * 0.5, s.y - strip_top + gap * 0.5)
	l["throttle_zone"] = Rect2(s.x - right - col - gap * 0.5, strip_top - gap * 0.5, right + col + gap * 0.5, s.y - strip_top + gap * 0.5)
	var cx0 := left + col + gap * 1.5
	var cx1 := s.x - right - col - gap * 1.5
	var center := Rect2(cx0, top, cx1 - cx0, s.y - top - bottom)
	l["center"] = center
	var lp: Rect2 = l["look_pad"]
	l["lock"] = Rect2(lp.get_center().x - LOCK_SIZE * u * 0.5, lp.end.y + 50.0 * u, LOCK_SIZE * u, LOCK_SIZE * u)
	var bh := BAR_H * u
	var bgap := 8.0 * u
	var x := center.position.x
	l["pause"] = Rect2(x, top, bh, bh)
	x += bh + bgap
	var room := center.size.x / u - (BAR_H * 2.0 + 80.0 + bgap / u * 5.0)
	var tilt_w := 70.0 if room - 96.0 - 70.0 >= MIN_VIEW else 0.0
	var rewind_w := 96.0 if room - 96.0 - tilt_w >= MIN_VIEW else 60.0
	l["rewind"] = Rect2(x, top, rewind_w * u, bh)
	var xr := center.end.x
	l["more"] = Rect2(xr - 80.0 * u, top, 80.0 * u, bh)
	xr -= 80.0 * u + bgap
	l["tilt"] = Rect2(xr - tilt_w * u, top, tilt_w * u, bh)
	if tilt_w > 0.0:
		xr -= tilt_w * u + bgap
	l["reset_view"] = Rect2(xr - bh, top, bh, bh)
	xr -= bh + bgap
	var vx: float = (l["rewind"] as Rect2).end.x + bgap
	l["view"] = Rect2(vx, top, maxf(xr - vx, 0.0), bh)
	l["bar_bottom"] = top + bh + gap
	l["view_area"] = Rect2(center.position.x, top + bh + gap, center.size.x, center.end.y - top - bh - gap)
	var tw := minf(center.size.x, 560.0 * u)
	var th := 12.0 * u + 26.0 * u + 8.0 * u + TILE_H * u * 2.0 + 8.0 * u + 12.0 * u
	var tray := Rect2(center.get_center().x - tw * 0.5, center.end.y - th, tw, th)
	l["tray"] = tray
	var inner := tray.grow(-12.0 * u)
	l["tray_close"] = Rect2(inner.end.x - 84.0 * u, inner.position.y, 84.0 * u, 28.0 * u)
	var tile_w := (inner.size.x - 3.0 * 8.0 * u) / 4.0
	var ty := inner.position.y + 26.0 * u + 8.0 * u
	for i in TRAY.size():
		var cx := inner.position.x + (i % 4) * (tile_w + 8.0 * u)
		var cy := ty + int(i / 4) * (TILE_H * u + 8.0 * u)
		l["tile:" + String(TRAY[i][0])] = Rect2(cx, cy, tile_w, TILE_H * u)
	if submenu != "":
		var items := _submenu_items()
		var rows := int(ceil(items.size() / 2.0))
		var sh := rows * ITEM_H * u + (rows - 1) * 6.0 * u + 16.0 * u
		var sub := Rect2(tray.position.x, maxf(tray.position.y - sh - 8.0 * u, top + bh + gap), tray.size.x, sh)
		l["sub"] = sub
		var iw := (sub.size.x - 16.0 * u - 6.0 * u) * 0.5
		for i in items.size():
			var ix := sub.position.x + 8.0 * u + (i % 2) * (iw + 6.0 * u)
			var iy := sub.position.y + 8.0 * u + int(i / 2) * (ITEM_H * u + 6.0 * u)
			l["item:" + String(items[i][0])] = Rect2(ix, iy, iw, ITEM_H * u)
	return l


func _submenu_items() -> Array:
	match submenu:
		"race":
			return [["race", "Start race"], ["hotlap", "AI hot lap (Alien)"], ["hotlap_level", "AI hot lap (race level)"], ["track", "Free drive"]]
		"watch":
			var planner := drive != null and drive.planner_view != null and drive.planner_view.visible
			return [["next", "Next car"], ["prev", "Previous car"], ["mine", "My car"], ["planner", "Hide planner" if planner else "Show planner"]]
	return []


func _r(key: String) -> Rect2:
	return _l.get(key, Rect2())


func _has_point(point: Vector2) -> bool:
	if not visible or _l.is_empty():
		return false
	if not paused():
		return true
	for key: String in ["pause", "rewind", "view", "reset_view", "more", "tilt", "look_back", "look_pad", "brake_zone", "throttle_zone"]:
		if _r(key).has_point(point):
			return true
	return false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		accept_event()


func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_release_all()
		_mouse_index = -1


func _input(event: InputEvent) -> void:
	var st := event as InputEventScreenTouch
	var sd := event as InputEventScreenDrag
	if st == null and sd == null:
		return
	if visible and not _l.is_empty():
		if st != null:
			var handled := false
			if st.pressed:
				handled = _down(st.index, st.position)
			else:
				handled = _up(st.index, st.position, st.canceled)
			if handled:
				get_viewport().set_input_as_handled()
				return
		elif _touches.has(sd.index):
			_move(sd.index, sd.position)
			get_viewport().set_input_as_handled()
			return
	if not Input.emulate_mouse_from_touch:
		_pointer(event)


func _pointer(event: InputEvent) -> void:
	var st := event as InputEventScreenTouch
	if st != null:
		if st.pressed and _mouse_index < 0:
			_mouse_index = st.index
			_push_button(st.position, true, false)
		elif not st.pressed and st.index == _mouse_index:
			_mouse_index = -1
			_push_button(st.position, false, st.canceled)
		return
	var sd := event as InputEventScreenDrag
	if sd != null and sd.index == _mouse_index:
		var m := InputEventMouseMotion.new()
		m.position = sd.position
		m.global_position = sd.position
		m.relative = sd.relative
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input.call_deferred(m, true)


func _push_button(p: Vector2, down: bool, canceled: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = p
	b.global_position = p
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.canceled = canceled
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	get_viewport().push_input.call_deferred(b, true)


func _bar_hit(p: Vector2) -> bool:
	for key: String in ["pause", "rewind", "view", "reset_view", "more", "tilt", "look_back", "look_pad"]:
		if _r(key).has_point(p):
			return true
	return false


func _claim(index: int, owner: String, p: Vector2) -> void:
	_touches[index] = {"owner": owner, "pos": p, "start": p}


func _down(index: int, p: Vector2) -> bool:
	if submenu != "":
		for it: Array in _submenu_items():
			if _r("item:" + String(it[0])).has_point(p):
				_claim(index, "item:" + String(it[0]), p)
				return true
		if not _r("sub").has_point(p):
			submenu = ""
	if more_open and not paused():
		if _r("tray").has_point(p):
			if _r("tray_close").grow(6.0 * _l["u"]).has_point(p):
				_claim(index, "tray_close", p)
				return true
			for it: Array in TRAY:
				if _r("tile:" + String(it[0])).has_point(p):
					_claim(index, "tile:" + String(it[0]), p)
					return true
			_claim(index, "none", p)
			return true
		if _r("view_area").has_point(p) and not _bar_hit(p):
			_close_tray()
			_claim(index, "none", p)
			return true
	for key: String in ["pause", "view", "reset_view", "more", "tilt"]:
		if _r(key).has_point(p):
			_claim(index, "btn:" + key, p)
			springs.kick("press:" + key, 0.92, 0.0)
			return true
	if _r("rewind").has_point(p):
		if not _owned("rewind"):
			_tap_feedback()
		_claim(index, "rewind", p)
		return true
	if _r("look_back").has_point(p):
		if not _owned("look_back"):
			_tap_feedback()
		_claim(index, "look_back", p)
		return true
	if _r("look_pad").grow(6.0 * _l["u"]).has_point(p):
		_orbit_down(index, p)
		return true
	if _r("brake_zone").has_point(p):
		_claim(index, "brake", p)
		return true
	if _r("throttle_zone").has_point(p):
		_claim(index, "throttle", p)
		return true
	if paused():
		return false
	if (_holding or _locked) and _r("view_area").has_point(p):
		_claim(index, "view", p)
		_view[index] = p
		return true
	_claim(index, "none", p)
	return true


func _move(index: int, p: Vector2) -> void:
	var t: Dictionary = _touches[index]
	var owner: String = t["owner"]
	if owner == "orbit":
		t["pos"] = p
		_orbit_move(p)
		return
	if owner == "view":
		_view_move(index, p)
	t["pos"] = p


func _up(index: int, p: Vector2, canceled: bool) -> bool:
	if not _touches.has(index):
		return false
	var t: Dictionary = _touches[index]
	_touches.erase(index)
	var owner: String = t["owner"]
	var inside := not canceled
	if owner == "orbit":
		_orbit_release()
		return true
	if owner == "unlock":
		_unlock = -1
		if inside and _r("look_pad").grow(24.0 * _l["u"]).has_point(p):
			_unlock_look()
		return true
	if owner == "view":
		_view.erase(index)
		if _view.is_empty():
			_view_live = false
			_view_travel = 0.0
			_pending_move = Vector2.ZERO
			_pending_scale = 1.0
		return true
	if not inside:
		return true
	var grow := 12.0 * float(_l["u"])
	if owner.begins_with("btn:"):
		var key := owner.substr(4)
		if _r(key).grow(grow).has_point(p):
			_press(key)
	elif owner.begins_with("tile:"):
		var key := owner.substr(5)
		if _r(owner).grow(grow).has_point(p):
			_tray(key)
	elif owner.begins_with("item:"):
		var key := owner.substr(5)
		if _r(owner).grow(grow).has_point(p):
			_item(key)
	elif owner == "tray_close":
		_close_tray()
	return true


func _press(key: String) -> void:
	_tap_feedback()
	match key:
		"pause":
			_pulse(BUTTON_PAUSE)
			_close_tray()
		"view":
			_pulse(BUTTON_NEXT_VIEW)
		"reset_view":
			_pulse(BUTTON_CAMERA_RESET)
			springs.kick("spin", 1.0, 0.0)
		"more":
			if more_open:
				_close_tray()
			elif not paused():
				more_open = true
		"tilt":
			recenter()


func _tray(key: String) -> void:
	_tap_feedback()
	match key:
		"center":
			recenter()
			_close_tray()
		"reset":
			_pulse(BUTTON_RESET)
			_close_tray()
		"race", "watch":
			submenu = "" if submenu == key else key
		"line":
			drive.toggle_racing_line()
		"tune":
			_close_tray()
			_pause_for_panel()
			drive.tuning_panel.visible = true
		"settings":
			_close_tray()
			_pause_for_panel()
			drive.settings_panel.open()
		"menu":
			_close_tray()
			drive.menu.open("car")


func _item(key: String) -> void:
	_tap_feedback()
	match key:
		"race", "hotlap", "hotlap_level", "track":
			drive.goto(key)
			_close_tray()
		"next":
			drive.watch(1)
		"prev":
			drive.watch(-1)
		"mine":
			drive.watch(0)
		"planner":
			drive.toggle_planner()
			submenu = ""


func _pause_for_panel() -> void:
	if drive.time != null and not drive.time.paused and not drive.time.rewinding:
		drive.time.pause()


func _close_tray() -> void:
	more_open = false
	submenu = ""


func _orbit_down(index: int, p: Vector2) -> void:
	if _locked:
		if _unlock < 0:
			_unlock = index
			_claim(index, "unlock", p)
		else:
			_claim(index, "none", p)
		return
	if _hold >= 0:
		_claim(index, "none", p)
		return
	_hold = index
	_hold_start = p
	_hold_last = p
	_slide = 0
	_held = true
	_glance = true
	_yaw = 0.0
	_pitch = 0.0
	_zoom = 1.0
	_holding = true
	_glancing = false
	_sliding = false
	_progress = 0.0
	_claim(index, "orbit", p)
	_tap_feedback()


func _orbit_move(p: Vector2) -> void:
	var u: float = _l["u"]
	match _slide:
		0:
			var d := (p - _hold_start) / u
			if d.length() > SLIDE_DEAD_ZONE:
				_slide = 2 if d.y > 0.0 and d.y > absf(d.x) * LOCK_DIRECTION else 1
				_glancing = _slide == 1
				_sliding = _slide == 2
		1:
			_look_by((p - _hold_last) / u)
		2:
			var target := _r("lock")
			var progress := (p.y - _hold_start.y) / maxf(target.get_center().y - _hold_start.y, 1.0)
			_progress = clampf(progress, 0.0, 1.0)
			if progress >= 1.0 or target.grow(10.0 * u).has_point(p):
				_latch_lock()
				return
	_hold_last = p


func _look_by(d: Vector2) -> void:
	_yaw += d.x * RADIANS_PER_POINT
	_pitch += d.y * RADIANS_PER_POINT


func _latch_lock() -> void:
	if _touches.has(_hold):
		_touches[_hold]["owner"] = "none"
	_hold = -1
	_slide = 0
	_held = true
	_glance = false
	_holding = false
	_locked = true
	_glancing = false
	_sliding = false
	_progress = 0.0
	Input.vibrate_handheld(18, 0.8)


func _unlock_look() -> void:
	_unlock = -1
	_held = false
	_glance = false
	_locked = false
	_yaw = 0.0
	_pitch = 0.0
	_zoom = 1.0
	_tap_feedback()


func _orbit_release() -> void:
	if _hold < 0:
		return
	_hold = -1
	_slide = 0
	if _locked:
		return
	_held = false
	_holding = false
	_glancing = false
	_sliding = false
	_progress = 0.0


func _view_metrics() -> Array:
	if _view.is_empty():
		return [Vector2.ZERO, 0.0]
	var c := Vector2.ZERO
	for p: Vector2 in _view.values():
		c += p
	c /= _view.size()
	var spread := 0.0
	for p: Vector2 in _view.values():
		spread += p.distance_to(c)
	return [c, spread / _view.size()]


func _view_move(index: int, p: Vector2) -> void:
	var before := _view_metrics()
	_view[index] = p
	var after := _view_metrics()
	var u: float = _l["u"]
	var move: Vector2 = ((after[0] as Vector2) - (before[0] as Vector2)) / u
	var scale := 1.0
	if _view.size() >= 2 and float(before[1]) > 4.0 * u and float(after[1]) > 4.0 * u:
		scale = float(after[1]) / float(before[1])
	if not (_holding or _locked):
		return
	if not _view_live:
		_pending_move += move
		_pending_scale *= scale
		_view_travel += move.length()
		if _view_travel > DRAG_START or absf(log(_pending_scale)) > PINCH_START:
			_view_live = true
			_view_drag(_pending_move, _pending_scale)
		return
	_view_drag(move, scale)


func _view_drag(move: Vector2, scale: float) -> void:
	_look_by(move)
	_zoom = clampf(_zoom * scale, ZOOM_MIN, ZOOM_MAX)
	if _hold >= 0:
		_glance = false


func _release_all() -> void:
	_touches.clear()
	_view.clear()
	_view_live = false
	_hold = -1
	_unlock = -1
	_slide = 0
	_held = false
	_holding = false
	_locked = false
	_glancing = false
	_sliding = false
	_progress = 0.0
	_close_tray()


func _tap_feedback() -> void:
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(10, 0.45)


func _px(pt: float) -> int:
	return maxi(int(round(pt * float(_l.get("u", 1.0)))), 1)


func _draw() -> void:
	_begin()
	if _l.is_empty():
		return
	var u: float = _l["u"]
	_draw_strip(_r("brake"), "BRAKE", brake, BRAKE_COLS, false)
	_draw_strip(_r("throttle"), "THROTTLE", throttle, THROTTLE_COLS, true)
	_draw_look_back()
	_draw_look_pad()
	_draw_bar()
	_draw_lock_track()
	var tray_k := spring("tray", 1.0 if more_open else 0.0, 18.0, 0.82)
	if tray_k > 0.01:
		layer(tray_k, Vector2(0, (1.0 - tray_k) * 40.0 * u))
		_draw_tray()
		end_layer()
	var sub_k := spring("sub", 1.0 if submenu != "" else 0.0, 22.0, 0.85)
	if submenu != "" and sub_k > 0.01:
		layer(sub_k, Vector2(0, (1.0 - sub_k) * 10.0 * u))
		_draw_submenu()
		end_layer()


func _draw_strip(r: Rect2, title: String, value: float, cols: Array, ink_on_fill: bool) -> void:
	var u: float = _l["u"]
	var radius := 26.0 * u
	panel(r, 0.45, radius)
	var shown := spring("pedal:" + title, value, 40.0, 0.9)
	if shown > 0.002:
		var h := size.y
		var bottom := h - h * REST_ZONE
		var top := h - h * FULL_TRAVEL
		var y := clampf(bottom - (bottom - top) * shown, r.position.y, r.end.y)
		var fill := Rect2(r.position.x, y, r.size.x, r.end.y - y)
		var col := (cols[1] as Color).lerp(cols[0], clampf(1.0 - shown, 0.0, 1.0))
		col.a = 0.9
		pill(fill, col, minf(radius, fill.size.y * 0.5))
	var big := value > 0.75
	var num_col := Color(1, 1, 1, 0.85)
	if big:
		num_col = Color(0.1, 0.07, 0.024) if ink_on_fill else Color.WHITE
	Graphite.text_c(self, Vector2(r.get_center().x, r.position.y + 54.0 * u), "%d%%" % int(round(value * 100.0)), Graphite.display(), _px(40), a(num_col))
	var label_col := Color(0.1, 0.07, 0.024) if ink_on_fill and value > 0.1 else Color.WHITE
	caps_c(Vector2(r.get_center().x, r.end.y - 18.0 * u), title, label_col, _px(11))


func _draw_look_back() -> void:
	var r := _r("look_back")
	var u: float = _l["u"]
	var on := _owned("look_back")
	var k := spring("look_back", 1.0 if on else 0.0, 30.0, 0.8)
	var rr := _scaled(r, 1.0 - 0.04 * k)
	panel(rr, 0.55, 20.0 * u)
	if k > 0.01:
		pill(rr, Color(Graphite.AMBER, k), 20.0 * u)
	var fg := Color.WHITE.lerp(Graphite.INK, k)
	var label := "Looking back" if on else "Look back"
	if _narrow(rr):
		var t := Graphite.fit(label, Graphite.title(), _px(12), rr.size.x - 12.0 * u)
		Graphite.text_c(self, Vector2(rr.get_center().x, rr.get_center().y - 1.0 * u), t, Graphite.title(), _px(12), a(fg))
		caps_c(Vector2(rr.get_center().x, rr.get_center().y + 14.0 * u), "RELEASE" if on else "HOLD", Color(fg, 0.7), _px(8))
		return
	_icon_back(Vector2(rr.position.x + 24.0 * u, rr.get_center().y), 9.0 * u, fg)
	var title := Graphite.fit(label, Graphite.title(), _px(14), rr.size.x - 48.0 * u)
	Graphite.text(self, Vector2(rr.position.x + 42.0 * u, rr.get_center().y - 1.0 * u), title, Graphite.title(), _px(14), a(fg))
	caps(Vector2(rr.position.x + 42.0 * u, rr.get_center().y + 14.0 * u), "RELEASE" if on else "HOLD", Color(fg, 0.7), _px(9))


func _narrow(r: Rect2) -> bool:
	return r.size.x < 110.0 * float(_l["u"])


func _draw_look_pad() -> void:
	var r := _r("look_pad")
	var u: float = _l["u"]
	var on := _holding or _locked
	var k := spring("look_pad", 1.0 if on else 0.0, 26.0, 0.9)
	panel(r, 0.55, 20.0 * u)
	if k > 0.01:
		pill(r, Color(LOOK_BLUE, k), 20.0 * u)
	var dots := Color(1, 1, 1, lerpf(0.1, 0.3, k))
	var y := r.position.y + 7.0 * u
	while y < r.end.y - 4.0 * u:
		Graphite.dotted_bar(self, Rect2(Vector2(r.position.x + 6.0 * u, y - 2.0 * u), Vector2(r.size.x - 12.0 * u, 4.0 * u)), a(dots), 10.0 * u, 1.2 * u)
		y += 10.0 * u
	var title := "Look around"
	var hint := "DRAG · PULL DOWN"
	if _locked:
		title = "Look locked"
		hint = "TAP TO UNLOCK"
	elif _sliding:
		title = "Pull to lock"
		hint = "LIFT TO CANCEL"
	elif _glancing or _holding:
		title = "Looking"
		hint = "PULL DOWN TO LOCK"
	if _narrow(r):
		Graphite.text_c(self, Vector2(r.get_center().x, r.get_center().y - 1.0 * u), Graphite.fit(title, Graphite.title(), _px(12), r.size.x - 12.0 * u), Graphite.title(), _px(12), a(Color.WHITE))
		caps_c(Vector2(r.get_center().x, r.get_center().y + 14.0 * u), Graphite.fit("TAP TO UNLOCK" if _locked else "PULL DOWN", Graphite.caps(), _px(8), r.size.x - 12.0 * u), Color(1, 1, 1, 0.75), _px(8))
		return
	Graphite.text(self, Vector2(r.position.x + 14.0 * u, r.get_center().y - 1.0 * u), Graphite.fit(title, Graphite.title(), _px(14), r.size.x - 20.0 * u), Graphite.title(), _px(14), a(Color.WHITE))
	Graphite.text(self, Vector2(r.position.x + 14.0 * u, r.get_center().y + 14.0 * u), Graphite.fit(hint, Graphite.caps(), _px(8), r.size.x - 20.0 * u), Graphite.caps(), _px(8), a(Color(1, 1, 1, 0.75)))


func _draw_lock_track() -> void:
	var u: float = _l["u"]
	if _locked:
		var area := _r("view_area")
		Graphite.outline(self, area.grow(4.0 * u), a(LOOK_BLUE), 22.0 * u, 3.0 * u)
		var text := "DRAG TO LOOK · PINCH TO ZOOM"
		var w := Graphite.width(Graphite.caps(), text, _px(10)) + 24.0 * u
		var chip := Rect2(Vector2(area.get_center().x - w * 0.5, area.end.y - 18.0 * u), Vector2(w, 22.0 * u))
		pill(chip, LOOK_BLUE)
		caps_c(Vector2(chip.get_center().x, chip.get_center().y + 4.0 * u), text, Color.WHITE, _px(10))
	if not _holding or _locked:
		return
	var pad := _r("look_pad")
	var target := _r("lock")
	var top := pad.end.y + 4.0 * u
	var bottom := target.get_center().y
	draw_rect(Rect2(Vector2(pad.get_center().x - 3.0 * u, top), Vector2(6.0 * u, maxf(bottom - top, 0.0))), a(Color(1, 1, 1, 0.35 if _sliding else 0.18)))
	var c := target.get_center()
	var rad := target.size.x * 0.5
	draw_circle(c, rad, a(Color(LOOK_BLUE, 0.4 + 0.6 * _progress) if _sliding else Color(0, 0, 0, 0.8)), true, -1.0, true)
	draw_arc(c, rad - 1.0 * u, 0.0, TAU, 48, a(LOOK_BLUE), 2.0 * u, true)
	_icon_lock(c, 9.0 * u, Color.WHITE, _progress > 0.85)
	if _sliding:
		var travel := bottom - pad.get_center().y
		var puck := Vector2(pad.get_center().x, pad.get_center().y + travel * _progress)
		draw_circle(puck, 15.0 * u, a(Color.WHITE), true, -1.0, true)
		draw_arc(puck, 13.5 * u, 0.0, TAU, 32, a(Graphite.INK), 3.0 * u, true)
	var label := "PULL TO LOCK"
	var lw := Graphite.width(Graphite.caps(), label, _px(9)) + 16.0 * u
	var chip := Rect2(Vector2(c.x - lw * 0.5, target.end.y + 4.0 * u), Vector2(lw, 18.0 * u))
	pill(chip, Color(0, 0, 0, 0.7))
	caps_c(Vector2(c.x, chip.get_center().y + 3.5 * u), label, Color.WHITE, _px(9))


func _draw_bar() -> void:
	var u: float = _l["u"]
	var is_paused := paused()
	var rewinding := _owned("rewind") or (drive != null and drive.time != null and drive.time.rewinding)
	var pr := _scaled(_r("pause"), press("pause"))
	panel(pr, 0.55, pr.size.y * 0.5)
	var pk := spring("paused", 1.0 if is_paused else 0.0, 24.0, 0.85)
	if pk > 0.01:
		pill(pr, Color(Graphite.GREEN, pk))
	var pfg := Color.WHITE.lerp(Graphite.GREEN_INK, pk)
	if is_paused:
		_icon_play(pr.get_center(), 9.0 * u, pfg)
	else:
		_icon_pause(pr.get_center(), 9.0 * u, pfg)
	var rr := _r("rewind")
	var rk := spring("rewinding", 1.0 if rewinding else 0.0, 30.0, 0.8)
	rr = _scaled(rr, 1.0 - 0.04 * rk)
	panel(rr, 0.55, rr.size.y * 0.5)
	if rk > 0.01:
		pill(rr, Color(1, 1, 1, rk))
	var rfg := Color.WHITE.lerp(Graphite.INK, rk)
	if rr.size.x < 80.0 * u:
		_icon_rewind(Vector2(rr.get_center().x, rr.get_center().y - 6.0 * u), 8.0 * u, rfg)
		caps_c(Vector2(rr.get_center().x, rr.get_center().y + 15.0 * u), "RELEASE" if rewinding else "HOLD", Color(rfg, 0.7), _px(8))
	else:
		_icon_rewind(Vector2(rr.position.x + 22.0 * u, rr.get_center().y), 8.0 * u, rfg)
		Graphite.text(self, Vector2(rr.position.x + 40.0 * u, rr.get_center().y - 1.0 * u), "Rewind", Graphite.title(), _px(14), a(rfg))
		caps(Vector2(rr.position.x + 40.0 * u, rr.get_center().y + 13.0 * u), "RELEASE" if rewinding else "HOLD", Color(rfg, 0.7), _px(8))
	var vr := _scaled(_r("view"), press("view"))
	panel(vr, 0.55, vr.size.y * 0.5)
	_icon_camera(Vector2(vr.position.x + 24.0 * u, vr.get_center().y), 9.0 * u, Color.WHITE)
	Graphite.text(self, Vector2(vr.position.x + 44.0 * u, vr.get_center().y - 1.0 * u), "View", Graphite.title(), _px(14), a(Color.WHITE))
	var name := "NEXT CAMERA"
	if drive != null and drive.watched != null:
		name = "WATCHING " + String(drive.watched.name).to_upper()
	elif drive != null and drive.camera != null:
		name = drive.camera.mode_name().to_upper()
	Graphite.text(self, Vector2(vr.position.x + 44.0 * u, vr.get_center().y + 13.0 * u), Graphite.fit(name, Graphite.caps(), _px(9), vr.size.x - 54.0 * u), Graphite.caps(), _px(9), a(Graphite.AMBER))
	var rv := _scaled(_r("reset_view"), press("reset_view"))
	panel(rv, 0.55, rv.size.y * 0.5)
	_icon_reset(rv.get_center(), 9.0 * u, Color.WHITE, spring("spin", 0.0, 9.0, 0.9) * -TAU)
	if _r("tilt").size.x > 0.0:
		var tr := _scaled(_r("tilt"), press("tilt"))
		panel(tr, 0.55, tr.size.y * 0.5)
		_draw_tilt(tr)
	var mr := _scaled(_r("more"), press("more"))
	panel(mr, 0.55, mr.size.y * 0.5)
	var mk := spring("more_on", 1.0 if more_open else 0.0, 24.0, 0.85)
	if mk > 0.01:
		pill(mr, Color(1, 1, 1, mk))
	var mfg := Color.WHITE.lerp(Graphite.INK, mk)
	for i in 3:
		draw_circle(Vector2(mr.position.x + (16.0 + i * 6.5) * u, mr.get_center().y), 2.1 * u, a(mfg), true, -1.0, true)
	caps(Vector2(mr.position.x + 40.0 * u, mr.get_center().y + 4.0 * u), "MORE", mfg, _px(10))


func _draw_tilt(r: Rect2) -> void:
	var u: float = _l["u"]
	var deg := tilt_degrees()
	var c := Vector2(r.get_center().x, r.position.y + 30.0 * u)
	var rad := 18.0 * u
	for k in 9:
		var t := deg_to_rad(-160.0 + k * 17.5)
		draw_circle(c + Vector2.from_angle(t) * rad, 1.4 * u, a(Color(1, 1, 1, 0.3)), true, -1.0, true)
	var ang := deg_to_rad(-90.0 + clampf(deg * 2.0, -80.0, 80.0))
	draw_circle(c + Vector2.from_angle(ang) * rad, 4.0 * u, a(Graphite.AMBER), true, -1.0, true)
	var sign := "+" if deg >= 0.0 else "−"
	Graphite.text_c(self, Vector2(c.x, r.end.y - 8.0 * u), "%s%.1f°" % [sign, absf(deg)], Graphite.display(), _px(17), a(Color.WHITE))


func _draw_tray() -> void:
	var u: float = _l["u"]
	var tray := _r("tray")
	panel(tray, 0.82, 24.0 * u)
	var inner := tray.grow(-12.0 * u)
	caps(Vector2(inner.position.x + 2.0 * u, inner.position.y + 18.0 * u), "MORE", DIM, _px(10))
	var close := _r("tray_close")
	pill(close, Color.WHITE)
	caps_c(Vector2(close.get_center().x, close.get_center().y + 4.0 * u), "CLOSE", Graphite.INK, _px(11))
	for it: Array in TRAY:
		var key := String(it[0])
		var r := _r("tile:" + key)
		var on := false
		match key:
			"line":
				on = drive != null and drive.line_view != null and drive.line_view.visible
			"watch":
				on = submenu == "watch" or (drive != null and (drive.watched != null or (drive.planner_view != null and drive.planner_view.visible)))
			"race":
				on = submenu == "race"
		var held := _touches.values().any(func(t: Dictionary) -> bool: return t["owner"] == "tile:" + key)
		var rr := _scaled(r, 0.96 if held else 1.0)
		pill(rr, Color.WHITE if on else Color(0.173, 0.173, 0.173, 0.95), 16.0 * u)
		var fg := Graphite.INK if on else Color.WHITE
		_tile_icon(key, Vector2(rr.get_center().x, rr.position.y + 19.0 * u), 7.5 * u, fg)
		caps_c(Vector2(rr.get_center().x, rr.end.y - 10.0 * u), String(it[1]), fg, _px(9))


func _draw_submenu() -> void:
	var u: float = _l["u"]
	var sub := _r("sub")
	panel(sub, 0.9, 18.0 * u)
	for it: Array in _submenu_items():
		var key := String(it[0])
		var r := _r("item:" + key)
		var held := _touches.values().any(func(t: Dictionary) -> bool: return t["owner"] == "item:" + key)
		pill(r, Color(1, 1, 1, 0.2 if held else 0.08), 14.0 * u)
		var label := Graphite.fit(String(it[1]), Graphite.title(600), _px(14), r.size.x - 24.0 * u)
		Graphite.text(self, Vector2(r.position.x + 14.0 * u, r.get_center().y + 5.0 * u), label, Graphite.title(600), _px(14), a(Color.WHITE))


func _tile_icon(key: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(s * 0.28, 1.5)
	var k := a(col)
	match key:
		"center":
			draw_arc(c, s, 0.0, TAU, 32, k, w, true)
			draw_circle(c, s * 0.3, k, true, -1.0, true)
		"reset":
			_icon_reset(c, s, col, 0.0)
		"race":
			for y in 2:
				for x in 3:
					if (x + y) % 2 == 0:
						draw_rect(Rect2(c + Vector2((x - 1.5) * s * 0.66, (y - 1.0) * s * 0.66), Vector2(s * 0.66, s * 0.66)), k)
			draw_rect(Rect2(c + Vector2(-1.5, -1.0) * s * 0.66, Vector2(s * 1.98, s * 1.32)), k, false, maxf(s * 0.12, 1.0))
		"line":
			var pts := PackedVector2Array()
			for i in 13:
				var t := i / 12.0
				pts.append(c + Vector2((t - 0.5) * s * 2.2, sin(t * TAU) * s * 0.6))
			draw_polyline(pts, k, w, true)
		"watch":
			draw_arc(c + Vector2(-s * 0.5, 0), s * 0.45, 0.0, TAU, 24, k, w, true)
			draw_arc(c + Vector2(s * 0.5, 0), s * 0.45, 0.0, TAU, 24, k, w, true)
		"tune":
			for i in 3:
				var x := c.x + (i - 1) * s * 0.75
				draw_line(Vector2(x, c.y - s), Vector2(x, c.y + s), k, w * 0.8, true)
				draw_circle(Vector2(x, c.y + [0.4, -0.5, 0.1][i] * s), s * 0.28, k, true, -1.0, true)
		"settings":
			_gear_icon(c, s, k)
		"menu":
			for i in 3:
				draw_line(c + Vector2(-s, (i - 1) * s * 0.65), c + Vector2(s, (i - 1) * s * 0.65), k, w, true)


func _gear_icon(c: Vector2, r: float, k: Color) -> void:
	draw_arc(c, r * 0.5, 0, TAU, 24, k, maxf(r * 0.28, 1.5), true)
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * TAU / 8.0)
		draw_line(c + d * r * 0.72, c + d * r * 1.05, k, maxf(r * 0.3, 1.5), true)


func _icon_pause(c: Vector2, s: float, col: Color) -> void:
	var w := s * 0.55
	pill(Rect2(c + Vector2(-s * 0.75, -s), Vector2(w, s * 2.0)), col, w * 0.3)
	pill(Rect2(c + Vector2(s * 0.2, -s), Vector2(w, s * 2.0)), col, w * 0.3)


func _icon_play(c: Vector2, s: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.7, -s), c + Vector2(s, 0), c + Vector2(-s * 0.7, s)]), a(col))


func _icon_rewind(c: Vector2, s: float, col: Color) -> void:
	for i in 2:
		var x := c.x + (i - 0.5) * s * 0.95
		draw_colored_polygon(PackedVector2Array([Vector2(x + s * 0.5, c.y - s * 0.85), Vector2(x - s * 0.5, c.y), Vector2(x + s * 0.5, c.y + s * 0.85)]), a(col))


func _icon_back(c: Vector2, s: float, col: Color) -> void:
	var w := maxf(s * 0.26, 1.5)
	draw_arc(c + Vector2(0, -s * 0.1), s * 0.75, -PI * 0.5, PI * 0.5, 16, a(col), w, true)
	draw_line(c + Vector2(0, -s * 0.85), c + Vector2(-s, -s * 0.85), a(col), w, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 1.3, -s * 0.85), c + Vector2(-s * 0.7, -s * 1.3), c + Vector2(-s * 0.7, -s * 0.4)]), a(col))
	draw_line(c + Vector2(0, s * 0.65), c + Vector2(-s * 0.4, s * 0.65), a(col), w, true)


func _icon_camera(c: Vector2, s: float, col: Color) -> void:
	var body := Rect2(c + Vector2(-s, -s * 0.6), Vector2(s * 2.0, s * 1.4))
	Graphite.outline(self, body, a(col), s * 0.3, maxf(s * 0.2, 1.4))
	draw_arc(c + Vector2(0, s * 0.1), s * 0.38, 0.0, TAU, 20, a(col), maxf(s * 0.2, 1.4), true)
	draw_rect(Rect2(c + Vector2(-s * 0.35, -s * 0.85), Vector2(s * 0.7, s * 0.25)), a(col))


func _icon_reset(c: Vector2, s: float, col: Color, turn: float) -> void:
	var w := maxf(s * 0.24, 1.5)
	draw_arc(c, s * 0.85, turn + PI * 0.15, turn + PI * 1.75, 24, a(col), w, true)
	var tip := c + Vector2.from_angle(turn + PI * 0.15) * s * 0.85
	var dir := Vector2.from_angle(turn + PI * 0.15 + PI * 0.5)
	var side := Vector2.from_angle(turn + PI * 0.15)
	draw_colored_polygon(PackedVector2Array([tip - dir * s * 0.45, tip + side * s * 0.4 + dir * s * 0.1, tip - side * s * 0.4 + dir * s * 0.1]), a(col))


func _icon_lock(c: Vector2, s: float, col: Color, closed: bool) -> void:
	pill(Rect2(c + Vector2(-s * 0.85, -s * 0.1), Vector2(s * 1.7, s * 1.25)), col, s * 0.25)
	var sh := c + Vector2(0, -s * 0.15)
	if closed:
		draw_arc(sh, s * 0.55, PI, TAU, 16, a(col), maxf(s * 0.24, 1.5), true)
	else:
		draw_arc(sh + Vector2(s * 0.55, -s * 0.1), s * 0.55, PI, TAU * 0.92, 16, a(col), maxf(s * 0.24, 1.5), true)
