extends SceneTree
## The web's baked far shadow (FarShadow, far_shadow.gdshaderinc).
##
## Everywhere, headless too: natively the ground's shaders never get the
## FAR_SHADOW define, even with the wet or detailed pavement variants.
## The fit and depth packing are sound. The bake leaves out casters the far ground
## wouldn't show (hidden by their visibility range, or thinner than THIN texels).
##
## With a window and the Compatibility renderer (the web's), it also draws:
## - parity: every receiver shader with FAR_SHADOW, its map bound and its
##   strength at 0 (night, or no bake yet), draws exactly the pixels it draws
##   without the define;
## - bake: a 10 m block on flat ground, lit by the golden-hour sun, bakes into
##   the map at its true depth, shadows a point behind it and not one beside it,
##   and darkens that point on screen once the strength is up.
##
##   godot --headless --path game --script res://tests/far_shadow_test.gd
##   godot --rendering-method gl_compatibility --path game --script res://tests/far_shadow_test.gd

const RECEIVERS := [
	["road", "res://scripts/world/road.gdshader", "NO_FLOOD GROUND_AA"],
	["far road", "res://scripts/world/road.gdshader", "NO_FLOOD NO_PIT GROUND_AA"],
	["kerb", "res://scripts/world/curb.gdshader", "NO_FLOOD GROUND_AA"],
	["terrain", "res://scripts/world/terrain.gdshader", "NO_FLOOD GROUND_AA"],
	["turf", "res://scripts/world/structure_turf.gdshader", "NO_FLOOD"],
	["pad", "res://scripts/world/playground_pad.gdshader", ""],
	["runway", "res://scripts/world/playground_runway.gdshader", ""],
]
const SIZE := Vector2i(640, 360)
const BLOCK := Vector3(6.0, 10.0, 6.0)

var failures := 0
var _view: SubViewport
var _cam: Camera3D
var _sun: DirectionalLight3D


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_native()
	_packing()
	_rest.call_deferred()


func _rest() -> void:
	_selection()
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		print("far_shadow_test: no window with the Compatibility renderer, the drawing checks are skipped")
		_done()
		return
	_drawn.call_deferred()


func _done() -> void:
	print("far_shadow_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _native() -> void:
	_check(not Graphics.web() and not Graphics.settings.get("far_shadow", false), "natively the graphics have no far shadow")
	_check(Graphics.far_shadow_define() == "" and Graphics.far_shadow_define(false) == "", "natively no shader gets FAR_SHADOW")
	var surfaces := TrackSurfaces.new()
	for m: ShaderMaterial in [surfaces.road_material, surfaces.road_far_material, surfaces.curb_material, surfaces.terrain_material]:
		_check(not m.shader.code.contains("#define FAR_SHADOW"), "native %s shader has no FAR_SHADOW" % m.shader.resource_name)
	var detailed := Graphics.realistic()
	var dry := Graphics.ground_shader("res://scripts/world/road.gdshader", not Graphics.flood, "PAVEMENT_DETAIL" if detailed else "")
	_check(surfaces.road_material.shader == dry, "native pavement uses only the selected detail tier")
	var terrain := surfaces.terrain_material.shader
	_check(terrain.code.contains("#define WIND_IN_GRASS") == detailed, "only the detailed terrain receives the grass and rain pass")
	surfaces.set_lighting(load("res://env/sky/rain.tres"))
	if detailed:
		_check(surfaces.terrain_material.get_shader_parameter("rainfall") == 1.0, "the runoff and verge receive rain")
	for m: ShaderMaterial in [surfaces.road_material, surfaces.road_far_material]:
		var code := m.shader.code
		_check(not code.contains("#define FAR_SHADOW"), "native wet pavement has no baked far shadow")
		_check(code.contains("#define WET_ROAD") == detailed and code.contains("#define AFTER_RAIN") != detailed, "rain picks the right water pass")
		if DisplayServer.get_name() != "headless":
			var uniforms := m.shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u.name)
			_check(uniforms.has("asphalt_ar") and uniforms.has("reflection") == detailed and uniforms.has("wheel_paths") == detailed, "only detailed wet roads bind the two extra samplers")
	surfaces.set_lighting(load("res://env/sky/sunny.tres"))
	_check(surfaces.road_material.shader == dry, "dry pavement shader is reused after rain")
	_check(surfaces.terrain_material.shader == terrain, "terrain keeps one shader through weather changes")
	if detailed:
		_check(surfaces.terrain_material.get_shader_parameter("rainfall") == 0.0, "the runoff and verge dry again")
	surfaces.free()
	# At every tier: the top one adds DETAIL_FILTER to Graphics.shader()'s variants.
	var aniso: bool = Graphics.settings.aniso_detail
	for on in [false, true]:
		Graphics.settings.aniso_detail = on
		for path in ["res://scripts/world/playground_pad.gdshader", "res://scripts/world/playground_runway.gdshader"]:
			_check(Playground.ground_shader(path) == load(path), "native %s uses its own file (aniso_detail %s)" % [path.get_file(), on])
	Graphics.settings.aniso_detail = aniso


