class_name TrackStructures
extends Node3D

## Bridges and tunnels where a drawn track crosses itself.
##
## Physically both kinds are the same. The road on top runs on a deck (the triangles in
## Track::deck, raycast by the wheels like the terrain), and the ground follows the road
## underneath. Everything here is looks and walls: a kit of 2 m modules (built by
## art/env/scripts/build_structures.py) is tiled along the deck and along the lower
## road, scaled along each run and sheared, so it fits any span, skew, bank and crest.
##
## The ground between the two roads is a cliff: the terrain steps from the embankment of
## the upper road down to the lower road, 11 to 14 m from the lower road's centre line,
## and flares away from it at about 45 degrees beyond the deck. `Crossing.trace` finds the foot
## of that step on each side of the lower road, and the abutments, tunnel walls and wing
## walls stand on it, as tall as the step, so the cliff never shows.
##
## Collision contract (unchanged from the blockout): parapets and every wall beside the
## lower road are boxes on Car.WALL_LAYER with friction 0.3. The wheels raycast only the
## ground layer, so none of this acts as ground.

const DECK_HALF := RaceTrack.HALF_WIDTH + RaceTrack.CURB_WIDTH + 1.0
const PARAPET_HEIGHT := 1.0
const PARAPET_THICK := 0.45
## Tunnel walls stand this far from the under road's centre line.
const TUNNEL_HALF := RaceTrack.HALF_WIDTH + RaceTrack.CURB_WIDTH + 2.0
## Bridge abutments stand at least this far from it (the arch's half span).
const ABUTMENT_HALF := TUNNEL_HALF
## The nearest a beam bridge's abutment comes to the lower road's centreline.
const BEAM_HALF := 9.2
## How far the tunnel runs beyond the deck on each side of the upper road.
const TUNNEL_EXTRA := 6.0
const WALL_FRICTION := 0.3
const MODULE := 2.0
const WALL_THICK := 0.6
## Deck points beyond the span that still carry the deck (Track::build_deck).
const DECK_OVERLAP := 2
## Portal headwall above the crown of the tunnel roof, and the roof's build-up under the
## lowest point of the upper road (slab and fill).
const HEAD := 3.0
const ROOF_DEPTH := 1.15
## Headroom the tunnel roof aims for, and how fast it may climb per 2 m ring to get it.
const ROOF_WANT := 4.8
const ROOF_SLOPE := 0.16
const ARCH_RISE := 2.6
## Stations (2 m track points) searched each way along the lower road for the cliff.
const TRACE_REACH := 40
const TRACE_FROM := 8.4
const TRACE_STEP := 0.5
const TRACE_COUNT := 60
const LOD_RANGE := [110.0, 320.0, 4000.0]
const LOD_FADE := 0.1
const LOD_FADE_MIN := 3.0
const TURF_SHADER := "res://scripts/world/structure_turf.gdshader"

const BRIDGES := ["beam", "steel", "arch"]
const TUNNELS := ["box", "brick", "green"]
const VARIANTS := {
	"beam": {"tunnel": false, "wall": "concrete", "parapet": "parapet_concrete", "deck": "deck_slab", "seat": 1.6, "skirt": 0.78},
	"steel": {"tunnel": false, "wall": "stone", "parapet": "plate_girder", "deck": "steel_deck", "seat": 1.5, "skirt": 1.2, "rail": 1.25},
	"arch": {"tunnel": false, "wall": "concrete", "parapet": "parapet_concrete", "deck": "deck_slab", "seat": 0.0, "skirt": 0.78},
	"box": {"tunnel": true, "wall": "concrete", "parapet": "parapet_concrete", "lining": "lining_box", "portal": "portal_box", "half": 11.2, "lamp": Color(0.86, 0.93, 1.0)},
	"brick": {"tunnel": true, "wall": "brick", "parapet": "parapet_brick", "lining": "lining_brick", "portal": "portal_brick", "half": 11.4, "lamp": Color(1.0, 0.74, 0.42)},
	"green": {"tunnel": true, "wall": "stone", "parapet": "parapet_stone", "lining": "lining_precast", "portal": "portal_green", "half": 11.4, "lamp": Color(1.0, 0.95, 0.84)},
}

var track: RaceTrack
## The variant built at each crossing, in crossing order.
var variants: PackedStringArray = []
## What covers the lower road at each crossing, for the sound (TunnelAcoustics), in
## crossing order: under-road point, covered half-length along it in metres, roof height
## above the road, and the wall's distance from its centre line.
var covers: Array[Dictionary] = []
var _body: StaticBody3D
var _n := 0
var _items := {}
var _turf: SurfaceTool
var _turf_material: ShaderMaterial
var _root: Node3D
var _lamps: Array[OmniLight3D] = []
var _rng := RandomNumberGenerator.new()
var _lamp_energy := 0.0


