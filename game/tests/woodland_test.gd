extends SceneTree
## Check the imported textures, since block compression can fill transparent
## atlas gutters even when the source cutouts have a clean silhouette.


func _isolated(mip: Image) -> bool:
	var h := mip.get_height() >> 1
	for y in mip.get_height():
		var w := h if y < h else h >> 1
		for x in range(0, mip.get_width(), w):
			# Both sides of each cell must stay below the 0.38 alpha cutoff.
			if maxf(mip.get_pixel(x, y).a, mip.get_pixel(x + w - 1, y).a) >= 0.38:
				return false
	for x in mip.get_width():
		# The upper trunks and lower crowns share a bilinear sample at the seam.
		if (mip.get_pixel(x, h - 1).a + mip.get_pixel(x, h).a) * 0.5 >= 0.38:
			return false
	return true


func _check(path: String) -> bool:
	var texture := CompressedTexture2D.new()
	if texture.load(path) != OK:
		return false
	var img := texture.get_image()
	if img.get_size() != Vector2i(2048, 1024) or img.get_mipmap_count() < 6:
		return false
	if img.is_compressed() and img.decompress() != OK:
		return false
	var data := img.get_data()
	# The shader limits gradients to levels 0 through 5.
	for level in 6:
		var bytes := data.slice(img.get_mipmap_offset(level), img.get_mipmap_offset(level + 1))
		var mip := Image.create_from_data(img.get_width() >> level, img.get_height() >> level, false, img.get_format(), bytes)
		if not _isolated(mip):
			push_error("Woodland atlas cells overlap at mip %d in %s" % [level, path])
			return false
	return true


func _initialize() -> void:
	var config := ConfigFile.new()
	var ok := config.load(Woodland.ATLAS + ".import") == OK
	for format in ["bptc", "astc"]:
		var passed := _check(config.get_value("remap", "path." + format, ""))
		print("woodland_test %s: %s" % [format, "PASS" if passed else "FAIL"])
		ok = ok and passed
	quit(0 if ok else 1)
