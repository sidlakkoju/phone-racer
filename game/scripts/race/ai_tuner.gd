class_name AiTuner
extends Node

const CACHE_DIR := "user://ai_tunes"
const STEADY := 3.0
const THREADS := 6
const BUDGET := 0.5
const SHOW_RESULT := 6.0

signal tuned(ok: bool, car_id: String)

var car: Car
var race: RaceDirector
var budget := BUDGET
## The car being tuned. The player can switch to another one meanwhile.
var tuning_car := ""

var _native := NativeTuner.new()
var _key_seen := ""
var _steady := 0.0
var _active_key := ""
var _done_keys := {}
var _message := ""
var _message_left := 0.0
var _apply_frame := -1
var _active_out := ""
# The values tuning_key() reads, so the key is only rebuilt when one changes.
var _values_seen := []
var _key_cached := ""

## Tuners for a drawn track the player switched away from. They keep running (a tune takes
## a minute or more) and save their result on their own thread; coming back to that track
## and car adopts the running one instead of starting again.
static var _orphans: Array[Dictionary] = []


static func tuning_key(t: CarTuning) -> String:
	var parts := PackedStringArray()
	for p in _key_props(t):
		var v: Variant = t.get(p)
		if v is float:
			parts.append("%s=%.4f" % [p, v])
		elif v is PackedFloat32Array:
			var items := PackedStringArray()
			for x in v:
				items.append("%.4f" % x)
			parts.append("%s=[%s]" % [p, ",".join(items)])
	return ";".join(parts)


# tuning_key(car.tuning), rebuilt only when a value it reads has changed: the
# key's text costs more each frame than comparing the values.
func _current_key() -> String:
	var t := car.tuning
	var values := []
	for p in _key_props(t):
		var v: Variant = t.get(p)
		# A packed array can be changed in place, under a stored reference.
		values.append(v.duplicate() if v is PackedFloat32Array else v)
	values.append(t)
	if values != _values_seen or _key_cached == "":
		_values_seen = values
		_key_cached = tuning_key(t)
	return _key_cached


static var _props_of := {}


static func _key_props(t: CarTuning) -> PackedStringArray:
	var script: Script = t.get_script()
	if not _props_of.has(script):
		var names := PackedStringArray()
		for p in t.get_property_list():
			if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
				names.append(p["name"])
		_props_of[script] = names
	return _props_of[script]


static func cache_path(line: RacingLine, t: CarTuning) -> String:
	return "%s/%s_%08x.tres" % [CACHE_DIR, line.signature().md5_text().substr(0, 8), tuning_key(t).hash() & 0xffffffff]


static func cached_tune(line: RacingLine, t: CarTuning) -> TrackTune:
	var path := cache_path(line, t)
	if not FileAccess.file_exists(path):
		return null
	var tune := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TrackTune
	if tune == null or tune.signature != line.signature() or tune.line_offsets.size() != line.n:
		return null
	return tune


static func covered(t: CarTuning, line: RacingLine) -> bool:
	var def := CarCatalog.find(t.car_id)
	if def == null:
		return false
	var defaults: CarTuning = def.factory_tuning.duplicate()
	var grip := t.tire_grip
	defaults.tire_grip = grip
	if tuning_key(defaults) != tuning_key(t):
		return false
	for tune in TrackTune.grip_table(line, t.car_id):
		if absf(tune.tire_grip - grip) < 0.001:
			return true
	return false


func running() -> bool:
	return _native.is_running()


func progress() -> float:
	return _native.progress() if _native.is_running() else -1.0


func status_text() -> String:
	if _native.is_running():
		var paused := " (paused during the race)" if _racing() else ""
		return "AI adapting to your car… %d%%%s" % [roundi(_native.progress() * 100.0), paused]
	return _message if _message_left > 0.0 else ""


func _racing() -> bool:
	return race != null and race.in_race() and race.state != RaceDirector.State.DONE


func _exit_tree() -> void:
	if _native.is_running() and _active_out != "" and race != null and race.track.custom and car != null:
		_native.set_paused(false)
		_orphans.append({"native": _native, "out": _active_out, "track": race.track.built_id, "car": tuning_car})
		_native = NativeTuner.new()
		return
	_native.cancel()


