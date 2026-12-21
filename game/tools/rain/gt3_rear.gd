extends RefCounted
## Rear hardware in the HD model's local coordinates. Only fit the watched car.

const SEGMENTS := 48
static var tips: ArrayMesh
static var plate: QuadMesh


static func fit(model: CarModel) -> Node3D:
	var assembly := Node3D.new()
	assembly.name = "GT3Rear"
	model.scene.add_child(assembly)
	if tips == null:
		tips = _rolled_edges()
	_add(assembly, "Tailpipes", tips)
	if plate == null:
		var enamel := StandardMaterial3D.new()
		enamel.albedo_texture = preload("assets/gt3_plate.svg")
		enamel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		enamel.roughness = 0.48
		enamel.emission_enabled = true
		enamel.emission_texture = enamel.albedo_texture
		enamel.emission_energy_multiplier = 0.055
		plate = QuadMesh.new()
		plate.size = Vector2(0.52, 0.11)
		plate.material = enamel
	var frame := BoxMesh.new()
	frame.size = Vector3(0.532, 0.122, 0.014)
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color("#18181a")
	trim.roughness = 0.38
	frame.material = trim
	var holder := _add(assembly, "Mount", frame)
	holder.position = Vector3(0.0, 0.483, 2.250)
	holder.rotation.x = -0.182
	_add(holder, "Plate", plate).position.z = 0.008
	return assembly


static func _add(parent: Node3D, label: String, mesh: Mesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = mesh
	part.layers = Graphics.WATCHED_LAYER
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.visibility_range_end = 32.0
	parent.add_child(part)
	return part


static func _rolled_edges() -> ArrayMesh:
	# Radius, axial offset and brightness from the outer sleeve over the
	# rounded lip into the sooted bore. Both tips share one indexed surface.
	var profile := [
		Vector3(0.0485, -0.023, 0.09), Vector3(0.0485, 0.002, 0.40),
		Vector3(0.0475, 0.004, 0.65), Vector3(0.0450, 0.004, 0.72),
		Vector3(0.0435, 0.002, 0.42), Vector3(0.0435, -0.006, 0.16),
		Vector3(0.0435, -0.036, 0.015),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for side in [-1.0, 1.0]:
		for ring in profile.size():
			var point: Vector3 = profile[ring]
			st.set_color(Color(point.z, point.z * 0.97, point.z * 0.94))
			for i in SEGMENTS:
				var radial := Vector2.from_angle(TAU * i / SEGMENTS) * point.x
				# Match the slash cut of the exhaust openings.
				st.add_vertex(Vector3(side * 0.0546 + radial.x, 0.2827 + radial.y, 2.273 + point.y + radial.y * 0.30))
				if ring == 0:
					continue
				var a := base + (ring - 1) * SEGMENTS
				var b := a + (i + 1) % SEGMENTS
				a += i
				for index in [a, a + SEGMENTS, b, b, a + SEGMENTS, b + SEGMENTS]:
					st.add_index(index)
		base += profile.size() * SEGMENTS
	st.generate_normals()
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.metallic = 0.82
	steel.roughness = 0.27
	st.set_material(steel)
	return st.commit()
