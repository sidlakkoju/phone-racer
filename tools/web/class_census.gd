extends SceneTree
## Lists the engine classes a project uses, for the web engine's build profile
## (tools/web/engine/README.md):
##   godot --headless --path <project> --script class_census.gd -- <out.txt> [engine_classes.txt]
## It loads every resource under res:// and walks what it holds (scenes through their
## SceneState, so no script runs), and reads every script for the engine class
## names it mentions. Each class is written with its ancestors, one per line.
## Given the class list of a built engine, it fails if the project uses a class
## that engine lacks.

const SKIP_DIRS := ["res://.godot", "res://tests", "res://tools", "res://web", "res://bin"]

var _engine := {}
var _used := {}
var _seen := {}
var _word := RegEx.create_from_string("\\b[A-Z][A-Za-z0-9_]*\\b")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("class_census: give an output path")
		quit(2)
		return
	for c: String in ClassDB.get_class_list():
		if ClassDB.class_get_api_type(c) == ClassDB.API_CORE:
			_engine[c] = true
	_scan_dir("res://")
	_note("ProjectSettings")
	var listed := {}
	for c: String in _used:
		var k := c
		while k != "" and _engine.has(k):
			listed[k] = true
			k = ClassDB.get_parent_class(k)
	var names := listed.keys()
	names.sort()
	var out := FileAccess.open(args[0], FileAccess.WRITE)
	out.store_string("\n".join(names) + "\n")
	out.close()
	print("class_census: %d classes used" % names.size())
	if args.size() > 1:
		var have := {}
		for line in FileAccess.get_file_as_string(args[1]).split("\n", false):
			have[line.strip_edges()] = true
		var missing := names.filter(func(c: String) -> bool: return not have.has(c))
		if not missing.is_empty():
			printerr("class_census: the web engine lacks classes the game uses: %s" % ", ".join(missing))
			printerr("Rebuild it with them (tools/web/engine/README.md).")
			quit(1)
			return
	quit(0)


func _scan_dir(dir: String) -> void:
	if dir in SKIP_DIRS:
		return
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_scan_dir(dir.path_join(sub))
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		var ext := file.get_extension()
		if ext in ["import", "uid", "txt", "md", "cfg", "html", "js"]:
			continue
		if ext in ["gd", "tscn", "tres", "gdshader", "gdshaderinc", "godot", "gdextension"]:
			_scan_text(FileAccess.get_file_as_string(path))
		if ext in ["godot", "gdextension"] or not ResourceLoader.exists(path):
			continue
		_walk(ResourceLoader.load(path))


func _scan_text(text: String) -> void:
	for m in _word.search_all(text):
		var w := m.get_string()
		if _engine.has(w):
			_note(w)


func _note(c: String) -> void:
	_used[c] = true


func _walk(v: Variant) -> void:
	match typeof(v):
		TYPE_ARRAY:
			for e: Variant in v:
				_walk(e)
		TYPE_DICTIONARY:
			for k: Variant in v:
				_walk(k)
				_walk(v[k])
		TYPE_OBJECT:
			_walk_object(v)


func _walk_object(o: Object) -> void:
	if o == null or _seen.has(o.get_instance_id()):
		return
	_seen[o.get_instance_id()] = true
	_note(o.get_class())
	if o is Script:
		var base := (o as Script).get_instance_base_type()
		if base != &"":
			_note(base)
		for k: String in (o as Script).get_script_constant_map():
			_walk((o as Script).get_script_constant_map()[k])
		return
	if o is PackedScene:
		var state := (o as PackedScene).get_state()
		for i in state.get_node_count():
			if state.get_node_type(i) != &"":
				_note(state.get_node_type(i))
			if state.get_node_instance(i) != null:
				_walk(state.get_node_instance(i))
			for p in state.get_node_property_count(i):
				_walk(state.get_node_property_value(i, p))
		return
	for p in o.get_property_list():
		if p.type in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY] and p.usage & PROPERTY_USAGE_STORAGE:
			_walk(o.get(p.name))
