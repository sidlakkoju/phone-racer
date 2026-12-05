class_name TimingBoard
extends Node3D

const SIZE := Vector2i(1024, 384)
const FACE_CENTRE := Vector3(-0.432, 8.345, 0.0)
const FACE_SIZE := Vector2(4.5, 1.69)
const HOUSING := AABB(Vector3(-0.42, 7.45, -2.3), Vector3(0.22, 1.79, 4.6))
const BEAM := AABB(Vector3(-0.5, 6.3, -8.7), Vector3(1.0, 1.0, 17.4))
const RATE := 5.0
const FAR := 700.0
const ENERGY := 3.0
const RECENT := 4
const SHADER := "res://scripts/race/timing_board.gdshader"

var furniture: TrackFurniture
var drive: DriveScene
var view: TimingBoardView
var screen: MeshInstance3D
var model := {}
var renders := 0

var _viewport: SubViewport
var _notifier: VisibleOnScreenNotifier3D
var _timer := 0.0
var _drawn := {}
var _laps := PackedFloat32Array()
var _seen_last := -1.0
var _seen_count := 0
var _trace := PackedFloat32Array()
var _best_trace := PackedFloat32Array()
var _hint := -1
var _samples := 0
var _session := ""


static func attach(f: TrackFurniture) -> TimingBoard:
	for it: Array in f.items:
		if it[0] == "start_gantry":
			var b := TimingBoard.new()
			b.name = "TimingBoard"
			b.furniture = f
			b.transform = it[2]
			f.add_child(b)
			return b
	return null


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "Screen"
	_viewport.size = SIZE
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	view = TimingBoardView.new()
	view.size = Vector2(SIZE)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(view)
	if DisplayServer.get_name() != "headless":
		_build_screen()
	_tick()


func _build_screen() -> void:
	var hd := furniture != null and furniture.hd
	var mesh: Mesh = null
	if hd:
		var a := FurnitureCatalog.asset("start_gantry")
		mesh = a.get("screen", a.get("start_gantry_screen"))
	screen = MeshInstance3D.new()
	screen.name = "Face"
	if mesh != null:
		screen.mesh = mesh
	else:
		var q := QuadMesh.new()
		q.size = FACE_SIZE
		screen.mesh = q
		screen.transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), FACE_CENTRE)
	if not hd:
		_stand_in()
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER)
	mat.set_shader_parameter("screen_tex", _viewport.get_texture())
	mat.set_shader_parameter("texels", Vector2(SIZE))
	mat.set_shader_parameter("energy", ENERGY)
	screen.material_override = mat
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.visibility_range_end = FAR
	add_child(screen)
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.aabb = HOUSING
	add_child(_notifier)


func _stand_in() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FurnitureCatalog.STAND_IN.get("start_gantry", Color(0.2, 0.22, 0.26))
	mat.roughness = 0.75
	var housing := AABB(Vector3(HOUSING.position.x, BEAM.end.y, HOUSING.position.z), Vector3(HOUSING.size.x, HOUSING.end.y - BEAM.end.y, HOUSING.size.z))
	for box: AABB in [housing, BEAM]:
		var bm := BoxMesh.new()
		bm.size = box.size
		bm.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.position = box.get_center()
		add_child(mi)


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 1.0 / RATE
	_tick()


func _tick() -> void:
	model = compose()
	if screen == null or not _wanted() or model == _drawn:
		return
	_drawn = model.duplicate(true)
	view.model = _drawn
	view.queue_redraw()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	renders += 1


func _wanted() -> bool:
	if _drawn.is_empty():
		return true
	if not is_visible_in_tree() or (_notifier != null and not _notifier.is_on_screen()):
		return false
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_to(global_transform * FACE_CENTRE) < FAR


func race() -> RaceDirector:
	if furniture != null and furniture.race != null:
		return furniture.race
	var d := _drive()
	return d.race if d != null else null


func _drive() -> DriveScene:
	if drive != null and is_instance_valid(drive):
		return drive
	var n := get_parent()
	while n != null:
		if n is DriveScene:
			drive = n
			return drive
		n = n.get_parent()
	return null


static func code(c: Competitor) -> String:
	var s := c.name.strip_edges().to_upper().replace(" ", "")
	return s.substr(0, 3) if s.length() >= 3 else s.rpad(3, " ")


static func lap_text(seconds: float, digits: int = 3) -> String:
	if seconds < 0.0:
		return "--:--." + "-".repeat(digits)
	var m := int(seconds) / 60
	var f := fmod(seconds, 60.0)
	if digits == 1:
		return "%d:%04.1f" % [m, floorf(f * 10.0) / 10.0]
	return "%d:%06.3f" % [m, f]


static func clock_text(seconds: float) -> String:
	var t := maxi(int(floorf(maxf(seconds, 0.0))), 0)
	if t >= 3600:
		return "%d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60]
	return "%d:%02d" % [t / 60, t % 60]


func compose() -> Dictionary:
	var r := race()
	if r != null and r.in_race() and not r.hot_lap and not r.competitors.is_empty():
		return _race_model(r)
	return _timing_model(r)


func _race_model(r: RaceDirector) -> Dictionary:
	_session = ""
	var order := r.standings()
	var leader: Competitor = order[0]
	var state := "race"
	if r.state == RaceDirector.State.COUNTDOWN:
		state = "grid"
	elif leader.finished:
		state = "finish"
	var rows: Array = []
	var behind := 0.0
	for i in order.size():
		var c: Competitor = order[i]
		if i > 0:
			behind += maxf(r.gap_seconds(order[i - 1], c), 0.0)
		rows.append([c.position, code(c), _gap(r, order, i, state, behind), c.is_player, c.color, c.finished])
	return {
		"kind": "race",
		"state": state,
		"lap": clampi(leader.crossings, 1, r.laps),
		"laps": r.laps,
		"clock": clock_text(r.race_clock),
		"rows": rows,
	}


