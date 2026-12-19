extends RefCounted
## Mixed trees and scrub between the safety barriers and distant woodland.

enum Kind { OAK, BIRCH, PINE, SCRUB }
const TILE := 64.0
const SPACING := 4.6
var rng := RandomNumberGenerator.new()


func build(f: TrackFurniture) -> void:
	rng.seed = 7253
	var mat := ShaderMaterial.new()
	mat.shader = preload("fir.gdshader")
	mat.set_shader_parameter("twigs", preload("res://tools/rain/assets/twig_diff.jpg"))
	mat.set_shader_parameter("coverage", preload("res://tools/rain/assets/twig_alpha.jpg"))
	mat.set_shader_parameter("bark", preload("res://tools/rain/assets/bark_diff.jpg"))
	mat.set_shader_parameter("canopy", preload("res://env/surfaces/woodland.png"))
	var meshes := [_hardwood(mat, false), _hardwood(mat, true), _pine(mat), _scrub(mat)]
	var reserved: Array[AABB] = []
	for item: Array in f.items:
		var kind := FurnitureCatalog.kind(item[3])
		var size := Vector3.ZERO
		match kind:
			"pit_building":
				size = Vector3(f.pit_half * 2.0, 0.0, TrackFurniture.PIT_DEPTH + TrackFurniture.PADDOCK_DEPTH)
			"grandstand":
				size = Vector3(FurnitureCatalog.STANDS[item[3]].length, 0.0, FurnitureCatalog.STAND_DEPTH)
			"marshal_post", "floodlight":
				size = Vector3(4.5, 0.0, 4.5)
			_:
				continue
		var xf: Transform3D = item[2]
		reserved.append((xf * AABB(Vector3(0, 0, -size.z), size)).grow(4.5))

	# Adjacent trees share age and species trends. Leave ragged openings in
	# the canopy, with a denser belt of brambles on the sunlit forest edge.
	var grove := FastNoiseLite.new()
	grove.frequency = 0.024
	grove.fractal_octaves = 2
	var cells := {}
	var roots := PackedVector2Array()
	var area := f.track.bounds.grow(64.0)
	for z in ceili(area.size.y / SPACING):
		for x in ceili(area.size.x / SPACING):
			var p := area.position + SPACING * Vector2(x + rng.randf(), z + rng.randf())
			var v := Vector3(p.x, 0.0, p.y)
			var gap := f.behind_barriers(v)
			if gap < 1.6 or gap > 44.0:
				continue
			v.y = f.track.surface_height(p.x, p.y)
			if _occupied(reserved, v):
				continue
			var age := grove.get_noise_2dv(p)
			if gap < 14.0 or rng.randf() < 0.25:
				var reach := minf((gap - 0.4) * 0.6, 2.5)
				for i in (2 if gap < 9.0 else 1):
					var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, reach)
					var height := rng.randf_range(1.0, 3.5) - age
					var base := Vector3(q.x, f.track.surface_height(q.x, q.y) - 0.32, q.y)
					_plant(cells, Kind.SCRUB, base, minf(reach * 1.4, height * 1.7), height)
			if gap < 2.6 or age < rng.randf_range(-0.88, -0.32):
				continue
			var mix := grove.get_noise_2d(p.x + 235.0, p.y) + rng.randf_range(-0.32, 0.32)
			var species := Kind.OAK
			if mix > 0.35 and gap > 7.0:
				species = Kind.PINE
			elif mix < -0.06:
				species = Kind.BIRCH
			var h := rng.randf_range(13.0, 22.0) + 8.0 * age
			if gap < 5.0 or rng.randf() < 0.18:
				h *= rng.randf_range(0.39, 0.72)
			var w := h * rng.randf_range(0.8, 1.15)
			_plant(cells, species, v - Vector3.UP * 0.42, w, h)
			roots.append(p)
	_root_shade(f.track.surfaces.terrain_material, roots)
	for tile: Vector3i in cells:
		var poses: Array = cells[tile]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = meshes[tile.y]
		batch.instance_count = poses.size()
		for i in poses.size():
			batch.set_instance_transform(i, poses[i])
			var tint := Color(0.54, 0.73, 0.88).lerp(Color(0.98, 0.91, 0.67), rng.randf())
			tint *= rng.randf_range(0.53, 1.12)
			tint.a = 1.0 if tile.y == Kind.BIRCH and tint.r > 0.68 else 0.0
			batch.set_instance_custom_data(i, tint)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		if tile.y == Kind.SCRUB:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = 170.0
		else:
			node.visibility_range_end = 380.0
		node.visibility_range_end_margin = 25.0
		f.add_child(node)


func _plant(cells: Dictionary, kind: Kind, v: Vector3, width: float, height: float) -> void:
	var tile := Vector3i(floori(v.x / TILE), kind, floori(v.z / TILE))
	if not cells.has(tile):
		cells[tile] = []
	var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.1, 0.1))
	cells[tile].append(Transform3D(basis * Basis.from_scale(Vector3(width, height, width)), v))


# Extend the existing distant woodland's sky occlusion to the new forest.
func _root_shade(ground: ShaderMaterial, roots: PackedVector2Array) -> void:
	var canopy := ground.get_shader_parameter("canopy_shade") as ImageTexture
	if canopy == null:
		return
	var rect: Vector4 = ground.get_shader_parameter("woodland_rect")
	var shade := canopy.get_image()
	shade.convert(Image.FORMAT_RGBA8)
	var stamp := Image.create(7, 7, false, Image.FORMAT_RGBA8)
	for y in 7:
		for x in 7:
			var r := Vector2(x - 3, y - 3).length()
			stamp.set_pixel(x, y, Color(0.15, 0.15, 0.15, 0.94 * (1.0 - smoothstep(0.0, 3.5, r))))
	for root in roots:
		var p := Vector2i((root - Vector2(rect.x, rect.y)) * 0.5)
		shade.blend_rect(stamp, Rect2i(0, 0, 7, 7), p - Vector2i(3, 3))
	shade.convert(Image.FORMAT_R8)
	canopy.update(shade)