func build() -> void:
	_n = track.points.size()
	_body = StaticBody3D.new()
	_body.name = "StructureWalls"
	_body.collision_layer = Car.WALL_LAYER
	_body.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = WALL_FRICTION
	_body.physics_material_override = pm
	add_child(_body)
	_turf_material = ShaderMaterial.new()
	_turf_material.shader = Graphics.shader(TURF_SHADER, not Graphics.flood)
	if track.surfaces != null:
		for key in ["lawn_ar", "noise_map", "lawn_tint", "lawn_size"]:
			var v = track.surfaces.terrain_material.get_shader_parameter(key)
			if v != null:
				_turf_material.set_shader_parameter(key, v)
	var forced := OS.get_environment("STRUCTURE_VARIANT")
	var c := track.crossings
	for k in range(0, c.size(), 5):
		var over := int(c[k])
		var under := int(c[k + 1])
		var tunnel := int(c[k + 2]) == 1
		var span := int(c[k + 3])
		var angle := float(c[k + 4])
		_rng.seed = hash([track.layout_hash(), k, 9173])
		var pool := TUNNELS if tunnel else BRIDGES
		var variant: String = pool[_rng.randi() % pool.size()]
		# One name forces every crossing to it; of several, each crossing takes its own kind.
		var names := forced.split(",", false)
		for name in names:
			if VARIANTS.has(name) and (names.size() == 1 or bool(VARIANTS[name]["tunnel"]) == tunnel):
				variant = name
		variants.append(variant)
		_items = {}
		_turf = SurfaceTool.new()
		_turf.begin(Mesh.PRIMITIVE_TRIANGLES)
		_root = Node3D.new()
		_root.name = "Crossing%d_%s" % [k / 5, variant]
		add_child(_root)
		var x := Crossing.new(self, over, under, span, angle, VARIANTS[variant])
		if x.spec["tunnel"]:
			_tunnel(x)
		else:
			_bridge(x)
		_flush()
		covers.append({"under": under, "variant": variant, "half": x.cover_half, "ceiling": x.cover_ceiling, "wall": x.cover_wall})
		print("structure: %s (%s) at %.0f m over %.0f m, %.0f deg, clearance %.1f m, headroom %.1f m" % [
			"tunnel" if x.spec["tunnel"] else "bridge", variant, track.surfaces.s_at_fi(over) if track.surfaces else 0.0,
			track.surfaces.s_at_fi(under) if track.surfaces else 0.0, rad_to_deg(angle),
			track.points[over].y - track.points[under].y, x.headroom])


