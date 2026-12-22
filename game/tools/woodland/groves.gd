extends "res://tools/rain/forest.gd"
## Mixed woodland for the playable desktop track. Fit the lower edge of
## the forest to the actual runoffs, pits and buildings on each circuit.
## Reuse the showcase's tapering bark mesh and bend each spray in 3D.

const ATLAS := preload("branches.webp")
const CELL := 64.0
const ROOT_MARGIN := 2.0
# Keep the handoff beyond the 160 m desktop shadow cascades. The Godot
# visibility range below only drops batches that have already faded out.
const TREE_FADE := Vector2(212.0, 288.0)
const SCRUB_FADE := Vector2(82.0, 136.0)

var layer := Node3D.new()
var leaves := ShaderMaterial.new()
var bank_leaves: ShaderMaterial
var soil: ShaderMaterial
var horizon: ShaderMaterial
var basic_horizon: Shader
var distant_shade: ImageTexture
var full_shade: ImageTexture


func plant(f: TrackFurniture, shade: Image) -> void:
	layer.name = "Groves"
	f.add_child(layer)
	rng.seed = 15763
	# Two growth habits in each species. Choose one per tile so a
	# forest region still costs at most one draw per species and pass.
	var meshes := []
	for variety in 2:
		meshes.append([_deciduous(false, variety), _deciduous(true, variety), _spruce(variety), _understory()])
	var cells := {}
	var roots := _layout(f, cells)
	soil = f.track.surfaces.terrain_material
	horizon = f.woodland_material
	basic_horizon = horizon.shader
	distant_shade = soil.get_shader_parameter("canopy_shade")
	# Cache both sets of shadows. Reuse the CPU image at startup, with
	# a readback only if the player raises the graphics tier mid-lap.
	if shade == null:
		shade = distant_shade.get_image()
	shade.convert(Image.FORMAT_RGBA8)
	Woodland.shade_roots(shade, f.track.bounds.grow(Woodland.BORDER).position, roots, null, true)
	Woodland.finish_shade(f, shade)
	full_shade = ImageTexture.create_from_image(shade)
	var crowns: Array[Transform3D] = []
	var colours := PackedColorArray()
	for tile: Vector3i in cells:
		_batch(tile.y, meshes[hash(tile) & 1][tile.y], cells[tile], crowns, colours)
	_distant_crowns(crowns, colours)
	_backdrop(f)
	if not f.bank_scrub.is_empty():
		# Only plants next to the road need the circuit's floodlight maps.
		bank_leaves = ShaderMaterial.new()
		bank_leaves.shader = Graphics.shader("res://tools/woodland/grove.gdshader", false, "BANK_SCRUB")
		bank_leaves.set_shader_parameter("canopy", ATLAS)
		bank_leaves.set_shader_parameter("scrub_fade", SCRUB_FADE)
		cells.clear()
		for xf in f.bank_scrub:
			var tile := Vector2i(floori(xf.origin.x / CELL), floori(xf.origin.z / CELL))
			cells.get_or_add(tile, []).append(xf)
		for tile: Vector2i in cells:
			_batch(Kind.SCRUB, meshes[hash(tile) & 1][Kind.SCRUB], cells[tile], crowns, colours, bank_leaves)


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
		var w := h * rng.randf_range(0.77, 1.19)
		var species := 0.75 if fir else 0.0
		if sapling:
			h = rng.randf_range(4.8, 10.0)
			w = h * rng.randf_range(1.1, 1.6)
			species = -1.0
		elif fir:
			w *= 0.57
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
			var span := rng.randf_range(2.8, 6.4)
			var height := rng.randf_range(0.62, 3.24) + meadow * 0.76
			for j in rng.randi_range(4, 12):
				var r := rng.randf()
				var q := p + Vector2.from_angle(rng.randf() * TAU) * span * r
				if not area.has_point(q) or mask.get_pixelv(Vector2i(q - area.position)).r > 0.9:
					continue
				var h := maxf(0.43, height * (1.0 - r * 0.64) * rng.randf_range(0.67, 1.27))
				var v := Vector3(q.x, f.track.surface_height(q.x, q.y) - 0.11, q.y)
				_place(cells, Kind.SCRUB, v, minf(1.0 + h * 1.11, 2.9), h)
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
		var width := minf(size * rng.randf_range(0.74, 1.34), 11.0 if edge > 0.0 else 20.0)
		_place(cells, kind, base - Vector3.UP * 0.43, width, size)
		roots.append(p)
	return roots


func set_wet(wet: bool) -> void:
	leaves.shader = preload("grove.gdshader")
	leaves.set_shader_parameter("canopy", ATLAS)
	leaves.set_shader_parameter("tree_fade", TREE_FADE)
	leaves.set_shader_parameter("scrub_fade", SCRUB_FADE)
	leaves.set_shader_parameter("bark", preload("res://tools/rain/assets/bark_diff.jpg"))
	leaves.set_shader_parameter("wet", 1.0 if wet else 0.0)
	if bank_leaves != null:
		bank_leaves.set_shader_parameter("wet", float(wet))


