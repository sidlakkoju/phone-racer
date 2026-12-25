extends SceneTree

const SRC := "res://../art/env/source/surfaces"
const HD := "res://env/hd/surfaces"
const LITE := "res://env/surfaces"
const LITE_SIZE := 512
const FLATTEN_CELL := 24

const MATERIALS := {
	"asphalt": {"dir": "asphalt_track", "albedo": "asphalt_track_diff_4k.jpg", "normal": "asphalt_track_nor_gl_4k.jpg", "arm": "asphalt_track_arm_4k.jpg", "height": "asphalt_track_disp_4k.jpg", "size": 4096},
	"patch": {"dir": "asphalt_pit_lane", "albedo": "asphalt_pit_lane_diff_4k.jpg", "normal": "asphalt_pit_lane_nor_gl_4k.jpg", "arm": "asphalt_pit_lane_arm_4k.jpg", "height": "asphalt_pit_lane_disp_4k.jpg", "size": 2048},
	"lawn": {"dir": "Grass004", "albedo": "Grass004_2K-JPG_Color.jpg", "normal": "Grass004_2K-JPG_NormalGL.jpg", "rough": "Grass004_2K-JPG_Roughness.jpg", "ao": "Grass004_2K-JPG_AmbientOcclusion.jpg", "height": "Grass004_2K-JPG_Displacement.jpg", "size": 2048},
	"meadow": {"dir": "Grass001", "albedo": "Grass001_2K-JPG_Color.jpg", "normal": "Grass001_2K-JPG_NormalGL.jpg", "rough": "Grass001_2K-JPG_Roughness.jpg", "ao": "Grass001_2K-JPG_AmbientOcclusion.jpg", "height": "Grass001_2K-JPG_Displacement.jpg", "size": 2048},
	"dry": {"dir": "grass_ground", "albedo": "grass_ground_diff_2k.jpg", "normal": "grass_ground_nor_gl_2k.jpg", "arm": "grass_ground_arm_2k.jpg", "height": "grass_ground_disp_2k.jpg", "size": 2048},
	"dirt": {"dir": "forest_ground_06", "albedo": "forest_ground_06_diff_2k.jpg", "normal": "forest_ground_06_nor_gl_2k.jpg", "arm": "forest_ground_06_arm_2k.jpg", "height": "forest_ground_06_disp_2k.jpg", "size": 2048},
	"rock": {"dir": "aerial_rocks_02", "albedo": "aerial_rocks_02_diff_2k.jpg", "normal": "aerial_rocks_02_nor_gl_2k.jpg", "arm": "aerial_rocks_02_arm_2k.jpg", "height": "aerial_rocks_02_disp_2k.jpg", "size": 2048},
	"turf": {"dir": "Carpet010", "albedo": "Carpet010_2K-JPG_Color.jpg", "normal": "Carpet010_2K-JPG_NormalGL.jpg", "rough": "Carpet010_2K-JPG_Roughness.jpg", "ao": "Carpet010_2K-JPG_AmbientOcclusion.jpg", "height": "Carpet010_2K-JPG_Displacement.jpg", "size": 2048, "flatten": true},
	"gravel": {"dir": "Gravel023", "albedo": "Gravel023_2K-JPG_Color.jpg", "normal": "Gravel023_2K-JPG_NormalGL.jpg", "rough": "Gravel023_2K-JPG_Roughness.jpg", "ao": "Gravel023_2K-JPG_AmbientOcclusion.jpg", "height": "Gravel023_2K-JPG_Displacement.jpg", "size": 2048},
}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HD))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LITE))
	var only := OS.get_cmdline_user_args()
	for key: String in MATERIALS:
		if not only.is_empty() and not only.has(key):
			continue
		_pack(key, MATERIALS[key])
	_noise()
	quit()


func _img(dir: String, file: String, size: int) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path("%s/%s/%s" % [SRC, dir, file]))
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() != size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return img


