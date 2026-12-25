class_name TrackFurniture
extends Node3D

enum Kind { NONE, ARMCO, TYRE, CONCRETE, FENCE }

const VERGE := 3.0
const WALL_VERGE := 2.5
const OWN_WINDOW := 25
const BASE_DIST := 14.0
const ZONE_MARGIN := 1.5
const SMOOTH := 20
const SINK := 0.04
const CELL := 40.0
const SEED := 1307
const CLEAR_MARGIN := 1.0
const FLAG_GRID := Vector2i(3, 3)
const FLAG_GT3_BLACK := 4
const FLAG_GT3_WHITE := 8
const FLAG_ORDER := [1, 2, 3, 6, 7, FLAG_GT3_BLACK, 5, 0]
const BOUNDS_MARGIN := 4.0
const FENCE_NEAR := 11.5
const STRAIGHT_CURVATURE := 1.0 / 500.0
const CORNER_CURVATURE := 1.0 / 400.0
const PIT_WALL_OPEN := 13.0
const PIT_NOSE_GAP := 4.0
const WALK := 3.0
const WIND := Vector3(0.62, 0.0, -0.78)
const MARSHAL_SPACING := 190.0
const MARSHAL_REACH := 110.0
const FLOODLIGHT_SPACING := 120.0
const FLOODLIGHT_SETBACK := 9.0
const FLOODLIGHT_CLEAR := 4.0
const NO_BARRIER_CLEAR := 24.0
const SPONSOR_SPACING := 90.0
const SPONSOR_CURVATURE := 1.0 / 120.0
const SPONSOR_SAMPLES := 3 # One 6 m banner
const SPONSOR_CLEARANCE := 0.20
const TURN_BOARD_LEAD := 8 # Track samples
## Keep turn numbers closer to turn-in than the 100 m braking board.
const TURN_BOARD_LIMIT := 80.0
const BOARD_HALF_WIDTH := 0.6 # The wider of the two signs (build_signage.py).
const WALL_FRICTION := 0.3
const ROAD_CLEAR := 0.5
## A marshal post is not put where the ground under it rises or falls more than this.
const POST_RELIEF := 1.3
const PIT_BAND_STEP := 2.5
const LIGHT_RED := Color(1.0, 0.06, 0.03)
const PANEL_GREEN := Color(0.05, 1.0, 0.18)
const PANEL_YELLOW := Color(1.0, 0.66, 0.0)
## Extra width of the two service turns on the full paddock apron.
const PADDOCK_RETURN := 13.0
const PIT_DEPTH := 12.5
const PADDOCK_DEPTH := 47.4
const PIT_WALL_LENGTH := 126.0
const PIT_WALL_PITCH := 14.0
const BUILDING_LENGTH := 130.0
const STAND_DEPTH := 18.6
## Venue sizes, matching VENUE_BUILDING in sim/core/src/track.rs. `FurnitureCatalog.VENUES`
## (with the models) takes precedence; this is the contract it follows.
const SIZE_NAMES := ["S", "M", "L"]
## Gap either side of the start gantry's leg between two grandstands.
const STAND_GAP := 7.6
## A drawn track with a straight at least this long gets the covered main stand.
const MAIN_STAND_STRAIGHT := 300.0
const MAIN_STAND_LENGTH := 64.0

const LOD_FADE := 0.1
const LOD_FADE_MIN := 3.0
const SHADOW_PROXY := ["tyres"]
const LOD_CLASS := {
	"barrier": [70.0, 180.0, 700.0, [true, true, false]],
	"tyres": [30.0, 120.0, 700.0, [true, true, false]],
	"armco": [60.0, 150.0, 600.0, [true, false, false]],
	"board": [55.0, 140.0, 420.0, [true, false, false]],
	"prop": [90.0, 260.0, 1600.0, [true, true, false]],
	"tower": [160.0, 480.0, 4000.0, [true, true, true]],
	"building": [220.0, 700.0, 4000.0, [true, true, true]],
	"stand": [110.0, 420.0, 4000.0, [true, true, true]],
	"grass": [45.0, 0.0, 0.0, [false, false, false]],
}

var track: RaceTrack
var race: RaceDirector
var cars_source := Callable()
var hd := false
var n := 0
var pts := PackedVector3Array()
var sides := PackedVector3Array()
var s_at := PackedFloat32Array()
var zone_kind := PackedByteArray()
var zone_side := PackedInt32Array()
var pad := PackedFloat64Array()
var pit_side := 0.0
var straight_from := 0.0
var straight_to := 0.0
var line_d := {}
var line_kind := {}
var req := {}
## Each item is [asset, LOD class, transform, family, grass] and, for a barrier tile,
## its joint trim: Vector4(lean at start, lean at end, drop at start, drop at end). A
## lean slides an end section along the run by that many metres per metre of depth, so
## it lies in the mitre plane it shares with the next tile; a drop lowers an end to its
## neighbour's height. furniture.gdshaderinc applies it; the collision box stays square.
var items: Array = []
## Every run of barrier tiles, in laying order: the tiles' entries in `items`.
var runs: Array = []
var board_items: Array = []
var start_lights: Array[GeometryInstance3D] = []
var marshal_panels: Array = []
var panel_spills: Array[OmniLight3D] = []
var probe_boxes: Array = []
var lit_count := -1
var garages: PitGarages
var woodland_material: ShaderMaterial
var bank_scrub: Array[Transform3D] = []
var bank_cards: MultiMeshInstance3D
var _groves: RefCounted
var _wet := false
var pit_half := BUILDING_LENGTH * 0.5
var venue: Dictionary = _venue("L")

var _grid := {}
var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _board_root: Node3D
var _marshal_timer := 0.0
var _visual_root: Node3D
var _lights: TrackLights


## With a pacer (the web build) the work is spread over frames; callers await it.
func build(pacer: BuildPacer = null) -> void:
	hd = FurnitureCatalog.has_hd() and OS.get_environment("FURNITURE_HD") != "0"
	_rng.seed = SEED
	_prep()
	await _barrier_lines(pacer)
	if pacer != null and pacer.due():
		await pacer.frame()
	_lay_barriers()
	if pacer != null and pacer.due():
		await pacer.frame()
	_complex()
	_marshal_posts()
	_floodlights()
	_sponsor_boards()
	if pacer != null and pacer.due():
		await pacer.frame()
	await _build_collision(pacer)
	_build_garages()
	_visual_root = Node3D.new()
	_visual_root.name = "Visuals"
	add_child(_visual_root)
	TimingBoard.attach(self)
	if DisplayServer.get_name() == "headless":
		hd = false
		return
	if pacer != null and pacer.due():
		await pacer.frame()
	if hd:
		var names := []
		for it: Array in items:
			if not names.has(it[0]):
				names.append(it[0])
		await track.fetch(FurnitureCatalog.paths_of(names))
		await _render(items, _visual_root, pacer)
	else:
		_render_stand_ins()


## What tree entry would otherwise do in its one frame: load the corner and braking
## boards' models (set_line places them) and build the floodlights (see set_lighting).
func prepare_entry(pacer: BuildPacer) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if hd:
		var boards := ["braking_board_100", "braking_board_200", "braking_board_300"]
		for k in 16:
			boards.append("corner_board_%02d" % (k + 1))
		for asset: String in boards:
			if pacer.due():
				await pacer.frame()
			FurnitureCatalog.asset(asset)
	await pacer.frame()
	_build_lights()


func _build_lights() -> void:
	_lights = TrackLights.new()
	add_child(_lights)
	_lights.build(self)


func set_line(line: RacingLine) -> void:
	if line == null or line.line_v.size() != n:
		return
	board_items.clear()
	_braking_boards(line)
	if _board_root != null:
		_board_root.free()
	_board_root = Node3D.new()
	_board_root.name = "Boards"
	add_child(_board_root)
	if hd and DisplayServer.get_name() != "headless":
		_render(board_items, _board_root)


func set_lighting(preset: SkyPreset) -> void:
	FurnitureMaterials.set_lamps(preset.lamp_energy, preset.panel_scale)
	FurnitureMaterials.set_windows(preset.lamp_energy)
	_wet = preset.key == "rain"
	FurnitureMaterials.set_wet(_wet)
	if woodland_material != null:
		woodland_material.set_shader_parameter("rain_sun", preset.sun_direction() if _wet else Vector3.ZERO)
	if bank_cards != null:
		(bank_cards.material_override as ShaderMaterial).set_shader_parameter("rain_sun", preset.sun_direction() if _wet else Vector3.ZERO)
	if _groves != null:
		_groves.set_wet(_wet)
	if _lights == null and DisplayServer.get_name() != "headless":
		_build_lights()
	if _lights != null:
		_lights.set_preset(preset)
	if Graphics.use_flood(_lights != null and preset.flood_energy > 0.0) and track.surfaces != null:
		track.surfaces.apply_graphics()
	for l in panel_spills:
		l.visible = preset.flood_energy > 0.0
		l.light_energy = preset.panel_scale * 2.6


