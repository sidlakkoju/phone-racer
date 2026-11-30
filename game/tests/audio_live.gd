extends SceneTree

const OUT := "res://../logs/audio/live_capture.wav"

var drive: Node
var audio: CarAudio
var capture: AudioEffectCapture
var pcm := PackedByteArray()
var t := 0.0
var started := 0
var ready_at := -1.0
var frames := 0
var peak := 0.0
var sum := 0.0
var count := 0
var keys := {}
var seconds := 16.0


func _initialize() -> void:
	started = Time.get_ticks_msec()
	if OS.get_environment("AUDIO_LIVE_SECONDS") != "":
		seconds = float(OS.get_environment("AUDIO_LIVE_SECONDS"))
	capture = AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(0, capture)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	print("audio driver: %s  mix rate: %d" % [AudioServer.get_driver_name(), int(AudioServer.get_mix_rate())])


func _key(code: Key, down: bool) -> void:
	if keys.get(code, false) == down:
		return
	keys[code] = down
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _process(delta: float) -> bool:
	if audio == null:
		audio = drive.get("audio")
		return false
	if ready_at < 0.0:
		if audio.ready_to_play:
			ready_at = Time.get_ticks_msec() - started
			print("audio ready %.0f ms after launch (bank render %.0f ms, threaded, non-blocking)" % [ready_at, audio.bank.render_msec])
			capture.clear_buffer()
		return false
	t += delta
	frames += 1
	if t > 1.0 and not keys.has("settled"):
		keys["settled"] = true
		print("first-second max _process %.0f usec (player start)" % audio.frame_usec_max)
		audio.frame_usec_max = 0.0
	_key(KEY_W, t > 1.0 and t < 8.0)
	_key(KEY_D, t > 6.0 and t < 9.5)
	_key(KEY_S, t > 10.0 and t < 13.0)
	if t > 13.5 and not keys.has("retune"):
		keys["retune"] = true
		audio.tuning.cylinders = 6.0
		audio.tuning.engine_burble = 0.0
	var available := capture.get_frames_available()
	if available > 0:
		var buffer := capture.get_buffer(available)
		var offset := pcm.size()
		pcm.resize(offset + available * 4)
		for i in available:
			var v := buffer[i]
			peak = maxf(peak, maxf(absf(v.x), absf(v.y)))
			sum += v.x * v.x + v.y * v.y
			pcm.encode_s16(offset + i * 4, int(clampf(v.x, -1.0, 1.0) * 32767.0))
			pcm.encode_s16(offset + i * 4 + 2, int(clampf(v.y, -1.0, 1.0) * 32767.0))
		count += available * 2
	if t >= seconds:
		_finish()
		return true
	return false


func _finish() -> void:
	var car: Car = drive.get("car")
	print("drove %.1f s, %d frames (%.0f fps), final speed %.0f km/h, gear %d" % [t, frames, frames / t, absf(car.speed) * 3.6, car.gear])
	print("CarAudio main-thread cost: _process avg %.1f usec, max %.0f usec, frames over 1 ms: %d of %d; director step avg %.1f usec per physics tick" % [audio.frame_usec, audio.frame_usec_max, audio.slow_frames, audio.frame_count, audio.physics_usec])
	print("captured %.1f s from the Master bus: peak %.1f dBFS, rms %.1f dBFS" % [count / 2.0 / AudioServer.get_mix_rate(), linear_to_db(maxf(peak, 1e-9)), linear_to_db(maxf(sqrt(sum / maxi(count, 1)), 1e-9))])
	var schema: TuningSchema = drive.get("schema")
	var sound_rows := 0
	for row in schema.rows:
		if row[1] == "audio":
			sound_rows += 1
	print("tuning rows registered for audio: %d; live engine re-render after changing cylinders to 6: %s (%.0f ms)" % [sound_rows, "swapped" if audio.get("_pending") == null and audio.get("_engine_params")["cylinders"] == 6 else "NOT swapped", audio.bank.render_msec])
	var names: PackedStringArray = []
	for i in AudioServer.bus_count:
		names.append("%s->%s(%d fx)" % [AudioServer.get_bus_name(i), AudioServer.get_bus_send(i), AudioServer.get_bus_effect_count(i)])
	print("buses: ", ", ".join(names))
	if pcm.size() > 0:
		var file := FileAccess.open(ProjectSettings.globalize_path(OUT), FileAccess.WRITE)
		var rate := int(AudioServer.get_mix_rate())
		file.store_string("RIFF")
		file.store_32(36 + pcm.size())
		file.store_string("WAVEfmt ")
		file.store_32(16)
		file.store_16(1)
		file.store_16(2)
		file.store_32(rate)
		file.store_32(rate * 4)
		file.store_16(4)
		file.store_16(16)
		file.store_string("data")
		file.store_32(pcm.size())
		file.store_buffer(pcm)
		file.close()
	drive.queue_free()
