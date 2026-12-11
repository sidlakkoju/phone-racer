class_name Graphics
extends RefCounted

const TIERS := ["low", "medium", "default", "max"]
const CAR_LAYER := 1 << 1
const WATCHED_LAYER := 1 << 19
const ALL_LAYERS := 0xFFFFF

const DEFAULT := {
	"aa": "metalfx",
	"scale": 0.72,
	"output": 1.0,
	"scale_mode": "bilinear",
	"fsr_sharpness": 0.2,
	"mipmap_bias": 0.0,
	"aniso": 4,
	"aniso_detail": false,
	"debanding": false,
	"mesh_lod_threshold": 1.0,
	"lod_fade": true,
	"lod_scale": 1.0,
	"shadows": true,
	"shadow_atlas": 4096,
	"shadow_splits": 4,
	"shadow_split_1": 0.06,
	"shadow_split_2": 0.18,
	"shadow_split_3": 0.45,
	"shadow_blend_splits": true,
	"shadow_distance": 260.0,
	"shadow_soft_quality": 1,
	"shadow_sun_size": true,
	"shadow_bias": 0.1,
	"shadow_normal_bias": 2.0,
	"furniture_shadows_all": false,
	"positional_atlas": 4096,
	"positional_soft_quality": 3,
	"ssao": true,
	"ssao_quality": 0,
	"ssao_half": true,
	"ssao_blur": 2,
	"ssao_adaptive": 0.5,
	"ssil": false,
	"ssil_quality": 1,
	"ssil_half": true,
	"ssil_blur": 4,
	"sdfgi": false,
	"sdfgi_cascades": 4,
	"sdfgi_min_cell": 0.2,
	"sdfgi_y_scale": 75,
	"sdfgi_occlusion": false,
	"sdfgi_read_sky": true,
	"sdfgi_bounce": 0.5,
	"sdfgi_energy": 1.0,
	"sdfgi_rays": 8,
	"sdfgi_converge": 30,
	"sdfgi_light_update": 4,
	"gi_half": false,
	"car_gi_dynamic": false,
	"ssr": false,
	"ssr_steps": 64,
	"ssr_half": true,
	"sky_radiance": 1024,
	"flood_shadows": 0,
	"car_probe": false,
	"car_probe_size": 30.0,
	"car_probe_distance": 300.0,
	"car_probe_shadows": false,
	"car_probe_interval": 0,
	"static_probes": false,
	"garage_probe": true,
	"glow": true,
	"glow_bicubic": false,
	"glow_blend": "softlight",
	"fog": true,
	"road_detail_near": 22.0,
	"road_detail_far": 34.0,
	"terrain_detail_near": 25.0,
	"terrain_detail_far": 40.0,
	"rt": false,
}

const MAX := {
	"aa": "metalfx",
	"scale": 1.0,
	"output": 1.0,
	"scale_mode": "bilinear",
	"fsr_sharpness": 0.2,
	"mipmap_bias": -0.5,
	"aniso": 4,
	"aniso_detail": true,
	"debanding": true,
	"mesh_lod_threshold": 0.0,
	"lod_fade": true,
	"lod_scale": 3.0,
	"shadows": true,
	"shadow_atlas": 16384,
	"shadow_splits": 4,
	"shadow_split_1": 0.04,
	"shadow_split_2": 0.12,
	"shadow_split_3": 0.35,
	"shadow_blend_splits": true,
	"shadow_distance": 400.0,
	"shadow_soft_quality": 5,
	"shadow_sun_size": true,
	"shadow_bias": 0.03,
	"shadow_normal_bias": 1.0,
	"furniture_shadows_all": true,
	"positional_atlas": 8192,
	"positional_soft_quality": 5,
	"ssao": true,
	"ssao_quality": 4,
	"ssao_half": false,
	"ssao_blur": 2,
	"ssao_adaptive": 1.0,
	"ssil": true,
	"ssil_quality": 4,
	"ssil_half": false,
	"ssil_blur": 4,
	"sdfgi": false,
	"sdfgi_cascades": 6,
	"sdfgi_min_cell": 0.2,
	"sdfgi_y_scale": 75,
	"sdfgi_occlusion": true,
	"sdfgi_read_sky": true,
	"sdfgi_bounce": 0.5,
	"sdfgi_energy": 1.0,
	"sdfgi_rays": 96,
	"sdfgi_converge": 30,
	"sdfgi_light_update": 1,
	"gi_half": false,
	"car_gi_dynamic": true,
	"ssr": true,
	"ssr_steps": 256,
	"ssr_half": false,
	"sky_radiance": 2048,
	"flood_shadows": 4,
	# Off: the probe re-rendered the scene around the watched car every frame,
	# with coarse shadows across its 300 m reach. Near shade, such as the pit
	# building's shadow on the grid, its picture changed from frame to frame
	# and the car's paint flashed between sunlit and shaded reflections. The
	# sky, static probes and SSR give nearly the same look without flicker.
	"car_probe": false,
	"car_probe_size": 30.0,
	"car_probe_distance": 300.0,
	"car_probe_shadows": false,
	"car_probe_interval": 0,
	"static_probes": true,
	"garage_probe": true,
	"glow": true,
	"glow_bicubic": true,
	"glow_blend": "softlight",
	"fog": true,
	"road_detail_near": 120.0,
	"road_detail_far": 180.0,
	"terrain_detail_near": 120.0,
	"terrain_detail_far": 180.0,
	"rt": false,
}