# The map's two 8-bit channels hold a depth to about 1/65000 of the range.
func _packing() -> void:
	var worst := 0.0
	for k in 2001:
		var d := DEPTH_AT(k)
		var e := (1.0 - d) * 255.0
		var hi := floorf(e)
		var r := roundi(hi) / 255.0
		var g := roundi((e - hi) * 255.0) / 255.0
		var back := 1.0 - (r + g / 255.0)
		worst = maxf(worst, absf(back - d))
	_check(worst < 1.0 / 65000.0, "packed depths read back within 1/65000 (worst %.7f)" % worst)
	var boxes := [AABB(Vector3(-50, 0, -20), Vector3(100, 10, 40))]
	var f := FarShadow.fit(boxes, Vector3(0.3, -0.5, -0.8), 2048)
	var corners_in := true
	for k in 8:
		var p: Vector3 = boxes[0].get_endpoint(k)
		var uv := Vector2(_dot4(f.u, p), _dot4(f.v, p))
		var z := _dot4(f.z, p)
		corners_in = corners_in and uv.x > 0.0 and uv.x < 1.0 and uv.y > 0.0 and uv.y < 1.0 and z >= FarShadow.DEPTH_NEAR - 1e-4 and z <= FarShadow.DEPTH_FAR + 1e-4
	_check(corners_in, "the fit holds every caster corner")


# Which casters the bake keeps.
func _selection() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35.0, 40.0, 0.0)
	root.add_child(sun)
	var ground := _box(root, Vector3(300.0, 0.1, 300.0), Vector3(0.0, -0.4, 0.0))
	var wall := _box(root, Vector3(1.0, 10.0, 4.0), Vector3(10.0, 5.0, 0.0))
	var pole := _box(root, Vector3(0.05, 10.0, 0.05), Vector3(-10.0, 5.0, 0.0))
	var sign := _box(root, Vector3(3.0, 2.0, 0.2), Vector3(0.0, 1.0, 20.0))
	sign.visibility_range_end = 60.0
	# A row of poles in one multimesh, as the track's lights are.
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pole.mesh
	mm.instance_count = 3
	for k in 3:
		mm.set_instance_transform(k, Transform3D(Basis(), Vector3(-20.0 - 5.0 * k, 5.0, 10.0)))
	var poles := MultiMeshInstance3D.new()
	poles.multimesh = mm
	root.add_child(poles)
	var fs := FarShadow.new()
	fs.caster_roots = [root]
	var skipped := []
	var list := fs.casters(146.0, skipped)
	_check(list.size() == 4 and skipped == [1], "a caster whose visibility range ends before the far shadow starts is left out (%d kept)" % list.size())
	var boxes := []
	var by := {}
	for c: Array in list:
		boxes.append(c[2])
		by[c[0]] = c
	var f := FarShadow.fit(boxes, -sun.global_transform.basis.z, 4096)
	_check(FarShadow.is_thin(by[pole.mesh.get_rid()], f, 4096), "a pole thinner than a texel is left out")
	_check(FarShadow.is_thin(by[mm.get_rid()], f, 4096), "so is a multimesh of them")
	_check(not FarShadow.is_thin(by[wall.mesh.get_rid()], f, 4096) and not FarShadow.is_thin(by[ground.mesh.get_rid()], f, 4096), "a wall and the ground are kept")
	var w := FarShadow.texel_width(by[wall.mesh.get_rid()][3], wall.global_transform, f, 4096)
	_check(not FarShadow.is_thin(by[pole.mesh.get_rid()], f, 4096 * 32), "the pole is kept in a map fine enough for it (the wall is %.1f texels wide at 4096)" % w)
	fs.free()
	root.free()


