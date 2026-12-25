class_name Lighting
extends Node3D

const FILL_SKY := 0.3
const PRESETS := ["res://env/sky/sunny.tres", "res://env/sky/golden.tres", "res://env/sky/night.tres",
	"res://env/sky/rain.tres"]

var world_env: WorldEnvironment
var _atmosphere: RefCounted
var env: Environment
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var preset: SkyPreset
var index := -1
var _agx_default := 1.0
var _hd_thread := Thread.new()
var _hd_key := ""
var _previews: Dictionary[String, Texture2D] = {}


# Sizes the web's sun shadow for this frame's lens once the camera has set it
# (Graphics.fit_shadows).
class ShadowFit extends Node:
	var sun: DirectionalLight3D

	func _init(light: DirectionalLight3D) -> void:
		sun = light
		process_priority = 100
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _process(_delta: float) -> void:
		Graphics.fit_shadows(sun, get_viewport().get_camera_3d())


func _init() -> void:
	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://scripts/world/sky.gdshader")
	sky_material.set_shader_parameter("ridgelines", preload("res://env/sky/ridgelines.png"))
	var sky := Sky.new()
	sky.sky_material = sky_material
	# Spread reflection filtering over frames when the sun moves or HD
	# arrives. Keep the existing web renderer mode.
	sky.process_mode = Sky.PROCESS_MODE_QUALITY if Graphics.web() else Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_agx_default = env.tonemap_agx_contrast
	env.ssao_radius = 1.2
	env.ssao_detail = 0.6
	env.glow_bloom = 0.02
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	# A preset jumps straight to its final direction, even between physics ticks.
	sun.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	sun.shadow_blur = 1.0
	add_child(sun)
	if Graphics.web():
		add_child(ShadowFit.new(sun))
	refresh_graphics()


func _ready() -> void:
	_default.call_deferred()


func _default() -> void:
	if index < 0:
		apply(0)
	# On phones without BPTC support, even the small preview would be
	# decompressed synchronously on every switch. Prepare each one once
	# at startup. WebContent streams the web presets only on demand.
	if Graphics.mobile() and not Graphics.web():
		for path in PRESETS:
			_preview(load(path))


func _preview(p: SkyPreset) -> Texture2D:
	var key := p.texture_key()
	if not _previews.has(key):
		_previews[key] = p.fallback_texture()
	return _previews[key]


static func count() -> int:
	return PRESETS.size()


static func preset_title(i: int) -> String:
	var p: SkyPreset = load(PRESETS[clampi(i, 0, PRESETS.size() - 1)])
	return p.title


## The files preset `i` loads, for WebContent.
static func content_paths(i: int) -> PackedStringArray:
	var p: SkyPreset = load(PRESETS[clampi(i, 0, PRESETS.size() - 1)])
	return p.content_paths()


func apply(i: int) -> void:
	i = clampi(i, 0, PRESETS.size() - 1)
	if i == index:
		return
	index = i
	apply_preset(load(PRESETS[i]))


func apply_preset(p: SkyPreset) -> void:
	# Keep a resident or in-flight
	# panorama when switching grades, including the large native sky tiles.
	var shared := preset != null and preset.texture_key() == p.texture_key()
	preset = p
	if not shared:
		_load_panorama()
	_apply_light()


func _load_panorama() -> void:
	var hd := preset.has_hd()
	if not hd or _async_sky():
		var small: Array[Texture2D] = [_preview(preset)]
		_set_bands(small, false)
		if hd:
			_load_hd()
	else:
		_set_bands(preset.band_textures(), true)