func _gap(r: RaceDirector, order: Array[Competitor], i: int, state: String, behind: float) -> String:
	var c := order[i]
	var leader := order[0]
	if state == "grid":
		return ""
	if i == 0:
		return lap_text(c.finish_time) if c.finished else "LEADER"
	if c.finished and leader.finished:
		return "+%.3f" % (c.finish_time - leader.finish_time)
	if leader.finished:
		return "LAP %d" % clampi(c.crossings, 1, r.laps)
	var down := int(floorf((leader.progress - c.progress) / r.line.length)) if r.line != null else 0
	if down >= 1:
		return "+%d LAP%s" % [down, "S" if down > 1 else ""]
	return "+%.3f" % behind


func _timing_model(r: RaceDirector) -> Dictionary:
	var laps := PackedFloat32Array()
	var current := -1.0
	var car: Car = null
	var title := "PRACTICE"
	var exact := NAN
	if r != null and r.in_race() and r.hot_lap and not r.competitors.is_empty():
		var c: Competitor = r.competitors[0]
		laps = c.lap_times
		current = r.race_clock - c.lap_start if c.lap_start >= 0.0 else -1.0
		car = c.car
		title = "AI HOT LAP"
	else:
		var d := _drive()
		if d != null:
			_sync_laps(d)
			laps = _laps
			current = d.lap_time
			car = d.car
			if d.solo_hot_lap:
				title = "HOT LAP"
				exact = d.hot_lap_delta()
	if title != _session:
		_session = title
		_trace = PackedFloat32Array()
		_best_trace = PackedFloat32Array()
		_seen_count = laps.size()
	var delta := _delta(laps, current, car)
	if not is_nan(exact):
		delta = exact
	var best := -1.0
	for t in laps:
		if t > 0.0 and (best < 0.0 or t < best):
			best = t
	var recent: Array = []
	for k in mini(RECENT, laps.size()):
		var i := laps.size() - 1 - k
		recent.append([i + 1, lap_text(laps[i]), best > 0.0 and is_equal_approx(laps[i], best)])
	return {
		"kind": "timing",
		"title": title,
		"lap": laps.size() + (1 if current >= 0.0 else 0),
		"current": lap_text(current, 1),
		"delta": "" if is_nan(delta) else "%+.2f" % delta,
		"last": lap_text(laps[laps.size() - 1] if laps.size() > 0 else -1.0),
		"best": lap_text(best),
		"has_best": best > 0.0,
		"recent": recent,
	}


func _sync_laps(d: DriveScene) -> void:
	if d.best_lap < 0.0 and d.last_lap < 0.0:
		_laps = PackedFloat32Array()
		_seen_last = -1.0
		return
	if d.time != null and d.time.paused:
		_seen_last = d.last_lap
		return
	if d.last_lap > 0.0 and not is_equal_approx(d.last_lap, _seen_last):
		_laps.append(d.last_lap)
	_seen_last = d.last_lap


func _delta(laps: PackedFloat32Array, current: float, car: Car) -> float:
	var track := furniture.track if furniture != null else null
	if track == null or car == null or not is_instance_valid(car):
		return NAN
	var n := track.points.size()
	if laps.size() != _seen_count:
		var best := INF
		for t in laps:
			best = minf(best, t)
		var newest := laps[laps.size() - 1] if laps.size() > 0 else INF
		if laps.size() > _seen_count and newest <= best and _trace.size() == n and n - _trace.count(-1.0) > _samples * 0.6 and _samples > 10:
			_best_trace = _trace.duplicate()
		_seen_count = laps.size()
		_trace = PackedFloat32Array()
		_samples = 0
	if current < 0.0:
		_trace = PackedFloat32Array()
		_samples = 0
		return NAN
	_samples += 1
	_hint = track.nearest(car.global_position, _hint)
	if _trace.size() != n:
		_trace.resize(n)
		_trace.fill(-1.0)
	if _trace[_hint] < 0.0:
		_trace[_hint] = current
	if _best_trace.size() != n:
		return NAN
	var ref := _lookup(_best_trace, _hint)
	return current - ref if ref >= 0.0 else NAN


static func _lookup(trace: PackedFloat32Array, i: int) -> float:
	var n := trace.size()
	if trace[i] >= 0.0:
		return trace[i]
	var a := -1
	var b := -1
	for k in range(1, 40):
		if a < 0 and i - k >= 0 and trace[i - k] >= 0.0:
			a = i - k
		if b < 0 and i + k < n and trace[i + k] >= 0.0:
			b = i + k
		if a >= 0 and b >= 0:
			break
	if a >= 0 and b >= 0 and trace[b] >= trace[a]:
		return lerpf(trace[a], trace[b], float(i - a) / float(b - a))
	return -1.0


func lines(m: Dictionary = model) -> PackedStringArray:
	var out := PackedStringArray()
	if m.get("kind", "") == "race":
		out.append("%s LAP %d / %d %s" % [m["state"], m["lap"], m["laps"], m["clock"]])
		for r: Array in m["rows"]:
			out.append("%d %s %s%s" % [r[0], r[1], r[2], " *" if r[3] else ""])
	elif m.get("kind", "") == "timing":
		out.append("%s LAP %d" % [m["title"], m["lap"]])
		out.append("CURRENT %s DELTA %s" % [m["current"], m["delta"]])
		out.append("LAST %s BEST %s" % [m["last"], m["best"]])
		for r: Array in m["recent"]:
			out.append("L%d %s" % [r[0], r[1]])
	return out
