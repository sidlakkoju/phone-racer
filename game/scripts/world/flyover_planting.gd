extends RefCounted
## Low bramble and fern patches on the exposed slopes at open flyovers.
## Both the desktop forest and the portable shrub cards draw from these poses.

const PROBE := 0.7
const STEP := 2


static func plant(f: TrackFurniture, shade: Image) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var structures := f.track.structures
	if structures == null or not structures.flyover_blend.has(1.0):
		return poses
	var stations := PackedInt32Array()
	var decks: Array[int] = []
	var area := Rect2()
	for i in f.n:
		if structures.flyover_blend[i] < 0.5:
			continue
		var p := Vector2(f.pts[i].x, f.pts[i].z)
		area = Rect2(p, Vector2.ZERO) if stations.is_empty() else area.expand(p)
		stations.append(i)
		if structures.flyover_decks[i] != 0 and f.track.on_deck(i):
			decks.append(i)
	area = area.grow(32.0)
	var mask := _clearance(f, area, decks)
	var rng := RandomNumberGenerator.new()
	rng.seed = f.track.layout_hash() ^ 46963
	var probes := PackedVector2Array()
	var sizes := PackedFloat32Array()
	var ceilings := PackedFloat32Array()
	# Each patch has a few larger bushes at the centre, trailing off into
	# scattered low ferns. Limit the number of patches on long sketches.
	for index in range(0, stations.size(), maxi(STEP, ceili(stations.size() / 180.0))):
		var i := stations[index]
		var p := Vector2(f.pts[i].x, f.pts[i].z)
		var side := Vector2(f.sides[i].x, f.sides[i].z)
		for signum: int in [-1, 1]:
			if rng.randf() < 0.16:
				continue
			var offset := rng.randf_range(3.5 if f.track.on_deck(i) else 13.0, 23.0)
			var centre := p + side * offset * signum
			var axis := side.orthogonal().rotated(rng.randf_range(-0.66, 0.66))
			var height := rng.randf_range(0.75, 2.35)
			for j in rng.randi_range(13, 26):
				var v := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf())
				var q := centre + axis * v.x * 5.5 + axis.orthogonal() * v.y * 2.5
				var pixel := Vector2i(q - area.position)
				var cover := mask.get_pixelv(pixel)
				if cover.r > 0.9 or Playground.contains(Vector3(q.x, 0, q.y), 24.0):
					continue
				# One root per metre cell. Record the overhead clearance before marking it occupied.
				ceilings.append(cover.g if cover.r > 0.0 else INF)
				mask.set_pixelv(pixel, Color.WHITE)
				var h := height * (1.0 - 0.56 * v.length()) * rng.randf_range(0.72, 1.23)
				sizes.append(maxf(h, 0.42))
				probes.append(q)
				for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
					probes.append(q + d * PROBE)
	var ys := f.ground(probes)
	var origin := f.track.bounds.grow(Woodland.BORDER).position
	for i in sizes.size():
		var k := i * 5
		var q := probes[k]
		var y := ys[k]
		var slope := Vector2(ys[k + 1] - ys[k + 2], ys[k + 3] - ys[k + 4]) / (2.0 * PROBE)
		var bend := Vector2(ys[k + 1] + ys[k + 2], ys[k + 3] + ys[k + 4]) - Vector2.ONE * (2.0 * y)
		if slope.length() > 1.25 or bend.length() > 0.4:
			continue
		var height := sizes[i]
		var width := minf(1.0 + height * 1.04, 2.9)
		if y + 0.75 * width * slope.length() + height > ceilings[i]:
			continue
		# Let the spreading tips follow the slope while shoots grow upright.
		var base := Basis(Vector3(1, slope.x, 0), Vector3.UP, Vector3(0, slope.y, 1))
		var turn := Basis(Vector3.UP, rng.randf() * TAU)
		var basis := base * turn * Basis.from_scale(Vector3(width, height, width))
		poses.append(Transform3D(basis, Vector3(q.x, y - 0.1, q.y)))
		# The scrub doesn't cast shadows. Soften its contact in the existing
		# two-metre canopy map without blackening overlapping clusters.
		var uv := (q - origin) * 0.5 - Vector2.ONE * 0.5
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var pixel := Vector2i(uv.round()) + Vector2i(dx, dz)
				var light := lerpf(0.52, 1.0, smoothstep(0.0, 0.7 * width, uv.distance_to(Vector2(pixel))))
				if light < shade.get_pixelv(pixel).r:
					shade.set_pixelv(pixel, Color(light, light, light))
	return poses


