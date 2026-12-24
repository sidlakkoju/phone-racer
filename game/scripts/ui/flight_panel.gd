class_name FlightPanel
extends Control

enum Page { JETS, CONTROL, SUPPLY, TUNE }
const TABS := ["Thrusters", "Feedback", "Pressure", "Tune"]
const TAB_W := 105.0
const Tune := preload("res://scripts/drive/flight_tune.gd")
const ROW_Y := 331.0
const ROW_H := 28.0
const TRACK_X := 171.0
const TRACK_W := 144.0
const RESET := Rect2(24, 716, 124, 40)
const SAVE := Rect2(320, 716, 124, 40)
const W := 468.0
const PAD := 24.0
const RIGHT := W - PAD
const INK := Graphite.CREAM
const DIM := Color("#b0bac5")
const GRID := Color("#38424c")
const MINT := Color("#57e3c0")
const BLUE := Color("#a1bdff")
const GOLD := Graphite.AMBER
const TABS_Y := 222.0
const JETS := ["Lift FL", "Lift FR", "Lift RL", "Lift RR", "Rear 1", "Rear 2", "Rear 3", "Rear 4", "Yaw L", "Yaw R"]
const LESSONS := {
	"Idle": "Hold J for lift. Release to coast. Landing assist levels the car and brakes automatically near the ground.",
	"Flying": "W/S, A/D and Q/E command pitch, roll and yaw rates. Center the controls to stop spinning at the current angle.",
	"Coasting": "Steer with your phone or W/S, A/D and Q/E. Release flight controls for landing assist.",
	"Flare": "Landing assist is leveling and slowing the car. Steer, boost or apply lift to take control.",
	"Run-up": "The motors and rear jets build forward speed. At 12.5 m/s the controller switches to vertical lift.",
	"Boost": "Space fires the rear jets while you hold it. Braking cuts the burn. Available thrust falls below half pressure.",
	"Launch": "All four rear jets push forward. They taper near 60 mph so the last burn stays close to the target.",
	"Approach": "The car aims for 17 m/s. Watch the wheels and fans carry the car up the curve before the jets take over.",
	"Wall stop": "The brakes hold the car on the wall. Fan suction presses the tyres into the surface for grip.",
	"Climb": "Rear thrust helps the car climb. The controller waits for the last tyre to clear the lip before rolling.",
	"Liftoff": "The controller adds height to the rise it expects from upward speed. It cuts lift before the apex.",
	"Coast": "Momentum keeps the car climbing. As vertical speed drops, the controller starts the roll.",
	"Roll": "One side pushes harder to start the roll. The opposite jets brake the spin as the car nears upright.",
	"Recovery": "The car levels out, then adds lift to slow its descent. The jets cut out when the tyres touch down.",
	"Landing": "The target moves down to the starting height. The controller slows the descent near wheel contact.",
}

var drive: DriveScene
var page := Page.JETS
var sample: Dictionary
var _selected := -1
var _drag := -1
var _save_state := ""
var _hits: Array[Rect2] = []
var _ports := PackedVector2Array()


func _ready() -> void:
	size = Vector2(W, 790)
	_hits.resize(JETS.size())
	_ports.resize(JETS.size())


func next_page() -> void:
	_set_page((page + 1) % TABS.size())


func _set_page(index: int) -> void:
	_drag = -1
	page = index as Page
	_selected = -1
	update_sample()


