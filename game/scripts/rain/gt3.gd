extends "res://scripts/rain/windscreen.gd"
## Projectors and tandem blades for the detailed GT3 RS.
## Blade coordinates are measured along the sloped glass from its lower edge.

const SPINDLES := [Vector2(-0.441, 0.022), Vector2(0.012, -0.008)]
const SPANS := [Vector2(0.114, 0.697), Vector2(0.086, 0.627)]


func _init() -> void:
	arc = Vector2(0.097, 1.719)


# CarLights skips the generic lamp sprites on the HD shell. Hook its
# running and low-beam controls up to the projector mesh instead.
static func lamps(model: CarModel, lights: CarLights) -> void:
	var cover := model.scene.get_node_or_null("glass_headlights") as MeshInstance3D
	var face := model.scene.get_node_or_null("light_head") as MeshInstance3D
	if cover == null or face == null or face in lights._drl:
		return
	var optics := ShaderMaterial.new()
	optics.shader = preload("gt3_lamps.gdshader")
	if InstanceParam.compat():
		# InstanceParam writes to a private override on WebGL. Bind that
		# same material to the surface so its RID remains valid throughout
		# the mesh teardown when the player switches cars.
		face.material_override = optics
		optics = InstanceParam.own_material(face)
	model._set_surface(face, 0, optics)
	lights._drl.append(face)

	var lens := StandardMaterial3D.new()
	lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lens.albedo_color = Color(0.07, 0.11, 0.16, 0.205)
	lens.roughness = 0.042
	lens.metallic_specular = 0.69
	model._set_surface(cover, 0, lens)

	for halo in lights._head_glare:
		var quad := halo.mesh as QuadMesh
		quad.size = Vector2.ONE * 0.29
		var glare := halo.get_active_material(0) as ShaderMaterial
		glare.set_shader_parameter("sharpness", 15.0)
		glare.set_shader_parameter("core", 0.085)
		glare.set_shader_parameter("streak", 0.1)
		InstanceParam.put(halo, "glare_color", Color(0.265, 0.31, 0.36))


func _configure(pane: ShaderMaterial) -> void:
	pane.set_shader_parameter("pivot", SPINDLES[0])
	pane.set_shader_parameter("second_pivot", SPINDLES[1])
	pane.set_shader_parameter("arc", arc)
	pane.set_shader_parameter("reach", SPANS[0])
	pane.set_shader_parameter("second_reach", SPANS[1])
	pane.set_shader_parameter("stroke", STROKE)
	pane.set_shader_parameter("tandem", true)


func _pane_mesh(source: MeshInstance3D) -> Mesh:
	# Headlamps share the windshield node in the GT3 GLB. Exclude their
	# lens surfaces from the transparent layer seen from the driver's seat.
	if source.mesh.get_surface_count() == 1:
		return source.mesh
	var pane := ArrayMesh.new()
	for i in source.mesh.get_surface_count():
		if source.mesh.surface_get_material(i).resource_name == "glass":
			pane.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source.mesh.surface_get_arrays(i))
	return pane


func _fit_blades() -> void:
	blade.shader = preload("gt3_blades.gdshader")
	blade.set_shader_parameter("pivot", SPINDLES[0])
	blade.set_shader_parameter("second_pivot", SPINDLES[1])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SPANS.size():
		# Select the spindle per vertex, keeping both arms in one draw.
		st.set_color(Color.BLACK if i == 0 else Color.WHITE)
		var span: Vector2 = SPANS[i]
		var hinge := (span.x + span.y) * 0.5
		_strip(st, span.x, span.y, 0.002, 0.011, 0.004, 0.003)
		_strip(st, span.x, span.y, 0.010, 0.018, 0.009, 0.004)
		_strip(st, -0.012, hinge, 0.018, 0.028, 0.008, 0.006)
		_strip(st, hinge - 0.036, hinge + 0.036, 0.012, 0.033, 0.012, 0.010)
	var arms := _mount(st.commit(), blade)
	arms.custom_aabb = AABB(Vector3(-0.67, 0.80, -0.98), Vector3(1.35, 0.49, 0.90))
	arms.visibility_range_end = 40.0