func _process(delta: float) -> void:
	if not hd:
		return
	var lit := 0
	if race != null and race.state == RaceDirector.State.COUNTDOWN:
		lit = race.start_lights()
	if lit != lit_count:
		lit_count = lit
		for k in start_lights.size():
			InstanceParam.put(start_lights[k], "lamp_energy", 7.0 if k < lit else 0.0)
	_marshal_timer -= delta
	if _marshal_timer <= 0.0:
		_marshal_timer = 0.25
		_update_marshals()


func _prep() -> void:
	n = track.points.size()
	pts = track.points
	sides.resize(n)
	s_at.resize(n + 1)
	s_at[0] = 0.0
	for i in n:
		sides[i] = track.tangents[i].cross(Vector3.UP).normalized()
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[(i + 1) % n].x, pts[(i + 1) % n].z)
		s_at[i + 1] = s_at[i] + a.distance_to(b)
	var zones := track.native.zones() if track.native != null else PackedByteArray()
	zone_kind.resize(n)
	zone_side.resize(n)
	for i in n:
		zone_kind[i] = zones[i * 2] if zones.size() >= n * 2 else 0
		zone_side[i] = int(zones[i * 2 + 1]) - 1 if zones.size() >= n * 2 else 0
	pad = track.native.paddock() if track.native != null and track.native.has_method("paddock") else PackedFloat64Array()
	pit_side = pad[0] if pad.size() >= 10 else 0.0
	pit_half = (pad[20] if pad.size() > 20 else BUILDING_LENGTH) * 0.5
	venue = _venue(SIZE_NAMES[int(pad[21])] if pad.size() > 21 else "L")
	var straight := func(i: int) -> bool: return absf(track.curvature[i]) < STRAIGHT_CURVATURE and zone_kind[i] == 0
	var a := 0
	while a < n and straight.call(posmod(-a - 1, n)):
		a += 1
	var b := 0
	while b < n and straight.call((b + 1) % n):
		b += 1
	straight_from = -(length() - s_at[n - a]) if a > 0 else 0.0
	straight_to = s_at[b]
	for i in n:
		var key := Vector2i(floori(pts[i].x / 32.0), floori(pts[i].z / 32.0))
		if not _grid.has(key):
			_grid[key] = []
		(_grid[key] as Array).append(i)


func length() -> float:
	return s_at[n]


func s_rel(i: int) -> float:
	var s := s_at[posmod(i, n)]
	return s - length() if s > length() * 0.5 else s


func index_at(s: float) -> int:
	var t := fposmod(s, length())
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if s_at[mid] <= t:
			lo = mid
		else:
			hi = mid
	return lo


func frame_at(s: float) -> Array:
	var t := fposmod(s, length())
	var i := index_at(t)
	var j := (i + 1) % n
	var f := clampf((t - s_at[i]) / maxf(s_at[i + 1] - s_at[i], 0.001), 0.0, 1.0)
	var p := pts[i].lerp(pts[j], f)
	var tan := track.tangents[i].lerp(track.tangents[j], f).normalized()
	var side := tan.cross(Vector3.UP).normalized()
	return [p, tan, side]


func paved_outer(s: float) -> float:
	if pad.size() < 10 or s < pad[1] or s > pad[4]:
		return 0.0
	if track.surfaces != null and track.surfaces.pit.size() >= 8:
		return track.surfaces.pit_band(s).y
	var rise := clampf(minf((s - pad[1]) / (pad[2] - pad[1]), (pad[4] - s) / (pad[4] - pad[3])), 0.0, 1.0)
	return RaceTrack.HALF_WIDTH + (pad[7] - RaceTrack.HALF_WIDTH) * rise


func _on_pit_road(q: Vector3, hint: int) -> bool:
	if pit_side == 0.0 or track.surfaces == null or track.surfaces.pit.size() < 8:
		return false
	var s := s_rel(hint)
	# The band is sampled every 2 m, so the lane's own edges reach one sample past the
	# pit wall's ends; the wall's last tile there is not on the lane.
	if s >= pad[2] - PIT_BAND_STEP and s <= pad[3] + PIT_BAND_STEP:
		return false
	var b := track.surfaces.pit_band(s)
	var lat := track.lateral_offset(q, hint) * pit_side
	# A barrier laid exactly ROAD_CLEAR off the paving is clear of it.
	return b.y > 0.0 and lat > b.x - ROAD_CLEAR + 0.01 and lat < b.y + ROAD_CLEAR - 0.01


func ground(flat: PackedVector2Array) -> PackedFloat64Array:
	if track.elevated and track.native != null:
		return track.native.heights_at(flat)
	var z := PackedFloat64Array()
	z.resize(flat.size())
	return z


func _edge(i: int) -> float:
	return RaceTrack.HALF_WIDTH + (RaceTrack.CURB_WIDTH if track.curbed[i] == 1 else 0.0)


func _requirement(i: int, sd: int) -> float:
	var edge := _edge(i)
	var r := edge + VERGE
	var s := s_rel(i)
	if (pit_side == 0.0 or sd != int(pit_side)) and s >= straight_from and s <= straight_to:
		r = edge + WALL_VERGE
	if zone_side[i] == sd:
		if zone_kind[i] == 1:
			r = edge + 1.5 + 18.0 + ZONE_MARGIN
		elif zone_kind[i] == 2:
			r = edge + 10.0 + ZONE_MARGIN
	if pit_side != 0.0 and sd == int(pit_side):
		var po := paved_outer(s)
		if po > 0.0:
			r = maxf(r, po + 0.5)
	return r


func _violation(q: Vector2, own: int = -1) -> float:
	var worst := -INF
	var cx := floori(q.x / 32.0)
	var cz := floori(q.y / 32.0)
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var key := Vector2i(cx + dx, cz + dz)
			if not _grid.has(key):
				continue
			for j: int in _grid[key]:
				var pj := Vector2(pts[j].x, pts[j].z)
				var rel := q - pj
				var sj := Vector2(sides[j].x, sides[j].z)
				var sd := 1 if rel.dot(sj) >= 0.0 else -1
				var r: float = (req[sd] as PackedFloat32Array)[j]
				var gap := absi(j - own) if own >= 0 else n
				gap = mini(gap, n - gap)
				worst = maxf(worst, r + (0.0 if gap < OWN_WINDOW else CLEAR_MARGIN) - rel.length())
	var b := track.bounds.grow(-BOUNDS_MARGIN)
	if not b.has_point(q):
		worst = maxf(worst, 1.0)
	return worst


func _barrier_lines(pacer: BuildPacer = null) -> void:
	for sd in [-1, 1]:
		var r := PackedFloat32Array()
		r.resize(n)
		for i in n:
			if pacer != null and i & 63 == 0 and pacer.due():
				await pacer.frame()
			r[i] = _requirement(i, sd)
		req[sd] = r
	for sd in [-1, 1]:
		var r: PackedFloat32Array = req[sd]
		var target := PackedFloat32Array()
		target.resize(n)
		for i in n:
			var t := maxf(r[i], BASE_DIST)
			var s := s_rel(i)
			if (pit_side == 0.0 or sd != int(pit_side)) and s >= straight_from and s <= straight_to:
				t = r[i]
			target[i] = t
		var d := _blur(_max_filter(target, SMOOTH), SMOOTH)
		var fit := PackedFloat32Array()
		fit.resize(n)
		for i in n:
			if pacer != null and i & 63 == 0 and pacer.due():
				await pacer.frame()
			fit[i] = _fit(i, sd, d[i], r[i])
		var cut := PackedFloat32Array()
		cut.resize(n)
		for i in n:
			cut[i] = d[i] - fit[i] if fit[i] >= 0.0 else 0.0
		cut = _blur(_max_filter(cut, SMOOTH / 2), SMOOTH / 2)
		var smooth := PackedFloat32Array()
		smooth.resize(n)
		for i in n:
			smooth[i] = d[i] - cut[i]
		for i in n:
			if pacer != null and i & 63 == 0 and pacer.due():
				await pacer.frame()
			if fit[i] < 0.0 or smooth[i] < r[i] - 0.05 or _violation(_at(i, sd, smooth[i]), i) > 0.4:
				smooth[i] = -1.0
			# The 2D clearance check sees the deck overhead. Keep the
			# ground-level guardrail inside the line of the flyover piers.
			if track.structures != null:
				var blend := track.structures.flyover_blend[i]
				if blend == 1.0 or (blend > 0.0 and smooth[i] > 0.0):
					smooth[i] = lerpf(smooth[i], TrackStructures.DECK_HALF - 0.3, blend)
			# A bridge's parapets and a tunnel's walls are the barrier where they stand.
			if track.structures != null and (track.structures.keep_clear[sd] as PackedByteArray)[i] == 1:
				smooth[i] = -1.0
		line_d[sd] = smooth
		var kinds := PackedByteArray()
		kinds.resize(n)
		for i in n:
			if pacer != null and i & 63 == 0 and pacer.due():
				await pacer.frame()
			kinds[i] = _kind(i, sd, smooth[i])
		_drop_short(kinds, 4)
		line_kind[sd] = kinds