func update_sample() -> void:
	var time := drive.time
	var modal := drive.tuning_panel.visible or drive.settings_panel.visible or drive.hud_layout.visible \
			or (time.paused and not time.rewinding and not time.frozen)
	mouse_filter = MOUSE_FILTER_IGNORE if modal else MOUSE_FILTER_STOP
	if modal:
		_drag = -1
		sample = {}
	else:
		var start := time.history_start_frame() if page == Page.CONTROL else -1
		sample = drive.car._core.flight_telemetry(time.displayed_frame(), start)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _drag >= 0:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_slide(_drag, event.position.x)
		else:
			_drag = -1
		accept_event()
		return
	if not event is InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_drag = -1
		return
	if not event.pressed or sample.is_empty():
		return
	if page == Page.TUNE and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var row := _row_at(event.position.y)
		if row >= 0:
			_step(row, 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		accept_event()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	var p: Vector2 = event.position
	if Rect2(384, 9, 72, 50).has_point(p):
		_drag = -1
		hide()
	elif Rect2(PAD, TABS_Y, 420, 42).has_point(p):
		_set_page(int((p.x - PAD) / TAB_W))
	elif page == Page.TUNE:
		var row := _row_at(p.y)
		if RESET.has_point(p):
			drive.flight_tune.reset()
			_save_state = "Defaults applied"
		elif SAVE.has_point(p):
			_save_state = "Saved locally" if drive.flight_tune.save() == OK else "Save unavailable"
		elif row >= 0:
			if p.x >= TRACK_X - 8 and p.x <= TRACK_X + TRACK_W + 8:
				_drag = row
				_slide(row, p.x)
			elif p.x >= TRACK_X - 36 and p.x < TRACK_X - 8:
				_step(row, -1)
			elif p.x > TRACK_X + TRACK_W + 8 and p.x < TRACK_X + TRACK_W + 36:
				_step(row, 1)
	elif page == Page.JETS:
		for i in _hits.size():
			if _hits[i].has_point(p) or p.distance_to(_ports[i]) <= 8.0:
				_selected = -1 if _selected == i else i
				break
	accept_event()


func _row_at(y: float) -> int:
	var i := floori((y - ROW_Y + ROW_H / 2) / ROW_H)
	return i if i >= 0 and i < Tune.ROWS.size() else -1


func _step(i: int, direction: int) -> void:
	var row: Array = Tune.ROWS[i]
	drive.flight_tune.set_value(i, drive.flight_tune.values[row[0]] + direction * row[6])
	_save_state = "Live"


func _slide(i: int, x: float) -> void:
	var row: Array = Tune.ROWS[i]
	drive.flight_tune.set_value(i, lerpf(row[4], row[5], (x - TRACK_X) / TRACK_W))
	_save_state = "Live"


func _label(x: float, y: float, s: String, px := 17, color := DIM) -> void:
	Graphite.text(self, Vector2(x, y), s, Graphite.title(620), px, color)


func _num(x: float, y: float, s: String, px := 17, color := INK) -> void:
	Graphite.text_r(self, Vector2(x, y), s, Graphite.mono(600), px, color)


func _caps(x: float, y: float, s: String, color := DIM) -> void:
	Graphite.text(self, Vector2(x, y), s, Graphite.caps(), 14, color)


func _bar(r: Rect2, fraction: float, color: Color) -> void:
	draw_rect(r, GRID)
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(fraction, 0, 1), r.size.y)), color)


