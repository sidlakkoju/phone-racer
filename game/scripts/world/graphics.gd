class_name Graphics
extends RefCounted


static func apply(viewport: Viewport) -> void:
	quality()
	var mode := OS.get_environment("GFX_AA")
	viewport.scaling_3d_scale = float(OS.get_environment("GFX_SCALE")) if OS.get_environment("GFX_SCALE") != "" else 1.0
	match mode:
		"none":
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		"taa":
			viewport.use_taa = true
		"msaa":
			viewport.msaa_3d = Viewport.MSAA_4X
		"fxaa":
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		"metalfx":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
		_:
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA


static func quality() -> void:
	if OS.get_environment("GFX_SOFT_Q").is_valid_int():
		RenderingServer.directional_soft_shadow_filter_set_quality(OS.get_environment("GFX_SOFT_Q").to_int() as RenderingServer.ShadowQuality)
	if OS.get_environment("GFX_SSAO_Q").is_valid_int():
		RenderingServer.environment_set_ssao_quality(OS.get_environment("GFX_SSAO_Q").to_int() as RenderingServer.EnvironmentSSAOQuality, true, 0.5, 2, 50.0, 300.0)


static func tweak(env: Environment, sun: DirectionalLight3D) -> void:
	var on := OS.get_environment("GFX_ON").split(",", false)
	if "ssil" in on:
		env.ssil_enabled = true
	if "ssr" in on:
		env.ssr_enabled = true
	var off := OS.get_environment("GFX_OFF").split(",", false)
	if "ssil" in off:
		env.ssil_enabled = false
	if "ssao" in off:
		env.ssao_enabled = false
	if "glow" in off:
		env.glow_enabled = false
	if "fog" in off:
		env.fog_enabled = false
	if "soft" in off:
		sun.light_angular_distance = 0.0
	if "splits" in off:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if "shadow" in off:
		sun.shadow_enabled = false
	if OS.get_environment("GFX_SHADOW_DIST") != "":
		sun.directional_shadow_max_distance = float(OS.get_environment("GFX_SHADOW_DIST"))
