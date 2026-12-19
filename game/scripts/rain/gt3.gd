extends "res://scripts/rain/windscreen.gd"
## Wipers, wet paint, exposed carbon and glazing for the detailed GT3 RS.
## Blade coordinates are measured along the sloped glass from its lower edge.

const SPINDLES := [Vector2(-0.441, 0.022), Vector2(0.012, -0.008)]
const SPANS := [Vector2(0.114, 0.697), Vector2(0.086, 0.627)]


static func coat(paint: StandardMaterial3D) -> ShaderMaterial:
	var beads := ShaderMaterial.new()
	beads.shader = preload("beads.gdshader")
	paint.metallic = 0.44
	paint.roughness = 0.19
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.055
	paint.next_pass = beads
	return beads


# Replace the generic floating dots with the optics already in the HD
# shell. The low-detail fallback still needs the original lamp sprites.
static func lamps(model: CarModel, lights: CarLights) -> void:
	var cover := model.scene.get_node_or_null("glass_headlights") as MeshInstance3D
	var face := model.scene.get_node_or_null("light_head") as MeshInstance3D
	if cover == null or face == null or face in lights._drl:
		return
	var optics := ShaderMaterial.new()
	optics.shader = preload("gt3_lamps.gdshader")
	model._set_surface(face, 0, optics)
	for dots in lights._drl:
		dots.queue_free()
	lights._drl.clear()
	# Feed the existing running and low-beam channels to the real mesh,
	# including subsequent changes made by the headlight control.
	lights._drl.append(face)
	lights._apply()

	var lens := StandardMaterial3D.new()
	lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lens.albedo_color = Color(0.07, 0.11, 0.16, 0.205)
	lens.roughness = 0.042
	lens.metallic_specular = 0.69
	model._set_surface(cover, 0, lens)

	for halo in lights._head_glare:
		var quad := halo.mesh as QuadMesh
		quad.size = Vector2.ONE * 0.29
		var glare := quad.material as ShaderMaterial
		glare.set_shader_parameter("sharpness", 15.0)
		glare.set_shader_parameter("core", 0.085)
		glare.set_shader_parameter("streak", 0.1)
		InstanceParam.put(halo, "glare_color", Color(0.265, 0.31, 0.36))


func fit(target: Car) -> void:
	arc = Vector2(0.097, 1.719)
	if portable:
		super.fit(target)
		return
	var model := target.model()
	var cover := model.scene.get_node_or_null("glass_headlights") as MeshInstance3D
	if cover != null:
		var lens := cover.get_active_material(0)
		lens.next_pass = ShaderMaterial.new()
		lens.next_pass.shader = preload("beads.gdshader")
	var beads := coat(model.paint_material)
	for part: MeshInstance3D in model.scene.find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null:
			continue
		for i in part.mesh.get_surface_count():
			var base := part.mesh.surface_get_material(i) as StandardMaterial3D
			if base == null:
				continue
			match base.resource_name:
				"carbon":
					var carbon := base.duplicate() as StandardMaterial3D
					carbon.clearcoat_enabled = true
					carbon.clearcoat = 0.76
					carbon.clearcoat_roughness = 0.095
					carbon.next_pass = beads
					model._set_surface(part, i, carbon)
				"glass":
					var layer := ShaderMaterial.new()
					layer.shader = preload("laminate.gdshader")
					if part.name == &"glass":
						layer.resource_name = "LaminatedScreen"
						layer.set_shader_parameter("windscreen", true)
						_configure(layer)
					model._set_surface(part, i, layer)
	for wheel: MeshInstance3D in target.find_children("wheel_??", "MeshInstance3D", true, false):
		for i in wheel.mesh.get_surface_count():
			if wheel.mesh.surface_get_material(i).resource_name != "rubber":
				continue
			var box := wheel.get_aabb()
			var tyre := ShaderMaterial.new()
			tyre.shader = preload("gt3_tyre.gdshader")
			tyre.set_shader_parameter("casing", Vector3(box.get_center().x, box.size.x * 0.5, box.size.y * 0.5))
			model._set_surface(wheel, i, tyre)
	super.fit(target)
	preload("rear_view.gd").new().fit(car, Vector2(0.234, 0.051),
			Vector3(-0.0034, 1.0952, -0.258), Vector3(5, -5, 0))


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