func _draw() -> void:
	if sample.is_empty():
		return
	Graphite.pill(self, Rect2(Vector2.ZERO, size), Color("#0c1119f5"), 16)
	Graphite.outline(self, Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.14), 16)
	Graphite.text(self, Vector2(PAD, 44), "FLIGHT LAB", Graphite.display(), 29, INK)
	var held := drive.time.rewinding or drive.time.frozen
	var state := "REPLAY" if held else "LIVE"
	var color := GOLD if held else MINT
	var status_x := PAD + Graphite.width(Graphite.display(), "FLIGHT LAB", 29) + 20.0
	draw_circle(Vector2(status_x, 34), 4.5, color)
	_caps(status_x + 13, 39, state, color)
	_num(RIGHT, 40, "F2  ×", 17, DIM)
	draw_line(Vector2(PAD, 63), Vector2(RIGHT, 63), GRID)
	_caps(PAD, 91, "COPV  /  NITROGEN")
	_num(RIGHT, 91, "Flow  %.1f kg/s" % sample.flow)
	Graphite.text(self, Vector2(PAD, 130), "%.1f" % sample.kg, Graphite.mono(700), 34, INK)
	_label(137, 129, "/ %.0f kg" % sample.capacity, 19)
	_num(RIGHT, 129, "%.1f%%" % (100.0 * sample.kg / sample.capacity), 24, MINT)
	var fill: float = sample.kg / sample.capacity
	_bar(Rect2(PAD, 143, 420, 12), fill, MINT if sample.kg > sample.reserve else GOLD)
	var mark: float = PAD + 420 * sample.reserve / sample.capacity
	draw_rect(Rect2(mark - 3, 141, 6, 16), Graphite.BLACK)
	draw_rect(Rect2(mark - 1.5, 140, 3, 18), GOLD)
	_label(PAD, 185, "Est. pressure")
	_num(219, 185, "%.1f%%" % (sample.pressure * 100.0), 18, BLUE)
	_bar(Rect2(PAD, 197, 195, 5), sample.pressure, BLUE)
	_label(249, 185, "Thrust limit")
	_num(RIGHT, 185, "%.1f%%" % (sample.limit * 100.0), 18, MINT)
	_bar(Rect2(249, 197, 195, 5), sample.limit, MINT)
	Graphite.pill(self, Rect2(PAD, TABS_Y, 420, 42), Color("#252d38"), 7)
	for i in TABS.size():
		var x := PAD + TAB_W * i
		if page == i:
			Graphite.pill(self, Rect2(x + 3, TABS_Y + 3, TAB_W - 6, 36), INK, 5)
		Graphite.text_c(self, Vector2(x + TAB_W / 2, TABS_Y + 27), TABS[i].to_upper(), Graphite.display(), 14, Graphite.BLACK if page == i else DIM)
	_caps(PAD, 297, sample.phase.to_upper(), MINT)
	match page:
		Page.JETS:
			_draw_jets()
		Page.CONTROL:
			_draw_feedback()
		Page.SUPPLY:
			_draw_supply()
		Page.TUNE:
			_draw_tune()
			return
	_lesson()
	Graphite.text_c(self, Vector2(W / 2, 771), "Hold J to fly    Space to boost    F3 next tab", Graphite.mono(500), 15, DIM)


func _draw_tune() -> void:
	_num(RIGHT, 297, "%.1f m   %+.1f m/s" % [maxf(sample.height, 0), sample.climb], 16)
	var tune := drive.flight_tune
	for i in Tune.ROWS.size():
		var row: Array = Tune.ROWS[i]
		var y := ROW_Y + ROW_H * i
		var value: float = tune.values[row[0]]
		var t := inverse_lerp(row[4], row[5], value)
		var color := MINT if i < 6 else (BLUE if i < 8 else GOLD)
		if i in [6, 8]:
			draw_line(Vector2(PAD, y - ROW_H / 2), Vector2(RIGHT, y - ROW_H / 2), GRID)
		_label(PAD, y + 5, row[1], 15, INK)
		for side in [-1, 1]:
			var x := TRACK_X - 22 if side == -1 else TRACK_X + TRACK_W + 22
			Graphite.text_c(self, Vector2(x, y + 6), "−" if side == -1 else "+", Graphite.mono(600), 19, DIM)
		_bar(Rect2(TRACK_X, y - 2, TRACK_W, 4), t, color)
		draw_circle(Vector2(TRACK_X + t * TRACK_W, y), 7 if i == _drag else 5, color, true, -1, true)
		var label := "%s %s" % [str(snappedf(value, 0.1)).trim_suffix(".0"), row[2]]
		_num(RIGHT, y + 5, "Off" if row[0] in ["coast", "margin"] and value == 0 else label, 15, color)
	_label(PAD, 678, "Coast control sets steering strength with Fly off.", 16)
	_label(PAD, 700, "More margin starts landing assist earlier. 0 = off.", 16)
	for rect: Rect2 in [RESET, SAVE]:
		Graphite.pill(self, rect, MINT if rect == SAVE else GRID, 7)
		Graphite.text_c(self, rect.get_center() + Vector2(0, 6), "SAVE" if rect == SAVE else "DEFAULTS", Graphite.display(), 15, Graphite.BLACK if rect == SAVE else INK)
	Graphite.text_c(self, Vector2(W / 2, 742), _save_state, Graphite.title(600), 15, DIM)