func _fit(i: int, sd: int, d: float, r: float) -> float:
	var a := d
	while a >= r - 0.01:
		var front := _at(i, sd, a)
		var back := _at(i, sd, a + 1.4)
		if _violation(front, i) <= 0.05 and _violation(back, i) <= 0.05:
			return a
		a -= 1.0
	return -1.0


func _at(i: int, sd: int, d: float) -> Vector2:
	var q := pts[i] + sides[i] * float(sd) * d
	return Vector2(q.x, q.z)


func _kind(i: int, sd: int, d: float) -> int:
	if d < 0.0:
		return Kind.NONE
	var s := s_rel(i)
	if pit_side != 0.0 and sd == int(pit_side) and paved_outer(s) > 0.0:
		var c := _pit_centre()
		var end_clearance := PADDOCK_RETURN if _has_paddock() else 0.0
		if absf(s - c) < pit_half + end_clearance + 0.5:
			return Kind.NONE
		return Kind.CONCRETE
	if (pit_side == 0.0 or sd != int(pit_side)) and s >= straight_from and s <= straight_to and d < FENCE_NEAR:
		return Kind.FENCE
	if zone_side[i] == sd and zone_kind[i] != 0:
		return Kind.TYRE
	return Kind.ARMCO


func _has_paddock() -> bool:
	return pad.size() >= 10 and pad[8] - pad[7] >= PIT_DEPTH + PADDOCK_DEPTH and _known(venue["paddock"])


func _pit_centre() -> float:
	return (pad[2] + pad[3]) * 0.5 if pad.size() >= 10 else 0.0


func _drop_short(kinds: PackedByteArray, min_len: int) -> void:
	for pass_i in 2:
		var i := 0
		while i < n:
			var k := kinds[i]
			var j := i
			while j < i + n and kinds[j % n] == k:
				j += 1
			if j - i < min_len and k != Kind.NONE:
				var prev := kinds[posmod(i - 1, n)]
				var next := kinds[j % n]
				var fill := prev if prev != Kind.NONE else next
				for m in range(i, j):
					kinds[m % n] = fill
			i = j


