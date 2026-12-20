extends Node
## Wet tires, wheel wells and the roof. Generate the loops once, then let the
## native mixer resample them. They share CarAudio's controls, fades and limiter.

const RATE := 24000
const STROKE := 0.42
const Film := preload("film.gd")
var sound: CarAudio
var grip: Node
var spray: Array[AudioStreamPlayer] = []
var wells: Array[AudioStreamPlayer] = []
var roof: AudioStreamPlayer
var air: AudioStreamPlayer
var blade: AudioStreamPlayer
var cabin_eq := AudioEffectEQ6.new()
var rng := RandomNumberGenerator.new()
var last_range := -1.0
var range_rate := 0.0
var doppler := 1.0
var last_cabin := -1.0
var passenger_mix := 0.0


func start(drive: DriveScene) -> void:
	sound = drive.audio
	if sound == null or sound.offline:
		free()
		return
	name = "RainAudio"
	process_priority = 100 # After the listener and film camera.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	drive.add_child(self)
	add_to_group("rain_audio")
	grip = drive.get_node_or_null("WetGrip")
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Own"), cabin_eq)
	rng.seed = 712
	var wash := _wash()
	var spatter := _drops(1.93, 1900, 490.0)
	for side in 2:
		var bus := "TiresL" if side == 0 else "TiresR"
		spray.append(_player(wash, bus, side * 1.17))
		wells.append(_player(spatter, bus, side * 0.83))
	roof = _player(_roof(), "Ambience")
	air = _player(_buffet(), "Ambience")
	blade = _player(_wiper(), "Ambience")