func _pack(key: String, m: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	var size: int = m["size"]
	var albedo_img := _img(m["dir"], m["albedo"], size)
	if m.get("flatten", false):
		albedo_img = _flatten(albedo_img)
	var albedo := albedo_img.get_data()
	var normal := _img(m["dir"], m["normal"], size).get_data()
	var height := _img(m["dir"], m["height"], size).get_data()
	var rough: PackedByteArray
	var ao: PackedByteArray
	var rough_ch := 0
	var ao_ch := 0
	if m.has("arm"):
		var arm := _img(m["dir"], m["arm"], size).get_data()
		rough = arm
		ao = arm
		rough_ch = 1
	else:
		rough = _img(m["dir"], m["rough"], size).get_data()
		ao = _img(m["dir"], m["ao"], size).get_data()
	var n := size * size
	for i in n:
		var b := i * 4
		albedo[b + 3] = ao[b + ao_ch]
		normal[b + 2] = rough[b + rough_ch]
		normal[b + 3] = height[b]
	var ar := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, albedo)
	var nh := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, normal)
	_save(ar, "%s/%s_ar.png" % [HD, key])
	ar.resize(LITE_SIZE, LITE_SIZE, Image.INTERPOLATE_LANCZOS)
	ar.save_webp(ProjectSettings.globalize_path("%s/%s_ar.webp" % [LITE, key]), true, 0.9)
	_import_settings("%s/%s_ar.webp" % [LITE, key])
	if key != "dry":  # The shaders use only its colour.
		_save(nh, "%s/%s_nh.png" % [HD, key])
		nh.resize(LITE_SIZE, LITE_SIZE, Image.INTERPOLATE_LANCZOS)
		nh.save_webp(ProjectSettings.globalize_path("%s/%s_nh.webp" % [LITE, key]), true, 0.95)
		_import_settings("%s/%s_nh.webp" % [LITE, key])
	print("packed %s %d in %d ms" % [key, size, Time.get_ticks_msec() - t0])


func _flatten(img: Image) -> Image:
	var size := img.get_width()
	var src := img.get_data()
	var lum := PackedFloat32Array()
	var sq := PackedFloat32Array()
	lum.resize(size * size)
	sq.resize(size * size)
	for i in size * size:
		var l := (0.25 * src[i * 4] + 0.6 * src[i * 4 + 1] + 0.15 * src[i * 4 + 2]) / 255.0
		lum[i] = l
		sq[i] = l * l
	var mean := _blurred(lum, size, FLATTEN_CELL)
	var mean_sq := _blurred(sq, size, FLATTEN_CELL)
	var out := PackedByteArray()
	out.resize(size * size * 4)
	for i in size * size:
		var dev := sqrt(maxf(mean_sq[i] - mean[i] * mean[i], 1e-5))
		var v := clampi(int(128.0 + (lum[i] - mean[i]) / dev * 34.0), 0, 255)
		out[i * 4] = v
		out[i * 4 + 1] = v
		out[i * 4 + 2] = v
		out[i * 4 + 3] = 255
	return Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, out)


func _blurred(values: PackedFloat32Array, size: int, cell: int) -> PackedFloat32Array:
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RF, values.to_byte_array())
	img.resize(size / cell, size / cell, Image.INTERPOLATE_BILINEAR)
	img.resize(size / cell * 2, size / cell * 2, Image.INTERPOLATE_BILINEAR)
	img.resize(size, size, Image.INTERPOLATE_CUBIC)
	return img.get_data().to_float32_array()


func _save(img: Image, path: String) -> void:
	img.save_png(ProjectSettings.globalize_path(path))
	_import_settings(path)


static func _import_settings(path: String) -> void:
	var f := FileAccess.open(ProjectSettings.globalize_path(path + ".import"), FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=true\nmipmaps/generate=true\ndetect_3d/compress_to=0\n")


func _noise() -> void:
	var size := 1024
	var layers: Array[Image] = []
	var specs := [
		[FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 3.0 / size, 5, 11],
		[FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 12.0 / size, 4, 23],
		[FastNoiseLite.TYPE_CELLULAR, 10.0 / size, 1, 37],
		[FastNoiseLite.TYPE_SIMPLEX, 48.0 / size, 3, 51],
	]
	for s: Array in specs:
		var fn := FastNoiseLite.new()
		fn.noise_type = s[0]
		fn.frequency = s[1]
		fn.fractal_octaves = s[2]
		fn.seed = s[3]
		if s[0] == FastNoiseLite.TYPE_CELLULAR:
			fn.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
			fn.fractal_type = FastNoiseLite.FRACTAL_NONE
		var img := fn.get_seamless_image(size, size, false, false, 0.15, true)
		img.convert(Image.FORMAT_L8)
		layers.append(img)
	var out := PackedByteArray()
	out.resize(size * size * 4)
	var d := [layers[0].get_data(), layers[1].get_data(), layers[2].get_data(), layers[3].get_data()]
	for i in size * size:
		out[i * 4] = d[0][i]
		out[i * 4 + 1] = d[1][i]
		out[i * 4 + 2] = d[2][i]
		out[i * 4 + 3] = d[3][i]
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, out)
	img.save_webp(ProjectSettings.globalize_path("%s/noise.webp" % LITE), false)
	_import_settings("%s/noise.webp" % LITE)
	print("noise done")
