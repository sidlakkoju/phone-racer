extends RefCounted
## Tactile finishes for the Roadster’s existing upholstery.

# Shading groups in cabin.gdshader. Only the dash has the stitched welt.
const UPHOLSTERY := {
	"cabin_suede": 0, "pillar_suede": 1, "headliner": 1,
	"yoke_hide": 2, "yoke_suede": 3, "carbon": 4,
}

var shell: Node3D
var car: Car


func fit(target: Car) -> void:
	car = target
	shell = car.model().scene
	_trim()
	preload("cockpit_trim.gd").new().fit(car)
	if OS.get_environment("RAIN_PAINT") != "red":
		_badge()
	# Parallel to the bevelled plate in rd_cabin.py, accounting for GLB scale.
	preload("res://scripts/rain/rear_view.gd").new().fit(car, Vector2(0.206, 0.057),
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


func _finish(base: StandardMaterial3D) -> Material:
	var key := base.resource_name
	if key in UPHOLSTERY:
		var mat := ShaderMaterial.new()
		mat.shader = preload("cabin.gdshader")
		mat.set_shader_parameter("nap", preload("res://env/surfaces/noise.webp"))
		mat.set_shader_parameter("kind", UPHOLSTERY[key])
		return mat
	if key not in ["thread", "aluminium", "titanium", "door_glow", "light_guide", "mark"]:
		return null
	var trim := base.duplicate() as StandardMaterial3D
	match key:
		"thread":
			trim.albedo_color = Color("#dbbc8e")
			trim.emission_enabled = true
			trim.emission = Color("#aa815c")
			trim.emission_energy_multiplier = 0.38
		"aluminium", "titanium":
			trim.albedo_color = Color("#b0bac6") if key == "aluminium" else Color("#baa688")
			trim.metallic = 0.81
			trim.roughness = 0.29
		"door_glow":
			trim.albedo_color = Color("#525961")
			trim.emission_energy_multiplier = 0.33
		"light_guide":
			trim.emission_energy_multiplier = 0.42
		"mark":
			trim.emission_enabled = true
			trim.emission = Color("#d6f8fa")
			trim.emission_energy_multiplier = 0.6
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
