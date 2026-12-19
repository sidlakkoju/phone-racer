extends "res://tools/rain/forest.gd"
## Mixed woodland for the playable desktop track. Fit the lower edge of
## the forest to the actual runoffs, pits and buildings on each circuit.
## Reuse the showcase's tapering bark mesh and bend each spray in 3D.

const ATLAS := preload("branches.webp")
const CELL := 64.0
const ROOT_MARGIN := 2.0

var layer := Node3D.new()
var leaves := ShaderMaterial.new()
var soil: ShaderMaterial
var horizon: ShaderMaterial
var distant_shade: ImageTexture
var full_shade: ImageTexture


func plant(f: TrackFurniture, shade: Image) -> void:
	layer.name = "Groves"
	f.add_child(layer)
	rng.seed = 15763
	var meshes := [_deciduous(false), _deciduous(true), _spruce(), _understory()]
	var cells := {}
	var roots := _layout(f, cells)
	soil = f.track.surfaces.terrain_material
	horizon = f.woodland_material
	distant_shade = soil.get_shader_parameter("canopy_shade")
	# Cache both sets of shadows. Reuse the CPU image at startup, with
	# a readback only if the player raises the graphics tier mid-lap.
	if shade == null:
		shade = distant_shade.get_image()
	shade.convert(Image.FORMAT_RGBA8)
	Woodland.shade_roots(shade, f.track.bounds.grow(Woodland.BORDER).position, roots, null, true)
	shade.convert(Image.FORMAT_R8)
	full_shade = ImageTexture.create_from_image(shade)
	for tile: Vector3i in cells:
		_batch(tile.y, meshes[tile.y], cells[tile])
	_backdrop(f)


## Fill the far slopes with a succession of saplings below taller trees.
## Keep this second belt cheap. Its trunks lie beyond the regular forest,
## so we share the horizon material and omit distant shadow casters.
func _backdrop(f: TrackFurniture) -> void:
	var area := f.track.bounds.grow(Woodland.BORDER)
	var mask := Woodland._reserve(f, area)
	var step := maxf(6.0, sqrt(area.get_area() / 24000.0))
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi_range(0, 65535)
	noise.frequency = 0.014
	var flat := PackedVector2Array()
	for z in floori(area.size.y / step):
		for x in floori(area.size.x / step):
			var p := Vector2(x + rng.randf(), z + rng.randf()) * step
			if mask.get_pixelv(Vector2i(p)).r > 0.0:
				continue
			p += area.position
			if not Playground.contains(Vector3(p.x, 0, p.y), 26.0):
				flat.append(p)
	var heights := f.ground(flat)
	var quad := QuadMesh.new()
	quad.material = horizon
	quad.custom_aabb = AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 1, 1.2))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = flat.size()
	for i in flat.size():
		var p := flat[i]
		var edge := noise.get_noise_2dv(p)
		var sapling := rng.randf() < 0.37 - 0.34 * edge
		var fir := noise.get_noise_2d(p.y + 200.0, p.x) > rng.randf_range(-0.22, 0.12)
		var h := maxf(6.0, rng.randf_range(10.0, 19.0) + 13.0 * edge)
		var w := h * rng.randf_range(0.90, 1.19)
		var species := 0.75 if fir else 0.0
		if sapling:
			h = rng.randf_range(4.8, 10.0)
			w = h * rng.randf_range(1.1, 1.6)
			species = -1.0
		elif fir:
			w *= 0.64
			h *= 1.22
		var base := Vector3(p.x, heights[i] - 0.41, p.y)
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, h, w)), base))
		batch.set_instance_custom_data(i, Color(species, 0.5, rng.randf(), rng.randf()))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.add_child(node)


