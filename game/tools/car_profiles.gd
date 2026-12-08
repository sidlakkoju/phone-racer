extends SceneTree

const OUT := "res://ui/cars"
const VIEW := Vector2i(2400, 800)
const SPAN := 2.4
const WIDTH := 216
const BODY := Color(0.82, 0.82, 0.82)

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
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	view.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, 70, 0)
	key.light_energy = 1.1
	view.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -110, 0)
	fill.light_energy = 0.35
	view.add_child(fill)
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
	var shots := {}
	var union := Rect2i()
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		var car := Car.new()
		car.definition = def
		car.tuning = def.load_tuning()
		car.body_color = BODY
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
		img.convert(Image.FORMAT_RGBA8)
		var used := img.get_used_rect()
		union = used if union.size == Vector2i.ZERO else union.merge(used)
		shots[def.id] = img
		car.free()
	union = union.grow(8)
	for id: String in shots:
		var img: Image = shots[id]
		var crop := img.get_region(union)
		crop.resize(WIDTH, roundi(WIDTH * float(union.size.y) / union.size.x), Image.INTERPOLATE_LANCZOS)
		_shade(crop)
		crop.save_png("%s/%s.png" % [OUT, id])
		print("car_profiles: %s %s" % [id, crop.get_size()])
	quit()


func _shade(img: Image) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var l := clampf(c.get_luminance() / maxf(c.a, 0.001), 0.0, 1.0)
			var v := 0.3 + 0.7 * pow(l, 0.8)
			img.set_pixel(x, y, Color(v, v, v, c.a))
