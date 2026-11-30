class_name DriveHud
extends Control

const TEXT := Color(0.95, 0.96, 0.97)
const DIM := Color(0.62, 0.65, 0.7)
const PANEL := Color(0.05, 0.06, 0.08, 0.72)
const GOOD := Color(0.35, 0.85, 0.5)
const WARN := Color(0.97, 0.75, 0.25)
const BAD := Color(0.96, 0.36, 0.33)
const ACCENT := Color(0.42, 0.66, 1.0)
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]

var car: Car
var receiver: PhoneReceiver
var camera: ChaseCamera
var drive: DriveScene
var input_source := ""
var steer_input := 0.0
var show_details := true
var minimap_overview := false
var minimap_zoom := 1.1

var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if car == null:
		return
	_draw_speedo(Vector2(size.x * 0.5, size.y - 40))
	_draw_inputs(Vector2(24, size.y - 190))
	_draw_link(Vector2(size.x - 300, size.y - 120))
	var racing := drive != null and drive.race != null and drive.race.in_race()
	if racing:
		_draw_race(drive.race)
	else:
		if show_details:
			_draw_wheels(Vector2(24, 24))
		_draw_lap(Vector2(size.x * 0.5 - 170, 20))
	if minimap_overview:
		_draw_minimap(Rect2(Vector2(size.x - 24 - 340, size.y - 120 - 14 - 250), Vector2(340, 250)))
	else:
		_draw_minimap(Rect2(Vector2(size.x - 24 - 290, size.y - 120 - 14 - 290), Vector2(290, 290)))
	var race_keys := "Esc end race · L restart race" if racing else "L race"
	_text(Vector2(24, size.y - 14), "R reset · T track · G test ground · %s · P pause · hold Backspace rewind · C camera (%s) · M map · Tab tuning · F1 details · WASD/arrows drive" % [race_keys, ChaseCamera.MODES[camera.mode if camera else 0]], 14, DIM)
	if drive != null and drive.time != null:
		_draw_time(drive.time)


func _draw_time(time: TimeControl) -> void:
	if not time.paused:
		return
	var cx := size.x * 0.5
	if time.rewinding or time.frozen:
		var r := Rect2(Vector2(cx - 230, size.y * 0.18), Vector2(460, 96))
		draw_rect(r, PANEL)
		var title := "◀◀  REWIND" if time.rewinding else "REWOUND"
		_text_c(Vector2(cx, r.position.y + 34), title, 26, WARN if time.rewinding else TEXT)
		_text_c(Vector2(cx, r.position.y + 58), "−%.1f s · %.1f s more available" % [time.rewind_offset(), time.history_seconds()], 15, DIM)
		var bar := Rect2(r.position + Vector2(20, 70), Vector2(r.size.x - 40, 8))
		draw_rect(bar, Color(1, 1, 1, 0.1))
		var total := maxf(time.history_seconds() + time.rewind_offset(), 0.01)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * time.history_seconds() / total, bar.size.y)), WARN)
		if time.frozen:
			_text_c(Vector2(cx, r.end.y + 28), "Press throttle to resume · P resume · hold Backspace to rewind further", 16, TEXT)
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	var p := Rect2(Vector2(cx - 260, size.y * 0.3), Vector2(520, 150))
	draw_rect(p, PANEL)
	_text_c(Vector2(cx, p.position.y + 52), "PAUSED", 40, TEXT)
	_text_c(Vector2(cx, p.position.y + 90), "P or phone Resume to continue", 16, DIM)
	_text_c(Vector2(cx, p.position.y + 114), "hold Backspace or phone Rewind to rewind (%.0f s available)" % time.history_seconds(), 16, DIM)
	_text_c(Vector2(cx, p.position.y + 138), "L restart race · T free drive · Tab tuning", 16, DIM)