func _draw_jets() -> void:
	_num(RIGHT, 297, "% rated  /  thrust in kN", 15, DIM)
	# Top view, nose up. Spread the rear labels to separate the four ports.
	var cx := W / 2
	var outline := PackedVector2Array()
	for side in [-1, 1]:
		var half := PackedVector2Array()
		for p in [Vector2(0, 315), Vector2(35, 318), Vector2(49, 328), Vector2(54, 355), Vector2(54, 389), Vector2(49, 434), Vector2(56, 468), Vector2(53, 522), Vector2(42, 533), Vector2(0, 535)]:
			half.append(Vector2(cx + side * p.x, p.y))
		if side > 0:
			half.reverse()
		outline.append_array(half)
		for y in [349, 478]:
			Graphite.pill(self, Rect2(cx + side * 52 - 7, y, 14, 35), Color("#62717e"), 4)
	draw_colored_polygon(outline, Color("#283440"))
	draw_polyline(outline, Color("#93a6b6"), 1.6, true)
	draw_colored_polygon(PackedVector2Array([Vector2(194, 385), Vector2(211, 377), Vector2(257, 377), Vector2(274, 385), Vector2(265, 414), Vector2(203, 414)]), Graphite.BLACK)
	draw_colored_polygon(PackedVector2Array([Vector2(203, 454), Vector2(265, 454), Vector2(274, 487), Vector2(194, 487)]), Graphite.BLACK)
	draw_dashed_line(Vector2(cx, 323), Vector2(cx, 526), Color(INK, 0.35), 1, 4)
	draw_circle(Vector2(cx, 432), 7, INK, false, 1.6, true)
	draw_line(Vector2(cx - 12, 432), Vector2(cx + 12, 432), INK, 1.4)
	_caps(cx + 15, 437, "CG", INK)
	for i in JETS.size():
		var color := MINT if i < 4 else (GOLD if i < 8 else BLUE)
		var aft := i >= 4 and i < 8
		var side := -1 if i % 2 == 0 else 1
		var y := 335.0 if i >= 8 else (379.0 if i < 2 else 518.0)
		var node := Vector2(cx + side * (38 if i in [2, 3] else 48), y)
		var box_y := 315.0 if i >= 8 else (393.0 if i < 2 else 472.0)
		var r := Rect2(PAD if side < 0 else 329, box_y, 115, 62)
		var joint := Vector2(r.end.x + 7 if side < 0 else r.position.x - 7, box_y + 25)
		if aft:
			node = Vector2(cx + (i - 5.5) * 16, 533)
			r = Rect2(PAD + (i - 4) * 107, 560, 99, 62)
			joint = Vector2(r.get_center().x, 555)
		_ports[i] = node
		_hits[i] = r.grow(3)
		var output: float = sample.jets[i]
		var q: float = output / sample.ratings[i]
		draw_line(joint, node, color if q > 0.001 else GRID, 1.4, true)
		draw_circle(node, 6, Graphite.BLACK)
		draw_circle(node, 6, color, false, 1.6, true)
		if q > 0.001:
			draw_circle(node, 5 + q * 8, Color(color, 0.3))
			draw_circle(node, 2 + q * 4, color)
		if _selected == i:
			Graphite.outline(self, r.grow(4), color, 5)
		_label(r.position.x, r.position.y + 17, JETS[i], 16, color)
		_num(r.end.x, r.position.y + 17, "%.0f%%" % (q * 100), 15, color if q > 0.001 else DIM)
		_num(r.end.x, r.position.y + 43, "%.2f" % (output / 1000), 21, INK if q > 0.001 else DIM)
		_bar(Rect2(r.position.x, r.position.y + 53, r.size.x, 5), q, color)


