class_name Woodland
extends RefCounted
## Distant tree belts, seeded by layout. One static batch per occupied tile, no
## per-frame placement, physics bodies or streaming during a lap.

const TILE := 160.0
const BORDER := 148.0
const CLEARANCE := 42
# The lower atlas row packs upright crowns into half-width cells.
const ASPECT := [1.08, 0.82, 0.95, 0.73, 0.36, 0.41, 0.56, 0.61, 0.64, 0.58, 0.56, 0.53]
const ATLAS := "res://env/surfaces/woodland.png"


## One metre per pixel. Exclude both levels at crossings and leave the pit
## apron, hospitality buildings, grandstands and light towers in the clear.
static func _reserve(f: TrackFurniture, area: Rect2) -> Image:
	var mask := Image.create(ceili(area.size.x), ceili(area.size.y), false, Image.FORMAT_R8)
	for i in range(0, f.pts.size(), 4):
		var p := Vector2(f.pts[i].x, f.pts[i].z) - area.position
		mask.fill_rect(Rect2i(Vector2i(p) - Vector2i.ONE * CLEARANCE, Vector2i.ONE * CLEARANCE * 2), Color.WHITE)
	reserve_furniture(f, area, mask, false)
	return mask


## Use the same venue footprint for nearby groves, distant crowns and portable
## woodland. The side aprons extend past both ends of the garage building.
static func reserve_furniture(f: TrackFurniture, area: Rect2, mask: Image, near: bool) -> void:
	for item: Array in f.items:
		var kind := FurnitureCatalog.kind(item[3])
		var size := Vector3.ZERO
		var start_x := 0.0
		match kind:
			"pit_building":
				var apron := TrackFurniture.PADDOCK_RETURN if f._has_paddock() else 0.0
				start_x = -apron
				size = Vector3((f.pit_half + apron) * 2.0, 0, f.pad[8] - f.pad[7])
			"grandstand":
				size = Vector3(FurnitureCatalog.STANDS[item[3]].length, 0, FurnitureCatalog.STAND_DEPTH)
			"floodlight", "marshal_post":
				if not near and kind == "marshal_post":
					continue
				size = Vector3(4.5, 0, 4.5) if near else Vector3(2, 0, 2)
			_:
				continue
		var xf: Transform3D = item[2]
		var box := (xf * AABB(Vector3(start_x, 0, -size.z), size)).grow(5.0 if near else 15.0)
		var start := Vector2(box.position.x, box.position.z) - area.position
		var end := Vector2(box.end.x, box.end.z) - area.position
		mask.fill_rect(Rect2i(Vector2i(start.floor()), Vector2i(end.ceil() - start.floor())), Color.WHITE)


static func build(f: TrackFurniture, pacer: BuildPacer = null) -> void:
	var area := f.track.bounds.grow(BORDER)
	var mask := _reserve(f, area)
	var rng := RandomNumberGenerator.new()
	rng.seed = f.track.layout_hash()
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi_range(0, 65535)
	noise.frequency = 0.009
	noise.fractal_octaves = 3
	# Limit overdraw on phones, and cap the work even on the largest drawings.
	var light := Graphics.mobile() or Graphics.web()
	var spacing := maxf(10.0 if light else 7.8, sqrt(area.get_area() / (9500 if light else 15500)))
	var inner := Rect2(Vector2.ZERO, area.size).grow(-10.0)
	var flat := PackedVector2Array()
	for z in floori(area.size.y / spacing):
		if pacer != null and pacer.due():
			await pacer.frame()
		for x in floori(area.size.x / spacing):
			var p := Vector2(x + rng.randf_range(0.1, 0.9), z + rng.randf_range(0.1, 0.9)) * spacing
			if mask.get_pixelv(Vector2i(p)).r > 0.0 or not inner.has_point(p):
				continue
			p += area.position
			var density := noise.get_noise_2dv(p)
			if density > rng.randf_range(-0.08, 0.32) and not Playground.contains(Vector3(p.x, 0.0, p.y), 30.0):
				flat.append(p)
	var shade := await _shade(f, area, flat, pacer)
	# The desktop forest has its own 3D undergrowth. On the portable
	# renderer, put low shrubs in the shade of the existing trees. Keep
	# one height query and one MultiMesh per tile for both canopy layers.
	var mature := flat.size()
	var scrub := RandomNumberGenerator.new()
	if light:
		scrub.seed = noise.seed
		for i in mature:
			if pacer != null and i % 128 == 0 and pacer.due():
				await pacer.frame()
			if scrub.randf() > 0.65:
				continue
			var centre := flat[i] + Vector2.from_angle(scrub.randf() * TAU) * scrub.randf_range(1.0, 4.2)
			for j in scrub.randi_range(1, 3):
				var pt := centre + Vector2.from_angle(scrub.randf() * TAU) * scrub.randf_range(0.3, 2.8)
				if (pt / TILE).floor() == (flat[i] / TILE).floor() and mask.get_pixelv(Vector2i(pt - area.position)).r == 0.0:
					flat.append(pt)
	var heights := f.ground(flat)
	var cells := {}
	for i in flat.size():
		var key := Vector2i((flat[i] / TILE).floor())
		if not cells.has(key):
			cells[key] = []
		cells[key].append(i)

	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/world/woodland.gdshader")
	material.set_shader_parameter("canopy", load(ATLAS))
	f.woodland_material = material
	var quad := QuadMesh.new()
	quad.material = material
	# The shader turns each upright quad about its foot. Bound every azimuth.
	quad.custom_aabb = AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 1.0, 1.2))
	var root := Node3D.new()
	root.name = "Woodland"
	f.add_child(root)
	for key: Vector2i in cells:
		if pacer != null and pacer.due():
			await pacer.frame()
		var trees: Array = cells[key]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = quad
		batch.instance_count = trees.size()
		for i in trees.size():
			var index: int = trees[i]
			var p := Vector3(flat[index].x, heights[index], flat[index].y)
			if index >= mature:
				# Bury the bare stems so only broad spreading crowns show.
				var height := scrub.randf_range(1.6, 4.9)
				var width := height * scrub.randf_range(1.05, 1.9)
				p.y -= height * 0.38
				batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(width, height, width)), p))
				batch.set_instance_custom_data(i, Color(scrub.randi_range(0, 3) * 0.25, 0.0, scrub.randf(), scrub.randf()))
				continue
			p.y -= 0.55
			# Each copse has a dominant species, with younger trees interspersed.
			var grove := noise.get_noise_2d(p.x + 300.0, p.z) + rng.randf_range(-0.12, 0.12)
			var species := rng.randi_range(0, 3)
			if grove > 0.24:
				species = rng.randi_range(8, 11)
			elif grove < -0.30:
				species = rng.randi_range(4, 7)
			var h := rng.randf_range(10.0, 19.0) * (1.2 if species >= 4 else 1.0)
			var w := h * float(ASPECT[species]) * rng.randf_range(0.87, 1.12)
			batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, h, w)), p))
			var uv := Vector2(species * 0.25, 0.0) if species < 4 else Vector2((species - 4) * 0.125, 0.5)
			batch.set_instance_custom_data(i, Color(uv.x, uv.y, rng.randf(), rng.randf()))
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		if light:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
	if not f.bank_scrub.is_empty():
		f.bank_cards = preload("flyover_planting.gd").cards(f, quad)
		root.add_child(f.bank_cards)
	f.apply_groves(shade)