## Geometry of one crossing: frames along both roads and the traced cliff.
class Crossing:
	var s: TrackStructures
	var over: int
	var under: int
	var span: int
	var reach: int
	var spec: Dictionary
	var centre: Vector3
	var dir_u: Vector3
	var side_u: Vector3
	var dir_o: Vector3
	var side_o: Vector3
	var sin_a: float
	## The deck's underside over the opening as a plane: `deck_low` above the crossing
	## point, tilted by `grade` (rise per metre, as a horizontal vector).
	var deck_low := INF
	var grade := Vector3.ZERO
	var headroom := 0.0
	## The covered stretch of the lower road, for the sound: half its length, the roof's
	## height above the road and the walls' distance from the centre line.
	var cover_half := 0.0
	var cover_ceiling := 5.0
	var cover_wall := TUNNEL_HALF
	## Per side (-1, 1): arrays over stations -TRACE_REACH..TRACE_REACH.
	var need := {}
	var wall_at := {}
	var top_y := {}
	var back := {}

	func _init(owner: TrackStructures, o: int, u: int, sp: int, _angle: float, v: Dictionary) -> void:
		s = owner
		over = o
		under = u
		span = sp
		reach = sp + DECK_OVERLAP
		spec = v
		centre = s.track.points[under]
		dir_u = flat(s.track.tangents[under])
		side_u = dir_u.cross(Vector3.UP)
		dir_o = flat(s.track.tangents[over])
		side_o = dir_o.cross(Vector3.UP)
		sin_a = maxf(absf(dir_u.dot(side_o)), 0.4)
		# Fit the plane under the stretch of deck that is over the opening; beyond the
		# abutments the deck is on the ground.
		var k0 := 0
		var k1 := 0
		var wide := ABUTMENT_HALF + DECK_HALF * absf(dir_u.dot(dir_o)) + 1.0
		while k0 > -reach and absf((op(k0 - 1) - centre).dot(side_u)) < wide:
			k0 -= 1
		while k1 < reach and absf((op(k1 + 1) - centre).dot(side_u)) < wide:
			k1 += 1
		var run := (op(k1) - op(k0)).dot(dir_o)
		if run > 1.0:
			grade = dir_o * ((op(k1).y - op(k0).y) / run)
		for k in range(k0, k1 + 1):
			deck_low = minf(deck_low, op(k).y - absf(s.track.bank[oi(k)]) * DECK_HALF - grade.dot(op(k) - centre))

	## Height of the deck plane above `p`.
	func deck_plane(p: Vector3) -> float:
		return deck_low + grade.x * (p.x - centre.x) + grade.z * (p.z - centre.z)

	## `v` tilted to lie in the deck plane.
	func tilted(v: Vector3) -> Vector3:
		return v + Vector3.UP * (grade.x * v.x + grade.z * v.z)

	static func flat(v: Vector3) -> Vector3:
		return Vector3(v.x, 0.0, v.z).normalized()

	func oi(k: int) -> int:
		return posmod(over + k, s._n)

	func ui(m: int) -> int:
		return posmod(under + m, s._n)

	func op(k: int) -> Vector3:
		return s.track.points[oi(k)]

	func up(m: int) -> Vector3:
		return s.track.points[ui(m)]

	func uside(m: int) -> Vector3:
		return flat(s.track.tangents[ui(m)]).cross(Vector3.UP)

	## Banked frame of the upper road at deck point k: [forward, side, up].
	func oframe(k: int) -> Array:
		var fwd := (op(k + 1) - op(k - 1)).normalized()
		var side := fwd.cross(Vector3.UP).normalized()
		side = (side + Vector3.UP * s.track.bank[oi(k)]).normalized()
		return [fwd, side, side.cross(fwd).normalized()]

	## A point on the deck surface at fractional deck point kf and lateral offset lat.
	func deck_at(kf: float, lat: float) -> Vector3:
		var k := int(floor(kf))
		var t := kf - k
		var a := op(k) + (oframe(k)[1] as Vector3) * lat
		var b := op(k + 1) + (oframe(k + 1)[1] as Vector3) * lat
		return a.lerp(b, t)

	## Where q sits relative to the deck: [surface height there, lateral offset, on the deck's length].
	func deck_coords(q: Vector3) -> Array:
		var best := 0
		var best_d := INF
		for k in range(-reach, reach + 1):
			var p := op(k)
			var d := (p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z)
			if d < best_d:
				best_d = d
				best = k
		var a := op(best)
		var fwd := flat(op(best + 1) - op(best - 1))
		var along := (q - a).dot(fwd)
		var nb := clampi(best + (1 if along >= 0.0 else -1), -reach, reach)
		var t := clampf(absf(along) / MODULE, 0.0, 1.0) if nb != best else 0.0
		var base := a.lerp(op(nb), t)
		var bank := lerpf(s.track.bank[oi(best)], s.track.bank[oi(nb)], t)
		var lat := (q - base).dot(fwd.cross(Vector3.UP))
		var inside := absf(along) <= MODULE * 0.75 or nb != best
		return [base.y + clampf(lat, -DECK_HALF, DECK_HALF) * bank, lat, inside]

	func lat_u(p: Vector3) -> float:
		return (p - centre).dot(side_u)

	## Finds the foot and the height of the terrain step on one side of the lower road.
	func trace(sd: int) -> void:
		var count := 2 * TRACE_REACH + 1
		var flat_pts := PackedVector2Array()
		flat_pts.resize(count * TRACE_COUNT)
		for mi in count:
			var m := mi - TRACE_REACH
			var p := up(m)
			var side := uside(m) * float(sd)
			for li in TRACE_COUNT:
				var q := p + side * (TRACE_FROM + li * TRACE_STEP)
				flat_pts[mi * TRACE_COUNT + li] = Vector2(q.x, q.z)
		var hs := s.track.native.heights_at(flat_pts)
		var nd := PackedByteArray()
		var w := PackedFloat32Array()
		var top := PackedFloat32Array()
		var bk := PackedFloat32Array()
		nd.resize(count)
		w.resize(count)
		top.resize(count)
		bk.resize(count)
		var ahead := int(2.0 / TRACE_STEP)
		for mi in count:
			var base := hs[mi * TRACE_COUNT]
			var toe := -1
			for li in range(1, TRACE_COUNT - ahead):
				var rise := hs[mi * TRACE_COUNT + li] - base
				if rise > 0.35 + 0.06 * li * TRACE_STEP and hs[mi * TRACE_COUNT + li + ahead] - base > rise + 0.9:
					toe = li
					break
			w[mi] = ABUTMENT_HALF
			top[mi] = base + 1.0
			bk[mi] = 3.0
			if toe < 0:
				continue
			var li := toe
			var limit := mini(toe + int(7.0 / TRACE_STEP), TRACE_COUNT - 2)
			while li < limit and hs[mi * TRACE_COUNT + li + 1] - hs[mi * TRACE_COUNT + li] > 0.25 * TRACE_STEP:
				li += 1
			var height := hs[mi * TRACE_COUNT + li] - base
			if height < 1.3:
				continue
			nd[mi] = 1
			w[mi] = TRACE_FROM + toe * TRACE_STEP - 0.8
			top[mi] = hs[mi * TRACE_COUNT + li] + 0.12
			bk[mi] = (li - toe) * TRACE_STEP + 2.2
		# Keep the one run through the crossing; bridge gaps of up to two stations.
		var lo := TRACE_REACH
		var hi := TRACE_REACH
		while lo > 1 and (nd[lo - 1] == 1 or nd[lo - 2] == 1):
			lo -= 1
		while hi < count - 2 and (nd[hi + 1] == 1 or nd[hi + 2] == 1):
			hi += 1
		for mi in count:
			if mi < lo or mi > hi:
				nd[mi] = 0
			elif nd[mi] == 0:
				nd[mi] = 1
				w[mi] = w[mi - 1]
				top[mi] = top[mi - 1]
				bk[mi] = bk[mi - 1]
		var ws := w.duplicate()
		for mi in range(lo + 1, hi):
			# The nearest toe of the stations around, so no spur of the cliff ends up in front.
			for o in range(-2, 3):
				if mi + o >= lo and mi + o <= hi:
					ws[mi] = minf(ws[mi], w[mi + o])
		# A wing wall only steps down as it leaves the crossing, and never juts back in.
		for dirn: int in [-1, 1]:
			var mi := TRACE_REACH + dirn * 6
			while mi > lo and mi < hi:
				top[mi + dirn] = minf(top[mi + dirn], top[mi])
				ws[mi + dirn] = maxf(ws[mi + dirn], ws[mi] - 0.4)
				mi += dirn
		var tops := top.duplicate()
		for mi in range(lo + 1, hi):
			tops[mi] = (top[mi - 1] + 2.0 * top[mi] + top[mi + 1]) * 0.25
		top = tops
		# Each end rakes down to the ground over five stations rather than stopping square.
		for dirn: int in [-1, 1]:
			var end := lo if dirn < 0 else hi
			if end == TRACE_REACH:
				continue
			for t in range(1, 6):
				var mi := end + dirn * t
				if mi < 0 or mi >= count:
					break
				var li := clampi(int((ws[end] - TRACE_FROM) / TRACE_STEP), 0, TRACE_COUNT - 1)
				nd[mi] = 1
				ws[mi] = ws[end]
				top[mi] = maxf(lerpf(top[end], hs[mi * TRACE_COUNT] + 0.7, t / 5.0), hs[mi * TRACE_COUNT + li] + 0.5)
				bk[mi] = 2.2
		var floor_w: float = TUNNEL_HALF if spec["tunnel"] or spec["seat"] == 0.0 else BEAM_HALF
		for mi in count:
			ws[mi] = maxf(ws[mi], floor_w)
		need[sd] = nd
		wall_at[sd] = ws
		top_y[sd] = top
		back[sd] = bk

	func has_wall(sd: int, m: int) -> bool:
		return absi(m) <= TRACE_REACH and (need[sd] as PackedByteArray)[m + TRACE_REACH] == 1

	## Front-top corner of the wall at station m.
	func wall_point(sd: int, m: int) -> Vector3:
		var p := up(m) + uside(m) * float(sd) * (wall_at[sd] as PackedFloat32Array)[m + TRACE_REACH]
		p.y = (top_y[sd] as PackedFloat32Array)[m + TRACE_REACH]
		return p


