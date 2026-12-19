extends Node
## A rear camera display on the assist camera housing and tactile finishes
## on the Roadster's existing upholstery. Lives and dies with the GLB instance.

# Shading groups in cabin.gdshader. Only the dash has the stitched welt.
const UPHOLSTERY := {
	"cabin_suede": 0, "pillar_suede": 1, "headliner": 1,
	"yoke_hide": 2, "yoke_suede": 3, "carbon": 4,
}

var shell: Node3D
var car: Car
var monitor: MeshInstance3D
var feed: SubViewport
var lens: Camera3D
var elapsed := 0.0


func fit(target: Car) -> void:
	name = "Cabin"
	car = target
	shell = car.model().scene
	process_priority = 80
	shell.add_child(self)
	_trim()
	_vents()
	if OS.get_environment("RAIN_PAINT") != "red":
		_badge()
	_install_feed()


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


func _install_feed() -> void:
	feed = SubViewport.new()
	feed.name = "RearFeed"
	feed.size = Vector2i(384, 96)
	feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
	feed.positional_shadow_atlas_size = 0
	feed.mesh_lod_threshold = 4.0
	feed.gui_disable_input = true
	add_child(feed)
	lens = Camera3D.new()
	lens.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	lens.cull_mask = Graphics.ALL_LAYERS & ~Graphics.WATCHED_LAYER
	lens.fov = 20.0
	lens.near = 0.28
	lens.far = 105.0
	var env := shell.get_world_3d().environment.duplicate() as Environment
	# Keep the small display from invalidating the main sky every update.
	env.sky = env.sky.duplicate()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ssr_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.glow_enabled = false
	env.volumetric_fog_enabled = false
	env.fog_density = 0.0075
	lens.environment = env
	feed.add_child(lens)
	var face := QuadMesh.new()
	face.size = Vector2(0.206, 0.057)
	var panel := ShaderMaterial.new()
	panel.shader = preload("rear_feed.gdshader")
	panel.set_shader_parameter("video", feed.get_texture())
	face.material = panel
	monitor = MeshInstance3D.new()
	monitor.name = "RearMonitor"
	monitor.mesh = face
	monitor.layers = Graphics.WATCHED_LAYER
	monitor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Parallel to the bevelled plate in rd_cabin.py, accounting for GLB scale.
	monitor.position = Vector3(-0.038, 1.0352, -0.343)
	monitor.rotation_degrees = Vector3(7, -8, 0)
	monitor.visible = false
	shell.add_child(monitor)


func _process(delta: float) -> void:
	if not car.model().interior_view or not shell.is_visible_in_tree():
		monitor.visible = false
		return
	elapsed += delta
	if monitor.visible and elapsed < 1.0 / 30.0:
		return
	monitor.visible = true
	elapsed = fmod(elapsed, 1.0 / 30.0)
	var xf := shell.get_global_transform_interpolated()
	lens.global_transform = xf * Transform3D(Basis.looking_at(Vector3(0.0, -0.048, 1.0)), Vector3(0, 0.96, 2.15))
	feed.render_target_update_mode = SubViewport.UPDATE_ONCE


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


# Demister grilles inset in the shelf. Lowered fins give each opening a
# highlight on the forward edge and a dark backing behind the louvres.
func _vents() -> void:
	var trim := StandardMaterial3D.new()
	trim.vertex_color_use_as_albedo = true
	trim.vertex_color_is_srgb = true
	trim.metallic_specular = 0.095
	trim.roughness = 0.76
	trim.metallic = 0.08
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(trim)
	for x in [-0.67, 0.0, 0.67]:
		var center := Vector3(x, 0.754, -0.846)
		var w := 0.147 if x == 0.0 else 0.084
		_slat(st, center, w, 0.043, 0.0, Color("#141619"))
		for j in [-1, 1]:
			_slat(st, center + Vector3(0, 0.003, 0.041 * j), w, 0.0022, 0.001, Color("#62656a"))
		for j in range(-2, 3):
			_slat(st, center + Vector3(0, 0.003, 0.014 * j), w - 0.005, 0.0038, 0.00075, Color("#393f47"))
	st.generate_normals()
	_mount(shell, st.commit(), Vector3.ZERO, "Demisters")


func _slat(st: SurfaceTool, center: Vector3, w: float, d: float, slope: float, color: Color) -> void:
	var x := Vector3.RIGHT * w
	var z := Vector3(0, slope, d)
	st.set_color(color)
	for p: Vector3 in [-x - z, x - z, x + z, -x - z, x + z, -x + z]:
		st.add_vertex(center + p)
