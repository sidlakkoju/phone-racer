extends RefCounted
## Undergrowth and conifers between the safety barriers and distant woodland.

const TILE := 48.0
const SPACING := 4.1
var rng := RandomNumberGenerator.new()


func build(f: TrackFurniture) -> void:
	rng.seed = 7253
	var mat := ShaderMaterial.new()
	mat.shader = preload("fir.gdshader")
	mat.set_shader_parameter("twigs", preload("res://tools/rain/assets/twig_diff.jpg"))
	mat.set_shader_parameter("coverage", preload("res://tools/rain/assets/twig_alpha.jpg"))
	mat.set_shader_parameter("bark", preload("res://tools/rain/assets/bark_diff.jpg"))
	var tree := _fir(mat)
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

	var leaves := ShaderMaterial.new()
	leaves.shader = preload("res://scripts/world/woodland.gdshader")
	leaves.set_shader_parameter("canopy", preload("res://env/surfaces/woodland.png"))
	var crown := QuadMesh.new()
	crown.material = leaves
	crown.custom_aabb = AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 1.0, 1.2))
	var cells := {}
	var area := f.track.bounds.grow(64.0)
	for z in ceili(area.size.y / SPACING):
		for x in ceili(area.size.x / SPACING):
			var p := area.position + SPACING * Vector2(x + rng.randf(), z + rng.randf())
			var v := Vector3(p.x, 0.0, p.y)
			var gap := f.behind_barriers(v)
			if gap < 1.6 or gap > 44.0:
				continue
			v.y = f.track.surface_height(p.x, p.y) - 0.4
			if _occupied(reserved, v):
				continue
			var tile := Vector3i(floori(p.x / TILE), rng.randi_range(0, 1), floori(p.y / TILE))
			if not cells.has(tile):
				cells[tile] = []
			var h := rng.randf_range(12.0, 28.0)
			if gap < 4.0 or rng.randf() < 0.28:
				h = rng.randf_range(3.5, 10.0)
			var w := h * rng.randf_range(0.8, 1.35)
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(w, h, w))
			if tile.y == 1:
				basis = Basis.from_scale(Vector3(w * 0.72, h * 0.72, w * 0.72))
			cells[tile].append(Transform3D(basis, v))
	for tile in cells:
		var poses: Array = cells[tile]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = tile.y == 1
		batch.mesh = crown if tile.y == 1 else tree
		batch.instance_count = poses.size()
		for i in poses.size():
			batch.set_instance_transform(i, poses[i])
			if tile.y == 1:
				batch.set_instance_custom_data(i, Color(rng.randi_range(0, 3) * 0.25, 0, rng.randf(), rng.randf()))
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = 380.0
		node.visibility_range_end_margin = 30.0
		f.add_child(node)


func _occupied(boxes: Array[AABB], v: Vector3) -> bool:
	for box in boxes:
		if box.has_point(v):
			return true
	return false


# One metre high in mesh space. Whorls spiral up a tapered trunk.
func _fir(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for i in 8:
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 8.0)
		var b := a.rotated(Vector3.UP, TAU / 8.0)
		_quad(st, a * 0.015, b * 0.015, Vector3.UP + b * 0.001, Vector3.UP + a * 0.001,
			Rect2(0, 0, 0.18, 6.0), Color.TRANSPARENT)
	for i in 130:
		var t := i / 130.0
		var base := Vector3.UP * (0.21 + 0.78 * t)
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.3, 0.3))
		var span := (0.023 + 0.17 * pow(1.0 - t, 0.72)) * rng.randf_range(0.72, 1.1)
		var tip := base + (axis + Vector3.UP * (t - 0.57 + rng.randf_range(-0.3, 0.25))) * span
		var tint := Color(0.34, 0.54, 0.47) * rng.randf_range(0.57, 1.1) * (0.52 + 0.48 * t)
		tint.a = 1.0
		for angle in [-0.63, 0.63]:
			var wing := axis.cross(Vector3.UP).rotated(axis, angle) * span * 0.58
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
