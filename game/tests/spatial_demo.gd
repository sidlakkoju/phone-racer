extends SceneTree

const RATE := 48000
const BLOCK := 400


func _initialize() -> void:
	var def := CarCatalog.find("gt3rs")
	var tuning := def.factory_tuning
	var bank := AudioBank.new()
	bank.start(AudioBank.engine_params(def.engine_sound, tuning.idle_rpm, tuning.redline_rpm), true)
	bank.finish()
	var mixer := NativeSpatialMixer.new()
	mixer.set_rate(RATE)
	var on := PackedInt32Array()
	var off := PackedInt32Array()
	for i in EngineSynth.ANCHORS:
		on.append(_add(mixer, bank, "eng_on_%d" % i))
		off.append(_add(mixer, bank, "eng_off_%d" % i))
	mixer.set_engine(on, off, _add(mixer, bank, "eng_lim"))
	mixer.set_extras(_add(mixer, bank, "tire_squeal"), _add(mixer, bank, "road"))
	mixer.set_voice_count(1)
	var out := PackedByteArray()
	var dt := float(BLOCK) / RATE
	var t := 0.0
	var prev := Vector3.ZERO
	while t < 24.0:
		var pos: Vector3
		var rpm: float
		var load := 1.0
		if t < 12.0:
			var a := t / 12.0 * TAU * 1.5
			pos = Vector3(sin(a) * 8.0, 0.0, -cos(a) * 8.0)
			rpm = 3500.0 + 2500.0 * sin(t * 0.8)
			load = 0.6
		else:
			var u := t - 12.0
			pos = Vector3(3.5, 0.0, 240.0 - u * 40.0)
			rpm = lerpf(7200.0, 8900.0, clampf(u / 12.0, 0.0, 1.0))
		var vel := (pos - prev) / dt if t > 0.0 else Vector3.ZERO
		prev = pos
		mixer.set_voice(0, pos, vel, rpm, load, load, false, 0.0, vel.length(), true)
		var block := mixer.render(BLOCK)
		var bytes := PackedByteArray()
		bytes.resize(block.size() * 4)
		for i in block.size():
			bytes.encode_s16(i * 4, int(clampf(block[i].x * 0.9, -1.0, 1.0) * 32767.0))
			bytes.encode_s16(i * 4 + 2, int(clampf(block[i].y * 0.9, -1.0, 1.0) * 32767.0))
		out.append_array(bytes)
		t += dt
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = RATE
	wav.data = out
	var path := OS.get_environment("OUT")
	wav.save_to_wav(path)
	print("wrote ", path)
	quit()


func _add(mixer: NativeSpatialMixer, bank: AudioBank, clip_name: String) -> int:
	var clip: AudioClip = bank.clips[clip_name]
	return mixer.add_clip(clip.bytes, clip.rate, clip.anchor, clip.stereo)
