extends SceneTree
## Checks the web build's baked sound effects (BakedSfx): a bake saved and loaded back
## holds every clip as FLAC that decodes to exactly the bytes AudioBank renders, with
## pops for every catalogue car's exhaust tone. Also checks
## res://audio/baked/sfx_bank.res when there is one, so a stale bake shows up.
##
##   PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/baked_sfx_test.gd

const TMP := "user://baked_sfx_test.res"

var failed := false


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL ", what)
		failed = true


func _initialize() -> void:
	var tones := BakedSfx.tones()
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		_check(AudioBank.engine_params(def.engine_sound, 900.0, 7200.0)["tone"] in tones, "%s's exhaust tone is baked" % def.id)
	_check(ResourceSaver.save(BakedSfx.bake(), TMP) == OK, "bake saves")
	var saved := ResourceLoader.load(TMP, "", ResourceLoader.CACHE_MODE_IGNORE) as BakedSfx
	_check(saved != null, "bake loads")
	if saved != null:
		_compare(saved, tones, "fresh bake")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	if ResourceLoader.exists(AudioBank.BAKED):
		_compare(ResourceLoader.load(AudioBank.BAKED, "", ResourceLoader.CACHE_MODE_IGNORE) as BakedSfx, tones, AudioBank.BAKED)
	else:
		print("no %s to check (tools/build_web.sh bakes it)" % AudioBank.BAKED)
	# A clip whose FLAC won't decode reports it and stays empty, so its bank renders it.
	var broken := AudioClip.new()
	broken.name = "broken"
	broken.frames = 8
	broken.flac = PackedByteArray([1, 2, 3, 4])
	_check(not broken.unpack() and broken.bytes.is_empty(), "a clip that won't decode is left for rendering")
	print("baked_sfx_test: %s" % ("FAILED" if failed else "ok"))
	quit(1 if failed else 0)


## Every clip in `baked` matches a new render, field for field and byte for byte.
func _compare(baked: BakedSfx, tones: Array[float], label: String) -> void:
	var found := {}
	for e: Dictionary in baked.clips:
		found["%s@%s" % [e["name"], e["tone"]]] = e
	var count := 0
	# The bake left its clips in the session cache. Drop them, or it is compared with itself.
	AudioBank._shared.clear()
	AudioBank._pops.clear()
	for k in tones.size():
		var bank := AudioBank.new()
		bank.start({"tone": tones[k]}, k == 0)
		bank.finish()
		for clip_name: String in bank.clips:
			var clip: AudioClip = bank.clips[clip_name]
			var key := "%s@%s" % [clip_name, tones[k] if clip_name.begins_with("pop_") else null]
			var e: Dictionary = found.get(key, {})
			count += 1
			if e.is_empty():
				_check(false, "%s has %s" % [label, key])
				continue
			_check(e.has("flac") and not e.has("bytes"), "%s: %s is stored as FLAC" % [label, key])
			var got := BakedSfx.clip(e)
			_check(got.bytes.is_empty() or got.flac.is_empty(), "%s: %s decodes when it's used, not when it loads" % [label, key])
			var stored := got.flac.size() if not got.flac.is_empty() else got.bytes.size()
			got.unpack()
			_check(got.flac.is_empty(), "%s: %s unpacks once" % [label, key])
			if not e.has("bytes"):
				_check(stored < got.bytes.size(), "%s: %s is smaller as FLAC (%d of %d bytes)" % [label, key, stored, got.bytes.size()])
			var same := got.rate == clip.rate and got.stereo == clip.stereo and got.loop == clip.loop and got.frames == clip.frames and got.anchor == clip.anchor and got.bytes == clip.bytes
			_check(same, "%s: %s matches the render" % [label, key])
	_check(count == baked.clips.size(), "%s has %d clips, the render %d" % [label, baked.clips.size(), count])
	var pcm := 0
	var stored := 0
	for e: Dictionary in baked.clips:
		pcm += e["frames"] * (2 if e["stereo"] else 1) * 2
		stored += (e.get("flac", e.get("bytes")) as PackedByteArray).size()
	print("%s: %d clips compared, %d bytes of samples stored in %d" % [label, count, pcm, stored])
