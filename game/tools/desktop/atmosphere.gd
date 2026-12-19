extends RefCounted
## Only installed for Forward+. Keep a preset's base environment untouched
## so quality changes always return to its original lighting and sky.

var storm: Sky
var original_sun_layers := -1


func _storm(direction: Vector3) -> Sky:
	if storm == null:
		var m := ShaderMaterial.new()
		m.shader = preload("storm.gdshader")
		var clouds := preload("shudu.res") as Image
		if clouds.is_compressed() and not RenderingServer.has_os_feature("bptc"):
			clouds = clouds.duplicate()
			clouds.decompress()
		m.set_shader_parameter("storm", ImageTexture.create_from_image(clouds))
		m.set_shader_parameter("woods", preload("../rain/assets/misty_pines.hdr"))
		m.set_shader_parameter("clearing", preload("../rain/assets/kloppenheim_01_puresky.hdr"))
		m.set_shader_parameter("to_sun", direction)
		storm = Sky.new()
		storm.sky_material = m
		storm.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		storm.radiance_size = Sky.RADIANCE_SIZE_1024
	return storm


func apply(light: Lighting) -> Environment:
	var env := light.env.duplicate() as Environment
	var sun := light.sun
	# Keep the full sun shadow atlas out of the tiny rear camera.
	if original_sun_layers == -1:
		original_sun_layers = sun.layers
	sun.layers = Graphics.SUN_LAYER
	var wet := light.preset.key == "rain"
	var night := light.preset.key == "night"
	env.ssao_radius = 1.45
	env.ssao_intensity = 2.0 if wet else 1.9
	env.ssao_detail = 0.78
	env.ssil_intensity = 1.45
	env.ssr_depth_tolerance = 0.12
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_intensity = 0.29 if night else 0.37
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.55
	env.volumetric_fog_enabled = env.fog_enabled
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_density = 0.00025 if not night else 0.0005
	env.volumetric_fog_albedo = Color("#dfe7f5")
	env.volumetric_fog_anisotropy = 0.35
	env.volumetric_fog_ambient_inject = 0.1
	env.volumetric_fog_sky_affect = 0.28
	env.volumetric_fog_temporal_reprojection_amount = 0.65
	if wet:
		var direction := Vector3(1.0, 0.245, 0.108).normalized()
		env.sky = _storm(direction)
		env.ambient_light_sky_contribution = 1.0
		env.ambient_light_energy = 1.16
		env.tonemap_exposure = 0.99
		env.tonemap_agx_contrast = 1.34
		env.adjustment_contrast = 1.065
		env.adjustment_saturation = 1.01
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_density = 0.00265
		env.fog_light_color = Color("#9db0cb")
		env.fog_light_energy = 0.51
		env.fog_sun_scatter = 0.045
		env.fog_aerial_perspective = 0.11
		env.fog_sky_affect = 0.18
		env.volumetric_fog_density = 0.00152
		sun.basis = Basis.looking_at(-direction)
		sun.light_color = Color("#fff1df")
		sun.light_energy = 0.94
		sun.light_angular_distance = 4.0
		sun.light_specular = 0.06
		sun.shadow_normal_bias = 1.05
		CarLights.set_beam(0.44)
	elif not night:
		env.tonemap_agx_contrast = 1.37
		env.adjustment_contrast = 1.085
		env.adjustment_saturation = 1.04
		env.fog_density *= 1.30
		env.ambient_light_energy *= 0.82
		sun.light_angular_distance = 0.65
	return env