static func _max_filter(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var m := a.size()
	var out := PackedFloat32Array()
	out.resize(m)
	for i in m:
		var v := -INF
		for k in range(-r, r + 1):
			v = maxf(v, a[posmod(i + k, m)])
		out[i] = v
	return out


static func _blur(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var m := a.size()
	var out := PackedFloat32Array()
	out.resize(m)
	for i in m:
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += a[posmod(i + k, m)]
		out[i] = acc / (2 * r + 1)
	return out


func _lay_barriers() -> void:
	for sd in [-1, 1]:
		var kinds: PackedByteArray = line_kind[sd]
		var d: PackedFloat32Array = line_d[sd]
		var start := 0
		while start < n and kinds[start] == kinds[posmod(start - 1, n)]:
			start += 1
		if start == n:
			if kinds[0] != Kind.NONE:
				var all := PackedInt32Array()
				for i in n + 1:
					all.append(i % n)
				_lay_run(sd, all, kinds[0], false, false)
			continue
		var i := start
		while i < start + n:
			var k := kinds[i % n]
			var j := i
			while j < start + n and kinds[j % n] == k:
				j += 1
			if k != Kind.NONE:
				var idx := PackedInt32Array()
				for m in range(i, j):
					idx.append(m % n)
				var next_valid := kinds[j % n] != Kind.NONE
				if next_valid:
					idx.append(j % n)
				var prev_gap := kinds[posmod(i - 1, n)] == Kind.NONE
				_lay_run(sd, idx, k, prev_gap, not next_valid)
			i = j


func _lay_run(sd: int, idx: PackedInt32Array, kind: int, gap_before: bool, gap_after: bool) -> void:
	var d: PackedFloat32Array = line_d[sd]
	var poly := PackedVector3Array()
	var toward := PackedVector3Array()
	for i in idx:
		poly.append(pts[i] + sides[i] * float(sd) * d[i])
		toward.append(-sides[i] * float(sd))
	# Track samples rarely fall exactly at a gate. End the concrete run at
	# the return wall, otherwise there can be a car-wide slot to the grass.
	if kind == Kind.CONCRETE and _has_paddock() and (gap_before or gap_after):
		var c := _pit_centre()
		var pb := _prop_span(c - pit_half, c + pit_half, sd, pad[7])
		for k in [0, idx.size() - 1]:
			var x := (pb.affine_inverse() * poly[k]).x
			var join := -PADDOCK_RETURN + 0.32 if x < 0 else pit_half * 2.0 + PADDOCK_RETURN - 0.32
			if absf(x - join) < 4.0:
				poly[k] = pb * Vector3(join, 0.0, -0.65)
	var head_gap := gap_before
	var tail_gap := gap_after
	if sd > 0:
		poly.reverse()
		toward.reverse()
		var t := head_gap
		head_gap = tail_gap
		tail_gap = t
	var family := ""
	match kind:
		Kind.ARMCO:
			family = "armco"
		Kind.TYRE:
			family = "tyre_wall_painted" if _rng.randf() < 0.4 else "tyre_wall"
		Kind.CONCRETE:
			family = "concrete_barrier"
		Kind.FENCE:
			family = "concrete_fence"
	var heads: Array[String] = []
	var tails: Array[String] = []
	if family == "armco":
		if head_gap:
			heads.append("armco_start")
		if tail_gap:
			tails.append("armco_end")
	var tangled := _tile_count(poly, family, heads, tails)
	if not _untangle(poly, toward):
		_lay_poly(poly, toward, family, heads, tails, true)
		return
	# Cutting a loop out leaves a corner where the line crossed itself.
	var corners := PackedInt32Array()
	for k in range(1, poly.size() - 1):
		var d0 := Vector2(poly[k].x - poly[k - 1].x, poly[k].z - poly[k - 1].z)
		var d1 := Vector2(poly[k + 1].x - poly[k].x, poly[k + 1].z - poly[k].z)
		if absf(d0.angle_to(d1)) > deg_to_rad(50.0):
			corners.append(k)
	# Each stretch between two corners is its own run, so tiles end on the corner
	# instead of cutting across it.
	var laid := 0
	var none: Array[String] = []
	corners.append(poly.size() - 1)
	var from := 0
	for c in corners.size():
		var to := corners[c]
		laid += _lay_poly(poly.slice(from, to + 1), toward.slice(from, to + 1), family, heads if c == 0 else none, tails if c == corners.size() - 1 else none, true)
		from = to
	# Take the random picks the tangled line would have, so every later choice of
	# variant and sponsor is the one it was before this run was straightened.
	for k in tangled - laid:
		_rng.randi()


## Removes the loops of a barrier line. On the inside of a bend tighter than the line's
## distance from the road, the offset line runs backwards and crosses itself, and the
## tiles laid along it pile up in a knot. Each backward stretch is cut out at the point
## where the line crosses itself. Returns whether anything changed.
func _untangle(poly: PackedVector3Array, toward: PackedVector3Array) -> bool:
	var changed := false
	for pass_i in 8:
		var m := poly.size()
		var a := -1
		for k in m - 1:
			# `toward` points at the road; with the road on the right the line runs this way.
			var ahead := Vector3.UP.cross(toward[k]).lerp(Vector3.UP.cross(toward[k + 1]), 0.5)
			if (poly[k + 1] - poly[k]).dot(ahead) < 0.0:
				a = k
				break
		if a < 0:
			break
		var b := a
		while b < m - 2 and (poly[b + 2] - poly[b + 1]).dot(Vector3.UP.cross(toward[b + 1])) < 0.0:
			b += 1
		var cut_from := a
		var cut_to := b + 1
		var cross := poly[a].lerp(poly[b + 1], 0.5)
		var found := false
		for i in range(a - 1, maxi(a - 30, -1), -1):
			for j in range(b + 1, mini(b + 30, m - 1)):
				var hit = Geometry2D.segment_intersects_segment(Vector2(poly[i].x, poly[i].z), Vector2(poly[i + 1].x, poly[i + 1].z), Vector2(poly[j].x, poly[j].z), Vector2(poly[j + 1].x, poly[j + 1].z))
				if hit != null:
					cut_from = i + 1
					cut_to = j
					cross = Vector3(hit.x, lerpf(poly[i].y, poly[j + 1].y, 0.5), hit.y)
					found = true
					break
			if found:
				break
		var tw := (toward[maxi(cut_from - 1, 0)] + toward[mini(cut_to + 1, m - 1)]).normalized()
		for k in range(cut_to, cut_from - 1, -1):
			poly.remove_at(k)
			toward.remove_at(k)
		poly.insert(cut_from, cross)
		toward.insert(cut_from, tw)
		changed = true
	return changed


## How many tiles `_lay_poly` lays along a line (one random pick each).
func _tile_count(poly: PackedVector3Array, family: String, heads: Array[String], tails: Array[String]) -> int:
	var total := 0.0
	for k in range(1, poly.size()):
		total += Vector2(poly[k].x - poly[k - 1].x, poly[k].z - poly[k - 1].z).length()
	var fixed := 0.0
	for h in heads + tails:
		fixed += FurnitureCatalog.TILE[h]
	var count := roundi((total - fixed) / FurnitureCatalog.TILE[family])
	if count < 1:
		if poly.size() < 2 or total < 6.0:
			return 0
		count = 1
	return count + heads.size() + tails.size()


func _lay_poly(poly: PackedVector3Array, toward: PackedVector3Array, family: String, heads: Array[String], tails: Array[String], grass: bool) -> int:
	var m := poly.size()
	if m < 2:
		return 0
	var arc := PackedFloat32Array()
	arc.resize(m)
	arc[0] = 0.0
	for k in range(1, m):
		arc[k] = arc[k - 1] + Vector2(poly[k].x - poly[k - 1].x, poly[k].z - poly[k - 1].z).length()
	var total := arc[m - 1]
	var fixed := 0.0
	for h in heads + tails:
		fixed += FurnitureCatalog.TILE[h]
	var tile: float = FurnitureCatalog.TILE[family]
	var count := roundi((total - fixed) / tile)
	if count < 1:
		if total < 6.0:
			return 0
		count = 1
	var scale := (total - fixed) / (count * tile)
	var plan: Array = []
	for h in heads:
		plan.append([h, FurnitureCatalog.TILE[h]])
	for c in count:
		plan.append([family, tile * scale])
	for t in tails:
		plan.append([t, FurnitureCatalog.TILE[t]])
	var u := 0.0
	var seg := 0
	var specs: Array = []
	for entry: Array in plan:
		var u1: float = u + float(entry[1])
		var a := _poly_at(poly, toward, arc, u)
		var b := _poly_at(poly, toward, arc, u1)
		var asset: String = entry[0]
		var variants: Array = FurnitureCatalog.VARIANTS.get(asset, [asset])
		asset = variants[_rng.randi() % variants.size()]
		var nominal: float = FurnitureCatalog.TILE[entry[0]]
		specs.append([asset, entry[0], a[0], b[0], (a[1] + b[1]).normalized(), nominal])
		u = u1
	_place_pieces(specs, grass)
	return specs.size()


func _poly_at(poly: PackedVector3Array, toward: PackedVector3Array, arc: PackedFloat32Array, u: float) -> Array:
	var m := poly.size()
	var lo := 0
	var hi := m - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if arc[mid] <= u:
			lo = mid
		else:
			hi = mid
	var f := clampf((u - arc[lo]) / maxf(arc[hi] - arc[lo], 0.0001), 0.0, 1.0)
	return [poly[lo].lerp(poly[hi], f), toward[lo].lerp(toward[hi], f).normalized()]


func _place_pieces(specs: Array, grass: bool) -> void:
	var flat := PackedVector2Array()
	for sp: Array in specs:
		var p0: Vector3 = sp[2]
		var p1: Vector3 = sp[3]
		var tw: Vector3 = sp[4]
		var depth: float = FurnitureCatalog.DEPTH.get(sp[1], 0.5)
		for q in [p0, p1, (p0 + p1) * 0.5, p0 - tw * depth, p1 - tw * depth]:
			flat.append(Vector2(q.x, q.z))
	var ys := ground(flat)
	var run: Array = []
	for k in specs.size():
		var sp: Array = specs[k]
		var p0: Vector3 = sp[2]
		var p1: Vector3 = sp[3]
		var tw: Vector3 = sp[4]
		var y0 := ys[k * 5]
		var y1 := ys[k * 5 + 1]
		var low := minf(0.0, ys[k * 5 + 2] - (y0 + y1) * 0.5)
		low = minf(low, ys[k * 5 + 3] - y0)
		low = minf(low, ys[k * 5 + 4] - y1)
		var o := Vector3(p0.x, y0 + low - SINK, p0.z)
		var x_full := Vector3(p1.x - p0.x, y1 - y0, p1.z - p0.z)
		var xh := Vector3(x_full.x, 0.0, x_full.z).normalized()
		var z := xh.cross(Vector3.UP)
		if z.dot(tw) < 0.0:
			z = -z
		var nominal: float = sp[5]
		var xf := Transform3D(Basis(x_full / nominal, Vector3.UP, z), o)
		var fam: String = sp[1]
		_add(sp[0], _class_of(fam), xf, fam, grass)
		run.append(items[items.size() - 1])
	_trim_joints(run)
	runs.append(run)


## Works out each tile's joint trim (see `items`), so neighbours meet on a shared
## section on the back face as well as the front, and at one height.
func _trim_joints(run: Array) -> void:
	var trims: Array[Vector4] = []
	trims.resize(run.size())
	trims.fill(Vector4.ZERO)
	for k in run.size() - 1:
		var a: Transform3D = run[k][2]
		var b: Transform3D = run[k + 1][2]
		var la: float = FurnitureCatalog.TILE[run[k][3]]
		var xa := Vector3(a.basis.x.x, 0.0, a.basis.x.z)
		var xb := Vector3(b.basis.x.x, 0.0, b.basis.x.z)
		var cos1 := 1.0 + a.basis.z.dot(b.basis.z)
		# Past 120 degrees a mitre would run away; leave the tiles square.
		if cos1 > 0.5:
			var mitre := (a.basis.z + b.basis.z) / cos1
			trims[k].y = mitre.dot(xa) / xa.length_squared()
			trims[k + 1].x = mitre.dot(xb) / xb.length_squared()
		var end_a := a.origin.y + a.basis.x.y * la
		var joint := minf(end_a, b.origin.y)
		trims[k].w = joint - end_a
		trims[k + 1].z = joint - b.origin.y
	for k in run.size():
		(run[k] as Array).append(trims[k])


func _class_of(family: String) -> String:
	if family.begins_with("armco"):
		return "armco"
	if family.begins_with("tyre"):
		return "tyres"
	if family.begins_with("concrete"):
		return "barrier"
	if family.contains("board"):
		return "board"
	if FurnitureCatalog.kind(family) in ["pit_building", "grandstand", "pit_wall", "start_gantry", "paddock"]:
		return "building"
	if family == "floodlight":
		return "tower"
	return "prop"


func _add(asset: String, cls: String, xf: Transform3D, family: String, grass: bool) -> void:
	items.append([asset, cls, xf, family, grass])


func _prop_span(s_from: float, s_to: float, sd: int, lateral: float) -> Transform3D:
	var a := frame_at(s_from if sd < 0 else s_to)
	var b := frame_at(s_to if sd < 0 else s_from)
	var p0: Vector3 = a[0] + (a[2] as Vector3) * float(sd) * lateral
	var p1: Vector3 = b[0] + (b[2] as Vector3) * float(sd) * lateral
	var x := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
	var len := x.length()
	x /= len
	var z := x.cross(Vector3.UP)
	var tw := -(a[2] as Vector3) * float(sd)
	if z.dot(tw) < 0.0:
		z = -z
	return Transform3D(Basis(x, Vector3.UP, z), p0)


func _seat(xf: Transform3D, size: Vector3, sink: float) -> Transform3D:
	var flat := PackedVector2Array()
	for fx in [0.0, 0.5, 1.0]:
		for fz in [0.0, 0.5, 1.0]:
			var q := xf * Vector3(size.x * fx, 0.0, -size.z * fz)
			flat.append(Vector2(q.x, q.z))
	var ys := ground(flat)
	var lo := INF
	for y in ys:
		lo = minf(lo, y)
	xf.origin.y = lo - sink
	return xf


## The difference between the highest and lowest ground under a footprint.
func _relief(xf: Transform3D, size: Vector3) -> float:
	var flat := PackedVector2Array()
	for fx in [0.0, 0.5, 1.0]:
		for fz in [0.0, 0.5, 1.0]:
			var q := xf * Vector3(size.x * fx, 0.0, -size.z * fz)
			flat.append(Vector2(q.x, q.z))
	var lo := INF
	var hi := -INF
	for y in ground(flat):
		lo = minf(lo, y)
		hi = maxf(hi, y)
	return hi - lo


func _seat_centre(xf: Transform3D, radius: float, sink: float) -> Transform3D:
	var flat := PackedVector2Array()
	for k in 5:
		var off := Vector3.ZERO if k == 0 else Vector3(cos(k * PI * 0.5), 0.0, sin(k * PI * 0.5)) * radius
		var q := xf.origin + off
		flat.append(Vector2(q.x, q.z))
	var ys := ground(flat)
	var lo := INF
	for y in ys:
		lo = minf(lo, y)
	xf.origin.y = lo - sink
	return xf


func _barrier_d(i: int, sd: int) -> float:
	return (line_d[sd] as PackedFloat32Array)[posmod(i, n)]


func _barrier_back(i: int, sd: int) -> float:
	var d := _barrier_d(i, sd)
	if d < 0.0:
		return -1.0
	var k: int = (line_kind[sd] as PackedByteArray)[posmod(i, n)]
	match k:
		Kind.TYRE:
			return d + 1.4
		Kind.FENCE:
			return d + 1.8
		Kind.CONCRETE:
			return d + 0.6
	return d + 0.35


func _free_behind(i: int, sd: int, from: float, depth: float, along: float) -> bool:
	var f := frame_at(s_at[posmod(i, n)])
	for t in [0.0, 0.5, 1.0]:
		for dd in [0.0, depth * 0.5, depth]:
			var q: Vector3 = f[0] + (f[1] as Vector3) * (t - 0.5) * along + (f[2] as Vector3) * float(sd) * (from + dd)
			if _violation(Vector2(q.x, q.z)) > -0.5:
				return false
	return true


func _venue(size: String) -> Dictionary:
	var v: Dictionary = FurnitureCatalog.VENUES[size]
	var stands := []
	for k in int(v["grandstands"]):
		stands.append(v["grandstand"])
	return {"pit_building": v["pit_building"], "pit_wall": v["pit_wall"], "pit_wall_length": v["pit_wall_length"],
		"paddock": v["paddock"], "stands": stands, "stand_length": v["grandstand_length"]}


## Whether a model exists (the S and M venue models come with FurnitureCatalog.VENUES).
static func _known(asset: String) -> bool:
	return FurnitureCatalog.BOXES.has(asset)


func _complex() -> void:
	var g := frame_at(0.0)
	var gxf := Transform3D(Basis(g[1], Vector3.UP, (g[1] as Vector3).cross(Vector3.UP)), g[0])
	gxf = _seat_centre(gxf, 1.0, 0.02)
	_add("start_gantry", "building", gxf, "start_gantry", false)
	if pad.size() < 10:
		_start_stands()
		return
	var ps := int(pit_side)
	var wall: float = pad[5]
	var c := _pit_centre()
	var wall_len: float = venue["pit_wall_length"]
	var wh := wall_len * 0.5
	var edge := -(c - wh) if ps < 0 else c + wh
	var shift := roundf(edge / PIT_WALL_PITCH) * PIT_WALL_PITCH - edge
	if edge < 0.0 or edge > wall_len:
		shift = 0.0
	var wc := c - shift if ps < 0 else c + shift
	var pw := _prop_span(wc - wh, wc + wh, ps, wall)
	pw = _seat(pw, Vector3(wall_len, 0.0, 2.5), 0.03)
	if _known(venue["pit_wall"]):
		_add(venue["pit_wall"], "stand", pw, venue["pit_wall"], false)
	var open_from: float = pad[13] + PIT_NOSE_GAP if pad.size() >= 20 else pad[1] + PIT_WALL_OPEN
	var open_to: float = pad[16] - PIT_NOSE_GAP if pad.size() >= 20 else pad[4] - PIT_WALL_OPEN
	_wall_segment(open_from, wc - wh, ps, wall)
	_wall_segment(wc + wh, open_to, ps, wall)
	var pb := _prop_span(c - pit_half, c + pit_half, ps, pad[7])
	pb = _seat(pb, Vector3(pit_half * 2.0, 0.0, PIT_DEPTH), 0.05)
	if _known(venue["pit_building"]):
		_add(venue["pit_building"], "building", pb, venue["pit_building"], false)
	if _has_paddock():
		# Keep the flags on the hospitality side of the service road.
		for k in 3:
			_flag(pb * Vector3(1.5 + k * 3.0, 0.0, -(PIT_DEPTH + 14.5)))
		_add(venue["paddock"], "stand", pb * Transform3D(Basis(), Vector3(0.0, 0.0, -PIT_DEPTH)), venue["paddock"], false)
	var far := -ps
	if pad[9] > 0.0:
		_grandstands(far, venue["stands"], venue["stand_length"])
	for k in 3:
		var s: float = c + pit_half + (PADDOCK_RETURN if _has_paddock() else 0.0) + 5.0 + k * 5.5
		var f := frame_at(s)
		var lat: float = pad[7] + 2.5
		_flag(f[0] + (f[2] as Vector3) * float(ps) * lat)
	for s in [c - pit_half - 2.0, c + pit_half + 2.0]:
		var f := frame_at(s)
		var q: Vector3 = f[0] + (f[2] as Vector3) * float(ps) * (pad[8] + 8.0)
		_tower(q, -(f[2] as Vector3) * float(ps))
	probe_boxes.append(_probe_box(c, float(ps) * (wall + pad[7] + 1.5) * 0.5, Vector3(pit_half * 2.0 + 6.0, 12.0, pad[7] - wall + 0.5)))


## Grandstands facing the start/finish line from across the track: two either side of
## the gantry's leg, or one just before the line. A drawn track with a long straight gets
## the covered main stand instead (the built-in circuit keeps its pair).
func _grandstands(sd: int, stands: Array, stand_len: float) -> bool:
	if track.custom and straight_to - straight_from >= MAIN_STAND_STRAIGHT and _known("grandstand_large"):
		stands = ["grandstand_large"]
		stand_len = MAIN_STAND_LENGTH
	var half := stand_len * 0.5
	var centres: Array = [-(half + STAND_GAP), half + STAND_GAP] if stands.size() >= 2 else [-(half + STAND_GAP)]
	if stands.size() == 1 and stand_len > 50.0:
		centres = [0.0]
	var reach: float = absf(centres[0]) + half - 1.6
	var stand_front := 0.0
	var k0 := index_at(-reach)
	for k in posmod(index_at(reach) - k0, n) + 1:
		stand_front = maxf(stand_front, _barrier_back(k0 + k, sd))
	stand_front += WALK
	for j in centres.size():
		var centre: float = centres[j]
		var asset: String = stands[mini(j, stands.size() - 1)]
		if not _known(asset):
			continue
		var st := _prop_span(centre - half - 1.4, centre + half + 1.4, sd, stand_front)
		st.origin += st.basis.x * 1.4
		# Without a level paddock a flyover approach can run right up to
		# the grid. Try the other side before burying the front rows.
		var footprint := Vector3(stand_len, 0.0, STAND_DEPTH)
		if pad.size() < 10 and _relief(st, footprint) > 0.9:
			return false
		st = _seat(st, footprint, 0.05)
		_add(asset, "stand", st, asset, false)
	for k in 4:
		var s := -reach - 4.0 - k * 5.5
		var f := frame_at(s)
		var lat := _barrier_back(index_at(s), sd) + 2.2
		_flag(f[0] + (f[2] as Vector3) * float(sd) * lat)
	for s in [-reach - 4.0, reach + 4.0]:
		var f := frame_at(s)
		var q: Vector3 = f[0] + (f[2] as Vector3) * float(sd) * (stand_front + STAND_DEPTH + 3.0)
		_tower(q, -(f[2] as Vector3) * float(sd))
	probe_boxes.append(_probe_box(0.0, float(sd) * (stand_front + 9.0), Vector3(reach * 2.0 - 2.0, 20.0, 20.0)))
	return true


## A track with no room for a pit lane still gets a grandstand at the line, on whichever
## side has room behind the barrier.
func _start_stands() -> void:
	var i0 := index_at(-(FurnitureCatalog.VENUES["S"]["grandstand_length"] * 0.5 + STAND_GAP))
	for sd in [1, -1]:
		var back := _barrier_back(i0, sd)
		if back < 0.0:
			continue
		if _free_behind(i0, sd, back + WALK, STAND_DEPTH + 6.0, FurnitureCatalog.VENUES["S"]["grandstand_length"] + 6.0):
			if _grandstands(sd, ["grandstand_small"], FurnitureCatalog.VENUES["S"]["grandstand_length"]):
				return


func _probe_box(s: float, lateral: float, size: Vector3) -> Array:
	var f := frame_at(s)
	var tan := Vector3((f[1] as Vector3).x, 0.0, (f[1] as Vector3).z).normalized()
	var p: Vector3 = f[0] + (f[2] as Vector3) * lateral
	p.y = track.surface_height(p.x, p.z) + size.y * 0.5 - 1.0
	return [Transform3D(Basis(tan, Vector3.UP, tan.cross(Vector3.UP)), p), size]


func _wall_segment(s_from: float, s_to: float, sd: int, lateral: float) -> void:
	if s_to - s_from < 4.0:
		return
	var poly := PackedVector3Array()
	var toward := PackedVector3Array()
	var steps := maxi(2, ceili((s_to - s_from) / 2.0))
	for k in steps + 1:
		var s := lerpf(s_from, s_to, float(k) / steps)
		var f := frame_at(s)
		poly.append(f[0] + (f[2] as Vector3) * float(sd) * lateral)
		toward.append(-(f[2] as Vector3) * float(sd))
	if sd > 0:
		poly.reverse()
		toward.reverse()
	var none: Array[String] = []
	_lay_poly(poly, toward, "concrete_fence", none, none, false)


func _flag(q: Vector3) -> void:
	var x := WIND.normalized()
	var xf := Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), q)
	xf = _seat_centre(xf, 0.35, 0.05)
	_add("flag_pole", "prop", xf, "flag_pole", false)