func _box(parent: Node3D, size: Vector3, at: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = at
	parent.add_child(mi)
	return mi


static func DEPTH_AT(k: int) -> float:
	return FarShadow.DEPTH_NEAR + (FarShadow.DEPTH_FAR - FarShadow.DEPTH_NEAR) * k / 2000.0


static func _dot4(a: Vector4, p: Vector3) -> float:
	return a.x * p.x + a.y * p.y + a.z * p.z + a.w


func _drawn() -> void:
	Graphics.settings["far_shadow"] = true
	Graphics.settings["far_shadow_size"] = 2048
	_view = SubViewport.new()
	_view.size = SIZE
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(_view)
	var world := Node3D.new()
	_view.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.6, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.4, 0.45, 0.5)
	world.add_child(env)
	var golden: SkyPreset = load("res://env/sky/golden.tres")
	_sun = DirectionalLight3D.new()
	_sun.basis = Basis.looking_at(-golden.sun_direction(), Vector3.UP)
	_sun.shadow_enabled = true
	_sun.shadow_opacity = 0.7
	_sun.directional_shadow_max_distance = 40.0
	world.add_child(_sun)
	_cam = Camera3D.new()
	_cam.far = 2000.0
	world.add_child(_cam)
	await _parity(world)
	await _bake(world)
	_done()


func _frame() -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return _view.get_texture().get_image()