func _layout(f: TrackFurniture, cells: Dictionary) -> PackedVector2Array:
	rng.seed = f.track.layout_hash() ^ 7253
	var density := FastNoiseLite.new()
	density.seed = rng.randi_range(0, 65535)
	density.frequency = 0.015
	density.fractal_octaves = 3
	var roots := PackedVector2Array()
	var area := f.track.bounds.grow(21.0)
	var mask := _clearance(f, area)
	# Bound startup work on large user-drawn circuits.
	var step := maxf(6.1, sqrt(area.get_area() / 17500.0))
	var candidates := PackedVector2Array()
	for z in floori(area.size.y / step):
		for x in floori(area.size.x / step):
			var p := Vector2(x + rng.randf(), z + rng.randf()) * step
			if mask.get_pixelv(Vector2i(p)).r > 0.9:
				continue
			p += area.position
			if not Playground.contains(Vector3(p.x, 0, p.y), 24.0):
				candidates.append(p)
	var heights := f.ground(candidates)
	for i in candidates.size():
		var p := candidates[i]
		var base := Vector3(p.x, heights[i], p.y)
		var edge := mask.get_pixelv(Vector2i(p - area.position)).r
		var age := density.get_noise_2dv(p)
		var variety := density.get_noise_2d(p.x + 200.0, p.y) + rng.randf_range(-0.21, 0.21)
		# A patch can extend across a clearing or follow a copse into shade.
		# Let dry ground show between the patches, never a row of bushes.
		var meadow := density.get_noise_2d(p.x - 235.0, p.y * 1.6)
		if meadow > rng.randf_range(-0.66, -0.08) and (edge > 0.0 or rng.randf() < 0.34):
			var span := rng.randf_range(2.8, 5.8)
			var height := rng.randf_range(0.72, 2.8) + meadow * 0.7
			for j in rng.randi_range(4, 12):
				var r := rng.randf()
				var q := p + Vector2.from_angle(rng.randf() * TAU) * span * r
				if not area.has_point(q) or mask.get_pixelv(Vector2i(q - area.position)).r > 0.9:
					continue
				var h := maxf(0.43, height * (1.0 - r * 0.67) * rng.randf_range(0.71, 1.18))
				var v := Vector3(q.x, f.track.surface_height(q.x, q.y) - 0.11, q.y)
				_place(cells, Kind.SCRUB, v, minf(1.0 + h * 0.86, 2.8), h)
		if edge > 0.5 or age < rng.randf_range(-0.38, -0.002):
			continue
		var size := rng.randf_range(11.5, 19.0) + 7.0 * age
		var kind := Kind.OAK
		if variety > 0.08:
			kind = Kind.PINE
			size *= 1.26
		elif variety < -0.24:
			kind = Kind.BIRCH
		if edge > 0.0 or rng.randf() < 0.16:
			size *= rng.randf_range(0.44, 0.81)
		var width := minf(size * rng.randf_range(0.77, 1.35), 11.0 if edge > 0.0 else 20.0)
		_place(cells, kind, base - Vector3.UP * 0.43, width, size)
		roots.append(p)
	return roots


func set_wet(wet: bool) -> void:
	leaves.shader = Graphics.shader("res://tools/woodland/grove.gdshader", false, "" if wet else "DRY_CROWN")
	leaves.set_shader_parameter("canopy", ATLAS)
	leaves.set_shader_parameter("bark", preload("res://tools/rain/assets/bark_diff.jpg"))
	leaves.set_shader_parameter("wet", 1.0 if wet else 0.0)


func activate(enabled: bool) -> void:
	layer.visible = enabled
	soil.set_shader_parameter("canopy_shade", full_shade if enabled else distant_shade)
	horizon.set_shader_parameter("canopy", ATLAS if enabled else load(Woodland.ATLAS))
	horizon.set_shader_parameter("detailed", enabled)


