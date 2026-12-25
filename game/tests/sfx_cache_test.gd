extends SceneTree
## Checks that the sound effects are rendered once a session: later banks, and the scene
## that replaces this one on a track change, get the same clips, only new exhaust pops
## are rendered, and playing them leaves every sample as a fresh render makes it.
##
##   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/sfx_cache_test.gd

var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1


func _bank(tone: float, include_sfx := true, keep_float := false) -> AudioBank:
	var bank := AudioBank.new()
	bank.keep_float = keep_float
	bank.start({"tone": tone}, include_sfx)
	bank.finish()
	return bank


## How many of `bank`'s clips are the very ones `other` has.
func _shared(bank: AudioBank, other: AudioBank) -> int:
	return bank.clips.keys().filter(func(n: String) -> bool: return is_same(bank.clips[n], other.clips.get(n))).size()


## Everything about each clip, by name, that says how it sounds.
func _prints(bank: AudioBank) -> Dictionary:
	var out := {}
	for n: String in bank.clips:
		var c: AudioClip = bank.clips[n]
		out[n] = [hash(c.bytes), c.bytes.size(), c.rate, c.stereo, c.loop, c.frames, c.anchor]
	return out


func _run() -> void:
	var first := _bank(1.0)
	var rendered := _prints(first)
	var count := first.clips.size()
	_check(count == 37 and first.clips.values().all(func(c: AudioClip) -> bool: return not c.bytes.is_empty()), "The first bank renders every clip (%d)" % count)
	_check(_shared(_bank(1.0), first) == count, "The next bank renders none")

	var pops := _bank(1.3, false)
	_check(pops.clips.size() == 6 and _shared(pops, first) == 0 and pops.clips["pop_0"].bytes != first.clips["pop_0"].bytes, "Another exhaust tone gets its own pops")
	_check(_shared(_bank(1.3), first) == count - 6 and _shared(_bank(1.3), pops) == 6, "It shares everything else")
	_check(_shared(_bank(1.0), first) == count, "The first tone's pops are still there")

	# Offline rendering reads the float samples, which the shared clips don't keep.
	var offline := _bank(1.0, true, true)
	_check(_shared(offline, first) == 0 and not offline.clips["road"].data.is_empty(), "An offline bank renders its own clips, with float samples")
	_check(_shared(_bank(1.0), first) == count and first.clips["road"].data.is_empty(), "and leaves the shared ones alone")

	# Two scenes in a row, as a track change makes them, with a race driven in the first.
	var scene := await _drive()
	var bank := scene.audio.bank
	var before := _prints(bank)
	scene.race.settings.opponents = 3.0
	scene.goto("race")
	for i in 900:
		scene.receiver.feed(0.3 * sin(i * 0.05), 1.0, 0.0, 0)
		await process_frame
	_check(scene.audio.director.gain[scene.audio.director.clip_names.find("road")] > 0.0, "The race plays the clips")
	scene.queue_free()
	await process_frame
	await process_frame
	scene = await _drive()
	_check(_shared(scene.audio.bank, bank) == bank.clips.size(), "A new scene renders none")
	scene.queue_free()
	await process_frame

	AudioBank._shared.clear()
	AudioBank._pops.clear()
	var again := _bank(1.0)
	_check(_shared(again, first) == 0 and _prints(again) == rendered and _prints(first) == rendered, "The shared clips match a fresh render, sample for sample")
	_check(_prints(bank) == before, "Playing the clips changes none of them")
	print("RESULT sfx cache test %s" % ("failed" if failures else "passed"))
	quit(1 if failures else 0)


func _drive() -> DriveScene:
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	root.add_child(drive)
	while not drive.audio.ready_to_play:
		await process_frame
	return drive
