class_name Lighting
extends Node3D

const PRESETS := ["res://env/sky/sunny.tres", "res://env/sky/golden.tres"]

var env: Environment
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var preset: SkyPreset
var index := -1


func _init() -> void:
	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://scripts/world/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_1024
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_detail = 0.6
	env.glow_enabled = true
	env.glow_bloom = 0.02
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.shadow_blur = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 260.0
	add_child(sun)


func _ready() -> void:
	_default.call_deferred()


func _default() -> void:
	if index < 0:
		apply(0)


static func count() -> int:
	return PRESETS.size()


static func preset_title(i: int) -> String:
	var p: SkyPreset = load(PRESETS[clampi(i, 0, PRESETS.size() - 1)])
	return p.title


func apply(i: int) -> void:
	i = clampi(i, 0, PRESETS.size() - 1)
	if i == index:
		return
	index = i
	preset = load(PRESETS[i])
	var bands := preset.band_textures()
	var hd := preset.has_hd()
	var width := float(preset.tile_core + 2 * preset.tile_pad) if hd else float(bands[0].get_width())
	sky_material.set_shader_parameter("band_0", bands[0])
	sky_material.set_shader_parameter("band_1", bands[1] if bands.size() > 1 else bands[0])
	sky_material.set_shader_parameter("tiles", bands.size())
	sky_material.set_shader_parameter("core_frac", (preset.tile_core if hd else width) / width)
	sky_material.set_shader_parameter("pad_frac", (preset.tile_pad if hd else 0.0) / width)
	sky_material.set_shader_parameter("band_bottom", deg_to_rad(preset.band_bottom_deg))
	sky_material.set_shader_parameter("yaw", deg_to_rad(preset.yaw_deg))
	sky_material.set_shader_parameter("energy", preset.sky_energy)
	sky_material.set_shader_parameter("sun_clamp", preset.sun_clamp)
	var g := preset.ground_color()
	sky_material.set_shader_parameter("ground_color", Vector3(g.r, g.g, g.b))
	env.ambient_light_energy = preset.ambient_energy
	env.tonemap_exposure = preset.exposure
	env.tonemap_white = preset.white
	env.ssao_intensity = preset.ssao_intensity
	env.glow_intensity = preset.glow_intensity
	env.glow_hdr_threshold = preset.glow_threshold
	env.fog_light_color = preset.fog_light_color
	env.fog_density = preset.fog_density
	env.fog_height = preset.fog_height
	env.fog_height_density = preset.fog_height_density
	env.fog_sun_scatter = preset.fog_sun_scatter
	env.fog_aerial_perspective = preset.fog_aerial
	env.adjustment_saturation = preset.saturation
	env.adjustment_contrast = preset.contrast
	var d := preset.sun_direction()
	sun.basis = Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
	sun.light_color = preset.sun_color
	sun.light_energy = preset.sun_energy
	sun.light_angular_distance = preset.sun_angular_deg
	Graphics.tweak(env, sun)