# A receiver material for `shader`, with the textures the ground uses.
func _material(shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	for key: String in TrackSurfaces.MATERIALS:
		m.set_shader_parameter(key + "_ar", TrackSurfaces.texture(key + "_ar"))
		m.set_shader_parameter(key + "_nh", TrackSurfaces.texture(key + "_nh"))
	return m


func _plane(world: Node3D, m: Material, at: Vector3, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	plane.material = m
	mi.mesh = plane
	mi.position = at
	world.add_child(mi)
	return mi


func _parity(world: Node3D) -> void:
	# A caster for the live shadow near the camera, and a map that would shade the
	# far ground if the strength let it.
	var post := MeshInstance3D.new()
	post.mesh = BoxMesh.new()
	post.scale = Vector3(1.0, 8.0, 1.0)
	post.position = Vector3(2.0, 4.0, -15.0)
	world.add_child(post)
	var map := Image.create_empty(64, 64, false, Image.FORMAT_RG8)
	map.fill(Color(0.6, 0.0, 0.0))
	var tex := ImageTexture.create_from_image(map)
	_cam.position = Vector3(0.0, 6.0, 12.0)
	_cam.look_at(Vector3(0.0, 0.0, -80.0))
	for r: Array in RECEIVERS:
		var extra: String = r[2]
		var plain := Graphics.shader(r[1], false, extra)
		var far := Graphics.shader(r[1], false, (extra + " FAR_SHADOW").strip_edges())
		_check(far.code.contains("#define FAR_SHADOW\n") and not plain.code.contains("#define FAR_SHADOW"), "%s: the variants differ only by FAR_SHADOW" % r[0])
		var m := _material(plain)
		var ground := _plane(world, m, Vector3(0.0, 0.0, -150.0), 400.0)
		var before := await _frame()
		m.shader = far
		m.set_shader_parameter("far_shadow_map", tex)
		m.set_shader_parameter("far_shadow_u", Vector4(0.002, 0.0, 0.0, 0.5))
		m.set_shader_parameter("far_shadow_v", Vector4(0.0, 0.0, 0.002, 0.5))
		m.set_shader_parameter("far_shadow_z", Vector4(0.0, -0.001, 0.0, 0.5))
		m.set_shader_parameter("far_shadow_texel", Vector4(64.0, 64.0, 0.0, 0.0))
		m.set_shader_parameter("far_shadow_sun", _sun.global_transform.basis.z)
		m.set_shader_parameter("far_shadow_fade", Vector4(5.0, 10.0, 0.0, 0.3))
		var after := await _frame()
		var same := before.get_data() == after.get_data()
		_check(same, "%s: FAR_SHADOW at strength 0 draws exactly the same pixels" % r[0])
		m.set_shader_parameter("far_shadow_fade", Vector4(5.0, 10.0, 0.7, 0.3))
		# The kerb draws nothing of its own on a plane without a kerb's UVs.
		if r[0] != "kerb":
			var on := await _frame()
			_check(on.get_data() != before.get_data(), "%s: with strength the far shadow shows" % r[0])
		ground.queue_free()
	post.queue_free()
	await process_frame


func _bake(world: Node3D) -> void:
	var root := Node3D.new()
	world.add_child(root)
	var block := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = BLOCK
	block.mesh = box
	block.position = Vector3(0.0, BLOCK.y * 0.5, 0.0)
	root.add_child(block)
	# A thin ground caster far off, so the map's depth range is a realistic size.
	var floor_caster := MeshInstance3D.new()
	floor_caster.mesh = BoxMesh.new()
	floor_caster.scale = Vector3(300.0, 0.1, 300.0)
	floor_caster.position = Vector3(0.0, -0.4, 0.0)
	root.add_child(floor_caster)
	var m := _material(Graphics.shader("res://scripts/world/playground_pad.gdshader", false, "FAR_SHADOW"))
	var ground := _plane(world, m, Vector3(0.0, 0.0, 0.0), 300.0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fs := FarShadow.new()
	fs.sun = _sun
	fs.sky = "golden"
	fs.caster_roots = [root]
	fs.receivers_source = func() -> Array: return [m]
	world.add_child(fs)
	var t0 := Time.get_ticks_msec()
	fs.refresh()
	while fs.busy() and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	_check(fs.texture != null, "the bake made a map (%s)" % str(fs.stats))
	if fs.texture == null:
		return
	var img := fs.texture.get_image()
	var light := -_sun.global_transform.basis.z
	# The block's top centre: the map holds its depth there.
	var top := Vector3(0.0, BLOCK.y, 0.0)
	var stored := _stored(fs, img, top)
	var want := _dot4(fs.map_z, top)
	var err_m := absf(stored - want) / (FarShadow.DEPTH_FAR - FarShadow.DEPTH_NEAR) * fs.depth_range
	_check(err_m < 0.05, "the block's top bakes at its depth (off by %.3f m)" % err_m)
	# A point on the ground behind the block, along the light from its middle, and
	# one well to the side.
	var mid := Vector3(0.0, BLOCK.y * 0.5, 0.0)
	var behind := mid + light * (mid.y / -light.y)
	var side := behind + light.cross(Vector3.UP).normalized() * 20.0
	_check(_shaded(fs, img, behind), "a point behind the block is in its baked shadow")
	_check(not _shaded(fs, img, side), "a point beside it is not")
	# On screen: look at both points from 60 m, with the live shadow ending at 40 m.
	_cam.position = behind + Vector3(0.0, 25.0, 60.0)
	_cam.look_at(behind.lerp(side, 0.5))
	var lit := await _frame()
	var p_behind := _cam.unproject_position(behind)
	var p_side := _cam.unproject_position(side)
	var lb := _lum(lit, p_behind)
	var ls := _lum(lit, p_side)
	_check(lb < ls * 0.9, "on screen the far shadow darkens the point behind (%.3f against %.3f beside)" % [lb, ls])
	var first := fs.texture
	var first_u := fs.map_u
	var original := _sun.transform
	_sun.rotate_y(0.45)
	fs.refresh()
	while fs.busy():
		await process_frame
	var second := fs.texture
	_check(second != null and second != first, "a different sun bakes its own map")
	_sun.shadow_enabled = false
	fs.refresh()
	_check(fs.texture == null and not fs.busy(), "night unbinds the map")
	_sun.shadow_enabled = true
	_sun.transform = original
	fs.refresh()
	_check(fs.texture == first and fs.map_u == first_u and not fs.busy(), "daylight restores the matching map and projection without baking")
	_sun.rotate_y(0.45)
	fs.refresh()
	_check(fs.texture == second and not fs.busy(), "both daylight maps survive a night switch")
	fs.casters_changed()
	_check(fs.busy(), "a change in geometry invalidates cached shadows")
	while fs.busy():
		await process_frame
	_check(fs.texture != second, "new casters get a fresh map")
	fs.queue_free()
	root.queue_free()
	ground.queue_free()


func _lum(img: Image, at: Vector2) -> float:
	var sum := 0.0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			sum += img.get_pixelv(Vector2i(at) + Vector2i(dx, dy)).get_luminance()
	return sum / 25.0


func _stored(fs: FarShadow, img: Image, p: Vector3) -> float:
	var uv := Vector2(_dot4(fs.map_u, p), _dot4(fs.map_v, p))
	var c := img.get_pixelv(Vector2i(uv * Vector2(fs.map_size)))
	return 1.0 - (c.r + c.g / 255.0)


func _shaded(fs: FarShadow, img: Image, p: Vector3) -> bool:
	return _stored(fs, img, p) < _dot4(fs.map_z, p) - 0.3 / fs.depth_range * (FarShadow.DEPTH_FAR - FarShadow.DEPTH_NEAR)
