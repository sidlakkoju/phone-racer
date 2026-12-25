class_name RacingLine
extends RefCounted

const DEFAULT_CACHE := "res://ai/racing_line.tres"
## Drawn tracks keep their solved line here, one file per layout, so a track is solved once.
const USER_CACHE_DIR := "user://lines"
const LINE_MARGIN := 0.9
const EDGE_MARGIN := 1.2
const CURB_REACH := 0.2
const LANE_EDGE := 0.3
const STATION := 5
const DELTAS := [-10.0, -8.0, -6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0, 8.0, 10.0]
const ZERO_LANE := 5
const DEFAULT_LAMBDA := 0.002

var track: RaceTrack
var limits: CarLimits
var n := 0
var length := 0.0
var wmax := 5.3
var wmax_at := PackedFloat32Array()
var pts := PackedVector2Array()
var tan2 := PackedVector2Array()
var side2 := PackedVector2Array()
var s_at := PackedFloat32Array()
var seg := PackedFloat32Array()
var line_d := PackedFloat32Array()
var line_kappa := PackedFloat32Array()
var line_v := PackedFloat32Array()
var line_t := PackedFloat32Array()
var lap_time := 0.0
var lane_v: Array[PackedFloat32Array] = []
var lane_t: Array[PackedFloat32Array] = []
var lane_ok: Array[PackedByteArray] = []
var lane_d: Array[PackedFloat32Array] = []
var lambda_used := DEFAULT_LAMBDA
var edge_margin := EDGE_MARGIN
var curb_reach := CURB_REACH
var cache_path := DEFAULT_CACHE
## 0..1 while solve() runs (it may run on a worker thread; the menu reads this).
var solve_progress := 0.0
var stations := 0
var station_loss: Array[PackedFloat32Array] = []
var apexes := PackedInt32Array()
var zone_of := PackedInt32Array()
var _solved := PackedFloat32Array()


func _init(target: RaceTrack, car_limits: CarLimits) -> void:
	track = target
	limits = car_limits
	n = track.points.size()
	wmax = RaceTrack.HALF_WIDTH - LINE_MARGIN
	if OS.get_environment("LINE_EDGE") != "":
		edge_margin = float(OS.get_environment("LINE_EDGE"))
	if OS.get_environment("LINE_CURB") != "":
		curb_reach = float(OS.get_environment("LINE_CURB"))
	if OS.get_environment("LINE_FILE") != "":
		cache_path = OS.get_environment("LINE_FILE")
	elif track.custom:
		cache_path = "%s/%s.tres" % [USER_CACHE_DIR, str(track.layout_hash())]
	_compute_wmax()
	pts.resize(n)
	tan2.resize(n)
	side2.resize(n)
	s_at.resize(n + 1)
	seg.resize(n)
	for i in n:
		var p := track.points[i]
		pts[i] = Vector2(p.x, p.z)
		var t := track.tangents[i]
		tan2[i] = Vector2(t.x, t.z).normalized()
		var sd := t.cross(Vector3.UP).normalized()
		side2[i] = Vector2(sd.x, sd.z)
	var acc := 0.0
	for i in n:
		s_at[i] = acc
		seg[i] = pts[i].distance_to(pts[(i + 1) % n])
		acc += seg[i]
	s_at[n] = acc
	length = acc


func set_margins(edge: float, curb: float) -> void:
	edge_margin = edge
	curb_reach = curb
	_compute_wmax()


func _compute_wmax() -> void:
	wmax_at.resize(n)
	for i in n:
		var curbed := track.curbed[i] == 1 and track.curbed[(i + 3) % n] == 1 and track.curbed[(i - 3 + n) % n] == 1
		wmax_at[i] = RaceTrack.HALF_WIDTH + (curb_reach if curbed else -edge_margin)
	# Kerbs beside a flyover parapet or the rails below it have no run-off.
	# Use the ordinary unkerbed margin through the span and its barrier links.
	for k in range(0, track.crossings.size(), 5):
		if int(track.crossings[k + 2]) == TrackStructures.FLYOVER:
			var reach := int(track.crossings[k + 3]) + TrackStructures.DECK_OVERLAP + TrackStructures.LINK_POINTS
			for j in range(-reach, reach + 1):
				wmax_at[posmod(int(track.crossings[k]) + j, n)] = RaceTrack.HALF_WIDTH - edge_margin
				wmax_at[posmod(int(track.crossings[k + 1]) + j, n)] = RaceTrack.HALF_WIDTH - edge_margin
	for pass_i in 6:
		var copy := wmax_at.duplicate()
		for i in n:
			wmax_at[i] = minf(copy[i], minf(copy[(i - 1 + n) % n], copy[(i + 1) % n]) + 0.15)