func _apply_light() -> void:
	sky_material.set_shader_parameter("storm", preset.key == "rain")
	sky_material.set_shader_parameter("band_bottom", deg_to_rad(preset.band_bottom_deg))
	sky_material.set_shader_parameter("yaw", deg_to_rad(preset.yaw_deg))
	sky_material.set_shader_parameter("energy", preset.sky_energy)
	sky_material.set_shader_parameter("sun_clamp", preset.sun_clamp)
	sky_material.set_shader_parameter("tint", Vector3(preset.sky_tint.r, preset.sky_tint.g, preset.sky_tint.b))
	sky_material.set_shader_parameter("warmth", Vector4(preset.sky_warmth.r, preset.sky_warmth.g, preset.sky_warmth.b, preset.sky_warmth.a))
	sky_material.set_shader_parameter("warmth_height", preset.warmth_height)
	sky_material.set_shader_parameter("warmth_base", preset.warmth_base)
	sky_material.set_shader_parameter("visible_clamp", preset.visible_clamp)
	sky_material.set_shader_parameter("visible_gain", preset.visible_gain)
	sky_material.set_shader_parameter("cube_grade", preset.cube_grade)
	sky_material.set_shader_parameter("sky_base", Vector3(preset.sky_base.r, preset.sky_base.g, preset.sky_base.b))
	sky_material.set_shader_parameter("dome", Vector4(preset.sky_dome.r, preset.sky_dome.g, preset.sky_dome.b, preset.sky_dome.a))
	sky_material.set_shader_parameter("dome_height", preset.dome_height)
	sky_material.set_shader_parameter("grade_mix", preset.grade_mix)
	for k in ["grade_sun", "grade_side", "grade_opp", "grade_zenith"]:
		var gc: Color = preset.get(k)
		sky_material.set_shader_parameter(k, Vector3(gc.r, gc.g, gc.b))
	sky_material.set_shader_parameter("grade_height", preset.grade_height)
	sky_material.set_shader_parameter("grade_detail", preset.grade_detail)
	sky_material.set_shader_parameter("grade_cube", preset.grade_cube)
	sky_material.set_shader_parameter("grade_cube_sat", preset.grade_cube_sat)
	sky_material.set_shader_parameter("cube_energy", preset.cube_energy)
	sky_material.set_shader_parameter("halo", Vector4(preset.halo.r, preset.halo.g, preset.halo.b, preset.halo.a))
	sky_material.set_shader_parameter("halo_width", preset.halo_width)
	sky_material.set_shader_parameter("disc", Vector4(preset.disc.r, preset.disc.g, preset.disc.b, preset.disc.a))
	sky_material.set_shader_parameter("glow", Vector4(preset.glow.r, preset.glow.g, preset.glow.b, preset.glow.a))
	var g := preset.ground_color()
	sky_material.set_shader_parameter("ground_color", Vector3(g.r, g.g, g.b))
	if preset.ambient_fill > 0.0:
		env.ambient_light_sky_contribution = FILL_SKY
		env.ambient_light_color = preset.fill_color().linear_to_srgb()
		env.ambient_light_energy = preset.ambient_energy * (1.0 + preset.ambient_fill - FILL_SKY) / (1.0 - FILL_SKY)
	else:
		env.ambient_light_sky_contribution = 1.0
		env.ambient_light_energy = preset.ambient_energy
	env.tonemap_exposure = preset.exposure
	env.tonemap_white = preset.white
	env.ssao_intensity = preset.ssao_intensity
	if preset.agx_contrast > 0.0:
		env.tonemap_agx_contrast = preset.agx_contrast
	else:
		env.tonemap_agx_contrast = _agx_default
	env.glow_intensity = preset.glow_intensity
	env.glow_bloom = preset.glow_bloom
	env.glow_hdr_threshold = preset.glow_threshold
	env.fog_light_color = preset.fog_light_color
	if preset.fog_depth_begin >= 0.0:
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = preset.fog_depth_begin
		env.fog_depth_end = preset.fog_depth_end
		env.fog_depth_curve = 1.0
	else:
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = preset.fog_density
	env.fog_height = preset.fog_height
	env.fog_height_density = preset.fog_height_density
	env.fog_sun_scatter = preset.fog_sun_scatter
	env.fog_aerial_perspective = preset.fog_aerial
	env.adjustment_saturation = preset.saturation
	env.adjustment_contrast = preset.contrast
	CarLights.on = preset.headlights
	refresh_graphics()


