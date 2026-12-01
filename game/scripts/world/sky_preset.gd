class_name SkyPreset
extends Resource

@export var title := ""
@export var key := ""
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
@export var sun_angular_deg := 0.53
@export var exposure := 1.0
@export var white := 1.0
@export var fog_density := 0.0004
@export var fog_height := 0.0
@export var fog_height_density := 0.0
@export var fog_sun_scatter := 0.0
@export var fog_aerial := 1.0
@export var fog_light_color := Color(0.7, 0.76, 0.85)
@export var ambient_energy := 1.0
@export var ssao_intensity := 1.6
@export var glow_intensity := 0.5
@export var glow_threshold := 1.4
@export var saturation := 1.0
@export var contrast := 1.0
@export var sky_irradiance := Color(1, 1, 1)
@export var sun_irradiance := Color(1, 1, 1)

const HD_DIR := "res://env/hd/sky"
const LIGHT_DIR := "res://env/sky"


func sun_direction() -> Vector3:
	var az := deg_to_rad(sun_azimuth_deg)
	var el := deg_to_rad(sun_elevation_deg)
	var r := Vector3(cos(el) * sin(az), sin(el), -cos(el) * cos(az))
	var y := deg_to_rad(yaw_deg)
	return Vector3(cos(y) * r.x + sin(y) * r.z, r.y, -sin(y) * r.x + cos(y) * r.z).normalized()


func has_hd() -> bool:
	return ResourceLoader.exists("%s/%s_band_0.res" % [HD_DIR, key])


func band_textures() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if has_hd():
		for t in tiles:
			out.append(ImageTexture.create_from_image(load("%s/%s_band_%d.res" % [HD_DIR, key, t])))
	else:
		out.append(ImageTexture.create_from_image(load("%s/%s_fallback.res" % [LIGHT_DIR, key])))
	return out


func ground_color() -> Color:
	var el := sin(deg_to_rad(sun_elevation_deg))
	var e := sun_irradiance * maxf(el, 0.0) + sky_irradiance
	return Color(ground_albedo.r * e.r, ground_albedo.g * e.g, ground_albedo.b * e.b) / PI
