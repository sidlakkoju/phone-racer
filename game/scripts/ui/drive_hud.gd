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
const TRACE_BIN := 5.0

var car: Car
var receiver: PhoneReceiver
var camera: ChaseCamera
var drive: DriveScene
var input_source := ""
var steer_input := 0.0
var show_details := true
var minimap_overview := false
var minimap_zoom := 1.1
var watched: Competitor

var _font: Font
var _ai_bottom := 0.0
var _trace := PackedFloat32Array()
var _best_trace := PackedFloat32Array()
var _trace_of: Competitor
var _trace_laps := -1
var _widths := {}


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	_track_hot_lap()
	queue_redraw()


func view_car() -> Car:
	return watched.car if watched != null and is_instance_valid(watched.car) else car


func _draw() -> void:
	if car == null:
		return
	_draw_speedo(Vector2(size.x * 0.5, size.y - 40))
	if watched != null:
		_draw_watch(watched, Vector2(24, size.y - 268))
	else:
		_draw_inputs(Vector2(24, size.y - 190))
	var link_pos := Vector2(size.x - 300, size.y - 120)
	_draw_link(link_pos)
	var tuning_open := drive != null and drive.tuning_panel != null and drive.tuning_panel.visible
	_ai_bottom = 0.0
	if drive != null and drive.ai_tuner != null:
		var ai_text := drive.ai_tuner.status_text()
		if ai_text != "":
			var max_w := 470.0
			if tuning_open:
				max_w = minf(max_w, 2.0 * (size.x * 0.5 - TuningPanel.WIDTH - 36.0))
			var w := clampf(_width(ai_text, 15) + 40.0, minf(420.0, max_w), max_w)
			var lines := _wrap(ai_text, 15, w - 32.0)
			var r := Rect2(Vector2(size.x * 0.5 - w * 0.5, 150), Vector2(w, 34 + 19 * (lines.size() - 1)))
			draw_rect(r, PANEL)
			if drive.ai_tuner.running():
				draw_rect(Rect2(r.position + Vector2(0, r.size.y - 4), Vector2(w * drive.ai_tuner.progress(), 4)), ACCENT)
			for i in lines.size():
				_text_c(Vector2(size.x * 0.5, r.position.y + 23 + 19 * i), lines[i], 15, TEXT)
			_ai_bottom = r.end.y
	var racing := drive != null and drive.race != null and drive.race.in_race()
	if racing and drive.race.hot_lap:
		_draw_hot_lap(drive.race)
	elif racing:
		_draw_race(drive.race)
	else:
		if show_details:
			_draw_wheels(Vector2(24, 24))
		if drive != null and drive.solo_hot_lap:
			_draw_solo_lap(drive)
		elif drive != null and drive.in_playground():
			_draw_top_speed(Vector2(size.x * 0.5 - 170, 20))
		else:
			_draw_lap(Vector2(size.x * 0.5 - 170, 20))
	if drive != null and drive.in_playground():
		pass
	elif not tuning_open and minimap_overview:
		_draw_minimap(Rect2(Vector2(size.x - 24 - 340, size.y - 120 - 14 - 250), Vector2(340, 250)))
	elif not tuning_open:
		_draw_minimap(Rect2(Vector2(size.x - 24 - 290, size.y - 120 - 14 - 290), Vector2(290, 290)))
	var race_keys := "Esc end race · L restart race · H AI hot lap" if racing else "Esc pause menu · L race · H AI hot lap"
	if racing and drive.race.hot_lap:
		race_keys = "Esc end hot lap · H next level · L race"
	var hint := "R reset · T track · %s · P pause · hold Backspace rewind · V racing line · O planner · [ ] watch car · \\ own car · C camera (%s) · B rear view · hold Q look back · drag look around · wheel zoom · X reset view · M map · Tab tuning · F1 details · WASD/arrows drive" % [race_keys, camera.mode_name() if camera else ChaseCamera.MODES[0]]
	var hint_w := link_pos.x - 16.0 - 24.0
	_text(Vector2(24, size.y - 14), hint, _fit_size(hint, 14, hint_w, 11), DIM, hint_w)
	if drive != null and drive.time != null:
		_draw_time(drive.time)


