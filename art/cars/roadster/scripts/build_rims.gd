extends SceneTree

## From the repo root, after importing the game:
## godot --headless --path game --script ../art/cars/roadster/scripts/build_rims.gd
## Append -- disc to rebuild just the carbon covers.
## Bake one wheel per axle. Reading back the imported surfaces and rebuilding
## the picking triangles during a swap stalls the render thread.
var _dark: SurfaceTool
var _bright: SurfaceTool
var _face: SurfaceTool
var _edge: SurfaceTool
var _covered := false


func _initialize() -> void:
	var model := CarCatalog.find("roadster").model_scene().instantiate()
	var selected := OS.get_cmdline_user_args()
	for style in ["apex", "forge", "disc"]:
		if not selected.is_empty() and style not in selected:
			continue
		var wheels := Resource.new()
		for key in ["fr", "rr"]:
			var node := model.find_child("wheel_" + key, true, false) as MeshInstance3D
			var mesh := _build(node.mesh, key == "fr", style)
			mesh.set_meta("pick_shape", mesh.create_trimesh_shape())
			wheels.set_meta("front" if key == "fr" else "rear", mesh)
		var path := "res://cars/roadster/rims_%s.res" % style
		if ResourceSaver.save(wheels, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + path)
			quit(1)
			return
		print("Baked ", path)
	model.free()
	quit()


func _build(stock: ArrayMesh, front: bool, style: String) -> ArrayMesh:
	# Keep the imported tyre, including the sidewall UVs, contact shading
	# and all LODs. Materials are linked to the live model by name on load.
	var mesh := stock.duplicate() as ArrayMesh
	mesh.shadow_mesh = null
	for i in range(mesh.get_surface_count() - 1, -1, -1):
		var key := mesh.surface_get_material(i).resource_name
		if key in ["rubber", "tyre_wall"]:
			mesh.surface_set_name(i, key)
			mesh.surface_set_material(i, null)
		else:
			mesh.surface_remove(i)
	assert(mesh.get_surface_count() == 2)
	_dark = SurfaceTool.new()
	_bright = SurfaceTool.new()
	_face = SurfaceTool.new()
	_edge = SurfaceTool.new()
	for surface in [_dark, _bright, _face, _edge]:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Bead seats from rd_wheels.py after the Roadster's real-world scale.
	# Work in metres along the outward axle, independent of suspension tuning.
	var h := stock.get_aabb().size.x * 0.5
	var r := 0.288 if front else 0.306
	var x := h - 0.010
	var bronze := style == "forge"
	_covered = style == "disc"
	_barrel(x, r, bronze)
	if _covered:
		_disc(stock, x, r)
		_finish(mesh, _dark, "metal_dark", Color("202127"), 0.47, 0.48)
		_finish(mesh, _bright, "aluminium", Color("bfc0c1"), 0.83, 0.30)
		_finish(mesh, _face, "rim_face", Color("47484b"), 0.22, 0.42)
		_finish(mesh, _edge, "rim_edge", Color("56585c"), 0.62, 0.33)
		return mesh
	_hub(x - (0.041 if front else 0.056))
	_spokes(x, r, bronze, front)
	_finish(mesh, _dark, "metal_dark", Color("272831"), 0.61, 0.41)
	_finish(mesh, _bright, "aluminium", Color("e4e6ed"), 0.89, 0.21)
	_finish(mesh, _face, "rim_face", Color("d99a5e") if bronze else Color("50545d"), 0.76, 0.27)
	_finish(mesh, _edge, "rim_edge", Color("f5c58b") if bronze else Color("8c8d94"), 0.87, 0.23)
	return mesh


func _finish(mesh: ArrayMesh, surface: SurfaceTool, key: String, color: Color, metal: float, rough: float) -> void:
	var material := StandardMaterial3D.new()
	material.resource_name = key
	material.albedo_color = color
	material.metallic = metal
	material.roughness = rough
	if _covered and surface == _face:
		material.normal_enabled = true
		material.normal_texture = load("res://cars/roadster/roadster_carbon_weave_n.png")
		material.normal_scale = 0.56
		surface.generate_tangents()
	surface.set_material(material)
	surface.index()
	surface.commit(mesh)


# X points out, Y is radial and Z runs across a spoke.
func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, smooth := false) -> void:
	var normal := (b - a).cross(d - a).normalized()
	for p: Vector3 in [a, d, c, a, c, b]:
		var n := normal
		if smooth:
			var radial := Vector3(0, p.y, p.z).normalized()
			var across := Vector3(0, normal.y, normal.z)
			n = Vector3.RIGHT * normal.x + radial * signf(radial.dot(across)) * across.length()
		if _covered and s == _face:
			# Same weave pitch as the Roadster's carbon sill. Lay the cloth
			# across the whole disc with no radial seam or pinching at the hub.
			s.set_uv(Vector2(p.y, p.z) * 18.0)
		s.set_normal(n)
		s.add_vertex(p)


# Turn an axial section around the wheel centre. Each consecutive pair
# specifies one band, so the narrow polished bevel has real thickness.
func _turn(profile: Array, bands: Array, count := 96, centre := Vector3.ZERO) -> void:
	for i in count:
		var a := TAU * i / count
		var b := TAU * (i + 1) / count
		var u := Vector3(0, cos(a), sin(a))
		var v := Vector3(0, cos(b), sin(b))
		for j in bands.size():
			var p: Vector2 = profile[j]
			var q: Vector2 = profile[j + 1]
			var x := centre + Vector3.RIGHT * p.x
			var y := centre + Vector3.RIGHT * q.x
			_quad(bands[j], x + u * p.y, x + v * p.y, y + v * q.y, y + u * q.y, count >= 32)


