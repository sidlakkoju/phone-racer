class_name SkyPreset
extends Resource

@export var title := ""
@export var key := ""
## A different light and grade can reuse the same panorama and web pack.
@export var panorama := ""
@export var tiles := 1
@export var tile_core := 4096
@export var tile_pad := 0
@export var band_bottom_deg := 10.0
@export var sun_azimuth_deg := 0.0
@export var sun_elevation_deg := 45.0
@export var yaw_deg := 0.0
@export var sky_energy := 1.0
@export var sun_clamp := 8.0
@export var ground_albedo := Color(0.2, 0.22, 0.17)
@export var sun_color := Color(1, 1, 1)
@export var sun_energy := 3.0
@export var sun_specular := 1.0
@export var sun_angular_deg := 0.53
@export var exposure := 1.0
@export var white := 1.0
@export var fog_density := 0.0004
@export var fog_height := 0.0
@export var fog_height_density := 0.0
@export var fog_sun_scatter := 0.0
@export var fog_aerial := 1.0
@export var fog_depth_begin := -1.0
@export var fog_depth_end := 3000.0
@export var fog_light_color := Color(0.7, 0.76, 0.85)
@export var ambient_energy := 1.0
@export var ambient_fill := 0.0
@export var fill_tint := Color(1.0, 1.02, 1.05)
@export var agx_contrast := 0.0
@export var ssao_intensity := 1.6
@export var glow_intensity := 0.5
@export var glow_threshold := 1.4
@export var glow_screen := false
@export var saturation := 1.0
@export var contrast := 1.0
@export var sky_irradiance := Color(1, 1, 1)
@export var sun_irradiance := Color(1, 1, 1)
@export var sun_shadows := true
@export var sky_tint := Color(1, 1, 1)
@export var sky_warmth := Color(1, 1, 1, 0)
@export var warmth_height := 0.35
@export var warmth_base := 0.3
@export var shadow_normal_bias := 0.0
@export var visible_clamp := 65000.0
@export var visible_gain := 1.0
@export var cube_grade := 1.0
@export var sky_base := Color(0, 0, 0)
@export var sky_dome := Color(0, 0, 0, 0)
@export var dome_height := 0.15
@export var grade_mix := 0.0
@export var grade_sun := Color(1, 1, 1)
@export var grade_side := Color(1, 1, 1)
@export var grade_opp := Color(1, 1, 1)
@export var grade_zenith := Color(1, 1, 1)
@export var grade_height := 0.3
@export var grade_detail := 1.0
@export var grade_cube := 1.0
@export var grade_cube_sat := 1.0
@export var cube_energy := 1.0
@export var glow_bloom := 0.02
@export var halo := Color(0, 0, 0, 0)
@export var halo_width := Vector2(0.05, 0.3)
@export var disc := Color(0, 0, 0, 0)
@export var glow := Color(0, 0, 0, 0)
@export var lamp_energy := 0.0
@export var panel_scale := 1.0
@export var flood_energy := 0.0
@export var flood_color := Color(1, 0.96, 0.9)
@export var halo_energy := 0.0
@export var headlights := false
# How strongly the cars' low beams light the road (0 = not at all).
@export var headlight_beam := 0.0

const HD_DIR := "res://env/hd/sky"
const LIGHT_DIR := "res://env/sky"


func sun_direction() -> Vector3:
	var az := deg_to_rad(sun_azimuth_deg)
	var el := deg_to_rad(sun_elevation_deg)
	var r := Vector3(cos(el) * sin(az), sin(el), -cos(el) * cos(az))
	var y := deg_to_rad(yaw_deg)
	return Vector3(cos(y) * r.x + sin(y) * r.z, r.y, -sin(y) * r.x + cos(y) * r.z).normalized()


func texture_key() -> String:
	return key if panorama.is_empty() else panorama


func has_hd() -> bool:
	return ResourceLoader.exists("%s/%s_band_0.res" % [HD_DIR, texture_key()])


func band_textures() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if has_hd():
		for path in hd_paths():
			out.append(ImageTexture.create_from_image(load(path)))
	else:
		out.append(fallback_texture())
	return out


func hd_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for t in tiles:
		out.append("%s/%s_band_%d.res" % [HD_DIR, texture_key(), t])
	return out


## The files this sky loads, for WebContent.
func content_paths() -> PackedStringArray:
	var out := hd_paths()
	out.append("%s/%s_fallback.res" % [LIGHT_DIR, texture_key()])
	return out


func fallback_texture() -> Texture2D:
	return ImageTexture.create_from_image(load("%s/%s_fallback.res" % [LIGHT_DIR, texture_key()]))


static func decode_band(img: Image) -> void:
	# The mobile resolution is already mip 1 of the baked panorama.
	# Extract it before decompressing to avoid a 225 MB full-size RGBH
	# intermediate per tile, then rebuild the smaller mips uncompressed.
	var w := maxi(img.get_width() / 2, 1)
	var h := maxi(img.get_height() / 2, 1)
	if img.get_mipmap_count() >= 2:
		var mip := img.get_data().slice(img.get_mipmap_offset(1), img.get_mipmap_offset(2))
		img.set_data(w, h, false, img.get_format(), mip)
	else:
		img.clear_mipmaps()
	if img.is_compressed():
		img.decompress()
	if img.get_width() != w or img.get_height() != h:
		img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	img.generate_mipmaps()
	img.convert(Image.FORMAT_RGBE9995)


func fill_color() -> Color:
	var c := sky_irradiance * (sky_energy / PI)
	c = Color(c.r * sky_tint.r, c.g * sky_tint.g, c.b * sky_tint.b)
	var l := c.get_luminance()
	return Color(fill_tint.r * l, fill_tint.g * l, fill_tint.b * l)


func ground_color() -> Color:
	var el := sin(deg_to_rad(sun_elevation_deg))
	var e := sun_irradiance * maxf(el, 0.0) + sky_irradiance
	return Color(ground_albedo.r * e.r, ground_albedo.g * e.g, ground_albedo.b * e.b) / PI
