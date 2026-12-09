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
	var bytes := 0
	for e: Dictionary in baked.clips:
		bytes += (e["bytes"] as PackedByteArray).size()
	print("bake_sfx: %d clips, exhaust tones %s, %.1f MB of samples -> %s (%s)" % [baked.clips.size(), BakedSfx.tones(), bytes / 1048576.0, AudioBank.BAKED, error_string(err)])
	quit(0 if err == OK else 1)
