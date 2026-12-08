extends SceneTree

const OUT := "res://ui/cars"
const ART := "../art/env/brand/%s_side.png"
const VIEW := Vector2i(2400, 800)
const SPAN := 2.4
const WIDTH := 320

var view: SubViewport
var cam: Camera3D


func _initialize() -> void:
	view = SubViewport.new()
	view.size = VIEW
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_8X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(view)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	view.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, 70, 0)
	key.light_energy = 0.8
	view.add_child(key)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = SPAN
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.position = Vector3(20, SPAN * 0.5 - 0.05, 0)
	cam.rotation_degrees = Vector3(0, 90, 0)
	view.add_child(cam)
	_bake.call_deferred()


func _bake() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		var art := ProjectSettings.globalize_path("res://").path_join(ART % def.id)
		var img: Image
		var source := "art"
		if FileAccess.file_exists(art):
			img = Image.load_from_file(art)
		else:
			img = await _render(def)
			source = "model"
		img.convert(Image.FORMAT_RGBA8)
		img = img.get_region(img.get_used_rect())
		img.resize(WIDTH, maxi(roundi(WIDTH * float(img.get_height()) / img.get_width()), 1), Image.INTERPOLATE_LANCZOS)
		img.save_png("%s/%s.png" % [OUT, def.id])
		print("car_profiles: %s from %s %s" % [def.id, source, img.get_size()])
	quit()


func _render(def: CarDefinition) -> Image:
	var car := Car.new()
	car.definition = def
	car.tuning = def.load_tuning()
	car.body_color = def.paint(0)
	car.process_mode = Node.PROCESS_MODE_DISABLED
	car.freeze = true
	car.collision_layer = 0
	car.collision_mask = 0
	view.add_child(car)
	for w in car.wheels:
		w.compression = car.tuning.static_compression(w.front)
		w.pivot.position = w.mount - Vector3(0, car.tuning.rest_length - w.compression, 0)
	car.position = Vector3(0, -car.tuning.ground_offset(), 0)
	for f in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	car.free()
	return img
