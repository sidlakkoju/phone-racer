extends SceneTree
## Bake the three portable voices with the same generators as the film mix.
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tools/rain/bake_audio.gd


func _initialize() -> void:
	var synth := preload("audio.gd").new()
	synth.rng.seed = 712
	var bank := BakedSfx.new()
	_add(bank, "spray", synth._wash())
	_add(bank, "roof", synth._drops(4.17, 117, 810.0))
	_add(bank, "blade", synth._wiper())
	synth.free()
	var err := ResourceSaver.save(bank, "res://scripts/audio/rain_bank.res")
	print("Rain audio bake: ", error_string(err))
	quit(0 if err == OK else 1)


func _add(bank: BakedSfx, key: String, stream: AudioStreamWAV) -> void:
	var clip := AudioClip.new()
	clip.name = key
	clip.rate = stream.mix_rate
	clip.loop = stream.loop_mode != AudioStreamWAV.LOOP_DISABLED
	clip.bytes = stream.data
	clip.frames = clip.bytes.size() >> 1
	bank.clips.append(BakedSfx.entry(clip, null))