func _draw_time(time: TimeControl) -> void:
	if not time.paused:
		return
	var cx := size.x * 0.5
	var max_w := size.x - 48.0
	if time.rewinding or time.frozen:
		var title := "◀◀  REWIND" if time.rewinding else "REWOUND"
		var detail := "−%.1f s · %.1f s more available" % [time.rewind_offset(), time.history_seconds()]
		var resume := "Press throttle to resume · P resume · hold Backspace to rewind further" if time.frozen else ""
		var w := clampf(maxf(_width(detail, 15), _width(resume, 16)) + 48.0, 460.0, max_w)
		var r := Rect2(Vector2(cx - w * 0.5, maxf(size.y * 0.18, _ai_bottom + 16.0)), Vector2(w, 128 if time.frozen else 96))
		draw_rect(r, PANEL)
		_text_c(Vector2(cx, r.position.y + 34), title, 26, WARN if time.rewinding else TEXT, w - 40.0)
		_text_c(Vector2(cx, r.position.y + 58), detail, 15, DIM, w - 40.0)
		var bar := Rect2(r.position + Vector2(20, 70), Vector2(r.size.x - 40, 8))
		draw_rect(bar, Color(1, 1, 1, 0.1))
		var total := maxf(time.history_seconds() + time.rewind_offset(), 0.01)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * time.history_seconds() / total, bar.size.y)), WARN)
		if time.frozen:
			_text_c(Vector2(cx, r.position.y + 108), resume, 16, TEXT, w - 40.0)
		return
	var right := size.x - 24.0
	var top := 24.0
	if drive.tuning_panel.visible:
		right = minf(right, drive.tuning_panel.position.x - 16.0)
	if drive.pairing.visible:
		top = drive.pairing.position.y + drive.pairing.size.y + 12.0
	var box := Rect2(Vector2(right - 48.0, top), Vector2(48.0, 48.0))
	draw_rect(box, PANEL)
	for k in 2:
		draw_rect(Rect2(box.position + Vector2(15.0 + 11.0 * k, 13.0), Vector2(7.0, 22.0)), TEXT)


func _draw_minimap(r: Rect2) -> void:
	if drive == null or drive.track == null or drive.track.points.is_empty():
		return
	var track := drive.track
	var me := view_car()
	var car_xf := me.get_global_transform_interpolated()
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
			if c.car == me or not is_instance_valid(c.car) or not c.car.visible:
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
			_text_c(center + Vector2(0, radius - 18), "to track", 13, WARN)


func _draw_lap(pos: Vector2) -> void:
	if drive == null:
		return
	var r := Rect2(pos, Vector2(340, 74))
	draw_rect(r, PANEL)
	_text(pos + Vector2(16, 42), _lap_text(drive.lap_time) if drive.lap_time >= 0.0 else "--:--.---", 32, TEXT, 176.0)
	_text(pos + Vector2(200, 28), "last " + _lap_text(drive.last_lap), 15, DIM, r.size.x - 214.0)
	_text(pos + Vector2(200, 52), "best " + _lap_text(drive.best_lap), 15, GOOD if drive.best_lap > 0.0 else DIM, r.size.x - 214.0)
	if car.wheels.any(func(w): return w.grounded and w.surface < 0.8):
		_text(pos + Vector2(16, 66), "OFF TRACK", 13, WARN)
	elif drive.best_lap > 0.0:
		var refs := drive.race.tune.reference_laps if drive.race != null and drive.race.tune != null else PackedFloat32Array()
		var lvl := AiSkill.suggest(drive.best_lap, refs)
		_text(pos + Vector2(16, 66), "Your pace ≈ AI level %.2f (%s) · L to race" % [lvl, AiSkill.level_name(roundf(lvl))], 13, ACCENT, r.size.x - 32.0)


# On the playground: the fastest speed of this run (since the start or the last
# reset) and of the session, in km/h and mph.
func _draw_top_speed(pos: Vector2) -> void:
	var r := Rect2(pos, Vector2(340, 74))
	draw_rect(r, PANEL)
	_text(pos + Vector2(16, 24), "TOP SPEED", 13, DIM)
	_text(pos + Vector2(16, 60), "%d km/h" % roundi(drive.run_top * 3.6), 30, TEXT, 176.0)
	_text(pos + Vector2(200, 28), "%d mph" % roundi(drive.run_top * 2.23694), 15, DIM, r.size.x - 214.0)
	_text(pos + Vector2(200, 52), "best %d km/h" % roundi(drive.best_top * 3.6), 15, GOOD if drive.best_top > 0.0 else DIM, r.size.x - 214.0)