func signature() -> String:
	# Rebuild cached lines and tunes only for drawings whose elevation changed.
	var version := 5
	for k in range(2, track.crossings.size(), 5):
		if int(track.crossings[k]) == TrackStructures.FLYOVER:
			version = 6
			break
	return "%d:%.3f:%.3f:%s:%.1f:v%d" % [n, length, wmax, str(track.layout_hash()), RaceTrack.START_SHIFT, version]


## Loads the line saved for this layout, or solves it (and saves it for a drawn track).
## `and_refresh` false leaves refresh() to the caller, which RaceDirector.build_line runs
## once it has set the car's limits and any tune. With a pacer (the web build) the solve
## is spread over frames; callers await it.
func build(use_cache := true, and_refresh := true, pacer: BuildPacer = null) -> void:
	var loaded := false
	if use_cache and ResourceLoader.exists(cache_path):
		var data: Resource = ResourceLoader.load(cache_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if data != null and data.get("signature") == signature():
			line_d = data.get("offsets")
			lambda_used = data.get("lambda")
			loaded = line_d.size() == n
	if not loaded:
		await _solve(DEFAULT_LAMBDA, pacer)
		line_d = _solved
		lambda_used = DEFAULT_LAMBDA
		if use_cache and track.custom and OS.get_environment("LINE_FILE") == "":
			save_cache()
	if and_refresh:
		refresh()


func save_cache() -> int:
	var data := RacingLineData.new()
	data.signature = signature()
	data.offsets = line_d
	data.lambda = lambda_used
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_path.get_base_dir()))
	return ResourceSaver.save(data, cache_path)


func refresh() -> void:
	line_kappa = curvature_of(line_d)
	line_v = speed_profile(line_kappa, 1.0, 1.0, 1.0)
	line_t = times_of(line_v)
	lap_time = line_t[n]
	_find_apexes()


## The lanes beside the line. The native planner keeps its own, so only tests and tools
## read these, and they ask for them.
func refresh_lanes() -> void:
	lane_v.clear()
	lane_t.clear()
	lane_ok.clear()
	lane_d.clear()
	for delta: float in DELTAS:
		var d := PackedFloat32Array()
		d.resize(n)
		var ok := PackedByteArray()
		ok.resize(n)
		for i in n:
			var room := (wmax_at[i] - LANE_EDGE) - line_d[i] * signf(delta) if delta != 0.0 else 0.0
			var reach: float = absf(delta) / float(DELTAS[DELTAS.size() - 1])
			var raw: float = line_d[i] + signf(delta) * maxf(room, 0.0) * reach
			ok[i] = 1 if delta == 0.0 or room > 1.6 else 0
			d[i] = clampf(raw, -wmax_at[i], wmax_at[i])
		lane_d.append(d)
		var v := speed_profile(curvature_of(d), 1.0, 1.0, 1.0)
		lane_v.append(v)
		lane_t.append(times_of(v))
		lane_ok.append(ok)
	stations = (n + STATION - 1) / STATION
	station_loss.clear()
	for j in DELTAS.size():
		var loss := PackedFloat32Array()
		loss.resize(stations)
		var lt: PackedFloat32Array = lane_t[j]
		for st in stations:
			var a := st * STATION
			var b := mini(a + STATION, n)
			loss[st] = (lt[b] - lt[a]) - (line_t[b] - line_t[a])
		station_loss.append(loss)


func _find_apexes() -> void:
	apexes.clear()
	for i in n:
		var v := line_v[i]
		if v > limits.top_speed * 0.92:
			continue
		var is_min := true
		for k in range(-15, 16):
			if k != 0 and line_v[(i + k + n) % n] < v:
				is_min = false
				break
		if is_min and (apexes.is_empty() or i - apexes[apexes.size() - 1] > 15):
			apexes.append(i)
	zone_of.resize(n)
	for i in n:
		var best := 0
		var best_d := INF
		for a in apexes.size():
			var dist := absf(ds(s_at[i], s_at[apexes[a]]))
			if dist < best_d:
				best_d = dist
				best = a
		zone_of[i] = best


func solve(lam: float) -> PackedFloat32Array:
	_solve(lam, null)
	return _solved