func _barrel(x: float, r: float, bronze: bool) -> void:
	var lip := _face if bronze else _bright
	_turn([Vector2(x - 0.016, r + 0.002), Vector2(x - 0.003, r + 0.002),
			Vector2(x, r), Vector2(x, r - 0.003), Vector2(x - 0.003, r - 0.006),
			Vector2(x - 0.010, r - 0.009), Vector2(x - 0.023, r - 0.011),
			Vector2(-x + 0.012, r - 0.011), Vector2(-x, r), Vector2(-x + 0.012, r + 0.002)],
			[_dark, lip, lip, lip, _dark, _dark, _dark, _dark, _dark], 96 if _covered else 128)


func _disc(stock: ArrayMesh, x: float, r: float) -> void:
	# Rocket display car. The cover ends inside the bead, leaving a real
	# vent around it. A shallow bevel rolls into the tapered centre well.
	var cover := r * 0.88
	var opening := cover * 0.26
	var cap := x - 0.045
	_turn([Vector2(cap - 0.006, 0.034), Vector2(x - 0.020, cover),
			Vector2(x - 0.004, cover), Vector2(x - 0.002, cover - 0.002),
			Vector2(x - 0.001, opening + 0.002), Vector2(x - 0.002, opening),
			Vector2(x - 0.004, opening - 0.001), Vector2(cap - 0.003, 0.035),
			Vector2(cap - 0.005, 0.031), Vector2(cap - 0.002, 0.031),
			Vector2(cap, 0.028), Vector2(cap, 0.0001)],
			[_dark, _dark, _edge, _face, _face, _edge, _edge, _dark, _dark, _edge, _edge])
	# Six paired bridges at the lip. The thin polished crests sit just below
	# the cover, with the webs going back into the shadow of the barrel.
	for i in 6:
		for side in [-1.0, 1.0]:
			_arm(i * TAU / 6.0 + side * 0.12, [
				[cover - 0.005, 0.0, 0.0036, x - 0.005],
				[r - 0.006, 0.0, 0.0040, x - 0.003],
			])
	# Reuse the raised badge from the imported factory cap. Its front faces
	# are the only "rim" triangles inside the 30 mm radius.
	for i in stock.get_surface_count():
		if stock.surface_get_material(i).resource_name != "rim":
			continue
		var arrays := stock.surface_get_arrays(i)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for j in range(0, indices.size(), 3):
			var first := points[indices[j]]
			if Vector2(first.y, first.z).length_squared() >= 0.030 * 0.030:
				continue
			for k in 3:
				var p := points[indices[j + k]]
				_dark.set_normal(Vector3.RIGHT)
				_dark.add_vertex(Vector3(cap + 0.0008, p.y, p.z))


func _hub(x: float) -> void:
	_turn([Vector2(0.035, 0.063), Vector2(x - 0.008, 0.063), Vector2(x, 0.058),
			Vector2(x + 0.003, 0.034), Vector2(x + 0.003, 0.029), Vector2(x + 0.005, 0.027),
			Vector2(x + 0.005, 0.024), Vector2(x + 0.007, 0.021), Vector2(x + 0.008, 0.0001)],
			[_dark, _face, _face, _dark, _bright, _bright, _dark, _dark], 48)
	for i in 5:
		var angle := i * TAU / 5.0
		var at := Vector3(0, cos(angle), sin(angle)) * 0.044
		_turn([Vector2(x, 0.010), Vector2(x + 0.004, 0.010), Vector2(x + 0.005, 0.008),
				Vector2(x + 0.009, 0.008), Vector2(x + 0.010, 0.006), Vector2(x + 0.010, 0.0001)],
				[_dark, _dark, _dark, _bright, _dark], 6, at)


func _spokes(x: float, r: float, bronze: bool, front: bool) -> void:
	# Apex has six pairs of folded blades. Forge has ten swept, single arms.
	# Each row gives radius, tangential offset, half-width and depth below lip.
	var depth := 0.041 if front else 0.056
	var count := 10 if bronze else 6
	for i in count:
		var angle := TAU * i / count
		if bronze:
			_arm(angle, [
				[0.052, 0.0, 0.016, x - depth - 0.004],
				[0.090, 0.0, 0.018, x - depth + 0.008],
				[r * 0.77, 0.028, 0.012, x - 0.012],
				[r - 0.010, 0.035, 0.020, x - 0.016],
			])
		else:
			for sign in [-1.0, 1.0]:
				_arm(angle, [
					[0.052, sign * 0.013, 0.013, x - depth - 0.004],
					[0.092, sign * 0.018, 0.016, x - depth + 0.012],
					[r * 0.74, sign * 0.019, 0.013, x - 0.012],
					[r - 0.008, sign * 0.026, 0.016, x - 0.015],
				])


func _arm(angle: float, rows: Array) -> void:
	# Chamfered shoulders, a raised ridge, and deep black pocket walls.
	var section := [[-1.0, 0.033], [-1.0, 0.006], [-0.8, 0.002], [0.22, 0.0],
			[0.82, 0.003], [1.0, 0.005], [1.0, 0.033]]
	var crest := _bright if _covered else _face
	var bands := [_dark, _edge, crest, crest, _edge, _dark, _dark]
	var last: Array[Vector3] = []
	for row: Array in rows:
		var ring: Array[Vector3] = []
		for p: Array in section:
			ring.append(Vector3(row[3] - p[1], row[0], row[1] + row[2] * p[0]).rotated(Vector3.RIGHT, angle))
		if not last.is_empty():
			for i in section.size():
				var j := (i + 1) % section.size()
				_quad(bands[i], last[i], ring[i], ring[j], last[j])
		last = ring
