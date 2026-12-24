extends "../../roadster/scripts/build_rims.gd"
## From the repo root after importing the game:
## godot --headless --path game --script ../art/cars/gt3rs/scripts/build_rims.gd
## Append -- black to rebuild just the satin ten-spoke set.
## Reuse the Roadster lathe and chamfer tools, with the Porsche's asymmetric
## bead seats, centre lock and separate front/rear offsets. All sizes in metres.

const FINISHES := {
	# Face, bevel, metallic, roughness
	"black": [Color("2c2b2a"), Color("3d3b38"), 0.41, 0.41],
	"forge": [Color("cc9e71"), Color("efc69c"), 0.73, 0.32],
	"silver": [Color("dadee4"), Color("f5f6f8"), 0.78, 0.30],
}


func _initialize() -> void:
	var selected := OS.get_cmdline_user_args()
	var def := CarCatalog.find("gt3rs")
	for scene: PackedScene in [def.model, def.model_scene()]:
		var model := scene.instantiate()
		for style in FINISHES:
			if not selected.is_empty() and style not in selected:
				continue
			var wheels := Resource.new()
			for key in ["fr", "rr"]:
				var node := model.find_child("wheel_" + key, true, false) as MeshInstance3D
				var mesh := _wheel(node.mesh, key == "fr", scene == def.model, style)
				mesh.set_meta("pick_shape", mesh.create_trimesh_shape())
				wheels.set_meta("front" if key == "fr" else "rear", mesh)
			var path := scene.resource_path.get_base_dir() + "/rims_%s.res" % style
			if ResourceSaver.save(wheels, path, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("Cannot save " + path)
				quit(1)
				return
			print("Baked ", path)
		model.free()
	quit()


func _wheel(stock: ArrayMesh, front: bool, lite: bool, style: String) -> ArrayMesh:
	# Keep the tyre's original vertex data and imported LODs.
	var mesh := stock.duplicate() as ArrayMesh
	mesh.shadow_mesh = null
	for i in range(mesh.get_surface_count() - 1, -1, -1):
		if mesh.surface_get_material(i).resource_name == "rubber":
			mesh.surface_set_name(i, "rubber")
			mesh.surface_set_material(i, null)
		else:
			mesh.surface_remove(i)
	assert(mesh.get_surface_count() == 1)
	_dark = SurfaceTool.new()
	_bright = SurfaceTool.new()
	_face = SurfaceTool.new()
	_edge = SurfaceTool.new()
	for surface in [_dark, _bright, _face, _edge]:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := 0.111 if front else 0.143
	var back := -0.137 if front else -0.165
	var r := 0.272 if front else 0.285
	if lite:
		x = 0.142 if front else 0.174
		back = -0.139 if front else -0.171
		r = 0.281 if front else 0.288
	var hub := x - (0.024 if front else 0.039)
	_turn([Vector2(x - 0.012, r), Vector2(x - 0.003, r), Vector2(x, r - 0.003),
			Vector2(x, r - 0.014), Vector2(x - 0.003, r - 0.018), Vector2(x - 0.012, r - 0.021),
			Vector2(back + 0.014, r - 0.021), Vector2(back, r - 0.003), Vector2(back + 0.010, r)],
			[_dark, _edge, _face, _edge, _face, _dark, _dark, _dark], 96)
	# Recessed, splined single nut and the narrow ring around the cap.
	_turn([Vector2(0.038, 0.072), Vector2(hub - 0.006, 0.072), Vector2(hub, 0.067),
			Vector2(hub, 0.052), Vector2(hub - 0.005, 0.048), Vector2(hub - 0.012, 0.043)],
			[_dark, _edge, _face, _edge, _dark], 64)
	_turn([Vector2(hub - 0.014, 0.046), Vector2(hub + 0.005, 0.043), Vector2(hub + 0.008, 0.039),
			Vector2(hub + 0.008, 0.028), Vector2(hub + 0.009, 0.026), Vector2(hub + 0.009, 0.025),
			Vector2(hub + 0.007, 0.024), Vector2(hub + 0.007, 0.0001)],
			[_dark, _dark, _bright, _bright, _bright, _bright, _bright], 48)
	for k in 16:
		var at := Vector3(0, 0.033, 0).rotated(Vector3.RIGHT, TAU * k / 16)
		_turn([Vector2(hub + 0.008, 0.005), Vector2(hub + 0.012, 0.004),
				Vector2(hub + 0.012, 0.0001)], [_dark, _bright], 6, at)
	_blades(style, x, r, hub)
	_finish(mesh, _dark, "metal_dark", Color("25262b"), 0.55, 0.42)
	_finish(mesh, _bright, "centre_lock", Color("303237"), 0.6, 0.36)
	mesh.surface_set_name(mesh.get_surface_count() - 1, "centre_lock")
	var finish: Array = FINISHES[style]
	_finish(mesh, _face, "rim_face", finish[0], finish[2], finish[3])
	_finish(mesh, _edge, "rim_edge", finish[1], finish[2], 0.21)
	return mesh


func _blades(style: String, x: float, r: float, hub: float) -> void:
	# Radius, tangential offset, half width, face position. The backs of
	# the spokes clear the outer edge of the fixed caliper as they spin.
	var count := 5 if style == "silver" else 10
	for i in count:
		var angle := TAU * i / count
		if style == "black":
			_factory_spoke(angle + PI / 10.0, x, r, hub)
		elif style == "forge":
			_blade(angle, [
				Vector4(0.059, 0.0, 0.017, hub - 0.002), Vector4(0.091, 0.002, 0.016, hub + 0.012),
				Vector4(r * 0.76, 0.029, 0.012, x - 0.005), Vector4(r - 0.016, 0.039, 0.019, x - 0.007),
			])
		else:
			_blade(angle, [
				Vector4(0.055, 0.0, 0.031, hub - 0.002), Vector4(0.095, 0.0, 0.032, x - 0.010),
				Vector4(r * 0.80, 0.0, 0.022, x - 0.004), Vector4(r - 0.013, 0.0, 0.033, x - 0.007),
			])


func _blade(angle: float, profile: Array[Vector4]) -> void:
	# Smooth the change in width and dish from the hub out to the lip.
	var rows := []
	for i in profile.size() - 1:
		for j in 4:
			var p := profile[i].cubic_interpolate(profile[i + 1], profile[maxi(0, i - 1)],
					profile[mini(profile.size() - 1, i + 2)], j * 0.25)
			rows.append([p.x, p.y, p.z, p.w])
	var end := profile[-1]
	rows.append([end.x, end.y, end.z, end.w])
	_arm(angle, rows)


func _factory_spoke(angle: float, x: float, r: float, hub: float) -> void:
	# The ten-spoke wheel has a thin leading edge on a deep, widening web.
	# Sweep the section out of the centre dish and flare it into the barrel.
	# Each row gives the radius, half width of the crown and face position.
	var rows := [
		Vector3(0.049, 0.016, hub - 0.002), Vector3(0.056, 0.018, hub + 0.001),
		Vector3(0.060, 0.013, hub + 0.003), Vector3(0.069, 0.008, hub + 0.005),
		Vector3(0.078, 0.006, hub + 0.008), Vector3(0.093, 0.005, hub + 0.013),
		Vector3(0.121, 0.0045, lerpf(hub, x, 0.60)), Vector3(r * 0.60, 0.004, x - 0.008),
		Vector3(r * 0.74, 0.004, x - 0.004), Vector3(r - 0.049, 0.0045, x - 0.003),
		Vector3(r - 0.037, 0.005, x - 0.002), Vector3(r - 0.031, 0.006, x - 0.002),
		Vector3(r - 0.025, 0.008, x - 0.003), Vector3(r - 0.020, 0.013, x - 0.004),
		Vector3(r - 0.017, 0.026, x - 0.005),
	]
	var section := [Vector2(-0.006, 0.036), Vector2(-0.003, 0.009), Vector2(-0.0016, 0.003),
			Vector2(0, 0.0006), Vector2.ZERO, Vector2(0, 0.0006),
			Vector2(0.0016, 0.003), Vector2(0.003, 0.009), Vector2(0.006, 0.036)]
	var rings := []
	for row: Vector3 in rows:
		var ring := PackedVector3Array()
		for i in section.size():
			var p: Vector2 = section[i]
			# Both the foot and the heel of the blade flare at the lip.
			var flare := 0.012 * pow(maxf(0.0, (row.x - r + 0.062) / 0.045), 2.0) * (p.y / 0.036)
			var width := p.x + signf(i - 4) * (row.y + flare)
			ring.append(Vector3(row.z - p.y, row.x, width).rotated(Vector3.RIGHT, angle))
		rings.append(ring)
	# Tangents along and across the casting keep the highlights continuous.
	for i in rings.size() - 1:
		for j in section.size() - 1:
			for corner in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0)]:
				var u: int = i + corner.x
				var v: int = j + corner.y
				var along: Vector3 = rings[mini(u + 1, rows.size() - 1)][v] - rings[maxi(u - 1, 0)][v]
				var across: Vector3 = rings[u][mini(v + 1, section.size() - 1)] - rings[u][maxi(v - 1, 0)]
				_face.set_normal(along.cross(across).normalized())
				_face.add_vertex(rings[u][v])
		_quad(_dark, rings[i][-1], rings[i + 1][-1], rings[i + 1][0], rings[i][0])