func _draw_race(race: RaceDirector) -> void:
	var me := race.player
	var total := race.competitors.size()
	var top := Rect2(Vector2(size.x * 0.5 - 230, 20), Vector2(460, 84))
	draw_rect(top, PANEL)
	if me != null:
		var place := "P%d" % me.position
		_text(top.position + Vector2(18, 56), place, 46, TEXT)
		_text(top.position + Vector2(18 + _width(place, 46) + 8, 56), "/ %d" % total, 22, DIM, 144.0 - _width(place, 46))
		var lap := clampi(me.crossings, 1, race.laps)
		_text(top.position + Vector2(170, 34), "LAP %d / %d" % [lap, race.laps] if not me.finished else "FINISHED", 20, ACCENT if not me.finished else GOOD, 138.0)
		var current := race.race_clock - me.lap_start if me.lap_start >= 0.0 and not me.finished else -1.0
		_text(top.position + Vector2(170, 64), _lap_text(current), 22, TEXT, 138.0)
		_text(top.position + Vector2(318, 34), "last " + _lap_text(me.last_lap), 14, DIM, top.size.x - 332.0)
		_text(top.position + Vector2(318, 56), "best " + _lap_text(me.best_lap), 14, GOOD if me.best_lap > 0.0 else DIM, top.size.x - 332.0)
	_text(top.position + Vector2(318, 76), "AI %s" % AiSkill.level_name(race.level), 14, WARN, top.size.x - 332.0)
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
		if c == watched:
			draw_rect(Rect2(Vector2(pos.x + 1, y + 1), Vector2(r.size.x - 2, row_h - 2)), ACCENT, false, 2.0)
		_text(Vector2(pos.x + 12, y + 21), "%d" % c.position, 16, TEXT)
		draw_rect(Rect2(Vector2(pos.x + 40, y + 7), Vector2(6, 16)), c.color)
		_text(Vector2(pos.x + 54, y + 21), c.name, 16, TEXT if not c.is_player else ACCENT, 98.0)
		var gap := ""
		if i == 0:
			gap = "Leader" if not c.finished else _lap_text(c.finish_time)
		elif c.finished and leader != null and leader.finished:
			gap = "+%.1f" % (c.finish_time - leader.finish_time)
		else:
			var ahead: Competitor = order[i - 1]
			var laps_down := int(floorf((leader.progress - c.progress) / race.line.length)) if leader != null else 0
			gap = "+%d lap" % laps_down if laps_down >= 1 else "+%.1f" % race.gap_seconds(ahead, c)
		_text(Vector2(pos.x + 160, y + 21), gap, 15, DIM, r.size.x - 170.0)