const MEDIUM := {
	"aa": "fxaa",
	"scale": 1.0,
	"output": 1.0,
	"scale_mode": "bilinear",
	"fsr_sharpness": 0.2,
	"mipmap_bias": 0.0,
	"aniso": 3,
	"aniso_detail": false,
	"debanding": false,
	"mesh_lod_threshold": 1.0,
	"lod_fade": true,
	"lod_scale": 0.75,
	"shadows": true,
	"shadow_atlas": 4096,
	"shadow_splits": 2,
	"shadow_split_1": 0.15,
	"shadow_split_2": 0.18,
	"shadow_split_3": 0.45,
	"shadow_blend_splits": true,
	"shadow_distance": 200.0,
	"shadow_soft_quality": 1,
	"shadow_sun_size": true,
	"shadow_bias": 0.1,
	"shadow_normal_bias": 2.0,
	"furniture_shadows_all": false,
	"positional_atlas": 2048,
	"positional_soft_quality": 1,
	"ssao": true,
	"ssao_quality": 0,
	"ssao_half": true,
	"ssao_blur": 2,
	"ssao_adaptive": 0.5,
	"ssil": false,
	"ssil_quality": 1,
	"ssil_half": true,
	"ssil_blur": 4,
	"sdfgi": false,
	"sdfgi_cascades": 4,
	"sdfgi_min_cell": 0.2,
	"sdfgi_y_scale": 75,
	"sdfgi_occlusion": false,
	"sdfgi_read_sky": true,
	"sdfgi_bounce": 0.5,
	"sdfgi_energy": 1.0,
	"sdfgi_rays": 8,
	"sdfgi_converge": 30,
	"sdfgi_light_update": 4,
	"gi_half": true,
	"car_gi_dynamic": false,
	"ssr": false,
	"ssr_steps": 64,
	"ssr_half": true,
	"sky_radiance": 512,
	"flood_shadows": 0,
	"car_probe": false,
	"car_probe_size": 30.0,
	"car_probe_distance": 300.0,
	"car_probe_shadows": false,
	"car_probe_interval": 0,
	"static_probes": false,
	"garage_probe": true,
	"glow": true,
	"glow_bicubic": false,
	"glow_blend": "softlight",
	"fog": true,
	"road_detail_near": 18.0,
	"road_detail_far": 28.0,
	"terrain_detail_near": 20.0,
	"terrain_detail_far": 32.0,
	"rt": false,
}