# ---------------------------------------------------------------------------------------
# Bridges


func _bridge(x: Crossing) -> void:
	var spec := x.spec
	var arch: bool = spec["seat"] == 0.0
	# Everything hangs a fixed depth below the deck plane, so a bridge on a grade slopes with it.
	var drop: float = 1.55 + ARCH_RISE - 0.25 if arch else float(spec["seat"])
	x.headroom = INF
	for along: float in [-DECK_HALF / x.sin_a, 0.0, DECK_HALF / x.sin_a]:
		var q := x.centre + x.dir_u * along
		x.headroom = minf(x.headroom, x.deck_plane(q) - (1.55 if arch else 1.3) - x.s.track.surface_height(q.x, q.z))
	x.cover_half = DECK_HALF / x.sin_a
	x.cover_ceiling = x.headroom - (ARCH_RISE * 0.5 if arch else 0.0)
	x.cover_wall = ABUTMENT_HALF if arch else BEAM_HALF + 1.0
	_deck(x, spec["deck"])
	_parapets(x, spec["parapet"], float(spec.get("rail", PARAPET_HEIGHT)))
	var gap := {}
	for sd: int in [-1, 1]:
		x.trace(sd)
		gap[sd] = ABUTMENT_HALF if arch else (x.wall_at[sd] as PackedFloat32Array)[TRACE_REACH]
		var pts: Array[Vector3] = []
		var zone := PackedByteArray()
		var rear: Array[Vector3] = []
		for m in range(-TRACE_REACH, TRACE_REACH + 1):
			if not x.has_wall(sd, m):
				continue
			var p := x.wall_point(sd, m)
			var dc := x.deck_coords(p)
			var under_deck: bool = dc[2] and absf(dc[1]) < DECK_HALF + 0.4
			if under_deck:
				if arch:
					p = x.centre + x.dir_u * (p - x.centre).dot(x.dir_u) + x.side_u * float(sd) * ABUTMENT_HALF
				p.y = x.deck_plane(p) - drop
				var r := p + x.uside(m) * float(sd) * 0.75
				r.y = float(dc[0]) - 0.32
				rear.append(r)
			else:
				p.y = minf(p.y, float(dc[0]) + 0.6)
			pts.append(p)
			zone.append(1 if under_deck else 0)
		_wall_line(pts, zone, sd, spec["wall"], true)
		if not arch and rear.size() > 1:
			var none := PackedByteArray()
			none.resize(rear.size())
			none.fill(1)
			_wall_line(rear, none, sd, spec["wall"], false)
			_fill_behind(x, sd, pts, zone)
		else:
			_fill_behind(x, sd, pts, zone)
	_return_walls(x, spec["wall"], float(spec["skirt"]), gap)
	if arch:
		_arch(x)
	elif spec["deck"] == "deck_slab":
		_girders(x, gap, drop)


func _deck(x: Crossing, asset: String) -> void:
	for k in range(-x.reach, x.reach):
		var a := x.op(k)
		var b := x.op(k + 1)
		var f := x.oframe(k)
		var fwd := b - a
		var up: Vector3 = (f[1] as Vector3).cross(fwd.normalized()).normalized()
		_emit(asset, Transform3D(Basis(fwd / MODULE * 1.004, up, f[1]), a))


func _parapets(x: Crossing, asset: String, height: float) -> void:
	for sd: int in [-1, 1]:
		for k in range(-x.reach, x.reach):
			var k0 := k if sd < 0 else k + 1
			var k1 := k + 1 if sd < 0 else k
			var lat := float(sd) * (DECK_HALF - PARAPET_THICK)
			var a := x.deck_at(k0, lat)
			var b := x.deck_at(k1, lat)
			var xf := _run(a, b)
			_emit(asset, xf)
			var ortho := Basis((b - a).normalized(), xf.basis.y, xf.basis.z).orthonormalized()
			_collide(Vector3((b - a).length() + 0.05, height + 0.4, PARAPET_THICK), Transform3D(ortho, (a + b) * 0.5 + Vector3.UP * (height - 0.4) * 0.5 - ortho.z * PARAPET_THICK * 0.5))


## Walls under both deck edges outside the abutments, so the embankment's end under
## the approach slab never shows from the side.
func _return_walls(x: Crossing, finish: String, drop: float, gap: Dictionary) -> void:
	for sd: int in [-1, 1]:
		for k in range(-x.reach, x.reach):
			var k0 := k if sd > 0 else k + 1
			var k1 := k + 1 if sd > 0 else k
			var lat := float(sd) * (DECK_HALF - 0.05)
			var a := x.deck_at(k0, lat)
			var b := x.deck_at(k1, lat)
			# Open between the abutments (or tunnel walls); a piece that straddles one is cut at it.
			var la := x.lat_u(a)
			var lb := x.lat_u(b)
			var ea := absf(la) - float(gap[1 if la > 0.0 else -1]) - 0.3
			var eb := absf(lb) - float(gap[1 if lb > 0.0 else -1]) - 0.3
			if ea < 0.0 and eb < 0.0:
				continue
			if ea < 0.0:
				a = a.lerp(b, ea / (ea - eb))
			elif eb < 0.0:
				b = b.lerp(a, eb / (eb - ea))
			if a.distance_to(b) < 0.15:
				continue
			a.y -= drop
			b.y -= drop
			_emit("wall_" + finish, _run(a, b))


