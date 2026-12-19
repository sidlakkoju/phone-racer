extends Node
## A 30 Hz view behind the watched car, active only from the driver’s seat.
## Position and angle refer to the mirror housing on each imported shell.

var shell: Node3D
var car: Car
var monitor: MeshInstance3D
var feed: SubViewport
var lens: Camera3D
var elapsed := 0.0


func fit(target: Car, size: Vector2, offset: Vector3, angles: Vector3) -> void:
	name = "RearView"
	car = target
	shell = car.model().scene
	process_priority = 80
	shell.add_child(self)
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
	# The rear lens sits inside the player’s own wake. At monitor
	# resolution the near droplets merge into a solid white curtain.
	lens.cull_mask = Graphics.ALL_LAYERS & ~Graphics.WATCHED_LAYER & ~Graphics.WEATHER_LAYER & ~Graphics.SUN_LAYER
	lens.fov = 20.0
	lens.near = 0.28
	lens.far = 84.0
	relight()
	feed.add_child(lens)
	var face := QuadMesh.new()
	face.size = size
	var panel := ShaderMaterial.new()
	panel.shader = preload("rear_feed.gdshader")
	panel.set_shader_parameter("video", feed.get_texture())
	face.material = panel
	monitor = MeshInstance3D.new()
	monitor.name = "RearMonitor"
	monitor.mesh = face
	monitor.layers = Graphics.WATCHED_LAYER
	monitor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	monitor.position = offset
	monitor.rotation_degrees = angles
	monitor.visible = false
	shell.add_child(monitor)


func relight() -> void:
	var world := shell.get_world_3d().environment
	if world == null or world.sky == null:
		return
	var env := world.duplicate() as Environment
	# Keep the small display from invalidating the main sky every update.
	env.sky = env.sky.duplicate()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ssr_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.glow_enabled = false
	env.volumetric_fog_enabled = false
	env.fog_density = 0.0075
	if Graphics.realistic():
		env.ambient_light_energy *= 1.40
	lens.environment = env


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