func _draw_minimap(r: Rect2) -> void:
	if drive == null or drive.track == null or drive.track.points.is_empty():
		return
	var track := drive.track
	var car_xf := car.get_global_transform_interpolated()
	var car_pos := Vector2(car_xf.origin.x, car_xf.origin.z)
	var heading := Vector2(-car_xf.basis.z.x, -car_xf.basis.z.z)
	if heading.length_squared() < 1e-6:
		heading = Vector2(0, -1)
	var center := r.get_center()
	var radius := minf(r.size.x, r.size.y) * 0.5 - 6.0
	var to_screen: Callable
	var clip_shape := PackedVector2Array()
	if minimap_overview:
		draw_rect(r, PANEL)
		var inner := r.grow(-14)
		var b := track.bounds.grow(-RaceTrack.VERGE_WIDTH + 10.0)
		var fit := minf(inner.size.x / b.size.x, inner.size.y / b.size.y)
		var offset := inner.get_center() - b.get_center() * fit
		to_screen = func(p: Vector2) -> Vector2: return offset + p * fit
		clip_shape = PackedVector2Array([inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)])
	else:
		draw_circle(center, radius + 6.0, PANEL)
		draw_arc(center, radius + 6.0, 0, TAU, 64, Color(1, 1, 1, 0.15), 2.0, true)
		var zoom := minimap_zoom
		var rot := -heading.angle() - PI / 2.0
		to_screen = func(p: Vector2) -> Vector2: return center + (p - car_pos).rotated(rot) * zoom
		for i in 48:
			clip_shape.append(center + Vector2.RIGHT.rotated(TAU * i / 48.0) * radius)
	var line := PackedVector2Array()
	var n := track.points.size()
	for i in range(0, n + 1):
		var p := track.points[i % n]
		line.append(to_screen.call(Vector2(p.x, p.z)))
	var width := 0.0 if minimap_overview else RaceTrack.HALF_WIDTH * 2.0 * minimap_zoom
	for segment: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(line, clip_shape):
		if segment.size() > 1:
			draw_polyline(segment, Color(0.85, 0.87, 0.9, 0.95), maxf(width + 4.0, 7.0), true)
			draw_polyline(segment, Color(0.17, 0.18, 0.21), maxf(width, 3.5), true)
	var start := track.points[0]
	var start_side := track.tangents[0].cross(Vector3.UP).normalized() * RaceTrack.HALF_WIDTH * 1.3
	var s0: Vector2 = to_screen.call(Vector2(start.x + start_side.x, start.z + start_side.z))
	var s1: Vector2 = to_screen.call(Vector2(start.x - start_side.x, start.z - start_side.z))
	if Geometry2D.is_point_in_polygon(s0, clip_shape) and Geometry2D.is_point_in_polygon(s1, clip_shape):
		draw_line(s0, s1, Color.WHITE, 3.0, true)
	if drive.race != null and drive.race.in_race():
		for c: Competitor in drive.race.competitors:
			if c.is_player:
				continue
			var cp := c.car.get_global_transform_interpolated().origin
			var dot_pos: Vector2 = to_screen.call(Vector2(cp.x, cp.z))
			if minimap_overview or Geometry2D.is_point_in_polygon(dot_pos, clip_shape):
				draw_circle(dot_pos, 6.0, c.color)
				draw_arc(dot_pos, 6.0, 0, TAU, 16, Color(0, 0, 0, 0.6), 1.5, true)
	var car_screen: Vector2 = to_screen.call(car_pos)
	var dir := Vector2.UP
	if minimap_overview:
		dir = (to_screen.call(car_pos + heading.normalized()) - car_screen).normalized()
		var inner := r.grow(-14)
		car_screen = Vector2(clampf(car_screen.x, inner.position.x, inner.end.x), clampf(car_screen.y, inner.position.y, inner.end.y))
	var side := Vector2(-dir.y, dir.x)
	var tri := PackedVector2Array([car_screen + dir * 12.0, car_screen - dir * 8.0 + side * 8.0, car_screen - dir * 8.0 - side * 8.0])
	draw_colored_polygon(tri, BAD)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.WHITE, 1.5, true)
	if not minimap_overview:
		var nearest := track.points[track.nearest(Vector3(car_pos.x, 0, car_pos.y), -1)]
		var target: Vector2 = to_screen.call(Vector2(nearest.x, nearest.z))
		if target.distance_to(center) > radius:
			var toward := (target - center).normalized()
			var tip := center + toward * (radius - 4.0)
			var perp := Vector2(-toward.y, toward.x)
			draw_colored_polygon(PackedVector2Array([tip, tip - toward * 14.0 + perp * 8.0, tip - toward * 14.0 - perp * 8.0]), WARN)
			_text(center + Vector2(-28, radius - 18), "to track", 13, WARN)