const LOW := {
	"aa": "fxaa",
	"scale": 0.75,
	"output": 1.0,
	"scale_mode": "fsr",
	"fsr_sharpness": 0.2,
	"mipmap_bias": 0.0,
	"aniso": 2,
	"aniso_detail": false,
	"debanding": false,
	"mesh_lod_threshold": 2.0,
	"lod_fade": true,
	"lod_scale": 0.5,
	"shadows": true,
	"shadow_atlas": 2048,
	"shadow_splits": 2,
	"shadow_split_1": 0.15,
	"shadow_split_2": 0.18,
	"shadow_split_3": 0.45,
	"shadow_blend_splits": false,
	"shadow_distance": 120.0,
	"shadow_soft_quality": 0,
	"shadow_sun_size": false,
	"shadow_bias": 0.1,
	"shadow_normal_bias": 2.0,
	"furniture_shadows_all": false,
	"positional_atlas": 1024,
	"positional_soft_quality": 0,
	"ssao": false,
	"ssao_quality": 0,
	"ssao_half": true,
	"ssao_blur": 2,
	"ssao_adaptive": 0.5,
	"ssil": false,
	"ssil_quality": 1,
	"ssil_half": true,
	"ssil_blur": 4,
	"sdfgi": false,
	"sdfgi_cascades": 4,
	"sdfgi_min_cell": 0.2,
	"sdfgi_y_scale": 75,
	"sdfgi_occlusion": false,
	"sdfgi_read_sky": true,
	"sdfgi_bounce": 0.5,
	"sdfgi_energy": 1.0,
	"sdfgi_rays": 8,
	"sdfgi_converge": 30,
	"sdfgi_light_update": 4,
	"gi_half": true,
	"car_gi_dynamic": false,
	"ssr": false,
	"ssr_steps": 64,
	"ssr_half": true,
	"sky_radiance": 256,
	"flood_shadows": 0,
	"car_probe": false,
	"car_probe_size": 30.0,
	"car_probe_distance": 300.0,
	"car_probe_shadows": false,
	"car_probe_interval": 0,
	"static_probes": false,
	"garage_probe": true,
	"glow": false,
	"glow_bicubic": false,
	"glow_blend": "softlight",
	"fog": true,
	"road_detail_near": 14.0,
	"road_detail_far": 22.0,
	"terrain_detail_near": 15.0,
	"terrain_detail_far": 24.0,
	"rt": false,
}

const MOBILE_SCALE := {"low": 0.5, "medium": 0.55, "default": 0.6, "max": 0.75}
const MOBILE_OUTPUT := {"low": 0.667, "medium": 0.667, "default": 0.667, "max": 0.8}
const MOBILE_CAPS := {"shadow_atlas": 4096, "positional_atlas": 2048, "sky_radiance": 512, "shadow_soft_quality": 2, "positional_soft_quality": 2, "ssao_quality": 2, "ssil_quality": 1}
const MOBILE_OFF := ["ssil", "ssr", "sdfgi", "car_probe", "car_gi_dynamic", "glow_bicubic"]
const SOFTWARE_GL_FAR := 90.0
const SOFTWARE_GL := {
	"aa": "none",
	"scale": 0.2,
	"aniso": 0,
	"mesh_lod_threshold": 24.0,
	"lod_scale": 0.3,
	"fog": false,
	"shadows": false,
	"ssao": false,
	"ssil": false,
	"ssr": false,
	"glow": false,
	"sky_radiance": 32,
	"static_probes": false,
}

# The web build runs on WebGL 2 (Godot's Compatibility renderer), which has no
# SSAO, SSIL, SSR, SDFGI or temporal upscalers, and caps per-instance shader
# parameters at a few hundred objects, too few for the LOD fades.
const WEB := {
	"aa": "msaa",
	"scale": 1.0,
	"output": 1.0,
	"scale_mode": "bilinear",
	"lod_fade": false,
	"ssao": false,
	"ssil": false,
	"ssr": false,
	"sdfgi": false,
	"car_probe": false,
	"car_gi_dynamic": false,
	"static_probes": false,
	# The garage bay's reflection probe builds a cubemap atlas and compiles its own
	# shaders the first time it comes into view, a stall of up to a second.
	"garage_probe": false,
	"glow_bicubic": false,
	"sky_radiance": 256,
	# Off: an experiment (?GFX_SET=tonemap_in_pass=1). With glow or colour
	# adjustments on, Compatibility tonemaps in a pass after the MSAA resolve,
	# which averages HDR samples, so bright edges resolve harder than they
	# should. This draws no glow or adjustments so the scene's shaders tonemap
	# instead. But Compatibility draws a shadowed sun as a second, additive pass
	# that is tonemapped on its own, so sunlit surfaces clip (see sun_gain).
	"tonemap_in_pass": false,
	# The sun's energy on the web while it casts a shadow, and the menu's key
	# light's (see shadowed_light_gain). Compatibility draws a
	# shadowed directional light as an additive pass encoded on its own and added
	# to the sRGB-encoded base pass: srgb(base) + srgb(sun) instead of
	# srgb(base + sun), about 1.5-1.7x too bright on sunlit surfaces next to
	# Forward+. An unshadowed sun is drawn in the base pass and needs none.
	# ?GFX_SET=sun_gain=1 shows the plain sun.
	"sun_gain": 0.42,
}

