extends SceneTree


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _go() -> void:
	await _wait(10)
	var d := DriveScene.current
	var peak := -200.0
	for i in 40:
		d.receiver.feed(0.0, 1.0, 0.0, 0)
		await process_frame
		peak = maxf(peak, maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0)))
	print("audio_probe: driver %s, mix rate %d, output latency %.1f ms, master muted %s, peak %.1f dB, speed %.1f km/h" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate(), AudioServer.get_output_latency() * 1000.0, AudioServer.is_bus_mute(0), peak, d.car.linear_velocity.length() * 3.6])
	quit()
