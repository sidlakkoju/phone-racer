extends SceneTree
## The game on the phone itself stays single-player: nothing of split screen is built,
## and nothing that ships there needs the scripts its export leaves out.

const DESKTOP := "res://scripts/split/desktop"

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	for i in 10:
		await physics_frame
	_check(drive.split == null and drive.split_debug == null and drive.get_node_or_null("UI/PlayerToasts") == null, "no split view, debug panel or toasts")
	_check(drive.players.list.size() == 1 and drive.receiver.get_child_count() == 0 and not drive.players.is_physics_processing(), "one player and no per-frame work")
	_check(not "split_direction" in drive.settings_panel.rows(), "no setting")
	_check(not drive.pause_menu.items().any(func(i: Array) -> bool: return i[0] == "pair"), "no pairing in the pause menu")
	drive.goto("race")
	for i in 30:
		await physics_frame
	_check(drive.race.competitors.filter(func(c: Competitor) -> bool: return c.is_player).size() == 1, "a race has one player")

	var names := PackedStringArray()
	for file in DirAccess.get_files_at(DESKTOP):
		if file.ends_with(".gd"):
			names.append(FileAccess.get_file_as_string(DESKTOP.path_join(file)).get_slice("class_name ", 1).get_slice("\n", 0))
	var word := RegEx.create_from_string("\\b(%s)\\b" % "|".join(names))
	_check(names.size() >= 4 and _users("res://scripts", word).is_empty(), "nothing shared names their classes %s" % _users("res://scripts", word))
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	for section in presets.get_sections():
		if section.count(".") == 1:
			var left_out: bool = "scripts/split/desktop/*" in String(presets.get_value(section, "exclude_filter"))
			var preset := String(presets.get_value(section, "name"))
			_check(left_out == (preset in ["iOS", "iOS Simulator", "Web"]), "%s %s the split-screen scripts" % [preset, "leaves out" if left_out else "ships"])
	print("FAILED %d" % failures if failures else "all ok")
	quit(1 if failures else 0)


func _users(folder: String, word: RegEx) -> PackedStringArray:
	var out := PackedStringArray()
	if folder == DESKTOP:
		return out
	for sub in DirAccess.get_directories_at(folder):
		out.append_array(_users(folder.path_join(sub), word))
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".gd"):
			continue
		for line in FileAccess.get_file_as_string(folder.path_join(file)).split("\n"):
			var code := line.get_slice("#", 0)
			var found := word.search(code)
			if found != null and code.count("\"", 0, found.get_start()) % 2 == 0:
				out.append(file)
				break
	return out