## Root contact remains visible beyond the cascades and on devices without
## foliage shadows. A single R8 texel per two metres, sampled at terrain
## vertices. Overlapping crowns leave some skylight at the forest floor.
static func _shade(f: TrackFurniture, area: Rect2, trees: PackedVector2Array, pacer: BuildPacer) -> Image:
	var ground := f.track.surfaces.terrain_material
	var size := Vector2i((area.size * 0.5).ceil())
	var shade := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	shade.fill(Color.WHITE)
	await shade_roots(shade, area.position, trees, pacer)
	f.bank_scrub = preload("flyover_planting.gd").plant(f, shade)
	finish_shade(f, shade)
	ground.set_shader_parameter("canopy_shade", ImageTexture.create_from_image(shade))
	ground.set_shader_parameter("woodland_rect", Vector4(area.position.x, area.position.y, 2 * size.x, 2 * size.y))
	return shade


## Use the second channel of the canopy map only on tracks with open
## spans. R is ambient light, G marks cut slopes and the exposed footing.
## Rebuild it after either the portable or the detailed forest is stamped.
static func finish_shade(f: TrackFurniture, shade: Image) -> void:
	shade.convert(Image.FORMAT_R8)
	var structures := f.track.structures
	if structures == null or structures.footings.is_empty():
		return
	shade.convert(Image.FORMAT_RG8)
	f.track.surfaces.terrain_material.set_shader_parameter("has_footings", true)
	var origin := f.track.bounds.grow(BORDER).position
	for xf in structures.footings:
		var centre := (Vector2(xf.origin.x, xf.origin.z) - origin) * 0.5 - Vector2.ONE * 0.5
		var across := Vector2(xf.basis.x.x, xf.basis.x.z)
		for z in range(-10, 11):
			for x in range(-10, 11):
				var px := Vector2i(centre.round()) + Vector2i(x, z)
				var d := (Vector2(px) - centre) * 2.0
				var local := Vector2(absf(d.dot(across)), absf(d.cross(across)))
				var dist := (local - Vector2(2.75, 1.96)).max(Vector2.ZERO).length()
				var light := lerpf(0.38, 1.0, smoothstep(0.0, 2.6, dist))
				var bank := 0.48 * (1.0 - smoothstep(6.0, 17.0, dist))
				var soil := bank + 0.52 * (1.0 - smoothstep(0.3, 3.7, dist))
				var old := shade.get_pixelv(px)
				shade.set_pixelv(px, Color(minf(old.r, light), maxf(old.g, soil), 0.0))


static func shade_roots(shade: Image, origin: Vector2, trees: PackedVector2Array, pacer: BuildPacer, near := false) -> void:
	var centre := 3 if near else 4
	var width := 2 * centre + 1
	var radius := 3.5 if near else 4.0
	var floor_light := 0.15 if near else 0.28
	var strength := 0.94 if near else 0.72
	var stamp := Image.create(width, width, false, Image.FORMAT_RGBA8)
	for y in width:
		for x in width:
			var r := Vector2(x - centre, y - centre).length()
			var alpha := (1.0 - smoothstep(0.0, radius, r)) * strength
			stamp.set_pixel(x, y, Color(floor_light, floor_light, floor_light, alpha))
	for i in trees.size():
		if pacer != null and i % 256 == 0 and pacer.due():
			await pacer.frame()
		var p := Vector2i((trees[i] - origin) * 0.5)
		shade.blend_rect(stamp, Rect2i(0, 0, width, width), p - Vector2i(centre, centre))