func _draw_lap(pos: Vector2) -> void:
	if drive == null:
		return
	var r := Rect2(pos, Vector2(340, 74))
	draw_rect(r, PANEL)
	_text(pos + Vector2(16, 42), _lap_text(drive.lap_time) if drive.lap_time >= 0.0 else "--:--.---", 32, TEXT)
	_text(pos + Vector2(200, 28), "last " + _lap_text(drive.last_lap), 15, DIM)
	_text(pos + Vector2(200, 52), "best " + _lap_text(drive.best_lap), 15, GOOD if drive.best_lap > 0.0 else DIM)
	if car.wheels.any(func(w): return w.grounded and w.surface < 0.8):
		_text(pos + Vector2(16, 66), "OFF TRACK", 13, WARN)
	elif drive.best_lap > 0.0:
		var refs := drive.race.tune.reference_laps if drive.race != null and drive.race.tune != null else PackedFloat32Array()
		var lvl := AiSkill.suggest(drive.best_lap, refs)
		_text(pos + Vector2(16, 66), "Your pace ≈ AI level %.2f (%s) · L to race" % [lvl, AiSkill.level_name(roundf(lvl))], 13, ACCENT)


func _draw_race(race: RaceDirector) -> void:
	var me := race.player
	var total := race.competitors.size()
	var top := Rect2(Vector2(size.x * 0.5 - 230, 20), Vector2(460, 84))
	draw_rect(top, PANEL)
	if me != null:
		_text(top.position + Vector2(18, 56), "P%d" % me.position, 46, TEXT)
		_text(top.position + Vector2(18 + 26 * str(me.position).length() + 34, 56), "/ %d" % total, 22, DIM)
		var lap := clampi(me.crossings, 1, race.laps)
		_text(top.position + Vector2(170, 34), "LAP %d / %d" % [lap, race.laps] if not me.finished else "FINISHED", 20, ACCENT if not me.finished else GOOD)
		var current := race.race_clock - me.lap_start if me.lap_start >= 0.0 and not me.finished else -1.0
		_text(top.position + Vector2(170, 64), _lap_text(current), 22, TEXT)
		_text(top.position + Vector2(318, 34), "last " + _lap_text(me.last_lap), 14, DIM)
		_text(top.position + Vector2(318, 56), "best " + _lap_text(me.best_lap), 14, GOOD if me.best_lap > 0.0 else DIM)
	_text(top.position + Vector2(318, 76), "AI %s" % AiSkill.level_name(race.level), 14, WARN)
	_draw_tower(race, Vector2(24, 24))
	if race.state == RaceDirector.State.COUNTDOWN or (race.state == RaceDirector.State.RACING and race.race_clock < 1.2):
		_draw_lights(race)
	if me != null and me.finished:
		_draw_results(race)


func _draw_tower(race: RaceDirector, pos: Vector2) -> void:
	var order := race.standings()
	var row_h := 30.0
	var r := Rect2(pos, Vector2(250, 16 + row_h * order.size()))
	draw_rect(r, PANEL)
	var leader: Competitor = order[0] if order.size() > 0 else null
	for i in order.size():
		var c: Competitor = order[i]
		var y := pos.y + 8 + row_h * i
		if c.is_player:
			draw_rect(Rect2(Vector2(pos.x, y), Vector2(r.size.x, row_h)), Color(1, 1, 1, 0.12))
		_text(Vector2(pos.x + 12, y + 21), "%d" % c.position, 16, TEXT)
		draw_rect(Rect2(Vector2(pos.x + 40, y + 7), Vector2(6, 16)), c.color)
		_text(Vector2(pos.x + 54, y + 21), c.name, 16, TEXT if not c.is_player else ACCENT)
		var gap := ""
		if i == 0:
			gap = "Leader" if not c.finished else _lap_text(c.finish_time)
		elif c.finished and leader != null and leader.finished:
			gap = "+%.1f" % (c.finish_time - leader.finish_time)
		else:
			var ahead: Competitor = order[i - 1]
			var laps_down := int(floorf((leader.progress - c.progress) / race.line.length)) if leader != null else 0
			gap = "+%d lap" % laps_down if laps_down >= 1 else "+%.1f" % race.gap_seconds(ahead, c)
		_text(Vector2(pos.x + 160, y + 21), gap, 15, DIM)