## The desktop web version draws the 3D at no more than this many canvas
## pixels per CSS pixel, and at no more than WEB_MAX_HEIGHT rows, and the
## browser scales it to the canvas.
const WEB_MAX_PIXEL_RATIO := 1.65
const WEB_MAX_HEIGHT := 1800.0
# Phones render the 3D at this fraction of the screen's real resolution and
# draw the UI sharp. The page reports at most a 2x screen (web/shell.html), so
# on a 3x phone the fraction of the canvas is 1.5 times this.
const WEB_TOUCH_OUTPUT := {"low": 0.5, "medium": 0.6, "default": 0.667, "max": 0.8}

static var tier := _env_tier()
static var settings := _load(tier)
static var _variants := {}
static var flood := false
static var view: Viewport
## The web FrameGuard's cuts: a factor on the 3D resolution, and the sun's
## shadow drawn near the camera only (1) or not at all (2).
static var guard_scale := 1.0
static var guard_shadows := 0
## The web FrameGuard's first cut: 4x MSAA drawn at 2x.
static var guard_msaa := false


static func _env_tier() -> String:
	var t := env("GFX_TIER")
	return t if t in TIERS else "default"


static func table(name: String) -> Dictionary:
	match name:
		"low":
			return LOW
		"medium":
			return MEDIUM
		"max":
			return MAX
	return DEFAULT


static func tier_index() -> int:
	return TIERS.find(tier)


static func tier_count() -> int:
	return TIERS.size() - 1 if mobile() else TIERS.size()


static func env_tier_set() -> bool:
	return env("GFX_TIER") in TIERS


static func use_tier(name: String) -> bool:
	if not name in TIERS or name == tier:
		return false
	tier = name
	settings = _load(name)
	return true


static func mobile() -> bool:
	return (OS.has_feature("mobile") or WebPage.touch() or env("GFX_MOBILE") == "1") and not software_gl()


static func device_class() -> String:
	if not OS.has_feature("mobile"):
		return "desktop"
	return class_for_model(OS.get_model_name())


static func class_for_model(model: String) -> String:
	var m := RegEx.create_from_string("^(iPhone|iPad)(\\d+),").search(model)
	if m == null:
		return "mid"
	var major := m.get_string(2).to_int()
	if m.get_string(1) == "iPad":
		return "high" if major >= 14 else "low"
	return "high" if major >= 18 else ("mid" if major >= 16 else "low")


static func mobile_default_tier(_cls := "") -> String:
	return "low"


static func mobile_default_frame_rate(cls := "") -> int:
	return 120 if (cls if cls != "" else device_class()) == "high" else 60


static func _mobile(s: Dictionary, name: String) -> void:
	s.aa = "metalfx"
	s.output = MOBILE_OUTPUT.get(name, 0.667)
	s.scale = minf(MOBILE_SCALE.get(name, 0.6) / s.output, 1.0)
	for key: String in MOBILE_CAPS:
		s[key] = mini(int(s[key]), int(MOBILE_CAPS[key]))
	for key: String in MOBILE_OFF:
		s[key] = false


## An environment variable, or on the web build the page's URL parameter of
## that name, so ?GFX_TIER=low works like GFX_TIER=low does on the desktop.
static func env(name: String) -> String:
	return WebPage.param(name) if WebPage.active() else OS.get_environment(name)


static func web() -> bool:
	return OS.has_feature("web")


## Whether the ground shaders filter their procedural patterns by pixel footprint:
## they get the GROUND_AA define (see env_common.gdshaderinc). Only the web build
## does, where they shimmered most; without the define the shaders are exactly what
## the native apps have always drawn. GFX_GROUND_AA=1 or 0 (?GFX_GROUND_AA= on the
## web) overrides it, for comparisons.
static func ground_aa() -> bool:
	var v := env("GFX_GROUND_AA")
	return web() if v == "" else v == "1"