func _girders(x: Crossing, gap: Dictionary, drop: float) -> void:
	for lat: float in [-7.2, -4.3, -1.45, 1.45, 4.3, 7.2]:
		var from := NAN
		var to := NAN
		var prev := 0.0
		for k in range(-x.reach, x.reach + 1):
			var lu := x.lat_u(x.deck_at(k, lat))
			var d := absf(lu) - (float(gap[1 if lu > 0.0 else -1]) + 0.75)
			if k > -x.reach and (prev > 0.0) != (d > 0.0):
				var kf := k - 1 + prev / (prev - d)
				if is_nan(from):
					from = kf
				else:
					to = kf
			prev = d
		if is_nan(from) or is_nan(to):
			continue
		var count := maxi(1, int(round((to - from))))
		for i in count:
			var a := x.deck_at(from + (to - from) * i / count, lat)
			var b := x.deck_at(from + (to - from) * (i + 1) / count, lat)
			var f := x.oframe(int(round(from + (to - from) * (i + 0.5) / count)))
			var fwd := b - a
			_emit("girder", Transform3D(Basis(fwd / MODULE * 1.003, (f[1] as Vector3).cross(fwd.normalized()).normalized(), f[1]), a))
		for end: float in [from + 0.2, to - 0.2]:
			var p := x.deck_at(end, lat)
			var bottom := p.y - 1.3
			var seat := x.deck_plane(p) - drop
			if bottom - seat > 0.05:
				var facing := x.side_u * (-1.0 if x.lat_u(p) > 0.0 else 1.0)
				var basis := Basis(Vector3.UP.cross(facing), Vector3.UP * (bottom - seat), facing)
				_emit("plinth", Transform3D(basis, Vector3(p.x, seat, p.z) - facing * 0.55))


## A skew arch: the vault runs along the lower road and each ring is sheared so its
## faces stay parallel to the upper road.
func _arch(x: Crossing) -> void:
	var across := x.tilted(x.dir_o / x.dir_o.dot(x.side_u))
	var half := (DECK_HALF - 0.45) / x.sin_a
	var count := maxi(1, int(ceil(2.0 * half / MODULE)))
	var step := 2.0 * half / count
	for i in count:
		var at := x.centre + x.dir_u * (-half + i * step)
		at.y = x.deck_plane(at) - 1.55
		_emit("arch_vault", Transform3D(Basis(across, Vector3.UP, x.tilted(-x.dir_u * step / MODULE)), at))
	for e: float in [-1.0, 1.0]:
		var out: Vector3 = x.dir_u * e
		var span_axis := x.tilted(x.dir_o / x.dir_o.dot(Vector3.UP.cross(out)))
		var at := x.centre + out * half
		at.y = x.deck_plane(at) - 1.55
		_emit("arch_face", Transform3D(Basis(span_axis, Vector3.UP, out), at))


# ---------------------------------------------------------------------------------------
# Tunnels