func refresh_graphics() -> void:
	if preset != null:
		var d := preset.sun_direction()
		# Path tracing and the rear camera cull the directional light. The
		# sky still needs its unit direction to line up with the panorama.
		sky_material.set_shader_parameter("sun_direction", d)
		sun.basis = Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
		sun.light_color = preset.sun_color
		sun.light_energy = preset.sun_energy
		sun.light_specular = preset.sun_specular
		CarLights.beam_level = preset.headlight_beam
	Graphics.tweak(env, sun, preset.sun_angular_deg if preset != null else 0.0)
	if preset != null and not preset.sun_shadows:
		sun.shadow_enabled = false
	if preset != null and preset.ssao_intensity <= 0.0:
		env.ssao_enabled = false
	if preset != null and preset.shadow_normal_bias > 0.0:
		sun.shadow_normal_bias = preset.shadow_normal_bias
	if preset != null and preset.glow_screen:
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	# Last, once every setting has decided whether the sun casts a shadow.
	if preset != null and Graphics.web():
		_web_tone()
	if preset != null and Graphics.realistic():
		if _atmosphere == null:
			_atmosphere = load("res://tools/desktop/atmosphere.gd").new()
		world_env.environment = _atmosphere.apply(self)
	elif _atmosphere != null:
		sun.layers = _atmosphere.original_sun_layers
		world_env.environment = env
		_atmosphere = null


## The web's corrections, keyed on the sun's final shadow state, so a preset, a
## graphics tier or the FrameGuard turning the sun's shadow on or off all land
## here (they all end in refresh_graphics). The sun's energy is a uniform, so
## this compiles nothing. Graphics.WEB.sun_gain says why a shadowed sun needs it.
## With tonemap_in_pass there are no colour adjustments, so the preset's contrast
## goes into AgX's own (its saturation, 1.05 at most, is left out).
func _web_tone() -> void:
	var in_pass := Graphics.tonemap_in_pass()
	sun.light_energy = preset.sun_energy * (Graphics.shadowed_light_gain() if sun.shadow_enabled else 1.0)
	sun.shadow_opacity = Graphics.shadow_opacity(preset.key)
	var agx := preset.agx_contrast if preset.agx_contrast > 0.0 else _agx_default
	env.tonemap_agx_contrast = agx * preset.contrast if in_pass else agx


func _set_bands(bands: Array[Texture2D], hd: bool) -> void:
	var width := float(preset.tile_core + 2 * preset.tile_pad) if hd else float(bands[0].get_width())
	sky_material.set_shader_parameter("band_0", bands[0])
	sky_material.set_shader_parameter("band_1", bands[1] if bands.size() > 1 else bands[0])
	sky_material.set_shader_parameter("tiles", bands.size())
	sky_material.set_shader_parameter("core_frac", (preset.tile_core if hd else width) / width)
	sky_material.set_shader_parameter("pad_frac", (preset.tile_pad if hd else 0.0) / width)


static func _async_sky() -> bool:
	return not OS.has_feature("nothreads") and OS.get_environment("GFX_SKY_ASYNC") != "0"


static func _decode_sky() -> bool:
	return not RenderingServer.has_os_feature("bptc") or OS.get_environment("GFX_SKY_DECODE") == "1"


func _load_hd() -> void:
	if _hd_thread.is_started():
		return
	_hd_key = preset.texture_key()
	# Keep these loads out of WorkerThreadPool. Godot 4.7 can return null
	# when the same uncached band is loaded again inside a pool task,
	# leaving every subsequent visit on the preview.
	_hd_thread.start(_read_bands.bind(preset.hd_paths(), _decode_sky(), Graphics.mobile()), Thread.PRIORITY_LOW)


static func _read_bands(paths: PackedStringArray, decode: bool, mobile: bool) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	for path in paths:
		var img := ResourceLoader.load(path, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
		if img == null:
			return []
		if decode and mobile:
			SkyPreset.decode_band(img)
		elif decode and img.is_compressed():
			# Desktops keep the full panorama even without BPTC.
			img.decompress()
		# RenderingDevice can create textures asynchronously. Submit each
		# band here instead of both large uploads on one gameplay frame.
		out.append(ImageTexture.create_from_image(img))
	return out


func _process(_delta: float) -> void:
	if not _hd_thread.is_started() or _hd_thread.is_alive():
		return
	var bands: Array[Texture2D] = _hd_thread.wait_to_finish()
	if preset == null or not preset.has_hd() or not _async_sky():
		return
	if _hd_key != preset.texture_key():
		_load_hd()
		return
	if bands.size() == preset.tiles:
		_set_bands(bands, true)


func _exit_tree() -> void:
	if _hd_thread.is_started():
		_hd_thread.wait_to_finish()
