extends RefCounted
## Mixed trees and scrub between the safety barriers and distant woodland.

enum Kind { OAK, BIRCH, PINE, SCRUB }
const TILE := 64.0
const SPACING := 5.05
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
				size = Vector3(f.pit_half * 2.0, 0.0, FurnitureCatalog.PIT_DEPTH + FurnitureCatalog.PADDOCK_DEPTH)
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
			if gap < 17.0 or rng.randf() < 0.30:
				var reach := minf((gap - 0.4) * 0.6, 2.5)
				for i in (3 if gap < 11.0 else 1):
					var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, reach)
					var height := maxf(0.6, rng.randf_range(0.69, 3.5) - age)
					var base := Vector3(q.x, f.track.surface_height(q.x, q.y) - 0.22, q.y)
					if _occupied(reserved, base):
						continue
					# Keep even the outermost twigs on the forest side of the rail.
					var clear := gap - p.distance_to(q) - 0.1 * height
					_plant(cells, Kind.SCRUB, base, minf(clear, minf(reach * 1.4, height * 1.7)), height)
			if gap < 2.6 or age < rng.randf_range(-0.88, -0.32):
				continue
			var mix := grove.get_noise_2d(p.x + 235.0, p.y) + rng.randf_range(-0.32, 0.32)
			var species := Kind.OAK
			if mix > 0.24 and gap > 5.0:
				species = Kind.PINE
			elif mix < -0.06:
				species = Kind.BIRCH
			var h := rng.randf_range(13.0, 22.0) + 8.0 * age
			if gap < 5.0 or rng.randf() < 0.18:
				h *= rng.randf_range(0.39, 0.72)
			if species == Kind.PINE:
				h *= 1.28
			var w := minf(h * rng.randf_range(0.81, 1.15), 2.75 * gap)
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
			var tint := Color(0.42, 0.71, 0.96).lerp(Color(1.0, 0.87, 0.43), rng.randf())
			tint *= rng.randf_range(0.67, 1.17)
			tint.a = 1.0 if tile.y == Kind.BIRCH and tint.r > 0.44 else 0.0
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


func _plant(cells: Dictionary, kind: Kind, v: Vector3, width: float, height: float, lean := 0.1) -> void:
	var tile := Vector3i(floori(v.x / TILE), kind, floori(v.z / TILE))
	if not cells.has(tile):
		cells[tile] = []
	var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-lean, lean))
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


# Clearance is horizontal, including on slopes below a grandstand.
func _occupied(boxes: Array[AABB], v: Vector3) -> bool:
	for box in boxes:
		if box.has_point(Vector3(v.x, box.get_center().y, v.z)):
			return true
	return false


# One-metre trees. Each limb forks again at its elbow, bearing separate
# clusters at different depths. Nothing turns to follow the camera.
func _hardwood(mat: Material, birch: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var root := Vector3(0.008, 0.08, -0.005)
	var foot := Vector3(0.019, 0.23 if birch else 0.17, -0.012)
	var stem := Vector3(-0.018, 0.87 if birch else 0.78, 0.022)
	var r := 0.007 if birch else 0.012
	_limb(st, Vector3.ZERO, root, r * 1.86, r * 1.07, 7)
	_limb(st, root, foot, r * 1.07, r, 7)
	_limb(st, foot, stem, r, r * 0.15, 6)
	var count := 10 if birch else 12
	for i in count:
		var t := i / float(count - 1)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.38, 0.38))
		var side := axis.cross(Vector3.UP)
		var fork := foot.lerp(stem, t)
		var spread := (0.125 if birch else 0.208) * rng.randf_range(0.72, 1.22) * (1.0 - 0.69 * t * t)
		var bend := fork + axis * spread * 0.43 + side * rng.randf_range(-0.034, 0.034)
		bend.y += rng.randf_range(0.015, 0.079)
		var end := bend + axis * spread * 0.43 + Vector3.UP * rng.randf_range(0.03, 0.093)
		var width := r * (0.63 - t * 0.48)
		_limb(st, fork, bend, width, width * 0.59, 3)
		_limb(st, bend, end, width * 0.59, width * 0.32, 3)
		var light := lerpf(0.59, 1.24, t)
		for k: float in [-1.0, 1.0]:
			var joint := bend if k < 0 else end
			var tip := joint + (axis + side * k) * spread * 0.42
			tip.y += rng.randf_range(0.01, 0.085)
			_limb(st, joint, tip, width * 0.42, 0.0004, 3)
			var w := rng.randf_range(0.21, 0.33) * (0.73 if birch else 1.0)
			_crown(st, tip, w, rng.randf_range(0.18, 0.305), light * rng.randf_range(0.68, 1.06))
		if i % 3 == 1:
			# Thin, low twigs arching out from under the leaf layer.
			var stub := bend + (axis - side * 0.55) * spread * 0.69
			_limb(st, bend, stub, 0.0019, 0.0005, 3)
			_crown(st, stub, 0.145, 0.117, light * 0.82)
	_crown(st, stem + Vector3.UP * 0.092, 0.20 if birch else 0.31, 0.24, 1.23)
	st.generate_normals()
	st.index()
	return st.commit()