func _draw_lights(race: RaceDirector) -> void:
	var center := Vector2(size.x * 0.5, size.y * 0.3)
	var r := Rect2(center - Vector2(150, 45), Vector2(300, 90))
	draw_rect(r, PANEL)
	for i in 3:
		var p := center + Vector2((i - 1) * 90, 0)
		var on := race.lights > i and race.state == RaceDirector.State.COUNTDOWN
		var go := race.state == RaceDirector.State.RACING
		var col := GOOD if go else (BAD if on else Color(0.2, 0.2, 0.22))
		draw_circle(p, 30.0, col)
	if race.state == RaceDirector.State.RACING:
		_text_c(center + Vector2(0, 90), "GO", 48, GOOD)


func _draw_results(race: RaceDirector) -> void:
	var order := race.standings()
	var r := Rect2(Vector2(size.x * 0.5 - 260, size.y * 0.22), Vector2(520, 90 + 34 * order.size()))
	draw_rect(r, Color(0.03, 0.04, 0.06, 0.88))
	_text(r.position + Vector2(24, 44), "Results  ·  AI %s" % AiSkill.level_name(race.level), 26, TEXT)
	for i in order.size():
		var c: Competitor = order[i]
		var y := r.position.y + 84 + 34 * i
		var col := ACCENT if c.is_player else TEXT
		_text(Vector2(r.position.x + 24, y), "%d" % c.position, 20, col)
		draw_rect(Rect2(Vector2(r.position.x + 60, y - 16), Vector2(6, 18)), c.color)
		_text(Vector2(r.position.x + 76, y), c.name, 20, col)
		_text(Vector2(r.position.x + 230, y), _lap_text(c.finish_time) if c.finished else "running", 18, col if c.finished else DIM)
		_text(Vector2(r.position.x + 380, y), "best " + _lap_text(c.best_lap), 16, DIM)
	_text(r.position + Vector2(24, r.size.y - 16), "L race again  ·  Esc free drive", 15, DIM)


static func _lap_text(seconds: float) -> String:
	if seconds < 0.0:
		return "--:--.---"
	return "%d:%06.3f" % [int(seconds) / 60, fmod(seconds, 60.0)]


func _draw_speedo(bottom_center: Vector2) -> void:
	var r := Rect2(bottom_center + Vector2(-190, -130), Vector2(380, 126))
	draw_rect(r, PANEL)
	var kmh := absf(car.speed) * 3.6
	_text_c(Vector2(bottom_center.x - 40, r.position.y + 70), "%d" % roundi(kmh), 60, TEXT)
	_text(Vector2(bottom_center.x + 30, r.position.y + 70), "km/h", 18, DIM)
	var gear_text := "R" if car.gear < 0 else str(car.gear)
	_text(Vector2(r.position.x + 20, r.position.y + 70), gear_text, 44, ACCENT)
	var bar := Rect2(r.position + Vector2(20, 88), Vector2(r.size.x - 40, 12))
	draw_rect(bar, Color(1, 1, 1, 0.08))
	var t := car.tuning
	var frac := clampf(car.engine_rpm / t.redline_rpm, 0.0, 1.0)
	var rpm_color := BAD if car.limiter else (WARN if car.engine_rpm > t.shift_up_rpm * 0.92 else GOOD)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), rpm_color)
	_text(Vector2(r.position.x + 20, r.end.y - 8), "%d rpm" % roundi(car.engine_rpm), 13, DIM)
	var flags := []
	if car.tc_active:
		flags.append("TC")
	if car.abs_active:
		flags.append("ABS")
	if car.shifting > 0.0:
		flags.append("SHIFT")
	_text(Vector2(r.end.x - 150, r.end.y - 8), "  ".join(flags), 13, WARN)


