extends SceneTree
## Bakes the clips AudioBank renders into res://audio/baked/sfx_bank.res for the web
## build, which plays them instead of rendering them on its only thread (see BakedSfx).
## tools/build_web.sh runs it before exporting, and removes the file after:
##
##   godot --headless --path game --script res://tools/bake_sfx.gd


func _initialize() -> void:
	var baked := BakedSfx.bake()
	DirAccess.make_dir_recursive_absolute(AudioBank.BAKED.get_base_dir())
	var err := ResourceSaver.save(baked, AudioBank.BAKED)
	var pcm := 0
	var stored := 0
	var raw := 0
	for e: Dictionary in baked.clips:
		pcm += e["frames"] * (2 if e["stereo"] else 1) * 2
		stored += (e.get("flac", e.get("bytes")) as PackedByteArray).size()
		raw += int(e.has("bytes"))
	print("bake_sfx: %d clips (%d not FLAC), exhaust tones %s, %.2f MB of samples as %.2f MB -> %s (%s)" % [baked.clips.size(), raw, BakedSfx.tones(), pcm / 1048576.0, stored / 1048576.0, AudioBank.BAKED, error_string(err)])
	quit(0 if err == OK else 1)
