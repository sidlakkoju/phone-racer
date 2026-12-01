extends SceneTree

var drive: DriveScene
var t := 0.0
var started := false
var peaks := PackedFloat32Array()
var car_peaks := PackedFloat32Array()


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _process(delta: float) -> bool:
	t += delta
	if t > 4.0 and not started:
		started = true
		drive.race.settings.opponents = float(OS.get_environment("OPP")) if OS.get_environment("OPP") != "" else 11.0
		drive.race.settings.laps = 3.0
		drive.goto("race")
	if t > 10.0:
		peaks.append(maxf(AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index("Opponents"), 0), AudioServer.get_bus_peak_volume_right_db(AudioServer.get_bus_index("Opponents"), 0)))
		car_peaks.append(AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index("Engine"), 0))
	if t > 22.0:
		var a := drive.audio
		peaks.sort()
		car_peaks.sort()
		print("OPPAUDIO mixer %s voices %d  opponents bus peak median %.1f dB max %.1f dB  player engine median %.1f dB  audio process %.0f us max %.0f us" % [a._mixer != null, a.race.competitors.size() - 1, peaks[peaks.size() / 2], peaks[peaks.size() - 1], car_peaks[car_peaks.size() / 2], a.frame_usec, a.frame_usec_max])
		var engine_stats: Vector3 = a._engine_synth.mix_stats()
		var mixer_stats: Vector3 = a._mixer.mix_stats()
		print("AUDIOTHREAD player engine %.0f us avg %.0f us max per %d-frame block; opponents %.0f us avg %.0f us max per %d-frame block; main thread slow frames %d of %d" % [engine_stats.x, engine_stats.y, int(engine_stats.z), mixer_stats.x, mixer_stats.y, int(mixer_stats.z), a.slow_frames, a.frame_count])
		quit()
	return false
