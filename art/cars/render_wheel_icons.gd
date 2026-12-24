extends SceneTree

## After building and importing, run with the desktop Forward+ renderer:
## godot --path game --script ../art/cars/render_wheel_icons.gd
## Capture the same right rear wheels and materials used in the showroom.
const SIZE := 192
var view := SubViewport.new()
var camera := Camera3D.new()


func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	if not Graphics.realistic():
		push_error("Wheel icons need the desktop Forward+ materials.")
		quit(1)
		return
	view.size = Vector2i.ONE * SIZE * 4
	view.transparent_bg = true
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_studio()
	for id: String in ["gt3rs", "roadster"]:
		var sheet := await _wheels(id)
		var path := "res://ui/wheels/%s.png" % id
		if sheet.save_png(path) != OK:
			push_error("Cannot save " + path)
			quit(1)
			return
		print("Rendered ", path)
	quit()


func _wheels(id: String) -> Image:
	var car := Car.new()
	car.definition = CarCatalog.find(id)
	car.contact_shadow = false
	car.freeze = true
	car.visible = false
	view.add_child(car)
	Graphics.apply_car(car, true)
	var wheel := car.wheels[3]
	wheel.steered.reparent(view, false)
	var stock := Car.Rims.active(wheel)
	var box := stock.transform * stock.get_aabb()
	var hub := box.get_center()
	camera.look_at_from_position(hub + Vector3(2, 0.14, 0.47), hub, Vector3.UP)
	camera.size = box.size.y * 1.08
	# Keep the space behind the discs dark on the cream selection highlight.
	var backing := MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = 0.298
	disk.bottom_radius = 0.298
	disk.height = 0.01
	backing.mesh = disk
	backing.rotation.z = PI / 2
	backing.position.x = -0.14
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("131419")
	backing.material_override = mat
	wheel.steered.add_child(backing)
	var rotor := wheel.spinner.get_node("disc_rr") as MeshInstance3D
	rotor.layers = 1 # Keep the studio highlights on the wheel, off the brake track.
	var keys := Car.Rims.options(id).keys()
	var offset := 2 if id == "roadster" else 0
	var sheet := Image.create_empty((keys.size() + offset) * SIZE, SIZE, false, Image.FORMAT_RGBA8)
	if id == "roadster":
		# Two shared layers under the spokes let the menu tint the caliper.
		var caliper := wheel.steered.get_node("caliper_rr") as MeshInstance3D
		car.set_roadster_calipers("silver")
		stock.hide()
		caliper.hide()
		await _capture(sheet, 0)
		rotor.hide()
		backing.hide()
		caliper.show()
		await _capture(sheet, 1)
		caliper.hide()
		stock.show()
	for i in keys.size():
		car.set_rims(keys[i])
		await _capture(sheet, i + offset)
	wheel.steered.free()
	car.free()
	return sheet


func _capture(sheet: Image, index: int) -> void:
	for frame in 6:
		await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(image, Rect2i(0, 0, SIZE, SIZE), Vector2i(index * SIZE, 0))


func _studio() -> void:
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ccd5e5")
	env.ambient_light_energy = 0.13
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.10
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.ssao_enabled = true
	env.ssao_radius = 0.10
	env.ssao_intensity = 3.25
	env.ssao_light_affect = 0.7
	# Reflected softboxes pick out the bevels on the dark spokes.
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ShaderMaterial.new()
	sky.shader = Shader.new()
	sky.shader.code = """
		shader_type sky;
		void sky() {
			vec3 d = EYEDIR;
			COLOR = vec3(0.024, 0.03, 0.046);
			COLOR += vec3(1.8, 1.9, 2.0) * smoothstep(0.75, 0.9, d.y);
			COLOR += vec3(2.8, 3.0, 3.2) * (1.0 - smoothstep(0.065, 0.1, abs(d.y + d.z * 0.5 - 0.45))) * step(0.0, d.x);
			COLOR += vec3(0.74, 0.8, 0.95) * smoothstep(0.6, 0.8, -d.z) * smoothstep(-0.6, 0.0, d.y);
		}
	"""
	env.sky.sky_material = sky
	camera.environment = env
	_sun(Vector3(1, 1, 1.25), Color("fff6e9"), 0.92, true)
	_sun(Vector3(0.5, -0.27, -1), Color("dae6ff"), 0.72)
	_sun(Vector3(-1.3, 1.25, -0.45), Color("eef3ff"), 5.2)
	var key := OmniLight3D.new()
	view.add_child(key)
	key.position = Vector3(0.72, 0.72, 0.46)
	key.omni_range = 2.0
	key.light_size = 0.2
	key.light_cull_mask = Graphics.WATCHED_LAYER
	key.light_energy = 1.53


func _sun(at: Vector3, color: Color, power: float, shadow := false) -> void:
	var light := DirectionalLight3D.new()
	view.add_child(light)
	light.look_at_from_position(at, Vector3.ZERO, Vector3.UP)
	light.light_color = color
	light.light_energy = power
	light.shadow_enabled = shadow
	light.shadow_bias = 0.02
	light.shadow_normal_bias = 0.6
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 4.0
	light.light_angular_distance = 6.0
	if not shadow:
		light.light_cull_mask = Graphics.WATCHED_LAYER
