extends SceneTree


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 4:
		printerr("usage: godot --script tools/env/import_sky.gd -- <baked_dir> <name> <hd_dir> <fallback_dir>")
		quit(2)
		return
	var baked: String = args[0]
	var sky_name: String = args[1]
	var hd_dir: String = args[2]
	var light_dir: String = args[3]
	DirAccess.make_dir_recursive_absolute(hd_dir)
	DirAccess.make_dir_recursive_absolute(light_dir)
	var t := 0
	while FileAccess.file_exists("%s/%s_band_%d.rgbh" % [baked, sky_name, t]):
		_compress("%s/%s_band_%d.rgbh" % [baked, sky_name, t], "%s/%s_band_%d.res" % [hd_dir, sky_name, t])
		t += 1
	_compress("%s/%s_fallback_band_0.rgbh" % [baked, sky_name], "%s/%s_fallback.res" % [light_dir, sky_name])
	quit()


func _load(path: String) -> Image:
	var f := FileAccess.open(path, FileAccess.READ)
	var magic := f.get_buffer(4).get_string_from_ascii()
	assert(magic == "RGBH")
	var w := f.get_32()
	var h := f.get_32()
	var data := f.get_buffer(w * h * 6)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBH, data)


func _compress(src: String, dst: String) -> void:
	var t0 := Time.get_ticks_msec()
	var img := _load(src)
	img.generate_mipmaps()
	var err := img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)
	if err != OK:
		printerr("compress failed ", err)
	ResourceSaver.save(img, dst, ResourceSaver.FLAG_COMPRESS)
	print("saved %s %dx%d format %d mips %d in %d ms" % [dst, img.get_width(), img.get_height(), img.get_format(), img.get_mipmap_count(), Time.get_ticks_msec() - t0])