func _occupied(boxes: Array[AABB], v: Vector3) -> bool:
	for box in boxes:
		if box.has_point(v):
			return true
	return false


# Trees are a metre high in mesh space. Put the leaves on the fork tips
# in fixed, tilted planes so the lighting, shadows and reflections agree.
func _hardwood(mat: Material, birch: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var foot := Vector3(0.025, 0.27, -0.015)
	var stem := Vector3(-0.013, 0.73, 0.042)
	var radius := 0.009 if birch else 0.015
	var root := Vector3(0.016, 0.09, -0.011)
	_limb(st, Vector3.ZERO, root, radius * 1.67, radius * 1.04, 7)
	_limb(st, root, foot, radius * 1.04, radius, 7)
	_limb(st, foot, stem, radius, radius * 0.27, 6)
	for i in 9:
		var t := i / 8.0
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.35, 0.35))
		var fork := foot.lerp(stem, t)
		var spread := (0.13 if birch else 0.21) * (1.0 - 0.72 * t * t)
		var arm := fork + axis * spread * 0.42 + Vector3.UP * rng.randf_range(0.038, 0.10)
		var elbow := fork.lerp(arm, 0.47) + axis.cross(Vector3.UP) * sin(3.7 * i) * 0.017
		elbow.y += cos(2.17 * i) * 0.015
		var tip := arm + axis * spread * rng.randf_range(0.24, 0.64) + Vector3.UP * 0.055
		_limb(st, fork, elbow, radius * 0.61, radius * 0.33, 3)
		_limb(st, elbow, arm, radius * 0.33, radius * 0.20, 3)
		_limb(st, arm, tip, radius * 0.20, 0.001, 3)
		var width := rng.randf_range(0.34, 0.51) * (0.72 if birch else 1.0)
		_crown(st, tip, width, rng.randf_range(0.34, 0.47), 0.50 + 0.48 * t)
	st.generate_normals()
	st.index()
	return st.commit()


func _limb(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, sides: int) -> void:
	var axis := (b - a).normalized()
	var radial := axis.cross(Vector3.FORWARD).normalized()
	var tint := Color(0.76, 0.77, 0.74, 0.0)
	# Overlap the tapered ends, so the bark stays closed at each bend.
	a -= axis * r0 * 0.42
	b += axis * r1 * 0.45
	for i in sides:
		var p := radial.rotated(axis, TAU * i / sides)
		var q := radial.rotated(axis, TAU * (i + 1) / sides)
		var uv := Rect2(float(i) / sides, 0.0, 1.0 / sides, a.distance_to(b) * 6.0)
		_quad(st, a + p * r0, a + q * r0, b + q * r1, b + p * r1, uv, tint)


func _crown(st: SurfaceTool, centre: Vector3, width: float, height: float, light: float) -> void:
	var start := rng.randf() * PI
	for i in 2:
		var x := Vector3.RIGHT.rotated(Vector3.UP, start + PI * 0.5 * i) * width * 0.5
		var y := Vector3.UP.rotated(x.normalized(), rng.randf_range(-0.38, 0.38)) * height * 0.5
		y += x * 0.13 * sin(start * 3.0)
		var tint := Color(0.59, 0.79, 0.9) * light
		tint.a = 0.5
		var uv := Rect2(0.25 * rng.randi_range(0, 3), 0.0, 0.25, 0.468)
		_quad(st, centre - x - y, centre + x - y, centre + x + y, centre - x + y, uv, tint)


func _scrub(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for i in 5:
		var base := Vector3.RIGHT.rotated(Vector3.UP, 2.4 * i) * 0.30
		var h := rng.randf_range(0.54, 1.0)
		_crown(st, base + Vector3.UP * h * 0.27, 0.72, h * 1.32, rng.randf_range(0.36, 0.76))
	st.generate_normals()
	st.index()
	return st.commit()


func _pine(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	_limb(st, Vector3.ZERO, Vector3.UP, 0.013, 0.001, 6)
	for i in 95:
		var t := i / 95.0
		var base := Vector3.UP * (0.38 + 0.59 * t)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.35, 0.35))
		var span := (0.04 + 0.15 * sin(PI * t)) * rng.randf_range(0.55, 1.18)
		var tip := base + (axis + Vector3.UP * (t - 0.24 + rng.randf_range(-0.3, 0.25))) * span
		var tint := Color(0.41, 0.61, 0.59) * rng.randf_range(0.65, 1.1) * (0.52 + 0.48 * t)
		tint.a = 1.0
		for angle in [-0.63, 0.63]:
			var wing := axis.cross(Vector3.UP).rotated(axis, angle) * span * 0.52
			_quad(st, base - wing, base + wing, tip + wing, tip - wing, Rect2(0.30, 0.40, 0.34, 0.38), tint)
	st.generate_normals()
	st.index()
	return st.commit()


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, rect: Rect2, tint: Color) -> void:
	var points := [a, b, c, d]
	var coords := [Vector2(0, 1), Vector2.ONE, Vector2.RIGHT, Vector2.ZERO]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint)
		st.set_uv(rect.position + rect.size * coords[i])
		st.add_vertex(points[i])