## R is zero in the open, 0.5 underneath a span or 1.0 on excluded ground.
## G stores the lowest underside at each pixel.
## Reserve an entire strip along deck centrelines for the concrete shafts.
static func _clearance(f: TrackFurniture, area: Rect2, decks: Array[int]) -> Image:
	var mask := Image.create(ceili(area.size.x), ceili(area.size.y), false, Image.FORMAT_RGH)
	decks.sort_custom(func(a: int, b: int) -> bool: return f.pts[a].y > f.pts[b].y)
	for i in decks:
		var p := Vector2(f.pts[i].x, f.pts[i].z) - area.position
		# Allow for banking, the girders, bearing seats and hammerheads.
		var deck := Rect2i(Vector2i(p) - Vector2i(12, 12), Vector2i(25, 25))
		mask.fill_rect(deck, Color(0.5, f.pts[i].y - 3.65, 0.0))
	for i in f.n:
		var p := Vector2(f.pts[i].x, f.pts[i].z) - area.position
		var a := f._barrier_back(i, -1)
		var b := f._barrier_back(i, 1)
		var back := maxf(a, b)
		# At each end the parapet continues onto the bank. A missing
		# furniture line here means a concrete link, not an open runoff.
		var link := f.track.structures.flyover_decks[i] != 0
		if minf(a, b) < 0.0:
			back = maxf(back, TrackStructures.DECK_HALF if link else TrackFurniture.NO_BARRIER_CLEAR)
		var radius := maxf(back + 2.2, 13.0)
		if link and f.track.on_deck(i):
			radius = 4.5
		var arm := Vector2(radius, radius * 0.71)
		for reach: Vector2 in [arm, Vector2(arm.y, arm.x)]:
			var lo := Vector2i((p - reach).floor())
			mask.fill_rect(Rect2i(lo, Vector2i((p + reach).ceil()) - lo), Color.WHITE)
	for xf in f.track.structures.footings:
		var p := Vector2(xf.origin.x, xf.origin.z) - area.position
		mask.fill_rect(Rect2i(Vector2i(p) - Vector2i(5, 5), Vector2i(11, 11)), Color.WHITE)
	Woodland.reserve_furniture(f, area, mask, true)
	return mask


## One draw for the portable crowns. Keep it separate from distant trees
## so changing graphics tiers can swap these cards for 3D fern sprays.
static func cards(f: TrackFurniture, quad: QuadMesh) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = f.bank_scrub.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = f.track.layout_hash() ^ 317
	for i in f.bank_scrub.size():
		var pose := f.bank_scrub[i]
		var height := pose.basis.y.y * 1.52
		var width := Vector2(pose.basis.x.x, pose.basis.x.z).length() * 1.22
		var p := pose.origin - Vector3.UP * (height * 0.38)
		# Keep the hill gradient in the two unused components, so
		# turning a card won't lift the downhill leaves off the ground.
		var slope := pose.basis.x.cross(pose.basis.z)
		var basis := Basis.from_scale(Vector3(width, height, width))
		basis.x.y = -slope.x / slope.y
		basis.z.y = -slope.z / slope.y
		batch.set_instance_transform(i, Transform3D(basis, p))
		batch.set_instance_custom_data(i, Color(rng.randi_range(0, 3) * 0.25, 0.0, rng.randf(), rng.randf()))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	var material := ShaderMaterial.new()
	material.shader = Graphics.shader("res://scripts/world/woodland.gdshader", false, "BANK_SCRUB")
	material.set_shader_parameter("canopy", load(Woodland.ATLAS))
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