func _draw_watch(c: Competitor, pos: Vector2) -> void:
	var race := drive.race
	var vc := view_car()
	var dr := c.driver
	var r := Rect2(pos, Vector2(370, 228))
	var w := r.size.x - 32.0
	draw_rect(r, PANEL)
	draw_rect(Rect2(pos, Vector2(6, r.size.y)), c.color)
	_text(pos + Vector2(18, 20), "WATCHING", 12, DIM)
	var place := "P%d / %d" % [c.position, race.competitors.size()] if not race.hot_lap else "hot lap"
	_text_r(pos + Vector2(r.size.x - 14, 20), place, 15, TEXT, 120.0)
	var level := ""
	if dr != null and dr.skill != null:
		level = AiSkill.level_name(dr.skill.level_value)
	var who := c.name + ("  ·  " + level if level != "" else "") + ("  ·  you" if c.is_player else "")
	_text(pos + Vector2(18, 44), who, 19, TEXT, w)
	var kmh := absf(vc.speed) * 3.6
	_text(pos + Vector2(18, 74), "%d km/h" % roundi(kmh), 22, TEXT, 130.0)
	if dr != null:
		var plan := dr.target_speed * 3.6
		var gap := plan - kmh
		var col := GOOD if gap > 3.0 else (BAD if gap < -3.0 else WARN)
		_text(pos + Vector2(150, 74), "plan %d  (%+d)" % [roundi(plan), roundi(gap)], 15, col, w - 132.0)
	var bar := Rect2(pos + Vector2(18, 86), Vector2(r.size.x - 36, 12))
	draw_rect(bar, Color(1, 1, 1, 0.08))
	var mid := bar.position.x + bar.size.x * 0.5
	var sw := bar.size.x * 0.5 * clampf(vc.input_steer, -1.0, 1.0)
	draw_rect(Rect2(Vector2(minf(mid, mid + sw), bar.position.y), Vector2(absf(sw), bar.size.y)), ACCENT)
	draw_line(Vector2(mid, bar.position.y - 3), Vector2(mid, bar.end.y + 3), TEXT, 1)
	_vbar(Rect2(pos + Vector2(18, 104), Vector2((r.size.x - 44) * 0.5, 22)), vc.input_throttle, GOOD, "THR")
	_vbar(Rect2(pos + Vector2(26 + (r.size.x - 44) * 0.5, 104), Vector2((r.size.x - 44) * 0.5, 22)), vc.input_brake, BAD, "BRK")
	var lines := _intent(c)
	for i in mini(lines.size(), 3):
		_text(pos + Vector2(18, 150 + 21 * i), lines[i], 15, ACCENT if i == 0 else TEXT, w)
	var foot := ""
	if dr != null and dr.skill != null:
		var pv := drive.planner_view
		foot = "planner %.0f Hz" % (1.0 / maxf(dr.skill.replan, 0.01))
		if pv != null and pv.visible and pv.builds > 0:
			foot += " · overlay %.2f ms" % (pv.build_usec / 1000.0)
		elif pv != null and not pv.visible:
			foot += " · O shows the plan"
	_text(pos + Vector2(18, r.size.y - 10), foot + ("  ·  [ ] next car · \\ own car" if not race.hot_lap else ""), 12, DIM, w)


func _intent(c: Competitor) -> PackedStringArray:
	var out: PackedStringArray = []
	var dr := c.driver
	if dr == null:
		out.append("Driven by you" if c.is_player else "No AI driver")
		return out
	if dr.mode == "cooldown":
		out.append("Cool-down lap")
	if dr.evading != 0.0:
		out.append("Evading to the %s" % _side(dr.evading))
	if dr.attack_target != null:
		var how := "passing on the %s" % _side(dr.pass_side) if dr.pass_side != 0 else "waiting for a run"
		out.append("Attacking %s · %s" % [dr.attack_target.name, how])
	if dr.defend_side != 0:
		out.append("Defending the %s" % _side(dr.defend_side))
	if dr.following != null:
		out.append("Following %s" % dr.following.name)
	var lane := (dr.plan_lane - 5) * 2
	out.append("Aiming for the racing line" if lane == 0 else "Aiming %d m %s of the racing line" % [absi(lane), _side(lane)])
	if dr.mistake_zone >= 0:
		out.append("Mistake rolled for corner %d" % (dr.mistake_zone + 1))
	return out


static func _side(v: float) -> String:
	return "right" if v > 0.0 else "left"


func _track_hot_lap() -> void:
	if drive == null or drive.race == null or not drive.race.hot_lap or drive.race.competitors.is_empty():
		_trace_of = null
		return
	var race := drive.race
	var c: Competitor = race.competitors[0]
	var bins := int(ceil(race.line.length / TRACE_BIN)) + 1
	if c != _trace_of:
		_trace_of = c
		_trace.resize(bins)
		_trace.fill(-1.0)
		_best_trace = PackedFloat32Array()
		_trace_laps = c.lap_times.size()
	if c.lap_times.size() != _trace_laps:
		var filled := 0
		for v in _trace:
			if v >= 0.0:
				filled += 1
		var last: float = c.lap_times[c.lap_times.size() - 1] if c.lap_times.size() > 0 else -1.0
		if filled > bins * 0.9 and last > 0.0 and absf(last - c.best_lap) < 0.0005:
			_best_trace = _trace.duplicate()
		_trace.fill(-1.0)
		_trace_laps = c.lap_times.size()
	if c.lap_start >= 0.0:
		var b := clampi(int(c.s / TRACE_BIN), 0, bins - 1)
		if _trace[b] < 0.0:
			_trace[b] = race.race_clock - c.lap_start


