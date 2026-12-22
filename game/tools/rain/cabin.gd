extends RefCounted
## Tactile finishes for the Roadster’s existing upholstery.

var shell: Node3D
var car: Car


func fit(target: Car) -> void:
	car = target
	shell = car.model().scene
	_trim()
	if OS.get_environment("RAIN_PAINT") != "red":
		_badge()
	# Parallel to the bevelled plate in rd_cabin.py, accounting for GLB scale.
	preload("rear_view.gd").new().fit(car, Vector2(0.206, 0.057),
			Vector3(-0.038, 1.0352, -0.343), Vector3(7, -8, 0))


func _trim() -> void:
	var finishes := {}
	for part in ["interior", "steering_wheel", "dash", "door_card_l", "door_card_r"]:
		var mesh := shell.find_child(part, true, false) as MeshInstance3D
		if mesh == null:
			continue
		for i in mesh.mesh.get_surface_count():
			var base := mesh.mesh.surface_get_material(i) as StandardMaterial3D
			if base == null:
				continue
			var key := base.resource_name
			if not finishes.has(key):
				finishes[key] = _finish(base)
			if finishes[key] != null:
				car.model()._set_surface(mesh, i, finishes[key])


# Keep the UVs, normal maps, two-sided roof lining and baked contact
# shadows authored in rd_finish.py. The faint cool fill keeps the grain
# visible where the canopy blocks the sun.
static func _finish(base: StandardMaterial3D) -> Material:
	var trim: StandardMaterial3D
	match base.resource_name:
		"cabin_suede", "headliner", "pillar_suede":
			trim = base.duplicate()
			trim.metallic_specular = 0.24
			trim.rim_enabled = true
			trim.rim = 0.10
			trim.rim_tint = 0.9
			trim.emission_enabled = true
			trim.emission = Color("#1b1d25")
			trim.emission_texture = trim.albedo_texture
			trim.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			trim.emission_energy_multiplier = 0.74
		"yoke_hide":
			trim = base.duplicate()
			trim.metallic_specular = 0.38
			trim.emission_enabled = true
			trim.emission = Color("#171a20")
			trim.emission_energy_multiplier = 0.65
		"trim_black":
			trim = base.duplicate()
			trim.albedo_color = Color("#1e2027")
			trim.metallic_specular = 0.31
		"carbon":
			trim = base.duplicate()
			trim.albedo_color = Color("#cdd4ea")
			trim.uv1_scale = Vector3(1.6, 1.6, 1)
			trim.normal_scale = 0.16
			trim.roughness = 0.42
			trim.metallic_specular = 0.40
			trim.clearcoat = 0.21
			trim.clearcoat_roughness = 0.34
		"thread":
			trim = base.duplicate()
			trim.albedo_color = Color("#34363b")
		"door_glow":
			trim = base.duplicate()
			trim.albedo_color = Color("#d2d4df")
			trim.emission_energy_multiplier = 0.42
	return trim


func _mount(parent: Node3D, mesh: Mesh, at: Vector3, label: String) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.layers = Graphics.WATCHED_LAYER
	node.visibility_range_end = 8.0
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


func _badge() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("#f7e6c8")
	metal.metallic = 0.65
	metal.roughness = 0.31
	metal.emission_enabled = true
	metal.emission = Color("#ded5bf")
	metal.emission_energy_multiplier = 0.21
	var badge := TextMesh.new()
	badge.text = "07"
	badge.font = preload("res://ui/fonts/InterTight.ttf")
	badge.font_size = 128
	badge.pixel_size = 0.000158
	badge.depth = 0.0013
	badge.material = metal
	var center := Vector3(0, 0.0014, 0.05525)
	_mount(car.model().steering_wheel, badge, center - badge.get_aabb().get_center(), "CarNumber")