func _tunnel(x: Crossing) -> void:
	var spec := x.spec
	var cos_a := sqrt(maxf(1.0 - x.sin_a * x.sin_a, 0.0))
	var half_len := maxf((DECK_HALF + TUNNEL_EXTRA) / x.sin_a, DECK_HALF / x.sin_a + (TUNNEL_HALF + 1.0) * cos_a / x.sin_a + 3.0)
	var mp := mini(int(ceil(half_len / MODULE)), TRACE_REACH - 4)
	# The roof follows the lower road where it climbs towards a mouth, but never rises
	# into the deck: `limit` is the deck's underside wherever the deck is overhead.
	var limit := PackedFloat32Array()
	var crowns := PackedFloat32Array()
	limit.resize(2 * mp + 1)
	crowns.resize(2 * mp + 1)
	var flat_crown := INF
	for m in range(-mp, mp + 1):
		var lowest := INF
		for l: float in [-TUNNEL_HALF, -5.0, 0.0, 5.0, TUNNEL_HALF]:
			var dc := x.deck_coords(x.up(m) + x.uside(m) * l)
			if dc[2] and absf(dc[1]) < DECK_HALF + 2.0:
				lowest = minf(lowest, float(dc[0]))
		limit[m + mp] = lowest - ROOF_DEPTH
		flat_crown = minf(flat_crown, limit[m + mp])
	for i in crowns.size():
		crowns[i] = minf(limit[i], maxf(flat_crown, x.up(i - mp).y + ROOF_WANT))
	for i in range(1, crowns.size()):
		crowns[i] = minf(crowns[i], crowns[i - 1] + ROOF_SLOPE)
	for i in range(crowns.size() - 2, -1, -1):
		crowns[i] = minf(crowns[i], crowns[i + 1] + ROOF_SLOPE)
	x.headroom = INF
	_deck(x, "deck_slab")
	_parapets(x, spec["parapet"], PARAPET_HEIGHT)
	_return_walls(x, spec["wall"], 0.78, {-1: TUNNEL_HALF + 1.0, 1: TUNNEL_HALF + 1.0})
	for m in range(-mp, mp):
		var a := x.up(m)
		var b := x.up(m + 1)
		var ca := crowns[m + mp]
		var cb := crowns[m + 1 + mp]
		x.headroom = minf(x.headroom, minf(ca - a.y, cb - b.y))
		var d := Crossing.flat(b - a)
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		var side := d.cross(Vector3.UP)
		_emit(spec["lining"], Transform3D(Basis(side, Vector3.UP, -(d * seg * 1.004 + Vector3.UP * (cb - ca)) / MODULE), Vector3(a.x, ca, a.z)))
		var mid := (a + b) * 0.5
		var wall_h := maxf(ca, cb) - mid.y + 1.0
		for sd: float in [-1.0, 1.0]:
			var at: Vector3 = mid + side * sd * (TUNNEL_HALF + 0.4)
			at.y = mid.y - 1.0 + wall_h * 0.5
			_collide(Vector3(0.8, wall_h, seg + 0.05), Transform3D(Basis(side, Vector3.UP, -d), at))
	var half: float = spec["half"]
	for e: int in [-1, 1]:
		var m := e * mp
		var p := x.up(m)
		var crown := crowns[m + mp]
		var out := Crossing.flat(x.s.track.tangents[x.ui(m)]) * float(e)
		var right := Vector3.UP.cross(out)
		_emit(spec["portal"], Transform3D(Basis(right, Vector3.UP, out), Vector3(p.x, crown, p.z)))
		var top := crown + HEAD
		for sd: float in [-1.0, 1.0]:
			var at: Vector3 = p + right * sd * (TUNNEL_HALF + half) * 0.5 - out * 0.4
			at.y = p.y - 1.0 + (top - p.y + 1.0) * 0.5
			_collide(Vector3(half - TUNNEL_HALF, top - p.y + 1.0, 1.9), Transform3D(Basis(right, Vector3.UP, out), at))
	for sd: int in [-1, 1]:
		x.trace(sd)
		for e: int in [-1, 1]:
			var m0 := e * mp
			var side := x.uside(m0) * float(sd)
			var base := x.up(m0)
			var top := crowns[m0 + mp] + HEAD
			var pts: Array[Vector3] = []
			var jamb := base + side * (half - 0.02)
			jamb.y = top
			pts.append(jamb)
			var w0: float = (x.wall_at[sd] as PackedFloat32Array)[m0 + TRACE_REACH]
			if x.has_wall(sd, m0) and w0 > half + 0.6:
				var corner := base + side * w0
				corner.y = top
				pts.append(corner)
			var m := m0 + e
			var last := top
			while x.has_wall(sd, m):
				var p := x.wall_point(sd, m)
				p.y = minf(p.y, last)
				last = p.y
				pts.append(p)
				m += e
			if pts.size() < 2:
				continue
			if e < 0:
				pts.reverse()
			var zone := PackedByteArray()
			zone.resize(pts.size())
			_wall_line(pts, zone, sd, spec["wall"], true, 0 if e > 0 else pts.size() - 1)
			_fill_behind(x, sd, pts, zone)
	x.cover_half = mp * MODULE
	x.cover_ceiling = crowns[mp] - x.up(0).y - (ARCH_RISE * 0.5 if spec["lining"] != "lining_box" else 0.0)
	x.cover_wall = TUNNEL_HALF
	_cover(x, mp, crowns)
	_lamps_for(x, mp, crowns[mp], spec["lamp"])


## Ground over the tunnel roof: a sheet at the height of the upper road from the deck
## edges out to the portals and the embankment either side.
func _cover(x: Crossing, mp: int, crowns: PackedFloat32Array) -> void:
	var cols := 20
	var rows := 2 * mp + 1
	var grid: Array[Vector3] = []
	var hole := PackedByteArray()
	grid.resize(rows * (cols + 1))
	hole.resize(rows * (cols + 1))
	var keep := TUNNEL_HALF + 1.5
	for r in rows:
		var m := r - mp
		var p := x.up(m)
		var side := x.uside(m)
		var ext := {}
		var edge := {}
		for sd: int in [-1, 1]:
			var e := 15.0
			if x.has_wall(sd, m):
				e = (x.wall_at[sd] as PackedFloat32Array)[m + TRACE_REACH] + (x.back[sd] as PackedFloat32Array)[m + TRACE_REACH] + 1.0
			e = clampf(e, 14.0, 26.0)
			ext[sd] = e
			var q := p + side * float(sd) * e
			edge[sd] = track.surface_height(q.x, q.z) - 0.12
		for c in cols + 1:
			var l := lerpf(-ext[-1], ext[1], float(c) / cols)
			var sd := 1 if l > 0.0 else -1
			var q := p + side * l
			var dc := x.deck_coords(q)
			var under_deck: bool = dc[2] and absf(dc[1]) < DECK_HALF + 0.5
			var y := float(dc[0]) - 0.05
			if not under_deck:
				y = maxf(y, crowns[r] + ROOF_DEPTH - 0.1)
				# Outside the tunnel walls the sheet falls or rises to meet the ground.
				y = lerpf(y, edge[sd], smoothstep(keep, ext[sd], absf(l)))
			q.y = y
			grid[r * (cols + 1) + c] = q
			hole[r * (cols + 1) + c] = 1 if dc[2] and absf(dc[1]) < DECK_HALF - 0.3 else 0
	for r in rows - 1:
		for c in cols:
			var i := r * (cols + 1) + c
			var j := i + cols + 1
			if hole[i] + hole[i + 1] + hole[j] + hole[j + 1] == 4:
				continue
			_turf_quad(grid[i], grid[i + 1], grid[j + 1], grid[j])
			if c == 0:
				_turf_quad(grid[i] + Vector3.DOWN * 2.0, grid[i], grid[j], grid[j] + Vector3.DOWN * 2.0)
			if c == cols - 1:
				_turf_quad(grid[i + 1], grid[i + 1] + Vector3.DOWN * 2.0, grid[j + 1] + Vector3.DOWN * 2.0, grid[j + 1])