func _limb(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, sides: int) -> void:
	var axis := (b - a).normalized()
	var radial := axis.cross(Vector3.FORWARD).normalized()
	var tint := Color(0.41, 0.47, 0.53, 0.0)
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
		var y := Vector3.UP.rotated(x.normalized(), rng.randf_range(-0.87, 0.87)) * height * 0.5
		y += x * rng.randf_range(-0.24, 0.24)
		var tint := Color(0.79, 0.84, 0.77) * light
		tint.a = 0.5
		var uv := Rect2(0.25 * rng.randi_range(0, 3), 0.0, 0.25, 0.393)
		if i == 0:
			# Wrap the denser central spray around a raised midrib. The
			# folded edges turn away from one another when seen in profile.
			var ridge := centre + x.cross(y).normalized() * width * 0.19
			uv.size.x *= 0.5
			_quad(st, centre - x - y, ridge - y, ridge + y, centre - x + y, uv, tint)
			uv.position.x += uv.size.x
			_quad(st, ridge - y, centre + x - y, centre + x + y, ridge + y, uv, tint)
		else:
			_quad(st, centre - x - y, centre + x - y, centre + x + y, centre - x + y, uv, tint)


func _scrub(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for i in 8:
		var base := Vector3.RIGHT.rotated(Vector3.UP, 2.4 * i) * 0.31
		var h := rng.randf_range(0.26, 0.96)
		var tip := base + Vector3.UP * h * 0.62
		_limb(st, Vector3.ZERO, tip, 0.009, 0.001, 3)
		_crown(st, tip, rng.randf_range(0.43, 0.74), h, rng.randf_range(0.51, 1.04))
	st.generate_normals()
	st.index()
	return st.commit()


# Taper in irregular whorls. The thin, dry lower sticks give way to
# down-swept branches and then narrower, upright shoots near the leader.
func _pine(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	_limb(st, Vector3.ZERO, Vector3.UP, 0.011, 0.001, 7)
	for i in 13:
		var base := Vector3.UP * (0.13 + i * 0.018)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		_limb(st, base, base + (axis - Vector3.UP * 0.32) * rng.randf_range(0.017, 0.085), 0.002, 0.00035, 3)
	for i in 78:
		var t := i / 77.0
		var base := Vector3.UP * (0.30 + 0.69 * t)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.35, 0.35))
		var span := (0.018 + 0.215 * (1.0 - t * t) * (1.0 - 0.30 * t)) * rng.randf_range(0.48, 1.1)
		var tip := base + (axis + Vector3.UP * (t - 0.33 + rng.randf_range(-0.26, 0.12))) * span
		var tint := Color(0.56, 0.79, 0.82) * rng.randf_range(0.58, 1.21) * (0.68 + 0.38 * t)
		tint.a = 1.0
		for angle in [-0.68, 0.68]:
			var wing := axis.cross(Vector3.UP).rotated(axis, angle) * span * 0.52
			_quad(st, base - wing, base + wing, tip + wing, tip - wing, Rect2(0.30, 0.40, 0.35, 0.38), tint)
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
