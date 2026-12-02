class_name Graphics
extends RefCounted

const DEFAULT := {
	"aa": "smaa",
	"scale": 1.0,
	"aniso": 4,
	"shadows": true,
	"shadow_atlas": 4096,
	"shadow_splits": 4,
	"shadow_blend_splits": true,
	"shadow_distance": 260.0,
	"shadow_soft_quality": 2,
	"shadow_sun_size": true,
	"ssao": true,
	"ssao_quality": 0,
	"ssao_half": true,
	"ssao_blur": 2,
	"ssil": false,
	"ssr": false,
	"glow": true,
	"glow_bicubic": false,
	"fog": true,
	"sky_radiance": 1024,
}

static var settings := _load()


static func _load() -> Dictionary:
	var s := DEFAULT.duplicate()
	if OS.get_environment("GFX_AA") != "":
		s.aa = OS.get_environment("GFX_AA")
	if OS.get_environment("GFX_SCALE") != "":
		s.scale = float(OS.get_environment("GFX_SCALE"))
	if OS.get_environment("GFX_SOFT_Q").is_valid_int():
		s.shadow_soft_quality = OS.get_environment("GFX_SOFT_Q").to_int()
	if OS.get_environment("GFX_SSAO_Q").is_valid_int():
		s.ssao_quality = OS.get_environment("GFX_SSAO_Q").to_int()
	if OS.get_environment("GFX_SHADOW_DIST") != "":
		s.shadow_distance = float(OS.get_environment("GFX_SHADOW_DIST"))
	for key in OS.get_environment("GFX_ON").split(",", false):
		if s.has(key):
			s[key] = true
	var off := {"soft": "shadow_sun_size", "shadow": "shadows"}
	for key in OS.get_environment("GFX_OFF").split(",", false):
		if key == "splits":
			s.shadow_splits = 2
		elif s.has(off.get(key, key)):
			s[off.get(key, key)] = false
	for pair in OS.get_environment("GFX_SET").split(",", false):
		var kv := pair.split("=")
		if kv.size() != 2 or not s.has(kv[0]):
			continue
		var v: Variant = s[kv[0]]
		if v is bool:
			s[kv[0]] = kv[1] == "1" or kv[1] == "true"
		elif v is int:
			s[kv[0]] = kv[1].to_int()
		elif v is float:
			s[kv[0]] = kv[1].to_float()
		else:
			s[kv[0]] = kv[1]
	return s


static func apply(viewport: Viewport) -> void:
	quality()
	viewport.scaling_3d_scale = settings.scale
	viewport.anisotropic_filtering_level = settings.aniso as Viewport.AnisotropicFiltering
	match settings.aa:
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
		"fsr2":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		_:
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA


static func quality() -> void:
	RenderingServer.directional_shadow_atlas_set_size(settings.shadow_atlas, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(settings.shadow_soft_quality as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(settings.ssao_quality as RenderingServer.EnvironmentSSAOQuality, settings.ssao_half, 0.5, settings.ssao_blur, 50.0, 300.0)
	RenderingServer.environment_glow_set_use_bicubic_upscale(settings.glow_bicubic)


static func tweak(env: Environment, sun: DirectionalLight3D) -> void:
	env.ssao_enabled = settings.ssao
	env.ssil_enabled = settings.ssil
	env.ssr_enabled = settings.ssr
	env.glow_enabled = settings.glow
	env.fog_enabled = settings.fog
	if env.sky != null and env.sky.radiance_size != _radiance(settings.sky_radiance):
		env.sky.radiance_size = _radiance(settings.sky_radiance)
	sun.shadow_enabled = settings.shadows
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if settings.shadow_splits >= 4 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if settings.shadow_splits >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL)
	sun.directional_shadow_blend_splits = settings.shadow_blend_splits
	sun.directional_shadow_max_distance = settings.shadow_distance
	if not settings.shadow_sun_size:
		sun.light_angular_distance = 0.0


static func _radiance(px: int) -> Sky.RadianceSize:
	var sizes := [32, 64, 128, 256, 512, 1024, 2048]
	var i := sizes.find(px)
	return (i if i >= 0 else 5) as Sky.RadianceSize