func _hot_lap_delta(c: Competitor, race: RaceDirector) -> float:
	if _best_trace.is_empty() or c.lap_start < 0.0:
		return NAN
	var x := c.s / TRACE_BIN
	var b := clampi(int(x), 0, _best_trace.size() - 2)
	var t0 := _best_trace[b]
	var t1 := _best_trace[b + 1]
	if t0 < 0.0 or t1 < 0.0:
		return NAN
	return (race.race_clock - c.lap_start) - lerpf(t0, t1, clampf(x - b, 0.0, 1.0))


func _draw_hot_lap(race: RaceDirector) -> void:
	var c: Competitor = race.competitors[0]
	var top := Rect2(Vector2(size.x * 0.5 - 250, 20), Vector2(500, 96))
	draw_rect(top, PANEL)
	_text(top.position + Vector2(18, 26), "AI HOT LAP  ·  %s" % AiSkill.level_name(race.level), 15, WARN, 300.0)
	var current := race.race_clock - c.lap_start if c.lap_start >= 0.0 else -1.0
	_text(top.position + Vector2(18, 72), _lap_text(current), 38, TEXT, 220.0)
	var delta := _hot_lap_delta(c, race)
	if not is_nan(delta):
		_text(top.position + Vector2(18, 90), "%+.2f s to best" % delta, 14, GOOD if delta <= 0.0 else BAD, 220.0)
	else:
		_text(top.position + Vector2(18, 90), "lap %d" % maxi(c.lap_times.size() + 1, 1), 14, DIM, 220.0)
	var col := Vector2(top.position.x + 260, top.position.y)
	_text(col + Vector2(0, 30), "last " + _lap_text(c.last_lap), 15, DIM, top.size.x - 274.0)
	_text(col + Vector2(0, 54), "best " + _lap_text(c.best_lap), 15, GOOD if c.best_lap > 0.0 else DIM, top.size.x - 274.0)
	var ref := race.tune.reference_lap(race.level) if race.tune != null else -1.0
	_text(col + Vector2(0, 78), "level ref " + _lap_text(ref), 14, DIM, top.size.x - 274.0)


func _draw_solo_lap(d: DriveScene) -> void:
	var top := Rect2(Vector2(size.x * 0.5 - 250, 20), Vector2(500, 96))
	draw_rect(top, PANEL)
	_text(top.position + Vector2(18, 26), "HOT LAP", 15, WARN, 300.0)
	_text(top.position + Vector2(18, 72), _lap_text(d.lap_time), 38, TEXT, 220.0)
	var delta := d.hot_lap_delta()
	if not is_nan(delta):
		_text(top.position + Vector2(18, 90), "%+.2f s to best" % delta, 14, GOOD if delta <= 0.0 else BAD, 220.0)
	elif d.lap_time < 0.0:
		_text(top.position + Vector2(18, 90), "cross the line to start the clock", 14, DIM, 240.0)
	var col := Vector2(top.position.x + 260, top.position.y)
	_text(col + Vector2(0, 30), "last " + _lap_text(d.last_lap), 15, DIM, top.size.x - 274.0)
	_text(col + Vector2(0, 54), "best " + _lap_text(d.best_lap), 15, GOOD if d.best_lap > 0.0 else DIM, top.size.x - 274.0)
	if car.wheels.any(func(w): return w.grounded and w.surface < 0.8):
		_text(col + Vector2(0, 78), "OFF TRACK", 14, WARN, top.size.x - 274.0)


func _draw_lights(race: RaceDirector) -> void:
	var center := Vector2(size.x * 0.5, size.y * 0.3)
	var r := Rect2(center - Vector2(190, 40), Vector2(380, 80))
	draw_rect(r, PANEL)
	var lit := race.start_lights()
	var go := race.state == RaceDirector.State.RACING
	for i in 5:
		var p := center + Vector2((i - 2) * 72, 0)
		var col := GOOD if go else (BAD if i < lit else Color(0.2, 0.2, 0.22))
		draw_circle(p, 26.0, col)
	if go:
		_text_c(center + Vector2(0, 90), "GO", 48, GOOD)