## Leaves the line in _solved. Without a pacer it never suspends.
func _solve(lam: float, pacer: BuildPacer) -> void:
	var d := PackedFloat32Array()
	d.resize(n)
	var jitter := int(OS.get_environment("LINE_SEED")) if OS.get_environment("LINE_SEED") != "" else 0
	if jitter > 0:
		var r := RandomNumberGenerator.new()
		r.seed = jitter
		for i in n:
			d[i] = clampf(sin(float(i) / n * TAU * (2 + jitter % 5)) * r.randf_range(0.5, 2.5), -wmax_at[i], wmax_at[i])
	var search := NativeLineSearch.new()
	search.setup(pts, side2, wmax_at, seg, limits)
	var steps := [48, 32, 20, 12, 7, 4, 2]
	for k in steps.size():
		var sweeps := 400 if steps[k] > 4 else 200
		while sweeps > 0:
			if pacer != null and pacer.due():
				await pacer.frame()
			var batch := mini(sweeps, 32) if pacer != null else sweeps
			d = search.smooth(d, steps[k], batch)
			sweeps -= batch
		solve_progress = 0.15 * float(k + 1) / steps.size()
	await _refine(d, 40.0, pacer, search.lap_time)
	solve_progress = 1.0


func _smooth(d: PackedFloat32Array, h: int, sweeps: int, pacer: BuildPacer = null) -> void:
	for sweep in sweeps:
		if pacer != null and pacer.due():
			await pacer.frame()
		for i in n:
			var im2 := (i - 2 * h + n * 4) % n
			var im1 := (i - h + n * 4) % n
			var ip1 := (i + h) % n
			var ip2 := (i + 2 * h) % n
			var pm2 := pts[im2] + side2[im2] * d[im2]
			var pm1 := pts[im1] + side2[im1] * d[im1]
			var pp1 := pts[ip1] + side2[ip1] * d[ip1]
			var pp2 := pts[ip2] + side2[ip2] * d[ip2]
			var ci := pts[i]
			var nk := side2[i]
			var a1 := pm2 - 2.0 * pm1 + ci
			var a0 := pm1 - 2.0 * ci + pp1
			var a2 := ci - 2.0 * pp1 + pp2
			var target := -(2.0 * nk.dot(a1) + 2.0 * nk.dot(a2) - 4.0 * nk.dot(a0)) / 12.0
			d[i] = clampf(lerpf(d[i], target, 0.9), -wmax_at[i], wmax_at[i])