func _tower(q: Vector3, toward: Vector3) -> void:
	var z := Vector3(toward.x, 0.0, toward.z).normalized()
	var x := Vector3.UP.cross(z)
	var xf := Transform3D(Basis(x, Vector3.UP, z), q)
	xf = _seat_centre(xf, 1.0, 0.1)
	_add("floodlight", "tower", xf, "floodlight", false)


func _near_complex(s: float, margin: float) -> bool:
	if pad.size() < 10:
		return absf(s) < margin
	return s > pad[1] - margin and s < pad[4] + margin


func _marshal_posts() -> void:
	var count := maxi(4, roundi(length() / MARSHAL_SPACING))
	for k in count:
		var s0 := length() * (k + 0.5) / count
		var placed := false
		for tries in 16:
			var s := s0 + (tries / 2) * 6.0 * (1.0 if tries % 2 == 0 else -1.0)
			var i := index_at(s)
			if _near_complex(s_rel(i), 30.0):
				continue
			var sd := zone_side[i] if zone_side[i] != 0 else (1 if (k % 2) == 0 else -1)
			for side_try in [sd, -sd]:
				var back := _barrier_back(i, side_try)
				if back < 0.0:
					continue
				var from := back + 1.2
				if not _free_behind(i, side_try, from, 4.2, 5.6):
					continue
				var xf := _prop_span(s_at[i] - 1.9, s_at[i] + 1.9, side_try, from)
				# Not across a cutting's edge or a retaining wall.
				if _relief(xf, Vector3(4.2, 0.0, 3.8)) > POST_RELIEF:
					continue
				xf = _seat(xf, Vector3(4.2, 0.0, 3.8), 0.05)
				_add("marshal_post", "prop", xf, "marshal_post", false)
				marshal_panels.append([s_at[i], xf, null])
				placed = true
				break
			if placed:
				break