func _draw_feedback() -> void:
	_num(RIGHT, 297, "%+.2f m/s   %+.0f°/s roll" % [snappedf(sample.climb, 0.01), roundi(sample.roll_rate)], 16)
	var history: PackedFloat32Array = sample.heights
	var top := 1.5
	for value in history:
		if is_finite(value):
			top = maxf(top, ceilf(value))
	var r := Rect2(PAD, 346, 420, 88)
	_label(PAD, 330, "Ground clearance" if sample.phase in ["Flying", "Coasting", "Flare"] else "Height from start", 17, INK)
	_num(RIGHT, 330, "%.2f m" % sample.height if sample.phase != "Idle" else "—", 19, MINT)
	_grid(r)
	if sample.phase == "Hover":
		var y: float = r.end.y - sample.hover_height / top * r.size.y
		draw_dashed_line(Vector2(PAD, y), Vector2(RIGHT, y), GOLD, 1.5, 6)
		_label(31, y - 6, "Target %.1f m" % sample.hover_height, 15, GOLD)
	var trace := PackedVector2Array()
	for i in history.size():
		if not is_finite(history[i]):
			if trace.size() > 1:
				draw_polyline(trace, MINT, 2.5, true)
			trace.clear()
			continue
		trace.append(Vector2(RIGHT - (history.size() - i - 1) * r.size.x / 149, r.end.y - clampf(history[i] / top, 0, 1) * r.size.y))
	if trace.size() > 1:
		draw_polyline(trace, MINT, 2.5, true)
		draw_circle(trace[-1], 4, MINT)
	_label(PAD, 456, "Last 5 s", 15)
	_num(RIGHT, 456, "0 – %.1f m" % top, 15, DIM)
	_caps(PAD, 489, "JET OUTPUT")
	_num(309, 489, "Requested", 15, GOLD)
	_num(RIGHT, 489, "Applied", 15, MINT)
	var target := [sample.lift_request, sample.torque_request.x, sample.torque_request.z, sample.torque_request.y]
	var actual := [sample.force.y, sample.torque.x, sample.torque.z, sample.torque.y]
	for i in 4:
		var y := 519 + 32 * i
		_label(PAD, y, ["Lift · kN", "Pitch · kN·m", "Roll · kN·m", "Yaw · kN·m"][i], 17, INK)
		_num(309, y, "%+.2f" % snappedf(target[i] / 1000.0, 0.01) if sample.allocated else "—", 18, GOLD)
		_num(RIGHT, y, "%+.2f" % snappedf(actual[i] / 1000.0, 0.01), 18, MINT)


func _grid(r: Rect2) -> void:
	draw_rect(r, Color("#151e29"))
	for i in 5:
		var p := r.position + r.size * (i / 4.0)
		draw_line(Vector2(p.x, r.position.y), Vector2(p.x, r.end.y), GRID)
		draw_line(Vector2(r.position.x, p.y), Vector2(r.end.x, p.y), GRID)


func _draw_supply() -> void:
	_num(RIGHT, 297, "Limit per lift or rear jet", 15, DIM)
	var r := Rect2(104, 330, 334, 124)
	_grid(r)
	var rating: float = sample.ratings[0] / 1000
	for i in 3:
		var f := i * 0.5
		_num(94, r.end.y - r.size.y * f + 5, "%.0f kN" % (rating * f), 15, DIM)
		Graphite.text_c(self, Vector2(r.position.x + r.size.x * f, 477), "%.0f%%" % (100 * f), Graphite.mono(), 15, DIM)
	var knee := Vector2(r.position.x + sample.knee * r.size.x, r.position.y)
	draw_polyline(PackedVector2Array([Vector2(r.position.x, r.end.y), knee, Vector2(r.end.x, r.position.y)]), MINT, 3, true)
	var pt := Vector2(r.position.x + sample.pressure * r.size.x, r.end.y - sample.limit * r.size.y)
	draw_dashed_line(pt, Vector2(pt.x, r.end.y), BLUE, 2, 4)
	draw_circle(pt, 8, Graphite.BLACK)
	draw_circle(pt, 6, BLUE)
	_label(149, 502, "Estimated tank pressure", 16, BLUE)
	_label(PAD, 539, "Lift / rear jet limit", 18, INK)
	_num(RIGHT, 539, "%.2f kN" % (rating * sample.limit), 19, MINT)
	_label(PAD, 576, "Hover landing reserve", 18, GOLD)
	_num(RIGHT, 576, "%.1f kg" % sample.reserve)
	_label(PAD, 613, "Gas above reserve", 18, INK)
	_num(RIGHT, 613, "%.1f kg" % maxf(0, sample.kg - sample.reserve))


