extends SceneTree
## Checks a split of the web pack (tools/web/split_pck.py): nothing left in the core
## may refer to a file that moved to a later pack, and no later pack to one in
## another, or loading it would fail until that pack arrives. Run in the project the
## pack was exported from:
##
##     godot --headless --path build/web-game --script tools/web/pack_check.gd -- index.pck.split.json
##
## Exits 1 and lists the references when there are any. A reference made in code with
## load() at run time isn't seen here: such code asks WebContent first.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("pack_check: give the .split.json split_pck.py wrote")
		quit(2)
		return
	var plan: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not plan is Dictionary:
		printerr("pack_check: can't read %s" % args[0])
		quit(2)
		return
	var pack_of := {}
	var packs: Dictionary = plan["packs"]
	for p: String in packs:
		for path: String in packs[p]:
			pack_of[path] = p
	var bad := PackedStringArray()
	var checked := 0
	for path: String in _files("res://"):
		if not ResourceLoader.exists(path):
			continue
		var mine: String = pack_of.get(path, "")
		for dep: String in ResourceLoader.get_dependencies(path):
			var to := _dep_path(dep)
			var theirs: String = pack_of.get(to, "")
			if theirs != "" and theirs != mine:
				bad.append("%s (%s) -> %s (%s)" % [path, mine if mine != "" else "core", to, theirs])
		checked += 1
	if not bad.is_empty():
		printerr("pack_check: %d references to files in a later pack:" % bad.size())
		for line in bad:
			printerr("  " + line)
		quit(1)
		return
	print("pack_check: %d resources, no references into a later pack" % checked)
	quit(0)


## "uid://...::Type::res://path" or a bare path -> the path.
static func _dep_path(dep: String) -> String:
	var parts := dep.split("::")
	var path := parts[parts.size() - 1]
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if ResourceUID.has_id(id):
			return ResourceUID.get_id_path(id)
	return path


## Every file under `dir` that the export could have packed (not the import cache,
## tests or tools).
static func _files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for sub in DirAccess.get_directories_at(dir):
		if sub.begins_with(".") or (dir == "res://" and sub in ["tests", "tools", "bin"]):
			continue
		out.append_array(_files(dir.path_join(sub)))
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		out.append(dir.path_join(f))
	return out
