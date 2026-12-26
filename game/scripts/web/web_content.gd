class_name WebContent
extends RefCounted
## The web build's content packs. The page starts the game with the core pack only;
## the rest (sounds, the GT3 RS, the playground, the other skies, bridge and tunnel
## parts...) comes in packs of its own (tools/web/packs.json, split by
## tools/web/split_pck.py), which the page fetches as the first track builds and copies into
## the file system between frames. The game mounts each one as it arrives.
##
## The core lists which source files went to which pack (res://web_packs.json), so
## code that loads one of them asks here first:
##   has_all(paths)          true when nothing in `paths` is still to come
##   ready_for(paths, what)  the same, and when not, asks the page for them now and
##                           puts `what` on the busy card (call it each frame while
##                           waiting; DriveScene shows the card)
##   await need(paths, s)    waits for them; with `s`, gives up (false) when their
##                           download has made no progress for `s` seconds
## Everything is true at once off the web and in a build that wasn't split.

const LIST := "res://web_packs.json"

## Asks older than this many frames no longer hold the card up.
const ASK_FRAMES := 2
## How long a wait with somewhere else to go (a car during a track change, a
## drawn track's parts) waits with no bytes coming. The page drops a download stalled
## as long and tries it again.
const PATIENCE := 20.0
## After this many failed downloads of a pack the card says it can't, and is retrying.
const FAILS_SHOWN := 2

static var _setup_done := false
static var _pack_of := {}
static var _model_deps := {}
static var _mounted := {}
static var _page: JavaScriptObject
static var _on_pack: JavaScriptObject
static var _asks := {}
static var _wanted := {}


## The pack `path` is in, "" when it is in the core (or there are no packs).
static func pack_of(path: String) -> String:
	_setup()
	return _pack_of.get(path, "")


## True when the file at `path` can be loaded now: it is in the core or in a mounted pack.
static func has(path: String) -> bool:
	var p := pack_of(path)
	return p == "" or _mounted.has(p)


static func has_all(paths: PackedStringArray) -> bool:
	for path in paths:
		if not has(path):
			return false
	return true