func behind_barriers(q: Vector3) -> float:
	var worst := INF
	var cx := floori(q.x / 32.0)
	var cz := floori(q.z / 32.0)
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var key := Vector2i(cx + dx, cz + dz)
			if not _grid.has(key):
				continue
			for j: int in _grid[key]:
				var rel := Vector2(q.x - pts[j].x, q.z - pts[j].z)
				var sd := 1 if rel.dot(Vector2(sides[j].x, sides[j].z)) >= 0.0 else -1
				var back := _barrier_back(j, sd)
				if back < 0.0:
					back = NO_BARRIER_CLEAR
				worst = minf(worst, rel.length() - back)
	return worst


func _floodlights() -> void:
	var centre := Vector3.ZERO
	for p in pts:
		centre += p
	centre /= float(n)
	var count := maxi(3, roundi(length() / FLOODLIGHT_SPACING))
	for k in count:
		var s0 := length() * (k + 0.25) / count
		var placed := false
		for inner in [false, true]:
			for tries in 24:
				var s := s0 + (tries / 2) * 7.0 * (1.0 if tries % 2 == 0 else -1.0)
				var i := index_at(s)
				if _near_complex(s_rel(i), 40.0):
					continue
				var sd := 1 if (pts[i] + sides[i] - centre).length() > (pts[i] - sides[i] - centre).length() else -1
				if inner:
					sd = -sd
				var back := _barrier_back(i, sd)
				if back < 0.0:
					continue
				var from := back + FLOODLIGHT_SETBACK
				if not _free_behind(i, sd, from - 1.5, 4.0, 4.0):
					continue
				var f := frame_at(s_at[i])
				var q: Vector3 = f[0] + (f[2] as Vector3) * float(sd) * from
				if behind_barriers(q) < FLOODLIGHT_CLEAR:
					continue
				_tower(q, -(f[2] as Vector3) * float(sd))
				placed = true
				break
			if placed:
				break


func _sponsor_boards() -> void:
	for sd in [-1, 1]:
		var kinds: PackedByteArray = line_kind[sd]
		var s := 30.0
		while s < length() - 30.0:
			var i := index_at(s)
			var ok := not _near_complex(s_rel(i), 20.0)
			for k in range(-2, 3 * SPONSOR_SAMPLES + 3):
				var j := posmod(i + k, n)
				if absf(track.curvature[j]) > SPONSOR_CURVATURE or kinds[j] == Kind.NONE or kinds[j] == Kind.FENCE:
					ok = false
					break
				# A rigid six-metre panel can't follow the barrier as it
				# curves away from the road at a flyover approach.
				if track.structures != null:
					var blend := track.structures.flyover_blend[j]
					if blend > 0.0 and blend < 1.0:
						ok = false
						break
			if ok:
				_sponsor_strip(i, sd)
				s += SPONSOR_SPACING
			else:
				s += 8.0


func _sponsor_strip(i: int, sd: int) -> void:
	# Share endpoints so the three panels follow the barrier as it flares
	# around runoff. Local +Z is the printed side, so reverse each right panel.
	var flat := PackedVector2Array()
	for k in 4:
		var j := (i + k * SPONSOR_SAMPLES) % n
		flat.append(_at(j, sd, _barrier_d(j, sd) - SPONSOR_CLEARANCE))
	var ys := ground(flat)
	var brand := _rng.randi() % 6
	var points := PackedVector3Array()
	for k in flat.size():
		points.append(Vector3(flat[k].x, ys[k] - SINK, flat[k].y))
	for b in 3:
		var a := points[b] if sd < 0 else points[b + 1]
		var end := points[b + 1] if sd < 0 else points[b]
		var x := (end - a) / 6.0
		var z := x.cross(Vector3.UP).normalized()
		# Shorten the freestanding model's rear braces into wall mounts.
		var xf := Transform3D(Basis(x, Vector3.UP, z * 0.25), a)
		_add("sponsor_board_%d" % ((brand + b) % 6 + 1), "board", xf, "sponsor_board", false)


func _braking_boards(line: RacingLine) -> void:
	var v := line.line_v
	var apexes := line.apexes
	for ai in apexes.size():
		var a := apexes[ai]
		var prev := apexes[posmod(ai - 1, apexes.size())]
		var b := a
		var guard := 0
		while guard < n / 2 and v[posmod(b - 1, n)] >= v[posmod(b, n)] - 0.05:
			b -= 1
			guard += 1
		var drop := v[posmod(b, n)] - v[a]
		var sign_a := signf(track.curvature[a])
		var turn_in := a
		while a - turn_in < n / 4 and signf(track.curvature[posmod(turn_in - 1, n)]) == sign_a and absf(track.curvature[posmod(turn_in - 1, n)]) > CORNER_CURVATURE:
			turn_in -= 1
		var sd := 1 if sign_a > 0.0 else -1
		if ai < 16:
			_turn_board("corner_board_%02d" % (ai + 1), posmod(turn_in, n), prev, sd)
		if drop < 35.0 / 3.6:
			continue
		var s_ref := s_at[posmod(turn_in, n)]
		var room := s_ref - s_at[posmod(prev, n)]
		if room <= 0.0:
			room += length()
		for dist in [100.0, 200.0, 300.0]:
			if dist > room - 50.0:
				continue
			var i := index_at(s_ref - dist)
			var straight_ok := true
			for k in range(-3, 4):
				if absf(track.curvature[posmod(i + k, n)]) > 1.0 / 200.0:
					straight_ok = false
			if straight_ok:
				# Try the other verge at the same distance if this one is blocked.
				var asset := "braking_board_%d" % int(dist)
				if not _try_board(asset, i, sd):
					_try_board(asset, i, -sd)