func _lamps_for(x: Crossing, mp: int, crown: float, colour: Color) -> void:
	for f: float in [-0.62, 0.0, 0.62]:
		var p := x.up(int(round(mp * f)))
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(p.x, crown - 1.1, p.z)
		lamp.omni_range = 26.0
		lamp.omni_attenuation = 1.3
		lamp.light_color = colour
		lamp.shadow_enabled = false
		lamp.light_specular = 0.4
		lamp.light_cull_mask = Graphics.ALL_LAYERS
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 220.0
		lamp.distance_fade_length = 60.0
		_root.add_child(lamp)
		_lamps.append(lamp)
	_set_lamps()


func set_lighting(preset: SkyPreset) -> void:
	_lamp_energy = preset.lamp_energy
	# The furniture has just switched the floodlights on or off for this preset.
	_turf_material.shader = Graphics.shader(TURF_SHADER, not Graphics.flood)
	_set_lamps()


func _set_lamps() -> void:
	for lamp in _lamps:
		lamp.light_energy = lerpf(1.1, 3.6, clampf(_lamp_energy / 70.0, 0.0, 1.0))


# ---------------------------------------------------------------------------------------
# Walls


## A wall along `pts` (front-top corners, in order of increasing station). Its face
## turns to the lower road. `zone` marks the points under the deck, which get no coping.
func _wall_line(pts: Array[Vector3], zone: PackedByteArray, sd: int, finish: String, collide: bool, skip_post := -1) -> void:
	if pts.size() < 2:
		return
	var order := range(pts.size())
	if sd > 0:
		order.reverse()
	for oi in order.size() - 1:
		var ia: int = order[oi]
		var ib: int = order[oi + 1]
		var a := pts[ia]
		var b := pts[ib]
		var open := zone[ia] == 0 and zone[ib] == 0
		var flat_len := Vector2(b.x - a.x, b.z - a.z).length()
		var count := maxi(1, int(round(flat_len / MODULE)))
		for i in count:
			var p := a.lerp(b, float(i) / count)
			var q := a.lerp(b, float(i + 1) / count)
			if zone[ia] != zone[ib]:
				# The step from the bearing shelf up to the wing wall happens at a pilaster.
				p.y = maxf(a.y, b.y) if open else minf(a.y, b.y)
				q.y = p.y
			var xf := _run(p, q)
			_emit("wall_" + finish, xf)
			if open:
				_emit("coping", xf)
		if collide:
			var dir := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
			var basis := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
			var top := maxf(a.y, b.y)
			_collide(Vector3(flat_len + 0.1, 9.0, WALL_THICK), Transform3D(basis, Vector3((a.x + b.x) * 0.5, top - 4.5, (a.z + b.z) * 0.5) - basis.z * WALL_THICK * 0.5))
	for i in pts.size():
		var edge := i == 0 or i == pts.size() - 1
		var step := not edge and (zone[i] != zone[i - 1] or zone[i] != zone[i + 1]) and zone[i] == 0
		var post := edge or step or (zone[i] == 0 and i % 4 == 0 and finish != "concrete")
		if not post or i == skip_post:
			continue
		var j := clampi(i + (-1 if sd > 0 else 1), 0, pts.size() - 1)
		var j0 := i if j != i else clampi(i - (-1 if sd > 0 else 1), 0, pts.size() - 1)
		var d := Vector3(pts[j].x - pts[j0].x, 0.0, pts[j].z - pts[j0].z).normalized()
		if j == i:
			d = Vector3(pts[i].x - pts[j0].x, 0.0, pts[i].z - pts[j0].z).normalized()
		var p := pts[i]
		if step:
			p.y = maxf(p.y, maxf(pts[i - 1].y, pts[i + 1].y))
		_emit("pilaster_" + finish, Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), p))


## A level shelf of ground behind each wing wall, from its top back to where the
## terrain reaches that height.
func _fill_behind(x: Crossing, sd: int, pts: Array[Vector3], zone: PackedByteArray) -> void:
	for i in pts.size() - 1:
		if zone[i] == 1 and zone[i + 1] == 1:
			continue
		var a := pts[i]
		var b := pts[i + 1]
		var along := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		# The face is on the right of the laying direction (see _wall_line); the fill goes behind it.
		var away := along.cross(Vector3.UP) * (1.0 if sd > 0 else -1.0)
		var a0 := a + away * (WALL_THICK - 0.1) + Vector3.DOWN * 0.06
		var b0 := b + away * (WALL_THICK - 0.1) + Vector3.DOWN * 0.06
		var a1 := _shelf_end(a0, away)
		var b1 := _shelf_end(b0, away)
		if sd > 0:
			_turf_quad(a0, a1, b1, b0)
		else:
			_turf_quad(a0, b0, b1, a1)


## The far edge of the shelf behind a wall: where the ground comes up to the wall's
## top, or 9 m back, dropped onto the ground there so the shelf never overhangs.
func _shelf_end(from: Vector3, away: Vector3) -> Vector3:
	var q := from
	for step in range(2, 10):
		q = from + away * float(step)
		var h := track.surface_height(q.x, q.z)
		if h >= from.y - 0.1 or step == 9:
			q.y = minf(from.y, h - 0.08)
			break
	return q