func activate(enabled: bool) -> void:
	layer.visible = enabled
	soil.set_shader_parameter("canopy_shade", full_shade if enabled else distant_shade)
	var sun: Variant = horizon.get_shader_parameter("rain_sun")
	horizon.shader = preload("horizon.gdshader") if enabled else basic_horizon
	horizon.set_shader_parameter("canopy", ATLAS if enabled else load(Woodland.ATLAS))
	horizon.set_shader_parameter("rain_sun", sun)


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
	Woodland.reserve_furniture(f, area, mask, true)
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


func _batch(kind: Kind, mesh: Mesh, poses: Array, crowns: Array[Transform3D], colours: PackedColorArray, material: ShaderMaterial = null) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = poses.size()
	var box := mesh.get_aabb()
	# Expand in local space for the maximum lean and a gust in rain.
	var envelope := box.grow(0.08)
	var bounds := AABB(poses[0].origin, Vector3.ZERO)
	for i in poses.size():
		var pose: Transform3D = poses[i]
		bounds = bounds.merge(pose * envelope)
		batch.set_instance_transform(i, pose)
		var tint := Color(0.58, 0.72, 0.91).lerp(Color(1.07, 0.83, 0.64), rng.randf())
		if kind == Kind.PINE:
			tint = tint.lerp(Color(0.52, 0.69, 0.95), 0.72)
		elif kind == Kind.SCRUB:
			tint *= Color(0.68, 0.83, 0.74)
		elif kind == Kind.BIRCH:
			tint *= Color(1.05, 1.12, 1.1)
		tint *= rng.randf_range(0.72, 1.2)
		# Custom alpha tags scrub (-1), ordinary trees (0), birch (1)
		# and distant broadleaves (2/3) or spruces (4/5). RGB is shared.
		tint.a = -1.0 if kind == Kind.SCRUB else float(kind == Kind.BIRCH)
		batch.set_instance_custom_data(i, tint)
		if kind != Kind.SCRUB:
			var w := pose.basis.x.length() * (box.size.x + box.size.z) * 0.45
			var h := pose.basis.y.length() * box.end.y
			crowns.append(Transform3D(Basis.from_scale(Vector3(w, h, w)), pose.origin))
			tint.a = (4.0 if kind == Kind.PINE else 2.0) + float(hash(pose.origin) & 1)
			colours.append(tint)
	# Godot tests a single distance to the batch centre. Keep even
	# the nearest root past its fade end before dropping this draw.
	batch.custom_aabb = bounds
	var radius_sq := 0.0
	for pose: Transform3D in poses:
		radius_sq = maxf(radius_sq, bounds.get_center().distance_squared_to(pose.origin))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = material
	if kind == Kind.SCRUB:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var reach := SCRUB_FADE.y if kind == Kind.SCRUB else TREE_FADE.y
	node.visibility_range_end = reach + sqrt(radius_sq)
	layer.add_child(node)


## One static draw for the same trees beyond branch range. No shadow or
## RT duplicates. The shader uses each original root and the same tint.
func _distant_crowns(poses: Array[Transform3D], colours: PackedColorArray) -> void:
	if poses.is_empty():
		return
	var quad := QuadMesh.new()
	quad.material = leaves
	# Keep the spruce needles aligned as the silhouette narrows.
	quad.subdivide_depth = 2
	quad.center_offset = Vector3.UP * 0.5
	quad.custom_aabb = AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 1, 1.2))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		batch.set_instance_custom_data(i, colours[i])
	var node := MultiMeshInstance3D.new()
	node.name = "DistantCrowns"
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.add_child(node)


## Atlas rows are broadleaf sprays, complete trees for the horizon,
## shrubs and fern, then fir shoots and a flowering plant. Each spray
## curves around its own axis, independent of the camera or the sun.
func _spray(st: SurfaceTool, cell: int, foot: Vector3, top: Vector3, width: Vector3, light: float) -> void:
	# Fold the outer corners so that the branch has both depth and
	# a drooping silhouette. Alpha above 0.25 separates leaves from
	# solid wood in the raster shader and RT canopy proxy.
	var forward := (top - foot).normalized()
	var across := width.normalized()
	var tip := (top - foot).length()
	var fold := across.cross(forward) * tip * rng.randf_range(-0.34, 0.34)
	var centre := foot.lerp(top, 0.25) - Vector3.UP * tip * 0.14
	var arch := Vector3.UP * tip * 0.21
	var points := [foot - width * 0.8, foot, foot + width * 0.8,
			top - width + fold - arch, top, top + width + fold - arch]
	var corner := Vector2(cell % 4, cell >> 2) * 0.25
	var colors := PackedColorArray()
	for i in points.size():
		var p: Vector3 = points[i]
		var encoded := (p - centre).normalized() * 0.5 + Vector3.ONE * 0.5
		var gain := light * (0.85 if i < 3 else 1.10)
		colors.append(Color(encoded.x, encoded.y, encoded.z, 0.27 + 0.5 * gain))
	for i in [0, 1, 4, 0, 4, 3, 1, 2, 5, 1, 5, 4]:
		st.set_color(colors[i])
		st.set_uv(corner + Vector2((i % 3) * 0.125, 0.25 if i < 3 else 0.0))
		st.add_vertex(points[i])


