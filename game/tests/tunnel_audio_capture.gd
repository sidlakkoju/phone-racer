extends SceneTree

## Records what the game plays while a car races through the tunnels and under the bridges
## of a drawn track, in real time from the Master bus, with the enclosure the audio
## worked out for each frame alongside.
##
##   SKETCH_TRACK=stroke.json PHONE_RACER_PORT=0 godot --headless --path game \
##     --script res://tests/tunnel_audio_capture.gd
##
## TUNNEL_SECONDS (default 70) is how long to record once the race starts; TUNNEL_VIEW is
## chase, cockpit, hood or bumper; TUNNEL_WATCH is which car to follow (0 the leader,
## 1 second place...); TUNNEL_OPP is the number of opponents; TUNNEL_OFF=1 records without
## the tunnel sound (the "before"); TUNNEL_BUS records one bus instead of Master (for
## example Opponents); TUNNEL_OUT names the output (logs/audio/<name>.wav and <name>.csv).

const OUT_DIR := "res://../logs/audio"

var drive: DriveScene
var capture: AudioEffectCapture
var pcm := PackedByteArray()
var t := 0.0
var phase := 0
var recorded := 0.0
var seconds := 70.0
var log_rows: PackedStringArray = ["audio_t,watched_index,enclosure,opponent_enclosure,speed_kmh"]
var watch_place := 1
var view := "chase"
var off := false
var capture_added := false


func _env(key: String, fallback: String) -> String:
	var v := OS.get_environment(key)
	return v if v != "" else fallback


func _initialize() -> void:
	seconds = float(_env("TUNNEL_SECONDS", "70"))
	watch_place = int(_env("TUNNEL_WATCH", "1"))
	view = _env("TUNNEL_VIEW", "chase")
	off = _env("TUNNEL_OFF", "0") == "1"
	capture = AudioEffectCapture.new()
	capture.buffer_length = 1.0
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	if _env("TUNNEL_BUS", "") == "":
		AudioServer.add_bus_effect(0, capture)


func _process(delta: float) -> bool:
	t += delta
	var audio := drive.audio
	if audio == null or not audio.ready_to_play:
		return false
	var bus := _env("TUNNEL_BUS", "")
	# Last on the bus (after the tunnel effect, which the audio adds once the track is known).
	if bus != "" and phase == 1 and not capture_added:
		capture_added = true
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), capture)
	if off:
		# Keep the track, drop what the audio knows about its structures: the tunnel
		# effects are never placed, so they pass the buses through untouched.
		audio.acoustics = null
	match phase:
		0:
			if t > 3.0:
				drive.race.settings.opponents = float(_env("TUNNEL_OPP", "5"))
				drive.race.settings.laps = 3.0
				drive.goto("race")
				phase = 1
		1:
			if drive.race.racing:
				var order := drive.race.standings()
				var pick := clampi(watch_place, 0, order.size() - 1)
				if order[pick].is_player:
					pick = (pick + 1) % order.size()
				drive._watch(order[pick])
				var modes := {"chase": ChaseCamera.CHASE, "cockpit": ChaseCamera.COCKPIT, "hood": ChaseCamera.HOOD, "bumper": ChaseCamera.BUMPER}
				drive.camera.set_mode(modes.get(view, ChaseCamera.CHASE))
				capture.clear_buffer()
				phase = 2
		2:
			recorded += delta
			_grab()
			var watched := drive.watched_car()
			# Time in the recording (the headless audio driver does not keep exact wall time).
			var heard := pcm.size() / 4.0 / AudioServer.get_mix_rate()
			log_rows.append("%.3f,%d,%.3f,%.3f,%.1f" % [heard, audio.get("_subject_index"), audio.enclosure, audio.opponent_enclosure, absf(watched.speed) * 3.6])
			if recorded >= seconds:
				_finish()
				return true
	return false


func _grab() -> void:
	var available := capture.get_frames_available()
	if available <= 0:
		return
	var buffer := capture.get_buffer(available)
	var offset := pcm.size()
	pcm.resize(offset + available * 4)
	for i in available:
		var v := buffer[i]
		pcm.encode_s16(offset + i * 4, int(clampf(v.x, -1.0, 1.0) * 32767.0))
		pcm.encode_s16(offset + i * 4 + 2, int(clampf(v.y, -1.0, 1.0) * 32767.0))


func _finish() -> void:
	var name := _env("TUNNEL_OUT", "tunnel_%s%s" % [view, "_off" if off else ""])
	var base := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(base)
	var rate := int(AudioServer.get_mix_rate())
	var file := FileAccess.open(base + "/" + name + ".wav", FileAccess.WRITE)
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
	var csv := FileAccess.open(base + "/" + name + ".csv", FileAccess.WRITE)
	for row in log_rows:
		csv.store_line(row)
	csv.close()
	var a := drive.audio
	print("TUNNEL capture %s: %.1f s, CarAudio _process avg %.1f us max %.0f us, slow frames %d of %d" % [name, recorded, a.frame_usec, a.frame_usec_max, a.slow_frames, a.frame_count])
	drive.queue_free()