func _draw_results(race: RaceDirector) -> void:
	var order := race.standings()
	var r := Rect2(Vector2(size.x * 0.5 - 260, maxf(size.y * 0.22, _ai_bottom + 16.0)), Vector2(520, 104 + 34 * order.size()))
	draw_rect(r, Color(0.03, 0.04, 0.06, 0.88))
	_text(r.position + Vector2(24, 44), "Results  ·  AI %s" % AiSkill.level_name(race.level), 26, TEXT, r.size.x - 48.0)
	for i in order.size():
		var c: Competitor = order[i]
		var y := r.position.y + 84 + 34 * i
		var col := ACCENT if c.is_player else TEXT
		_text(Vector2(r.position.x + 24, y), "%d" % c.position, 20, col)
		draw_rect(Rect2(Vector2(r.position.x + 60, y - 16), Vector2(6, 18)), c.color)
		_text(Vector2(r.position.x + 76, y), c.name, 20, col, 144.0)
		_text(Vector2(r.position.x + 230, y), _lap_text(c.finish_time) if c.finished else "running", 18, col if c.finished else DIM, 140.0)
		_text(Vector2(r.position.x + 380, y), "best " + _lap_text(c.best_lap), 16, DIM, r.size.x - 400.0)
	_text(r.position + Vector2(24, r.size.y - 18), "L race again  ·  Esc free drive", 15, DIM, r.size.x - 48.0)


static func _lap_text(seconds: float) -> String:
	if seconds < 0.0:
		return "--:--.---"
	return "%d:%06.3f" % [int(seconds) / 60, fmod(seconds, 60.0)]


func _draw_speedo(bottom_center: Vector2) -> void:
	var car := view_car()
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
	_text_r(Vector2(r.end.x - 20, r.end.y - 8), "  ".join(flags), 13, WARN, r.size.x - 120.0)
	var df := car.downforce_kg()
	var total := df.x + df.y
	var balance := "%d%% front" % roundi(100.0 * df.x / total) if total > 5.0 else ""
	var aero := "downforce %d kg" % roundi(total)
	var aero_w := r.end.x - 16.0 - (bottom_center.x + 30.0)
	if balance == "" or _width(aero + "  " + balance, 13) <= aero_w:
		_text_r(Vector2(r.end.x - 16, r.position.y + 24), aero + ("  " + balance if balance != "" else ""), 13, DIM, aero_w)
	else:
		_text_r(Vector2(r.end.x - 16, r.position.y + 22), aero, 13, DIM, aero_w)
		_text_r(Vector2(r.end.x - 16, r.position.y + 39), balance, 13, DIM, aero_w)


func _draw_inputs(pos: Vector2) -> void:
	var r := Rect2(pos, Vector2(250, 150))
	draw_rect(r, PANEL)
	_text(pos + Vector2(14, 22), "Input: %s" % input_source, 14, DIM, 222.0)
	var steer_bar := Rect2(pos + Vector2(14, 34), Vector2(222, 14))
	draw_rect(steer_bar, Color(1, 1, 1, 0.08))
	var mid := steer_bar.position.x + steer_bar.size.x * 0.5
	var w := steer_bar.size.x * 0.5 * steer_input
	draw_rect(Rect2(Vector2(minf(mid, mid + w), steer_bar.position.y), Vector2(absf(w), steer_bar.size.y)), ACCENT)
	draw_line(Vector2(mid, steer_bar.position.y - 3), Vector2(mid, steer_bar.end.y + 3), TEXT, 1)
	_text(pos + Vector2(14, 66), "Wheel angle %+.1f°   slip %+.1f°" % [rad_to_deg(car.steer_angle), rad_to_deg(car.body_slip)], 13, DIM, 222.0)
	_vbar(Rect2(pos + Vector2(14, 76), Vector2(222, 26)), car.input_throttle, GOOD, "THR")
	_vbar(Rect2(pos + Vector2(14, 110), Vector2(222, 26)), car.input_brake, BAD, "BRK")


func _vbar(r: Rect2, value: float, color: Color, label: String) -> void:
	draw_rect(r, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(r.position, Vector2(r.size.x * value, r.size.y)), color)
	_text(r.position + Vector2(6, 18), label, 13, TEXT)


