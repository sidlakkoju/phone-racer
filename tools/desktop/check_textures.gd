extends Node

## The dummy renderer keeps the image given to texture_2d_create. Its data
## includes every mip level in order, so this also checks the smallest levels.
func _matches(path: String, ctex: String) -> bool:
	var original := CompressedTexture2D.new()
	if original.load(ctex) != OK or original.get_format() != Image.FORMAT_RGB8:
		return false
	if ResourceLoader.load_threaded_request(path, "Texture2D", true) != OK:
		return false
	var candidate: Texture2D = ResourceLoader.load_threaded_get(path)
	if not candidate is ImageTexture or candidate.resource_path != path or load(path) != candidate:
		return false
	return (candidate.get_size() == original.get_size()
		and candidate.get_format() == original.get_format()
		and candidate.has_alpha() == original.has_alpha()
		and candidate.has_mipmaps() == original.has_mipmaps()
		and candidate.get_mipmap_count() == original.get_mipmap_count()
		and candidate.get_image().get_data() == original.get_image().get_data())


func _ready() -> void:
	var checks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://checks.json"))
	var verified := PackedStringArray()
	for path: String in checks:
		if _matches(path, checks[path]):
			verified.append(path)
		else:
			print("Keeping imported texture ", path)
	var result := OS.get_executable_path().get_base_dir().path_join("verified.json")
	var file := FileAccess.open(result, FileAccess.WRITE)
	file.store_string(JSON.stringify(verified))
	get_tree().quit()