func _draw_inputs(pos: Vector2) -> void:
	var r := Rect2(pos, Vector2(250, 150))
	draw_rect(r, PANEL)
	_text(pos + Vector2(14, 22), "Input: %s" % input_source, 14, DIM)
	var steer_bar := Rect2(pos + Vector2(14, 34), Vector2(222, 14))
	draw_rect(steer_bar, Color(1, 1, 1, 0.08))
	var mid := steer_bar.position.x + steer_bar.size.x * 0.5
	var w := steer_bar.size.x * 0.5 * steer_input
	draw_rect(Rect2(Vector2(minf(mid, mid + w), steer_bar.position.y), Vector2(absf(w), steer_bar.size.y)), ACCENT)
	draw_line(Vector2(mid, steer_bar.position.y - 3), Vector2(mid, steer_bar.end.y + 3), TEXT, 1)
	_text(pos + Vector2(14, 66), "Wheel angle %+.1f°   slip %+.1f°" % [rad_to_deg(car.steer_angle), rad_to_deg(car.body_slip)], 13, DIM)
	_vbar(Rect2(pos + Vector2(14, 76), Vector2(222, 26)), car.input_throttle, GOOD, "THR")
	_vbar(Rect2(pos + Vector2(14, 110), Vector2(222, 26)), car.input_brake, BAD, "BRK")


func _vbar(r: Rect2, value: float, color: Color, label: String) -> void:
	draw_rect(r, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(r.position, Vector2(r.size.x * value, r.size.y)), color)
	_text(r.position + Vector2(6, 18), label, 13, TEXT)


func _draw_link(pos: Vector2) -> void:
	var r := Rect2(pos, Vector2(276, 96))
	draw_rect(r, PANEL)
	if receiver.connected:
		_text(pos + Vector2(14, 24), "Phone connected", 15, GOOD)
		_text(pos + Vector2(14, 46), receiver.peer_address, 13, DIM)
		_text(pos + Vector2(14, 68), "lost %d · ignored %d · age %.1f ms" % [receiver.lost, receiver.ignored, receiver.last_packet_age_usec / 1000.0], 13, DIM)
	else:
		_text(pos + Vector2(14, 24), "No phone", 15, WARN)
		_text(pos + Vector2(14, 46), "Scan the QR code to pair", 13, DIM)
	_text(pos + Vector2(14, 88), "%d fps · physics %d Hz" % [Engine.get_frames_per_second(), Engine.physics_ticks_per_second], 13, DIM)


func _draw_wheels(pos: Vector2) -> void:
	for i in 4:
		var w: Car.Wheel = car.wheels[i]
		var col := i % 2
		var row := i / 2
		var r := Rect2(pos + Vector2(col * 186, row * 126), Vector2(178, 118))
		draw_rect(r, PANEL)
		var usage := w.grip_usage
		var usage_color := GOOD if usage < 0.85 else (WARN if usage < 1.25 else BAD)
		draw_rect(Rect2(r.position, Vector2(6, r.size.y)), usage_color if w.grounded else Color(0.4, 0.4, 0.45))
		var t := car.tuning
		_text(r.position + Vector2(16, 20), WHEEL_NAMES[i], 15, TEXT)
		_text(r.position + Vector2(56, 20), "%.2f kN" % (w.load / 1000.0), 14, TEXT)
		_text(r.position + Vector2(16, 42), "slip ratio %+.3f" % w.slip_ratio, 13, DIM)
		_text(r.position + Vector2(16, 60), "slip angle %+.1f°" % rad_to_deg(w.slip_angle), 13, DIM)
		_text(r.position + Vector2(16, 78), "grip used %d%%" % roundi(minf(usage, 9.99) * 100.0), 13, usage_color)
		var comp := Rect2(r.position + Vector2(16, 90), Vector2(146, 8))
		draw_rect(comp, Color(1, 1, 1, 0.08))
		draw_rect(Rect2(comp.position, Vector2(comp.size.x * clampf(w.compression / t.max_compression, 0.0, 1.0), comp.size.y)), ACCENT)
		_text(r.position + Vector2(16, 112), "%d rad/s" % roundi(w.spin), 12, DIM)


func _text(pos: Vector2, s: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _text_c(pos: Vector2, s: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos - Vector2(80, 0), s, HORIZONTAL_ALIGNMENT_CENTER, 160, font_size, color)
