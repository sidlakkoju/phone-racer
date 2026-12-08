class_name SavePath
extends RefCounted


static func project_writable() -> bool:
	return not OS.has_feature("template")


static func of(path: String) -> String:
	if project_writable() or not path.begins_with("res://"):
		return path
	return "user://" + path.trim_prefix("res://")


static func read(path: String) -> String:
	var saved := of(path)
	if saved != path and ResourceLoader.exists(saved):
		return saved
	return path