func refine(start: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	_refine(start, seconds, null, lap_time_for)
	return _solved


## Leaves the line in _solved. `seconds` caps the time spent refining; with a pacer,
## the frames drawn in between don't count, so a paced solve does the same work.
func _refine(start: PackedFloat32Array, seconds: float, pacer: BuildPacer, score: Callable) -> void:
	var d := start.duplicate()
	var best: float = score.call(d)
	var t0 := Time.get_ticks_msec()
	var waited := 0
	for w: int in [40, 24, 14, 8]:
		for amp: float in [1.0, 0.5, 0.25]:
			for pass_i in 2:
				var improved := false
				var c := 0
				while c < n:
					if pacer != null and pacer.due():
						var y := Time.get_ticks_msec()
						await pacer.frame()
						waited += Time.get_ticks_msec() - y
					solve_progress = 0.15 + 0.85 * minf(float(Time.get_ticks_msec() - t0 - waited) / (seconds * 1000.0), 0.99)
					for dir: float in [1.0, -1.0]:
						var trial := d.duplicate()
						for k in range(-w, w + 1):
							var i := (c + k + n) % n
							var b := 0.5 * (1.0 + cos(PI * float(k) / float(w)))
							trial[i] = clampf(trial[i] + dir * amp * b, -wmax_at[i], wmax_at[i])
						var cost: float = score.call(trial)
						if cost < best - 1e-4:
							best = cost
							d = trial
							improved = true
							break
					c += maxi(w / 3, 2)
				if not improved or Time.get_ticks_msec() - t0 - waited > seconds * 1000.0:
					break
	_solved = d


func _knot_cost(knots: PackedFloat32Array, knot_step: int, lam: float) -> float:
	var d := expand(knots, knot_step)
	var reg := 0.0
	var m := knots.size()
	for k in m:
		var second := knots[(k - 1 + m) % m] - 2.0 * knots[k] + knots[(k + 1) % m]
		reg += second * second
	return lap_time_for(d) + lam * reg


func expand(knots: PackedFloat32Array, knot_step: int) -> PackedFloat32Array:
	var m := knots.size()
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var k := mini(i / knot_step, m - 1)
		var base := k * knot_step
		var span := knot_step if k < m - 1 else n - base
		var u := float(i - base) / span
		var y0 := knots[(k - 1 + m) % m]
		var y1 := knots[k]
		var y2 := knots[(k + 1) % m]
		var y3 := knots[(k + 2) % m]
		var u2 := u * u
		var u3 := u2 * u
		out[i] = clampf(0.5 * ((2.0 * y1) + (-y0 + y2) * u + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * u2 + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * u3), -wmax, wmax)
	return out


func point(i: int, d: float) -> Vector2:
	return pts[i] + side2[i] * d


func curvature_of(d: PackedFloat32Array) -> PackedFloat32Array:
	var p := PackedVector2Array()
	p.resize(n)
	for i in n:
		p[i] = pts[i] + side2[i] * d[i]
	return _curvature(p, true)


static func _curvature(p: PackedVector2Array, closed: bool) -> PackedFloat32Array:
	var m := p.size()
	var k := PackedFloat32Array()
	k.resize(m)
	var tangents := PackedVector2Array()
	tangents.resize(m)
	for i in m:
		var a := p[(i - 1 + m) % m] if closed or i > 0 else p[i]
		var b := p[(i + 1) % m] if closed or i < m - 1 else p[i]
		tangents[i] = (b - a).normalized()
	for i in m:
		var ia := (i - 2 + m) % m if closed else maxi(i - 2, 0)
		var ib := (i + 2) % m if closed else mini(i + 2, m - 1)
		var arc := 0.0
		var j := ia
		while j != ib:
			var jn := (j + 1) % m
			arc += p[j].distance_to(p[jn])
			j = jn
		var ang := -tangents[ia].angle_to(tangents[ib])
		k[i] = ang / maxf(arc, 0.5)
	return k


func speed_profile(kappa: PackedFloat32Array, mu_scale: float, brake_scale: float, accel_scale: float) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(n)
	for i in n:
		v[i] = limits.corner_speed(kappa[i], mu_scale)
	for lap in 2:
		for step in n:
			var i := n - 1 - step
			var j := (i + 1) % n
			var b := _avail(limits.braking(v[i]) * brake_scale, v[i], kappa[i], mu_scale)
			v[i] = minf(v[i], sqrt(v[j] * v[j] + 2.0 * b * seg[i]))
	for lap in 2:
		for i in n:
			var j := (i + 1) % n
			var a := _avail(limits.accel(v[i]) * accel_scale, v[i], kappa[i], mu_scale)
			v[j] = minf(v[j], sqrt(maxf(v[i] * v[i] + 2.0 * a * seg[i], 0.0)))
	return v


func _avail(a_max: float, v: float, kappa: float, mu_scale: float) -> float:
	var lat := limits.lateral(v) * mu_scale
	var u := clampf(v * v * absf(kappa) / lat, 0.0, 1.0)
	return a_max * sqrt(1.0 - u * u)


func times_of(v: PackedFloat32Array) -> PackedFloat32Array:
	var t := PackedFloat32Array()
	t.resize(n + 1)
	var acc := 0.0
	for i in n:
		t[i] = acc
		acc += seg[i] / maxf((v[i] + v[(i + 1) % n]) * 0.5, 0.5)
	t[n] = acc
	return t


func lap_time_for(d: PackedFloat32Array) -> float:
	var v := speed_profile(curvature_of(d), 1.0, 1.0, 1.0)
	return times_of(v)[n]


func locate(p: Vector3, hint: int) -> int:
	return track.nearest(p, hint)


func s_of(p: Vector3, idx: int) -> float:
	var q := Vector2(p.x, p.z) - pts[idx]
	return wrapf(s_at[idx] + q.dot(tan2[idx]), 0.0, length)


func d_of(p: Vector3, idx: int) -> float:
	return (Vector2(p.x, p.z) - pts[idx]).dot(side2[idx])


func index_at(s: float) -> int:
	var x := wrapf(s, 0.0, length)
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if s_at[mid] <= x:
			lo = mid
		else:
			hi = mid
	return lo


func sample(arr: PackedFloat32Array, s: float) -> float:
	var x := wrapf(s, 0.0, length)
	var i := index_at(x)
	var j := (i + 1) % n
	var u := (x - s_at[i]) / maxf(seg[i], 0.01)
	return lerpf(arr[i], arr[j], u)


func time_at(s: float) -> float:
	var x := wrapf(s, 0.0, length)
	var i := index_at(x)
	var u := (x - s_at[i]) / maxf(seg[i], 0.01)
	return lerpf(line_t[i], line_t[i + 1], u)


func s_after(s: float, dt: float) -> float:
	var target := time_at(s) + dt
	var laps := floorf(target / lap_time)
	var t := target - laps * lap_time
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if line_t[mid] <= t:
			lo = mid
		else:
			hi = mid
	var u := (t - line_t[lo]) / maxf(line_t[lo + 1] - line_t[lo], 1e-4)
	return wrapf(s_at[lo] + u * seg[lo], 0.0, length)


func ds(a: float, b: float) -> float:
	var x := b - a
	if x > length * 0.5:
		x -= length
	elif x < -length * 0.5:
		x += length
	return x