## Rasterize the barrier setbacks in three bands at one metre per texel.
## Two rectangles cover a disc, including abrupt steps between different
## wall types. The tightest restriction wins at crossings and in hairpins.
func _clearance(f: TrackFurniture, area: Rect2) -> Image:
	var mask := Image.create(ceili(area.size.x), ceili(area.size.y), false, Image.FORMAT_R8)
	for band: Vector2 in [Vector2(17.0, 0.25), Vector2(6.5, 0.75), Vector2(ROOT_MARGIN, 1.0)]:
		for i in f.n:
			var p := Vector2(f.pts[i].x, f.pts[i].z) - area.position
			var a := f._barrier_back(i, -1)
			var b := f._barrier_back(i, 1)
			var back := maxf(a, b)
			if minf(a, b) < 0.0:
				back = maxf(back, TrackFurniture.NO_BARRIER_CLEAR)
			var arm := Vector2(1.0, 0.71) * (back + band.x)
			_fill(mask, Rect2(p - arm, arm * 2.0), band.y)
			arm = Vector2(arm.y, arm.x)
			_fill(mask, Rect2(p - arm, arm * 2.0), band.y)
	for item: Array in f.items:
		var size := Vector3.ZERO
		match FurnitureCatalog.kind(item[3]):
			"pit_building":
				size = Vector3(f.pit_half * 2.0, 0.0, f.PIT_DEPTH + f.PADDOCK_DEPTH)
			"grandstand":
				size = Vector3(FurnitureCatalog.STANDS[item[3]].length, 0.0, f.STAND_DEPTH)
			"marshal_post", "floodlight":
				size = Vector3(4.5, 0.0, 4.5)
			_:
				continue
		var xf: Transform3D = item[2]
		var box := (xf * AABB(Vector3(0, 0, -size.z), size)).grow(5.0)
		var start := Vector2(box.position.x, box.position.z) - area.position
		_fill(mask, Rect2(start, Vector2(box.size.x, box.size.z)), 1.0)
	return mask


func _fill(mask: Image, rect: Rect2, value: float) -> void:
	var low := Vector2i(rect.position.floor())
	var size := Vector2i(rect.end.ceil()) - low
	mask.fill_rect(Rect2i(low, size), Color(value, 0.0, 0.0))


func _place(cells: Dictionary, kind: Kind, base: Vector3, width: float, height: float) -> void:
	var cell := Vector3i(floori(base.x / CELL), kind, floori(base.z / CELL))
	if not cells.has(cell):
		cells[cell] = []
	var turn := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.045, 0.045))
	cells[cell].append(Transform3D(turn * Basis.from_scale(Vector3(width, height, width)), base))


func _batch(kind: Kind, mesh: Mesh, poses: Array) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		var tint := Color(0.55, 0.77, 0.98).lerp(Color(1.18, 0.91, 0.48), rng.randf())
		if kind == Kind.PINE:
			tint = tint.lerp(Color(0.59, 0.88, 1.06), 0.58)
		tint *= rng.randf_range(0.72, 1.2)
		tint.a = 1.0 if kind == Kind.BIRCH else 0.0
		batch.set_instance_custom_data(i, tint)
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	if kind == Kind.SCRUB:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 155.0
	else:
		node.visibility_range_end = 315.0
	node.visibility_range_end_margin = 24.0
	layer.add_child(node)


## Atlas rows are broadleaf sprays, complete trees for the horizon,
## shrubs and fern, then fir shoots and a flowering plant. Each spray
## curves around its own axis, independent of the camera or the sun.
func _spray(st: SurfaceTool, cell: int, foot: Vector3, top: Vector3, width: Vector3, light: float) -> void:
	var uv := Rect2((cell % 4) * 0.25, (cell >> 2) * 0.25, 0.125, 0.25)
	var tint := Color(0.96, 1.0, 0.93) * light
	tint.a = 1.0
	var lift := width.normalized().cross(top - foot) * rng.randf_range(-0.23, 0.23)
	var left := top - width + lift
	var right := top + width + lift
	_quad(st, foot - width, foot, top, left, uv, tint)
	uv.position.x += 0.125
	_quad(st, foot, foot + width, right, top, uv, tint)