func _draw_link(pos: Vector2) -> void:
	var r := Rect2(pos, Vector2(276, 96))
	draw_rect(r, PANEL)
	var w := r.size.x - 28.0
	if receiver.connected:
		_text(pos + Vector2(14, 24), "Phone connected", 15, GOOD, w)
		_text(pos + Vector2(14, 46), receiver.peer_address, _fit_size(receiver.peer_address, 13, w, 11), DIM, w)
		var stats := "lost %d · ignored %d · age %.1f ms" % [receiver.lost, receiver.ignored, receiver.last_packet_age_usec / 1000.0]
		_text(pos + Vector2(14, 68), stats, _fit_size(stats, 13, w, 11), DIM, w)
	else:
		_text(pos + Vector2(14, 24), "No phone", 15, WARN, w)
		_text(pos + Vector2(14, 46), "Scan the QR code to pair", 13, DIM, w)
	_text(pos + Vector2(14, 88), "%d fps · physics %d Hz" % [Engine.get_frames_per_second(), Engine.physics_ticks_per_second], 13, DIM, w)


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
		var tw := r.size.x - 26.0
		_text(r.position + Vector2(16, 20), WHEEL_NAMES[i], 15, TEXT)
		_text(r.position + Vector2(56, 20), "%.2f kN" % (w.load / 1000.0), 14, TEXT, r.size.x - 66.0)
		_text(r.position + Vector2(16, 42), "slip ratio %+.3f" % w.slip_ratio, 13, DIM, tw)
		_text(r.position + Vector2(16, 60), "slip angle %+.1f°" % rad_to_deg(w.slip_angle), 13, DIM, tw)
		_text(r.position + Vector2(16, 78), "grip used %d%%" % roundi(minf(usage, 9.99) * 100.0), 13, usage_color, tw)
		var comp := Rect2(r.position + Vector2(16, 90), Vector2(146, 8))
		draw_rect(comp, Color(1, 1, 1, 0.08))
		draw_rect(Rect2(comp.position, Vector2(comp.size.x * clampf(w.compression / t.max_compression, 0.0, 1.0), comp.size.y)), ACCENT)
		_text(r.position + Vector2(16, 112), "%d rad/s" % roundi(w.spin), 12, DIM, tw)


func _width(s: String, font_size: int) -> float:
	if s == "":
		return 0.0
	var by_size: Dictionary = _widths.get(font_size, {})
	if by_size.is_empty():
		_widths[font_size] = by_size
	var w: Variant = by_size.get(s)
	if w != null:
		return w
	if by_size.size() > 4096:
		by_size.clear()
	var measured := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	by_size[s] = measured
	return measured


func _fit(s: String, font_size: int, max_w: float) -> String:
	if max_w <= 0.0 or _width(s, font_size) <= max_w:
		return s
	var cut := s
	while cut.length() > 1 and _width(cut + "…", font_size) > max_w:
		cut = cut.left(-1)
	return cut.strip_edges(false, true) + "…"


func _fit_size(s: String, font_size: int, max_w: float, min_size: int) -> int:
	var fs := font_size
	while fs > min_size and _width(s, fs) > max_w:
		fs -= 1
	return fs


func _wrap(s: String, font_size: int, max_w: float) -> PackedStringArray:
	var lines: PackedStringArray = []
	var line := ""
	for word: String in s.split(" ", false):
		var candidate := word if line == "" else line + " " + word
		if line != "" and _width(candidate, font_size) > max_w:
			lines.append(_fit(line, font_size, max_w))
			line = word
		else:
			line = candidate
	if line != "" or lines.is_empty():
		lines.append(_fit(line, font_size, max_w))
	return lines


func _text(pos: Vector2, s: String, font_size: int, color: Color, max_w := -1.0) -> void:
	draw_string(_font, pos, _fit(s, font_size, max_w), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _text_r(pos: Vector2, s: String, font_size: int, color: Color, max_w := -1.0) -> void:
	var t := _fit(s, font_size, max_w)
	draw_string(_font, pos - Vector2(_width(t, font_size), 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _text_c(pos: Vector2, s: String, font_size: int, color: Color, max_w := -1.0) -> void:
	var t := _fit(s, font_size, max_w)
	draw_string(_font, pos - Vector2(_width(t, font_size) * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