## Progress (0..1) of a tuner left running for a track and car, or -1.
static func orphan_progress(track_id: String, car_id: String) -> float:
	for o in _orphans:
		if o["track"] == track_id and o["car"] == car_id and (o["native"] as NativeTuner).is_running():
			return (o["native"] as NativeTuner).progress()
	return -1.0


## Retires finished orphans (recording the tune on the saved track) and pauses the rest
## during a race, like the tuner of the track being raced.
static func poll_orphans(racing: bool) -> void:
	for k in range(_orphans.size() - 1, -1, -1):
		var o := _orphans[k]
		var nt: NativeTuner = o["native"]
		if nt.is_finished():
			if nt.succeeded() and UserTracks.is_user_id(o["track"]):
				UserTracks.mark_tuned(o["track"], o["car"])
			_orphans.remove_at(k)
		else:
			nt.set_paused(racing)


func _process(delta: float) -> void:
	_message_left = maxf(_message_left - delta, 0.0)
	poll_orphans(_racing())
	if car == null or race == null or race.line == null:
		return
	_native.set_paused(_racing())
	if _apply_frame >= 0 and Engine.get_process_frames() >= _apply_frame:
		_apply_frame = -1
		if not race.in_race():
			race.build_line(car.tuning)
		return
	if _native.is_finished() and _active_key != "":
		_finish()
	var key := _current_key()
	if key != _key_seen:
		_key_seen = key
		_steady = 0.0
		return
	_steady += delta
	if _steady < STEADY or key == _active_key or _done_keys.has(key):
		return
	if covered(car.tuning, race.line) or cached_tune(race.line, car.tuning) != null:
		_done_keys[key] = true
		return
	_start(key)


func _start(key: String) -> void:
	var base := race.tune
	var cache := ProjectSettings.globalize_path("res://ai/racing_line.tres")
	if race.track.custom:
		# A drawn track has no tune to adapt: start from the default parameters on the
		# solved line (an empty line_offsets keeps it), as racer_tune does for a drawing.
		cache = ""
		if base == null:
			base = TrackTune.new()
			base.signature = race.line.signature()
			base.line_offsets = PackedFloat32Array()
	elif not FileAccess.file_exists(cache) and not OS.has_feature("mobile"):
		cache = unpack_line(race.line.cache_path)
	if base == null or (cache != "" and not FileAccess.file_exists(cache)):
		_done_keys[key] = true
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var out := ProjectSettings.globalize_path(cache_path(race.line, car.tuning))
	for k in _orphans.size():
		if _orphans[k]["out"] == out:
			# Still running from an earlier visit to this track: pick it up.
			_native = _orphans[k]["native"]
			tuning_car = _orphans[k]["car"]
			_orphans.remove_at(k)
			_active_key = key
			_active_out = out
			return
	if _native.start(race.track.native, car.tuning, base, cache, out, THREADS, budget):
		tuning_car = car.tuning.car_id
		_active_key = key
		_active_out = out
	else:
		# The web build has no worker threads to tune on. Don't ask again every frame.
		_done_keys[key] = true


## Copies a line out of an exported game's pack, for the native tuner to read as a file.
static func unpack_line(path: String) -> String:
	var copy := CACHE_DIR.path_join("line_" + path.get_file())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	if ResourceSaver.save(load(path), copy) != OK:
		push_warning("could not copy %s for the AI tuner" % path)
	return ProjectSettings.globalize_path(copy)


func _finish() -> void:
	var key := _active_key
	_active_key = ""
	_active_out = ""
	_done_keys[key] = true
	if _native.succeeded():
		_message = "AI tuned for your car (Alien %.2f s)" % _native.best_lap()
		if key == tuning_key(car.tuning) and not race.in_race():
			_apply_frame = Engine.get_process_frames() + 1
	else:
		_message = "AI kept its previous tune (%s)" % _native.phase()
	if tuning_car == car.tuning.car_id:
		_message_left = SHOW_RESULT
	tuned.emit(_native.succeeded(), tuning_car)
