extends ImageTexture
## Only used in Windows and Linux packs. The build checks this resource against
## the imported texture in the release player before replacing it.

var _levels := 0
@export_storage var generate_mips := false
@export_storage var source: String:
	set(path):
		source = path
		var image := Image.new()
		if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
			push_error("Cannot decode " + path)
			return
		if generate_mips and image.generate_mipmaps() != OK:
			push_error("Cannot generate mips for " + path)
			return
		_levels = image.get_mipmap_count()
		set_image(image)


## ImageTexture inherits Texture2D's zero/false defaults in Godot 4.8.
func _get_mipmap_count() -> int:
	return _levels


func _has_mipmaps() -> bool:
	return _levels > 0