func _turn_board(asset: String, turn_in: int, prev: int, sd: int) -> void:
	# Try the usual position, then any remaining verge before turn-in.
	for lead in range(TURN_BOARD_LEAD, 0, -1):
		if _try_board(asset, posmod(turn_in - lead, n), sd):
			return
	# A crossing may cover that entire stretch. Look earlier on the approach.
	var i := posmod(turn_in - TURN_BOARD_LEAD - 1, n)
	while i != prev and fposmod(s_at[turn_in] - s_at[i], length()) <= TURN_BOARD_LIMIT:
		if _try_board(asset, i, sd):
			return
		i = posmod(i - 1, n)


func _try_board(asset: String, i: int, sd: int) -> bool:
	# Clear the start line before looking up the verge at the final sample.
	if absf(s_rel(i)) < 3.0:
		i = posmod(i + 3, n)
	if track.structures != null and (track.structures.keep_clear[sd] as PackedByteArray)[i] == 1:
		return false
	var d := _barrier_d(i, sd)
	var lat := _edge(i) + 2.5
	if zone_side[i] == sd and zone_kind[i] != 0:
		lat = (req[sd] as PackedFloat32Array)[i] - ZONE_MARGIN + 0.8
	if d > 0.0:
		lat = minf(lat, d - 0.9)
	lat = maxf(lat, RaceTrack.HALF_WIDTH + 1.0)
	var f := frame_at(s_at[i])
	var p: Vector3 = f[0] + (f[2] as Vector3) * float(sd) * lat
	var xf := Transform3D(Basis(f[1], Vector3.UP, (f[1] as Vector3).cross(Vector3.UP)), p)
	xf = _seat_centre(xf, 0.5, 0.04)
	# The terrain under a runoff area can belong to a different stretch of
	# road. Find the nearest road after seating, without a hint from the turn.
	var j := track.nearest(xf.origin, -1)
	var offset := track.lateral_offset(xf.origin, j)
	var edge := _edge(j)
	if offset * pit_side > 0.0:
		edge = maxf(edge, paved_outer(s_rel(j)))
	if absf(offset) < edge + BOARD_HALF_WIDTH + ROAD_CLEAR:
		return false
	board_items.append([asset, "board", xf, "", false])
	return true


func _on_road(it: Array) -> bool:
	var xf: Transform3D = it[2]
	var hint := -1
	for box: Array in FurnitureCatalog.boxes(it[3]):
		var pos: Vector3 = box[0]
		var size: Vector3 = box[1]
		for fx in [0.0, 0.5, 1.0]:
			for fz in [0.0, 0.5, 1.0]:
				var q := xf * (pos + Vector3(size.x * fx, 0.0, size.z * fz))
				hint = track.nearest(q, hint)
				if absf(track.lateral_offset(q, hint)) < RaceTrack.HALF_WIDTH + ROAD_CLEAR or _on_pit_road(q, hint):
					return true
	return false


func _build_collision(pacer: BuildPacer = null) -> void:
	var kept: Array = []
	for it: Array in items:
		if pacer != null and pacer.due():
			await pacer.frame()
		if _on_road(it):
			push_warning("furniture: %s would stand on the road, skipped" % it[0])
		else:
			kept.append(it)
	items = kept
	_body = StaticBody3D.new()
	_body.name = "Walls"
	_body.collision_layer = Car.WALL_LAYER
	_body.collision_mask = 0
	var mat := PhysicsMaterial.new()
	mat.friction = WALL_FRICTION
	_body.physics_material_override = mat
	var count := 0
	for it: Array in items:
		if pacer != null and pacer.due():
			await pacer.frame()
		var fam: String = it[3]
		for box: Array in FurnitureCatalog.boxes(fam):
			var xf: Transform3D = it[2]
			var pos: Vector3 = box[0]
			var size: Vector3 = box[1]
			var centre := xf * (pos + size * 0.5)
			var x := xf.basis.x
			var sx := x.length()
			var bx := x / sx
			var bz := xf.basis.z.normalized()
			var by := bz.cross(bx).normalized()
			bz = bx.cross(by)
			var shape := BoxShape3D.new()
			shape.size = Vector3(size.x * sx, size.y, size.z)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.transform = Transform3D(Basis(bx, by, bz), centre)
			_body.add_child(cs)
			count += 1
	# Added once its shapes are in: adding ~900 shapes to a body already in the tree costs
	# a physics-server update each (219 -> 46 ms for the circuit).
	add_child(_body)
	if OS.get_environment("FURNITURE_LOG") == "1":
		print("furniture: %d items, %d collision boxes" % [items.size(), count])


func _build_garages() -> void:
	for it: Array in items:
		if FurnitureCatalog.kind(it[3]) == "pit_building":
			garages = PitGarages.new()
			garages.name = "Garages"
			add_child(garages)
			garages.setup(it[2], FurnitureCatalog.garage_count(it[3]))
			return


func _render(list: Array, root: Node3D, pacer: BuildPacer = null) -> void:
	var groups := {}
	var trims := {}
	var flag_index := 0
	# Keep cosmetic choices independent of the seeded track layout.
	var flag_rng := RandomNumberGenerator.new()
	for it: Array in list:
		var xf: Transform3D = it[2]
		# Pick prints in placement order. Restarting at each culling cell
		# means short rows of poles never reach the GT3 RS in the atlas.
		if it[0] == "flag_pole":
			var cloth: Mesh = FurnitureCatalog.asset("flag_pole").get("flag_cloth")
			if cloth != null:
				var flag := _special(root, cloth, xf, 500.0)
				InstanceParam.put(flag, "flag_rect", flag_rect(flag_index, flag_rng))
			flag_index += 1
		var cell := Vector2i(floori(xf.origin.x / CELL), floori(xf.origin.z / CELL))
		var key := "%s|%s|%d|%d" % [it[0], it[1], cell.x, cell.y]
		var trim := Color(0, 0, 0, 0)
		if it.size() > 5:
			# As the shader wants it: the value at the start and its change per metre.
			var t: Vector4 = it[5]
			var tile: float = FurnitureCatalog.TILE[it[3]]
			trim = Color(t.x, (t.y - t.x) / tile, t.z, (t.w - t.z) / tile)
		if not groups.has(key):
			groups[key] = []
			trims[key] = []
		(groups[key] as Array).append(xf)
		(trims[key] as Array).append(trim)
		if it[4]:
			var gkey := "%s|grass|%d|%d" % [it[0], cell.x, cell.y]
			if not groups.has(gkey):
				groups[gkey] = []
				trims[gkey] = []
			(groups[gkey] as Array).append(xf)
			(trims[gkey] as Array).append(trim)
	for key: String in groups:
		if pacer != null and pacer.due():
			await pacer.frame()
		var parts := key.split("|")
		var asset := parts[0]
		var cls := parts[1]
		var xfs: Array = groups[key]
		if cls == "grass":
			var gm: Mesh = FurnitureCatalog.asset(asset).get("grass")
			if gm != null:
				_mmi(root, gm, xfs, 0.0, LOD_CLASS["grass"][0], INF, false, false, false, trims[key])
			continue
		var spec: Array = LOD_CLASS[cls]
		var begin := 0.0
		var proxy: Mesh = FurnitureCatalog.lod(asset, 1) if cls in SHADOW_PROXY else null
		# Only the web build casts the boxes' shadow (Graphics.WEB_SHADOWS).
		var boxes: Mesh = FurnitureCatalog.shadow_mesh(asset) if Graphics.settings.get("shadow_stand_ins", false) else null
		for l in FurnitureCatalog.LODS:
			var mesh := FurnitureCatalog.lod(asset, l)
			var end: float = spec[l]
			if mesh != null:
				var proxied: bool = (l == 0 and proxy != null and spec[3][0]) or boxes != null
				_mmi(root, mesh, xfs, begin, end, spec[2], spec[3][l] and not proxied, not proxied, false, trims[key])
				if proxied and boxes == null:
					_mmi(root, proxy, xfs, begin, end, spec[2], true, true, true, trims[key])
			begin = end
		if boxes != null:
			_mmi(root, boxes, xfs, 0.0, begin, spec[2], true, true, true)
		_specials(asset, xfs, root)