## Young birches are slender, with drooping lateral shoots. Older trees
## divide just above the trunk and reach upwards around several leaders.
func _deciduous(birch: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(leaves)
	var foot := Vector3(0.009, 0.22 if birch else 0.165, -0.014)
	var r := 0.007 if birch else 0.014
	_limb(st, Vector3.ZERO, foot, r * 1.55, r, 7)
	var forks := 2 if birch else 4
	for j in forks:
		var out := Vector3.RIGHT.rotated(Vector3.UP, j * 2.4)
		var extent := 0.072 if birch else rng.randf_range(0.13, 0.24)
		var elbow := foot + Vector3.UP * 0.215 + out * extent * 0.51
		var leader := foot + out * extent + Vector3.UP * (0.61 - j * 0.045)
		_limb(st, foot, elbow, r * 0.73, r * 0.46, 5)
		_limb(st, elbow, leader, r * 0.46, 0.0012, 4)
		for k in 9:
			var t := (k + 1) / 9.0
			var base := elbow.lerp(leader, t) if k > 0 else foot.lerp(elbow, 0.72)
			var axis := out.rotated(Vector3.UP, k * 2.39 + rng.randf_range(-0.5, 0.5))
			var span := rng.randf_range(0.084, 0.195) * (0.75 if birch else 1.0)
			var tip := base + axis * span + Vector3.UP * rng.randf_range(0.01, 0.087)
			_limb(st, base, tip, 0.0034, 0.0006, 3)
			var reach := 0.133 if birch else 0.182
			var height := rng.randf_range(0.115, 0.21)
			var light := 0.60 + t * 0.53
			for angle: float in [0.0, 1.32]:
				var wing := axis.cross(Vector3.UP).rotated(Vector3.UP, angle)
				wing *= reach * rng.randf_range(0.66, 1.12)
				var delta := axis * 0.051 + Vector3.UP * height
				if birch and t < 0.79 and angle > 0.0:
					delta.y *= -0.84
				_spray(st, rng.randi_range(0, 3), tip - delta * 0.24, tip + delta * 0.84, wing, light)
	st.generate_normals()
	st.index()
	return st.commit()


## Bare limbs below the canopy, then long sweeping tiers of needles.
func _spruce() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(leaves)
	_limb(st, Vector3.ZERO, Vector3.UP, 0.012, 0.001, 7)
	for i in 16:
		var base := Vector3.UP * (0.06 + i * 0.012)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		_limb(st, base, base + (axis - Vector3.UP * 0.45) * rng.randf_range(0.034, 0.090), 0.0022, 0.00046, 3)
	# Keep a twiggy inner silhouette all the way to the tip. Outer
	# sprays overlap this core and project far enough to catch light.
	for i in 2:
		var wing := Vector3.RIGHT.rotated(Vector3.UP, i * PI * 0.5) * (0.165 + 0.025 * i)
		_spray(st, 6 + i, Vector3.ZERO, Vector3.UP, wing, 0.73)
	for i in 63:
		var t := i / 62.0
		var base := Vector3.UP * (0.22 + 0.78 * t)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.39, 0.39))
		var span := (0.022 + 0.214 * (1.0 - t * t) * (1.0 - 0.30 * t)) * rng.randf_range(0.55, 1.21)
		var tip := base + (axis + Vector3.UP * (t - 0.56 + rng.randf_range(-0.27, 0.21))) * span
		var light := rng.randf_range(0.57, 1.07) * (0.71 + 0.35 * t)
		for angle: float in [-0.66, 0.66]:
			var wing := axis.cross(Vector3.UP).rotated(axis, angle) * span * 0.52
			_spray(st, rng.randi_range(12, 14), base, tip, wing, light)
	st.generate_normals()
	st.index()
	return st.commit()


func _understory() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(leaves)
	for i in 14:
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		var shoot := i < 4
		var base := axis * (0.08 if shoot else 0.36)
		var top := base + axis * 0.18 + Vector3.UP * rng.randf_range(0.46, 1.0) * (1.0 if shoot else 0.41)
		var wing := axis.cross(Vector3.UP) * rng.randf_range(0.22, 0.4)
		var cell := rng.randi_range(8, 10) if shoot else 11
		if i % 5 == 4:
			cell = 15
		_spray(st, cell, base, top, wing, rng.randf_range(0.54, 1.0))
	st.generate_normals()
	st.index()
	return st.commit()