func _lesson() -> void:
	var title := "How it works"
	var message: String = LESSONS.get(sample.phase, "")
	if page == Page.SUPPLY:
		title = "How the regulator works"
		message = "Pressure tracks the gas left at constant temperature. The regulator holds full thrust down to %.0f%% pressure, then the limit falls." % (sample.knee * 100)
	elif page == Page.CONTROL:
		if sample.phase in ["Flying", "Coasting", "Flare"]:
			title = "Pitch / yaw / roll   ·   degrees per second"
			var requested: Vector3 = sample.requested_rates * (180.0 / PI)
			var actual: Vector3 = sample.rates * (180.0 / PI)
			message = "Target    %+.0f   /   %+.0f   /   %+.0f\nActual    %+.0f   /   %+.0f   /   %+.0f" % [
				requested.x, requested.y, requested.z, actual.x, actual.y, actual.z]
		elif sample.phase == "Hover":
			title = "Hold the target height"
			message = "Below target, the car adds lift. Rising too fast, it eases off. In steady hover, lift balances the car’s %.2f kN weight." % (sample.weight / 1000)
		elif sample.phase == "Roll":
			title = "Watch the roll torque change sign"
			message = "A difference in left and right lift starts the spin. Near zero torque the car keeps rolling. Opposite torque slows it down."
		elif sample.allocated:
			title = "Request vs. result"
			message = "The controller asks for lift and turning moments. Each jet can only push in one direction. Watch for gaps when a jet hits its limit."
		elif sample.phase == "Boost":
			title = "Manual boost"
		elif sample.phase != "Idle":
			title = "Direct control"
			message = "During the ground run the controller sets the pedals and rear jets directly. A dash means there is no lift or torque request."
		else:
			title = "Read the feedback loop"
			message = "Hold J to lift off. Compare the commanded rotation rates with the measured rates as you bank, pitch or turn."
	elif _selected >= 0:
		var rated: float = sample.ratings[_selected]
		var output: float = sample.jets[_selected]
		title = "%s   /   %.1f%% of rated thrust" % [JETS[_selected], output / rated * 100]
		var m: Vector3 = sample.moments[_selected] / 1000.0
		message = "%.2f kN applied of %.2f kN available.\nTurning moments about the CG (kN·m)\nPitch %+.2f     Roll %+.2f     Yaw %+.2f" % [
			output / 1000, rated * sample.limit / 1000, snappedf(m.x, 0.01), snappedf(m.z, 0.01), snappedf(m.y, 0.01)]
	elif sample.phase == "Hover":
		var front: float = sample.jets[0] + sample.jets[1]
		var total: float = front + sample.jets[2] + sample.jets[3]
		title = "Front lift share   /   %.1f%%" % (100 * front / maxf(total, 1))
		message = "The front jets sit closer to the centre of gravity (CG). They need more thrust to balance the rear pair’s longer lever arm."
	elif sample.phase == "Launch":
		title = "Forward thrust   /   %.1f kN" % (-sample.force.z / 1000.0)
	elif sample.phase == "Idle":
		title = "Hold J for lift  ·  Click any jet to inspect"
		if sample.kg < sample.capacity:
			title = "Idle   /   %.1f kg used since reset" % (sample.capacity - sample.kg)
			message = "Hold Backspace to rewind and release to inspect the jets. Press P to resume or R to reset the car and refill the tanks."
	Graphite.pill(self, Rect2(16, 639, 436, 106), Color("#202b35"), 8)
	_label(30, 665, title, 18, MINT)
	draw_multiline_string(Graphite.title(520), Vector2(30, 689), message, HORIZONTAL_ALIGNMENT_LEFT, 406, 17, 3)