## Whether the ground takes the web's calmer daylight colours (TrackSurfaces.WEB_DAY).
## Only the web build does; natively the materials keep their shaders' own values.
## GFX_WEB_PALETTE=1 or 0 (?GFX_WEB_PALETTE= on the web) overrides it, for comparisons.
static func web_palette() -> bool:
	var v := env("GFX_WEB_PALETTE")
	return web() if v == "" else v == "1"


## A ground shader (road, kerbs, terrain, tyre marks): shader() with the GROUND_AA
## define added when ground_aa().
static func ground_shader(path: String, no_flood := false, extra := "") -> Shader:
	if not ground_aa():
		return shader(path, no_flood, extra)
	return shader(path, no_flood, (extra + " GROUND_AA").strip_edges())


static func software_gl() -> bool:
	return OS.has_feature("ios") and RenderingServer.get_current_rendering_method() == "gl_compatibility"


static func _load(name: String) -> Dictionary:
	var s := table(name).duplicate()
	if software_gl():
		s.merge(SOFTWARE_GL, true)
	elif web():
		s.merge(WEB, true)
		if WebPage.touch():
			s.output = minf(WEB_TOUCH_OUTPUT.get(name, 0.6) * WebPage.pixel_ratio_cut(), 1.0)
			# Phone GPUs pay for every sample; 2x keeps the edges clean at this size.
			s.aa = "msaa2"
		# The desktop's 3D size follows the window: see view_output().
	elif OS.has_feature("mobile") or env("GFX_MOBILE") == "1":
		_mobile(s, name)
	if env("GFX_AA") != "":
		s.aa = env("GFX_AA")
	# On the web a scale below 1 adds a second upscale; GFX_OUTPUT sizes View3D.
	if env("GFX_SCALE") != "":
		s.scale = float(env("GFX_SCALE"))
	if env("GFX_OUTPUT") != "":
		s.output = float(env("GFX_OUTPUT"))
	if env("GFX_SOFT_Q").is_valid_int():
		s.shadow_soft_quality = env("GFX_SOFT_Q").to_int()
	if env("GFX_SSAO_Q").is_valid_int():
		s.ssao_quality = env("GFX_SSAO_Q").to_int()
	if env("GFX_SHADOW_DIST") != "":
		s.shadow_distance = float(env("GFX_SHADOW_DIST"))
	for key in env("GFX_ON").split(",", false):
		if s.has(key):
			s[key] = true
	var off := {"soft": "shadow_sun_size", "shadow": "shadows"}
	for key in env("GFX_OFF").split(",", false):
		if key == "splits":
			s.shadow_splits = 2
		elif s.has(off.get(key, key)):
			s[off.get(key, key)] = false
	for pair in env("GFX_SET").split(",", false):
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
	s.shadow_atlas = _atlas_size(s.shadow_atlas)
	return s


## The 3D picture's size as a fraction of a window `rows` pixels tall. On the
## desktop web a high-density screen makes the canvas twice the page's size or
## more, so the 3D is drawn at no more than WEB_MAX_PIXEL_RATIO and WEB_MAX_HEIGHT
## and the browser scales it up; the web FrameGuard's resolution cut comes on top,
## in the same single upscale.
static func view_output(rows: float) -> float:
	var k: float = settings.output
	if not web():
		return k
	if not WebPage.touch() and env("GFX_OUTPUT") == "":
		var ratio := maxf(DisplayServer.screen_get_scale(), 1.0)
		k = minf(minf(WEB_MAX_PIXEL_RATIO / ratio, WEB_MAX_HEIGHT / maxf(rows, 1.0)), 1.0)
	return k * guard_scale


## The factor on a shadow-casting light's energy: WEB.sun_gain on the web (which
## says why), 1 elsewhere and with tonemap_in_pass. Only for lights that cast a
## shadow; Compatibility draws the others in the base pass.
static func shadowed_light_gain() -> float:
	return float(settings.get("sun_gain", 1.0)) if web() and not tonemap_in_pass() else 1.0