## Ordered source paths, so Godot still picks the right texture remaps. An
## absent or unusable list leaves PacedLoad to discover them as usual.
static func model_dependencies(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not has(path) or not _model_deps.get(path) is Array:
		return out
	for dep: Variant in _model_deps[path]:
		if not dep is String or not dep.begins_with("res://") or dep == path or out.has(dep):
			return PackedStringArray()
		if not has(dep) or not ResourceLoader.exists(dep):
			return PackedStringArray()
		out.append(dep)
	return out


## The packs still to mount for `paths`.
static func missing(paths: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for path in paths:
		var p := pack_of(path)
		if p != "" and not _mounted.has(p) and not out.has(p):
			out.append(p)
	return out


## Asks the page for the packs holding `paths` now, ahead of the rest, and to mount
## them as they arrive.
static func want(paths: PackedStringArray) -> void:
	for p in missing(paths):
		if _wanted.has(p):
			continue
		_wanted[p] = true
		if _page != null:
			_page.wantPack(p)


## Stops asking the page for the packs holding `paths` (which then fetches them as it
## would anyway, and stops after a few failures). Anything still waiting for one asks
## again (want, ready_for).
static func give_up(paths: PackedStringArray) -> void:
	for p in missing(paths):
		if _wanted.erase(p) and _page != null:
			_page.unwantPack(p)


## Waits until every pack holding `paths` is mounted (true), or with a `patience`, until
## their download has made no progress for that many seconds (false).
static func need(paths: PackedStringArray, patience := 0.0) -> bool:
	if has_all(paths):
		return true
	want(paths)
	var tree := Engine.get_main_loop() as SceneTree
	var most := -1.0
	var since := Time.get_ticks_msec()
	while not has_all(paths):
		var got := progress(paths)
		# The most so far: a retried download starts again from 0.
		if got.x > most:
			most = got.x
			since = Time.get_ticks_msec()
		elif patience > 0.0 and Time.get_ticks_msec() - since > patience * 1000.0:
			give_up(paths)
			return false
		await tree.process_frame
	return true


## True when `paths` can be loaded now. Otherwise asks for them, and for the busy card
## saying "Downloading `what`" while the caller keeps asking (see waiting()).
static func ready_for(paths: PackedStringArray, what: String) -> bool:
	if has_all(paths):
		return true
	want(paths)
	_asks[what] = [Engine.get_process_frames(), paths]
	return false


## While something waits for a pack, what the busy card should say: [what is coming,
## "Downloading" and how far it is]. Empty when nothing waits.
static func waiting() -> Array:
	var now := Engine.get_process_frames()
	var what := ""
	var paths := PackedStringArray()
	for k: String in _asks.keys():
		var ask: Array = _asks[k]
		if now - int(ask[0]) > ASK_FRAMES or has_all(ask[1]):
			_asks.erase(k)
			continue
		what = k
		paths = ask[1]
	if what == "":
		return []
	return [what, status(paths)]


## The line saying how the download of `paths` goes: "Downloading  3 / 15 MB", or after
## failures, that it can't and is retrying.
static func status(paths: PackedStringArray) -> String:
	if failures(paths) >= FAILS_SHOWN:
		return "Can't download, retrying"
	var got := progress(paths)
	if got.y <= 0.0:
		return "Downloading"
	return "Downloading  %d / %d MB" % [roundi(got.x / 1048576.0), maxi(roundi(got.y / 1048576.0), 1)]


## The most failed downloads among the packs still missing for `paths`.
static func failures(paths: PackedStringArray) -> int:
	var out := 0
	for s in _states(missing(paths)):
		if s.size() >= 4:
			out = maxi(out, int(s[3]))
	return out


## Bytes downloaded and in all of the packs still missing for `paths`.
static func progress(paths: PackedStringArray) -> Vector2:
	var out := Vector2.ZERO
	for s in _states(missing(paths)):
		if s.size() >= 2:
			out += Vector2(float(s[0]), float(s[1]))
	return out


## The page's state of each of `packs`: [bytes so far, size, state, failures].
static func _states(packs: PackedStringArray) -> Array[Array]:
	var out: Array[Array] = []
	if packs.is_empty() or _page == null:
		return out
	var state: Variant = JSON.parse_string(str(_page.packState()))
	if not state is Dictionary:
		return out
	for p in packs:
		var s: Variant = (state as Dictionary).get(p)
		if s is Array:
			out.append(s)
	return out


static func _setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	if not OS.has_feature("web") or not FileAccess.file_exists(LIST):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIST))
	if not data is Dictionary or not (data as Dictionary).get("packs") is Dictionary:
		push_error("WebContent: can't read %s" % LIST)
		return
	_page = JavaScriptBridge.get_interface("phoneRacer")
	if _page == null or not _page.hasOwnProperty("wantPack"):
		# A page that doesn't fetch packs (an export run by hand): their files never come,
		# so let the game fall back as it does for any missing file.
		push_warning("WebContent: the page doesn't load content packs")
		_page = null
		return
	var packs: Dictionary = data["packs"]
	if data.get("model_deps") is Dictionary:
		_model_deps = data["model_deps"]
	for p: String in packs:
		for path: String in packs[p]:
			_pack_of[path] = p
	_on_pack = JavaScriptBridge.create_callback(_arrived)
	_page.onPack = _on_pack
	# Packs that arrived before the game asked (and the ones it never waits for).
	var early: Variant = JSON.parse_string(str(_page.takePacks()))
	if early is Array:
		for e: Variant in early:
			if e is Array and (e as Array).size() == 2:
				_mount(str(e[0]), str(e[1]))


static func _arrived(args: Array) -> void:
	if args.size() >= 2:
		_mount(str(args[0]), str(args[1]))


static func _mount(pack: String, file: String) -> void:
	if _mounted.has(pack):
		return
	var t := Time.get_ticks_usec()
	if not ProjectSettings.load_resource_pack(file, false):
		push_error("WebContent: can't mount %s (%s)" % [pack, file])
		return
	_mounted[pack] = true
	print("WebContent: mounted %s in %.1f ms" % [pack, (Time.get_ticks_usec() - t) / 1000.0])
