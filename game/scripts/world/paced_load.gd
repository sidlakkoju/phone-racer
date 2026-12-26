class_name PacedLoad
extends RefCounted
## Loads a model a piece a frame. The web build has no threads, so a plain load() of a
## car's model holds the page while every texture it uses decodes and uploads at once.
## This loads each file the model depends on first, one a frame (each lands in the
## resource cache, where the model's own load then finds it), then the model itself on
## a frame of its own:
##     var scene := await PacedLoad.model(path)
## Instancing the scene and setting its graphics up are the caller's, on later frames.


## The loaded scene (or null if there is none at `path`). Returns at once when it's
## loaded already.
static func model(path: String) -> PackedScene:
	if path == "" or not ResourceLoader.exists(path):
		return null
	if not ResourceLoader.has_cached(path):
		var tree := Engine.get_main_loop() as SceneTree
		# The cache only keeps what something holds.
		var held: Array[Resource] = []
		for dep in _model_dependencies(path):
			if not ResourceLoader.has_cached(dep):
				held.append(load(dep))
				await tree.process_frame
		var scene := load(path) as PackedScene
		await tree.process_frame
		return scene
	return load(path) as PackedScene


## The web export already walked this model. Asking Godot for its dependencies
## here would decompress the whole scene, then load(path) would do it again.
static func _model_dependencies(path: String) -> PackedStringArray:
	var baked := WebContent.model_dependencies(path)
	return baked if not baked.is_empty() else _dependencies(path, {})


## The files `path` depends on, deepest first.
static func _dependencies(path: String, seen: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for entry in ResourceLoader.get_dependencies(path):
		# "uid://…::type::res://…": the path is the last part, or a uid when it's the only one.
		var dep := entry.get_slice("::", entry.get_slice_count("::") - 1)
		if dep.begins_with("uid://"):
			dep = ResourceUID.get_id_path(ResourceUID.text_to_id(dep))
		if dep == "" or seen.has(dep) or not ResourceLoader.exists(dep):
			continue
		seen[dep] = true
		out.append_array(_dependencies(dep, seen))
		out.append(dep)
	return out
