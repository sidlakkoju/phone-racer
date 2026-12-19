extends "res://scripts/rain/gt3.gd"
## Additional finish and reflection passes for the desktop showcase.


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


func fit(target: Car) -> void:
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