## Carries each parapet on to the trackside barrier line, which stops short of the
## crossing, with concrete barriers that swing out from the deck edge.
func link_barriers(furniture: TrackFurniture) -> void:
	var c := track.crossings
	for k in range(0, c.size(), 5):
		var over := int(c[k])
		var reach := int(c[k + 3]) + DECK_OVERLAP
		_items = {}
		_turf = SurfaceTool.new()
		_turf.begin(Mesh.PRIMITIVE_TRIANGLES)
		_root = get_child(1 + k / 5)
		_rng.seed = hash([track.layout_hash(), k, 331])
		for sd: int in [-1, 1]:
			for e: int in [-1, 1]:
				var inner := DECK_HALF - PARAPET_THICK
				var found := 0
				var target := inner + 2.5
				if furniture != null and furniture.line_kind.has(sd):
					for j in range(1, 46):
						var idx := posmod(over + e * (reach + j), _n)
						if (furniture.line_kind[sd] as PackedByteArray)[idx] != 0:
							found = j
							target = (furniture.line_d[sd] as PackedFloat32Array)[idx]
							break
				var count := found if found > 0 else 7
				if found == 1:
					continue
				var pts: Array[Vector3] = []
				for j in count + 1:
					var idx := posmod(over + e * (reach + j), _n)
					var side := Crossing.flat(track.tangents[idx]).cross(Vector3.UP)
					var q := track.points[idx] + side * float(sd) * lerpf(inner, target, smoothstep(0.0, 1.0, float(j) / count))
					q.y = (track.points[idx].y if j == 0 else track.surface_height(q.x, q.z)) - 0.04
					pts.append(q)
				# Lay with the road on the right of the direction of travel.
				if (e > 0) == (sd > 0):
					pts.reverse()
				_barrier_line(pts)
		_flush()


func _barrier_line(pts: Array[Vector3]) -> void:
	var length := 0.0
	for i in pts.size() - 1:
		length += pts[i].distance_to(pts[i + 1])
	var count := maxi(1, int(round(length / 4.0)))
	var tile := length / count
	var at := 0
	var run := 0.0
	var prev := pts[0]
	for t in range(1, count + 1):
		var want := tile * t
		while at < pts.size() - 2 and run + pts[at].distance_to(pts[at + 1]) < want:
			run += pts[at].distance_to(pts[at + 1])
			at += 1
		var seg := pts[at].distance_to(pts[at + 1])
		var q := pts[at].lerp(pts[at + 1], clampf((want - run) / maxf(seg, 0.001), 0.0, 1.0))
		var d := q - prev
		var dir := Vector3(d.x, 0.0, d.z).normalized()
		var front := dir.cross(Vector3.UP)
		_emit(["concrete_barrier", "concrete_barrier_b", "concrete_barrier_c"][_rng.randi() % 3], Transform3D(Basis(d / 4.0 * 1.002, Vector3.UP, front), prev))
		_collide(Vector3(d.length() + 0.05, 1.4, 0.6), Transform3D(Basis(dir, Vector3.UP, front), (prev + q) * 0.5 + Vector3.UP * 0.5 - front * 0.3))
		prev = q


# ---------------------------------------------------------------------------------------
# Pieces


## Places a 2 m run piece from a to b: stretched to their distance, sheared to their
## heights, its front face on the right of the direction of travel.
func _run(a: Vector3, b: Vector3) -> Transform3D:
	var d := b - a
	var dir := Vector3(d.x, 0.0, d.z).normalized()
	return Transform3D(Basis(d / MODULE * 1.003, Vector3.UP, dir.cross(Vector3.UP)), a)


func _emit(asset: String, xf: Transform3D) -> void:
	if not _items.has(asset):
		_items[asset] = []
	(_items[asset] as Array).append(xf)


func _turf_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.y < -0.01:
		n = -n
	for v: Vector3 in [a, b, c, a, c, d]:
		_turf.set_normal(n)
		_turf.add_vertex(v)


func _collide(size: Vector3, xf: Transform3D) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	_body.add_child(cs)


## Turns the crossing's pieces into one MultiMesh per asset and detail level.
func _flush() -> void:
	for asset: String in _items:
		var xfs: Array = _items[asset]
		var begin := 0.0
		for l in FurnitureCatalog.LODS:
			var mesh: Mesh = FurnitureCatalog.asset(asset).get("lod%d" % l)
			var end: float = LOD_RANGE[l]
			if mesh == null:
				continue
			FurnitureMaterials.fix_mesh(mesh)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = xfs.size()
			for i in xfs.size():
				mm.set_instance_transform(i, xfs[i])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			# Roofs are modelled from below only, so they shadow from both faces.
			var roof := asset.begins_with("lining_") or asset in ["arch_vault", "deck_slab", "steel_deck"]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if roof else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.set_meta("gfx_lod", [begin, end])
			_root.add_child(mi)
			_apply_lod(mi)
			begin = end
	var mesh := _turf.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = "Ground"
		mi.mesh = mesh
		mi.material_override = _turf_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		_root.add_child(mi)


func _apply_lod(mi: GeometryInstance3D) -> void:
	var m: Array = mi.get_meta("gfx_lod")
	var begin := Graphics.scaled_range(m[0], LOD_RANGE[2])
	var end := Graphics.scaled_range(m[1], LOD_RANGE[2])
	if not Graphics.settings.lod_fade:
		mi.visibility_range_begin = begin
		mi.visibility_range_begin_margin = 4.0 if begin > 0.0 else 0.0
		mi.visibility_range_end = end
		mi.visibility_range_end_margin = 4.0
		mi.set_instance_shader_parameter("lod_fade", Vector4.ZERO)
		return
	var bm := maxf(begin * LOD_FADE, LOD_FADE_MIN) if begin > 0.0 else 0.0
	var em := maxf(end * LOD_FADE, LOD_FADE_MIN)
	var slack := mi.get_aabb().size.length() * 0.5
	mi.visibility_range_begin = maxf(begin - bm - slack, 0.0) if begin > 0.0 else 0.0
	mi.visibility_range_begin_margin = 0.0
	mi.visibility_range_end = end + em + slack
	mi.visibility_range_end_margin = 0.0
	mi.set_instance_shader_parameter("lod_fade", Vector4(begin, end, bm, em))


func apply_graphics() -> void:
	_turf_material.shader = Graphics.shader(TURF_SHADER, not Graphics.flood)
	for root in get_children():
		for child in root.get_children():
			if child is GeometryInstance3D and child.has_meta("gfx_lod"):
				_apply_lod(child)