## True when the web build tonemaps in the scene's shaders (see WEB).
static func tonemap_in_pass() -> bool:
	return web() and bool(settings.get("tonemap_in_pass", false))


## The MSAA a viewport draws with for the current settings and web FrameGuard cut.
static func msaa_mode() -> Viewport.MSAA:
	match settings.aa:
		"msaa":
			return Viewport.MSAA_2X if guard_msaa else Viewport.MSAA_4X
		"msaa2":
			return Viewport.MSAA_2X
	return Viewport.MSAA_DISABLED


static func _atlas_size(want: int) -> int:
	var size := want
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		size = mini(size, int(rd.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D)))
	if size > 8192 and int(OS.get_memory_info().get("physical", 0)) < 12 * 1024 * 1024 * 1024:
		size = 8192
	return size


static func apply(viewport: Viewport) -> void:
	view = viewport
	quality()
	# The web FrameGuard's resolution cut sizes View3D's picture (view_output).
	viewport.scaling_3d_scale = settings.scale
	viewport.anisotropic_filtering_level = settings.aniso as Viewport.AnisotropicFiltering
	viewport.mesh_lod_threshold = settings.mesh_lod_threshold
	viewport.use_debanding = settings.debanding
	viewport.positional_shadow_atlas_size = settings.positional_atlas
	viewport.fsr_sharpness = settings.fsr_sharpness
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.msaa_3d = msaa_mode()
	match settings.scale_mode:
		"fsr":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		"metalfx_spatial":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if OS.get_name() in ["macOS", "iOS"] else Viewport.SCALING_3D_MODE_FSR
		_:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	var temporal := false
	match settings.aa:
		"none":
			pass
		"taa":
			viewport.use_taa = true
			temporal = true
		"taa_fxaa":
			viewport.use_taa = true
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			temporal = true
		"taa_smaa":
			viewport.use_taa = true
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
			temporal = true
		"msaa", "msaa2":
			pass
		"fxaa":
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		"metalfx":
			var apple := OS.get_name() in ["macOS", "iOS"]
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL if apple else Viewport.SCALING_3D_MODE_FSR2
			temporal = true
		"fsr2":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			temporal = true
		_:
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	viewport.texture_mipmap_bias = settings.mipmap_bias if temporal else 0.0
	RenderingServer.global_shader_parameter_set("gfx_dither", 1.0 if temporal else 0.0)
	RenderingServer.global_shader_parameter_set("gfx_detail", Vector4(settings.road_detail_near, settings.road_detail_far, settings.terrain_detail_near, settings.terrain_detail_far))