## Young birches are slender, with drooping lateral shoots. Older trees
## divide just above the trunk and reach upwards around several leaders.
func _deciduous(birch: bool, variety := 0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(leaves)
	var foot := Vector3(0.009, 0.22 if birch else 0.165, -0.014)
	foot.y += 0.045 * variety
	var r := 0.008 if birch else 0.014
	var dogleg := foot * 0.56 + Vector3.RIGHT * rng.randf_range(-0.012, 0.012)
	_limb(st, Vector3.ZERO, dogleg, r * 1.55, r * 1.17, 6)
	_limb(st, dogleg, foot, r * 1.17, r, 6)
	var forks := 2 if birch else 4
	for j in forks:
		var out := Vector3.RIGHT.rotated(Vector3.UP, j * 2.4)
		var extent := 0.072 if birch else rng.randf_range(0.15, 0.235)
		var elbow := foot + Vector3.UP * rng.randf_range(0.135, 0.21) + out * extent * 0.51
		var rise := (0.83 - 0.046 * j) if birch else (0.82 - j * 0.045)
		var leader := Vector3.UP * rise + out * extent
		_limb(st, foot, elbow, r * 0.73, r * 0.46, 5)
		_limb(st, elbow, leader, r * 0.46, 0.0012, 4)
		for k in 9:
			var t := (k + 1) / 9.0
			var base := elbow.lerp(leader, t) if k > 0 else foot.lerp(elbow, 0.72)
			var axis := out.rotated(Vector3.UP, k * 2.39 + rng.randf_range(-0.5, 0.5))
			var span := rng.randf_range(0.087, 0.178) * (0.76 if birch else 1.0)
			span *= 1.0 - 0.53 * t * t
			var tip := base + axis * span + Vector3.UP * rng.randf_range(0.01, 0.078)
			_limb(st, base, tip, 0.0034, 0.0006, 3)
			var reach := 0.114 if birch else 0.162
			var height := rng.randf_range(0.106, 0.192)
			var light := 0.64 + t * 0.44
			for angle: float in [0.0, 1.32]:
				var wing := axis.cross(Vector3.UP).rotated(Vector3.UP, angle)
				wing *= reach * rng.randf_range(0.66, 1.12)
				# Birch twigs bow down on one side. Oak leaves form
				# broad, flattish sprays which turn up at the tip.
				var delta := axis * (0.064 + variety * 0.031) + Vector3.UP * height
				if birch and t < 0.75 and angle > 0.0:
					delta.y *= -0.71
				elif angle > 0.0:
					delta.y *= 0.69
				var start := tip - delta * 0.25 - axis * span * 0.43
				_spray(st, rng.randi_range(0, 3), start, tip + delta * 0.82, wing, light)
	st.generate_normals()
	st.index()
	return st.commit()


## Bare limbs below the canopy, then long sweeping tiers of needles.
func _spruce(variety := 0) -> ArrayMesh:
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
		var base := Vector3.UP * (0.19 + variety * 0.09 + (0.81 - variety * 0.09) * t)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.39, 0.39))
		var span := (0.014 + (0.244 + variety * 0.055) * (1.0 - t * t) * (1.0 - 0.36 * t)) * rng.randf_range(0.55, 1.21)
		var tip := base + (axis + Vector3.UP * (t - 0.65 + variety * 0.22 + rng.randf_range(-0.36, 0.23))) * span
		var light := rng.randf_range(0.57, 1.07) * (0.71 + 0.35 * t)
		for angle: float in [-0.64, 0.53]:
			var wing := axis.cross(Vector3.UP).rotated(axis, angle) * span * 0.5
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
		var shoot := i < 6
		var base := axis * (0.16 if shoot else 0.35)
		var top := base + axis * rng.randf_range(0.08, 0.19) + Vector3.UP * rng.randf_range(0.43, 1.0) * (1.0 if shoot else 0.49)
		var wing := axis.cross(Vector3.UP) * rng.randf_range(0.27, 0.46)
		var cell := rng.randi_range(8, 10) if shoot else 11
		if i < 3:
			cell = i
		if i == 9:
			cell = 15
		_spray(st, cell, base, top, wing, rng.randf_range(0.54, 1.0))
	st.generate_normals()
	st.index()
	return st.commit()