func _mmi(root: Node3D, mesh: Mesh, xfs: Array, begin: float, end: float, cap: float, shadow: bool, can_shadow: bool, shadow_only := false, trims: Array = []) -> void:
	FurnitureMaterials.fix_mesh(mesh)
	var trimmed := false
	for t: Color in trims:
		trimmed = trimmed or t != Color(0, 0, 0, 0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = trimmed
	# The Compatibility renderer (the web build) reads COLOR as zero from a
	# multimesh with custom data but no colours, which blacks out the barriers;
	# white instance colours leave the mesh's vertex colours as they are.
	var white := trimmed and RenderingServer.get_current_rendering_method() == "gl_compatibility"
	mm.use_colors = white
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
		if trimmed:
			mm.set_instance_custom_data(k, trims[k])
		if white:
			mm.set_instance_color(k, Color.WHITE)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.set_meta("gfx_lod", [begin, end, cap, shadow, can_shadow, shadow_only])
	_apply_lod(mi)
	root.add_child(mi)


func _apply_lod(mi: GeometryInstance3D) -> void:
	var m: Array = mi.get_meta("gfx_lod")
	var begin := Graphics.scaled_range(m[0], m[2])
	var end := Graphics.scaled_range(m[1], m[2])
	_fade_range(mi, begin, end)
	var shadow: bool = m[3] or (m[4] and Graphics.settings.furniture_shadows_all)
	if m.size() > 5 and m[5]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = shadow
		return
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _fade_range(mi: GeometryInstance3D, begin: float, end: float) -> void:
	if not Graphics.settings.lod_fade:
		mi.visibility_range_begin = begin
		mi.visibility_range_begin_margin = 4.0 if begin > 0.0 else 0.0
		mi.visibility_range_end = end
		mi.visibility_range_end_margin = 4.0 if end > 0.0 else 0.0
		# Only clear a fade set before: each instance given a parameter takes a
		# slot, and WebGL has room for a few hundred.
		if mi.get_instance_shader_parameter("lod_fade") != null:
			mi.set_instance_shader_parameter("lod_fade", Vector4.ZERO)
		return
	var bm := maxf(begin * LOD_FADE, LOD_FADE_MIN) if begin > 0.0 else 0.0
	var em := maxf(end * LOD_FADE, LOD_FADE_MIN) if end > 0.0 else 0.0
	var slack := mi.get_aabb().size.length() * 0.5
	mi.visibility_range_begin = maxf(begin - bm - slack, 0.0) if begin > 0.0 else 0.0
	mi.visibility_range_begin_margin = 0.0
	mi.visibility_range_end = end + em + slack if end > 0.0 else 0.0
	mi.visibility_range_end_margin = 0.0
	# Compatibility shaders treat lod_fade as a constant; setting it would
	# still take one of WebGL's few instance slots.
	if not InstanceParam.compat():
		mi.set_instance_shader_parameter("lod_fade", Vector4(begin, end, bm, em))


## Close-up foliage lives only in the desktop project. Keep prepared batches
## across graphics changes so a second switch never rebuilds the forest.
func apply_groves(shade: Image = null) -> void:
	if woodland_material == null:
		return
	var active := Graphics.realistic()
	if bank_cards != null:
		bank_cards.visible = not active
	if active and _groves == null:
		_groves = load("res://tools/woodland/groves.gd").new()
		_groves.plant(self, shade)
		_groves.set_wet(_wet)
	if _groves != null:
		_groves.activate(active)


func apply_graphics() -> void:
	apply_groves()
	FurnitureMaterials.apply_graphics()
	for root: Node3D in [_visual_root, _board_root]:
		if root == null:
			continue
		for n in root.get_children():
			if n.has_meta("gfx_lod"):
				_apply_lod(n as GeometryInstance3D)


func _specials(asset: String, xfs: Array, root: Node3D) -> void:
	var a := FurnitureCatalog.asset(FurnitureCatalog.kind(asset))
	match FurnitureCatalog.kind(asset):
		"start_gantry":
			for xf: Transform3D in xfs:
				for k in 5:
					var mesh: Mesh = a.get("start_light_%d" % (k + 1))
					if mesh == null:
						continue
					var mi := _special(root, mesh, xf, 600.0)
					mi.material_override = FurnitureMaterials.lamp_material(mesh.surface_get_material(0))
					InstanceParam.put(mi, "lamp_color", LIGHT_RED)
					InstanceParam.put(mi, "lamp_energy", 0.0)
					start_lights.append(mi)
		"marshal_post":
			var mesh: Mesh = a.get("marshal_light_panel")
			for xf: Transform3D in xfs:
				for m: Array in marshal_panels:
					if (m[1] as Transform3D).origin.is_equal_approx(xf.origin) and mesh != null:
						var mi := _special(root, mesh, xf, 400.0)
						mi.material_override = FurnitureMaterials.panel_material(mesh)
						InstanceParam.put(mi, "lamp_color", PANEL_GREEN)
						InstanceParam.put(mi, "lamp_energy", 2.0)
						m[2] = mi
						var spill := OmniLight3D.new()
						spill.position = mesh.get_aabb().get_center()
						spill.omni_range = 3.2
						spill.omni_attenuation = 1.4
						spill.light_color = PANEL_GREEN
						spill.light_specular = 0.6
						spill.visible = false
						mi.add_child(spill)
						panel_spills.append(spill)
						var num: Mesh = a.get("num_%d" % (marshal_panels.find(m) % 8 + 1))
						if num != null:
							_special(root, num, xf, 200.0)
		"pit_building":
			var door: Mesh = a.get("door")
			if door != null and garages != null:
				var bay: Mesh = a.get("bay")
				garages.add_visuals(root, func() -> MeshInstance3D: return _special(root, door, garages.building, 4000.0), func() -> MeshInstance3D: return _special(root, bay, garages.building, 4000.0) if bay != null else null)


static func flag_rect(k: int, rng: RandomNumberGenerator = null) -> Vector4:
	var cell: int = FLAG_ORDER[k % FLAG_ORDER.size()]
	# The static phone export uses black. In game, pick once per GT3 RS pole.
	if cell == FLAG_GT3_BLACK and rng != null and rng.randi_range(0, 1) == 1:
		cell = FLAG_GT3_WHITE
	var size := Vector2(1.0 / FLAG_GRID.x, 1.0 / FLAG_GRID.y)
	return Vector4((cell % FLAG_GRID.x) * size.x, (cell / FLAG_GRID.x) * size.y, size.x, size.y)


func _special(root: Node3D, mesh: Mesh, xf: Transform3D, end: float) -> MeshInstance3D:
	FurnitureMaterials.fix_mesh(mesh)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("gfx_lod", [0.0, end, end, false, false])
	_apply_lod(mi)
	root.add_child(mi)
	return mi


func _render_stand_ins() -> void:
	var groups := {}
	for it: Array in items:
		var fam: String = FurnitureCatalog.COLLISION_FAMILY.get(it[3], it[3])
		var boxes := FurnitureCatalog.boxes(fam)
		for b in boxes.size():
			var key := "%s|%d" % [fam, b]
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(it[2])
	for key: String in groups:
		var parts := key.split("|")
		var fam := parts[0]
		var box: Array = FurnitureCatalog.boxes(fam)[int(parts[1])]
		var pos: Vector3 = box[0]
		var size: Vector3 = box[1]
		var mesh := BoxMesh.new()
		mesh.size = size
		var mat := StandardMaterial3D.new()
		mat.albedo_color = FurnitureCatalog.stand_in(fam)
		mat.roughness = 0.75
		mesh.material = mat
		var off := Transform3D(Basis(), pos + size * 0.5)
		var xfs: Array = []
		for xf: Transform3D in groups[key]:
			xfs.append(xf * off)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xfs.size()
		for k in xfs.size():
			mm.set_instance_transform(k, xfs[k])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		_visual_root.add_child(mi)


func _update_marshals() -> void:
	if marshal_panels.is_empty() or not cars_source.is_valid():
		return
	var offs := PackedFloat32Array()
	for car: Car in cars_source.call():
		if car == null or not is_instance_valid(car) or not car.visible:
			continue
		var bad := 0
		var hint := -1
		for w in car.wheels:
			if w.grounded and w.surface < 0.7:
				bad += 1
			if w.track_hint >= 0:
				hint = w.track_hint
		if bad >= 2:
			var i := track.nearest(car.global_position, hint)
			offs.append(s_at[i])
	for m: Array in marshal_panels:
		var mi := m[2] as MeshInstance3D
		if mi == null:
			continue
		var yellow := false
		for s in offs:
			var ds := absf(s - float(m[0]))
			ds = minf(ds, length() - ds)
			if ds < MARSHAL_REACH:
				yellow = true
				break
		InstanceParam.put(mi, "lamp_color", PANEL_YELLOW if yellow else PANEL_GREEN)
		InstanceParam.put(mi, "lamp_energy", 3.5 if yellow else 2.0)
		for c in mi.get_children():
			if c is OmniLight3D:
				(c as OmniLight3D).light_color = PANEL_YELLOW if yellow else PANEL_GREEN
