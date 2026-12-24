extends SceneTree
## Exercise both Metal road shaders and their fallback without a Metal device.

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	var surface := TrackSurfaces.new()
	var roads := [surface.road_material, surface.road_far_material]
	var texture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBAH))
	var eye := Vector4(2, 3, 4, 1)
	var far := Graphics.far_shadow_define(not Graphics.flood)
	for weather: String in ["sunny", "rain"]:
		var wet := weather == "rain"
		var base := TrackSurfaces.pavement_shaders(wet, far)
		surface.set_lighting(load("res://env/sky/%s.tres" % weather))
		surface.set_metal_rays(true)
		_check(surface.curb_material.shader == base[2], "Kerbs keep their original shader")
		for road: ShaderMaterial in roads:
			var shader := road.shader
			var names := shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u.name)
			_check(names.has("metal_rays") and names.has("metal_eye"), "Road exposes both ray uniforms")
			var desktop := Graphics.realistic()
			_check(shader.code.contains("#define AFTER_RAIN") == (wet and not desktop),
					"Only the portable wet variant uses the mobile rain film")
			_check(shader.code.contains("#define PAVEMENT_DETAIL") == desktop and names.has("wheel_paths") == (wet and desktop),
					"Desktop keeps pavement detail and wet wheel tracks")
			_check(not names.has("reflection"), "The mirror and Metal reflection do not stack")
			_check(road.get_shader_parameter("metal_eye") == Vector4.ZERO, "Previous weather cannot light this frame")
			road.set_shader_parameter("metal_rays", texture)
			road.set_shader_parameter("metal_eye", eye)
			surface.set_metal_rays(true)
			_check(road.get_shader_parameter("metal_rays") == texture and road.get_shader_parameter("metal_eye") == eye,
					"Repeated enable preserves the bound frame")
		_check(roads[0].shader != roads[1].shader, "Near and far roads have distinct variants")
		surface.set_metal_rays(false)
		for i in roads.size():
			var road: ShaderMaterial = roads[i]
			_check(road.shader == base[i] and road.get_shader_parameter("metal_rays") == null,
					"Fallback restores the original shader and releases its ray texture")
		surface.set_metal_rays(true)
		for road: ShaderMaterial in roads:
			road.set_shader_parameter("metal_eye", eye)
	surface.free()
	print("metal_road_test: %d failures" % failures)
	quit(1 if failures else 0)