static func quality() -> void:
	RenderingServer.directional_shadow_atlas_set_size(settings.shadow_atlas, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(settings.shadow_soft_quality as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(settings.positional_soft_quality as RenderingServer.ShadowQuality)
	RenderingServer.environment_set_ssao_quality(settings.ssao_quality as RenderingServer.EnvironmentSSAOQuality, settings.ssao_half, settings.ssao_adaptive, settings.ssao_blur, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(settings.ssil_quality as RenderingServer.EnvironmentSSILQuality, settings.ssil_half, 0.5, settings.ssil_blur, 50.0, 300.0)
	RenderingServer.environment_set_ssr_half_size(settings.ssr_half)
	RenderingServer.environment_glow_set_use_bicubic_upscale(settings.glow_bicubic)
	RenderingServer.environment_set_sdfgi_ray_count(_index([4, 8, 16, 32, 64, 96, 128], settings.sdfgi_rays, 1) as RenderingServer.EnvironmentSDFGIRayCount)
	RenderingServer.environment_set_sdfgi_frames_to_converge(_index([5, 10, 15, 20, 25, 30], settings.sdfgi_converge, 5) as RenderingServer.EnvironmentSDFGIFramesToConverge)
	RenderingServer.environment_set_sdfgi_frames_to_update_light(_index([1, 2, 4, 8, 16], settings.sdfgi_light_update, 2) as RenderingServer.EnvironmentSDFGIFramesToUpdateLight)
	RenderingServer.gi_set_use_half_resolution(settings.gi_half)


static func tweak(env: Environment, sun: DirectionalLight3D, sun_angle: float) -> void:
	env.ssao_enabled = settings.ssao
	env.ssil_enabled = settings.ssil
	env.ssr_enabled = settings.ssr
	env.ssr_max_steps = settings.ssr_steps
	env.ssr_depth_tolerance = 0.2
	env.glow_enabled = settings.glow and not tonemap_in_pass()
	if web():
		env.adjustment_enabled = not tonemap_in_pass()
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN if settings.glow_blend == "screen" else Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = settings.fog
	env.sdfgi_enabled = settings.sdfgi
	env.sdfgi_cascades = settings.sdfgi_cascades
	env.sdfgi_min_cell_size = settings.sdfgi_min_cell
	env.sdfgi_y_scale = _index([50, 75, 100], settings.sdfgi_y_scale, 1) as Environment.SDFGIYScale
	env.sdfgi_use_occlusion = settings.sdfgi_occlusion
	env.sdfgi_read_sky_light = settings.sdfgi_read_sky
	env.sdfgi_bounce_feedback = settings.sdfgi_bounce
	env.sdfgi_energy = settings.sdfgi_energy
	if env.sky != null and env.sky.radiance_size != _radiance(settings.sky_radiance):
		env.sky.radiance_size = _radiance(settings.sky_radiance)
	sun.shadow_enabled = settings.shadows
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if settings.shadow_splits >= 4 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if settings.shadow_splits >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL)
	sun.directional_shadow_split_1 = settings.shadow_split_1
	sun.directional_shadow_split_2 = settings.shadow_split_2
	sun.directional_shadow_split_3 = settings.shadow_split_3
	sun.directional_shadow_blend_splits = settings.shadow_blend_splits
	sun.directional_shadow_max_distance = settings.shadow_distance
	sun.shadow_bias = settings.shadow_bias
	sun.shadow_normal_bias = settings.shadow_normal_bias
	sun.light_angular_distance = sun_angle if settings.shadow_sun_size else 0.0
	if guard_shadows == 1:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = minf(settings.shadow_distance, FrameGuard.WEB_SHADOW_NEAR)
	elif guard_shadows >= 2:
		sun.shadow_enabled = false


static func shader(path: String, no_flood := false, extra := "") -> Shader:
	var base: Shader = load(path)
	var defines := ""
	if settings.aniso_detail:
		defines += "#define DETAIL_FILTER filter_linear_mipmap_anisotropic\n"
	if no_flood:
		defines += "#define NO_FLOOD\n"
	for e in extra.split(" ", false):
		defines += "#define %s\n" % e
	if defines == "":
		return base
	var key := path + "|" + defines
	if not _variants.has(key):
		var code := base.code
		var at := code.find("\n") + 1
		var variant := Shader.new()
		variant.code = code.substr(0, at) + defines + code.substr(at)
		variant.resource_name = path.get_file().get_basename()
		_variants[key] = variant
	return _variants[key]


static func use_flood(on: bool) -> bool:
	if on == flood:
		return false
	flood = on
	return true


static func scaled_range(v: float, cap: float) -> float:
	if v <= 0.0 or v >= cap:
		return v
	return minf(v * settings.lod_scale, cap)


static func apply_car(car: Node, watched: bool) -> void:
	var layer := WATCHED_LAYER if watched else CAR_LAYER
	var gi := GeometryInstance3D.GI_MODE_DYNAMIC if settings.car_gi_dynamic else GeometryInstance3D.GI_MODE_STATIC
	for n in car.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		g.layers = layer
		g.gi_mode = gi
		var mi := g as MeshInstance3D
		if mi != null and mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var m := mi.get_active_material(i) as BaseMaterial3D
				if m == null:
					continue
				if not m.has_meta("gfx_filter"):
					m.set_meta("gfx_filter", m.texture_filter)
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC if settings.aniso_detail else m.get_meta("gfx_filter")
	for n in car.find_children("*", "CarModel", true, false):
		(n as CarModel).apply_graphics(watched)


static func _index(values: Array, v: int, fallback: int) -> int:
	var i := values.find(v)
	return i if i >= 0 else fallback


static func _radiance(px: int) -> Sky.RadianceSize:
	var sizes := [32, 64, 128, 256, 512, 1024, 2048]
	var i := sizes.find(px)
	return (i if i >= 0 else 5) as Sky.RadianceSize