func _player(stream: AudioStreamWAV, bus: String, offset := 0.0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = bus
	player.volume_linear = 0.0
	player.process_mode = Node.PROCESS_MODE_ALWAYS # CarAudio.PauseGate does the fade.
	add_child(player)
	if stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		player.play(offset)
	return player


func _clip(data: PackedFloat32Array, level: float, loop := true) -> AudioStreamWAV:
	var clip := AudioClip.new()
	clip.frames = data.size()
	clip.rate = RATE
	clip.loop = loop
	clip.data = data
	AudioDsp.normalize_rms(data, level)
	return clip.to_stream()


# Fine spray: broad splashes with a much faster, airy edge. Warm the filters
# from the end of the recording so they join without a click at the loop.
func _wash() -> AudioStreamWAV:
	var raw := AudioDsp.noise(roundi(2.57 * RATE), rng)
	var body := AudioDsp.filter(raw, AudioDsp.bandpass(990.0, 0.8, RATE), 512)
	var fizz := AudioDsp.filter(raw, AudioDsp.bandpass(5200.0, 0.9, RATE), 512)
	var ripple := AudioDsp.smooth_random(raw.size(), 87.0, RATE, rng)
	for i in raw.size():
		body[i] = body[i] * (1.0 + 0.29 * ripple[i]) + fizz[i] * (0.28 + 0.22 * ripple[i])
	return _clip(body, 0.12)


# The tires kick up a dense spatter of impacts under the wheel arches.
func _drops(seconds: float, frequency: int, modal: float) -> AudioStreamWAV:
	var hits := PackedFloat32Array()
	hits.resize(roundi(seconds * RATE))
	for i in roundi(seconds * frequency):
		hits[rng.randi_range(0, hits.size() - 1)] += rng.randf_range(-1.0, 1.0) * rng.randf() ** 2
	var body := AudioDsp.filter(hits, AudioDsp.bandpass(modal, 7.0, RATE), 1024)
	var ring := AudioDsp.filter(hits, AudioDsp.bandpass(modal * 2.71, 5.0, RATE), 1024)
	AudioDsp.add_scaled(body, ring, 0.22)
	return _clip(body, 0.067)


# Rain stays audible between individual drops, even with the car parked.
# Warm each filter from the end of the loop and wrap the tails of drops.
func _roof() -> AudioStreamWAV:
	const SECONDS := 4.17
	var frames := roundi(SECONDS * RATE)
	var rain := RandomNumberGenerator.new()
	rain.seed = 12046
	var raw := AudioDsp.noise(frames, rain)
	var bed := AudioDsp.filter(raw, AudioDsp.bandpass(230.0, 0.70, RATE), 1024)
	var wash := AudioDsp.filter(raw, AudioDsp.bandpass(1150.0, 0.68, RATE), 1024)
	var mist := AudioDsp.filter(raw, AudioDsp.bandpass(4500.0, 0.78, RATE), 1024)
	var gust := AudioDsp.smooth_random(frames, 2.4, RATE, rain)
	var ripple := AudioDsp.smooth_random(frames, 57.0, RATE, rain)
	for i in frames:
		bed[i] += 0.31 * wash[i] + mist[i] * (0.19 + 0.03 * ripple[i])
		bed[i] *= 1.0 + 0.095 * gust[i]
	AudioDsp.normalize_rms(bed, 0.067)

	# Keep the original drop timings. Each impact has a rounded attack and
	# a short, damped resonance. Larger drops sound lower and decay slower.
	var drops := PackedFloat32Array()
	drops.resize(frames)
	for i in roundi(SECONDS * 117):
		var start := rng.randi_range(0, frames - 1)
		var amp := rng.randf_range(-1.0, 1.0)
		var size := rng.randf()
		var hz := lerpf(1840.0, 290.0, size) * rain.randf_range(0.75, 1.3)
		var decay := lerpf(0.002, 0.006, size) * RATE
		var phase := rain.randf_range(-PI, PI)
		for j in roundi(4.0 * decay):
			var k := (start + j) % frames
			var t := j / decay
			var panel := sin(phase + TAU * j * hz / RATE)
			drops[k] += amp * t * exp(-1.85 * t) * (0.56 * panel + wash[k] + 0.15 * mist[k])
	AudioDsp.normalize_rms(drops, 0.023)
	AudioDsp.add_scaled(bed, drops, 1.0)
	return _clip(AudioDsp.filter(bed, AudioDsp.lowpass(5620.0, 0.63, RATE), 1024), 0.067)


func _buffet() -> AudioStreamWAV:
	var raw := AudioDsp.noise(roundi(3.11 * RATE), rng)
	var body := AudioDsp.filter(raw, AudioDsp.bandpass(84.0, 1.05, RATE), 1536)
	var gust := AudioDsp.smooth_random(raw.size(), 5.0, RATE, rng)
	for i in body.size():
		body[i] *= 1.0 + 0.55 * gust[i]
	return _clip(body, 0.13)


func _wiper() -> AudioStreamWAV:
	var raw := AudioDsp.noise(roundi(STROKE * RATE), rng)
	var rubber := AudioDsp.filter(raw, AudioDsp.bandpass(365.0, 1.7, RATE))
	var sweep := AudioDsp.filter(raw, AudioDsp.bandpass(1640.0, 0.65, RATE))
	for i in raw.size():
		var t := float(i) / raw.size()
		# A cushioned change of direction that reaches silence at the seam.
		var stop := 1.0 - smoothstep(0.0, 0.052, absf(t - 0.948))
		var pressure := sin(PI * t)
		raw[i] = rubber[i] * (0.62 * pressure + 0.23 * stop) + sweep[i] * pressure * pressure * 0.14
	return _clip(raw, 0.069, false)


func wipe(duration := STROKE) -> void:
	if blade == null:
		return
	blade.pitch_scale = clampf(STROKE / maxf(duration, 0.01), 0.55, 2.0)
	blade.volume_linear = lerpf(0.03, 0.22, sound.director.cabin)
	blade.play()


func _process(delta: float) -> void:
	var car := sound.subject
	var camera := get_viewport().get_camera_3d()
	if not sound.ready_to_play or not is_instance_valid(car) or camera == null:
		return
	# The passenger mount is inside the cabin too, even though it uses
	# the tracking camera to keep the driver visible.
	var seated: bool = camera is Film and camera.passenger
	passenger_mix = move_toward(passenger_mix, float(seated), delta * 4.0)
	var cabin := maxf(sound.director.cabin, passenger_mix)
	if cabin != last_cabin:
		last_cabin = cabin
		# Body conduction and the sealed cabin's high frequency rolloff.
		cabin_eq.set_band_gain_db(0, 1.8 * cabin)
		cabin_eq.set_band_gain_db(1, 1.2 * cabin)
		cabin_eq.set_band_gain_db(3, -1.5 - 2.5 * cabin)
		cabin_eq.set_band_gain_db(4, -1.0 - 5.0 * cabin)
		cabin_eq.set_band_gain_db(5, -9.0 * cabin)
	if camera is ChaseCamera:
		if last_range >= 0.0:
			# Restore all pitches, even those whose director values are
			# unchanged and therefore skipped by CarAudio's update cache.
			for i in AudioDirector.COUNT:
				sound._players[i].pitch_scale = maxf(sound.director.pitch[i], 0.02)
			last_range = -1.0
			doppler = 1.0
	else:
		_flyby(camera, car, delta, cabin)

	var wet := PackedFloat32Array()
	if grip != null and car == sound.car:
		wet = grip.wheel_water
	var speed := car.linear_velocity.length()
	var load := Vector2.ZERO
	var splash := Vector2.ZERO
	for i in car.wheels.size():
		var wheel := car.wheels[i]
		if not wheel.grounded or wheel.surface_kind not in [RaceTrack.Surface.ROAD, RaceTrack.Surface.CURB]:
			continue
		var depth := wet[i] if i < wet.size() else 0.4
		var side := 0 if wheel.left else 1
		var slide := smoothstep(0.03, 0.22, absf(wheel.slip_angle) + absf(wheel.slip_ratio))
		var weight := sqrt(clampf(wheel.load / Car.NOMINAL_LOAD, 0.0, 2.0))
		load[side] += weight * (0.15 + 0.19 * depth + 0.09 * slide)
		splash[side] += weight * (0.06 + 0.48 * depth * depth + 0.10 * slide)
	var rush := sqrt(smoothstep(0.4, 58.0, speed))
	for side in 2:
		var pitch := 0.73 + 0.39 * rush + 0.018 * side
		_level(spray[side], load[side] * rush * (0.58 - 0.16 * cabin), pitch, delta)
		_level(wells[side], splash[side] * rush * (0.43 + 0.29 * cabin), pitch + 0.09, delta)
	_level(roof, (0.12 + 0.095 * rush) * cabin, 1.0 + 0.13 * rush, delta)
	# Dynamic pressure grows with speed squared and falls in a slipstream.
	var pressure := minf(1.0, speed * speed / 3600.0) * (1.0 - 0.6 * clampf(car.draft, 0.0, 1.0))
	_level(air, pressure * (0.27 + 0.10 * cabin), 0.78 + 0.27 * rush, delta)


func _level(player: AudioStreamPlayer, value: float, pitch: float, delta: float) -> void:
	var current := player.volume_linear
	var tau := 0.025 if value > current else 0.10
	player.volume_linear = lerpf(current, value, 1.0 - exp(-delta / tau))
	player.pitch_scale = pitch * doppler


# CarAudio spatializes the chase views. Film uses its own Camera3D. Measure
# range rate in the listener frame so a camera travelling with the car hears
# a steady pitch while a fixed camera hears the pass. Reject jumps on cuts.
func _flyby(camera: Camera3D, car: Car, delta: float, cabin: float) -> void:
	var offset := car.get_global_transform_interpolated().origin - camera.global_position
	var distance := offset.length()
	var rate := (distance - last_range) / maxf(delta, 0.001) if last_range >= 0.0 else 0.0
	last_range = distance
	var k := 1.0 - exp(-delta / 0.038)
	range_rate = lerpf(range_rate, rate, k) if absf(rate) < 100.0 else 0.0
	doppler = 343.0 / (343.0 + range_rate)
	var g := clampf(6.5 / maxf(distance, 1.0), 0.065, 1.05)
	sound._own_gain = lerpf(sound._own_gain, g, k)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Own"), linear_to_db(sound._own_gain))
	sound._own_filter.cutoff_hz = lerpf(3500.0, 17500.0, minf(1.0, g))
	var sweep := clampf(camera.global_basis.x.dot(car.linear_velocity) / 6.0, -1.0, 1.0)
	var pan := clampf(range_rate / 72.0, -0.54, 0.54) * sweep
	sound._own_panner.pan = lerpf(sound._own_panner.pan, pan, k)
	var d := sound.director
	sound._engine_synth.set_control(d.rpm * doppler, d.load_mix, d.engine_throttle, d.limit, d.engine_gain, 0.0, cabin)
	for i in AudioDirector.COUNT:
		sound._players[i].pitch_scale = maxf(d.pitch[i], 0.02) * doppler
