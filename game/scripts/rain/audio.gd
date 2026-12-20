extends Node
## Three clips from the desktop rain mix, baked by tools/rain/bake_audio.gd.
## CarAudio owns all buses, pause fades and the listening perspective.

const BANK := "res://scripts/audio/rain_bank.res"

var sound: CarAudio
var bank: BakedSfx
var streams := {}
var spray: Array[AudioStreamPlayer] = []
var roof: AudioStreamPlayer
var blade: AudioStreamPlayer


static func set_active(audio: CarAudio, enabled: bool) -> void:
	if audio == null or audio.offline:
		return
	var rain := audio.get_node_or_null("RainAudio")
	if enabled and rain == null:
		rain = new()
		rain.name = "RainAudio"
		audio.add_child(rain)
	elif not enabled and rain != null:
		rain.free()


func _ready() -> void:
	sound = get_parent()
	process_priority = 100 # After CarAudio updates the listener.
	add_to_group(&"rain_audio")


# The web sound pack can arrive after the sky. Decode one clip per frame.
func _prepare() -> void:
	if bank == null:
		if not WebContent.has(BANK):
			return
		bank = load(BANK)
		if bank == null:
			set_process(false)
			return
	var clip := BakedSfx.clip(bank.clips[streams.size()])
	if not clip.unpack():
		set_process(false)
		return
	streams[clip.name] = clip.to_stream()
	if streams.size() < bank.clips.size():
		return
	spray.append(_player(streams.spray, "TiresL"))
	spray.append(_player(streams.spray, "TiresR", 1.17))
	roof = _player(streams.roof, "Ambience")
	blade = _player(streams.blade, "Ambience")
	streams.clear()
	bank = null


func _player(stream: AudioStreamWAV, bus: String, offset := 0.0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = bus
	player.volume_linear = 0.0
	player.process_mode = Node.PROCESS_MODE_ALWAYS # CarAudio.PauseGate fades the mix.
	add_child(player)
	if stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		player.play(offset)
	return player


func wipe(duration: float) -> void:
	if blade == null:
		return
	blade.pitch_scale = clampf(blade.stream.get_length() / maxf(duration, 0.01), 0.55, 2.0)
	blade.volume_linear = lerpf(0.03, 0.22, sound.director.cabin)
	blade.play()


func _process(delta: float) -> void:
	if not sound.ready_to_play:
		return
	if blade == null:
		_prepare()
		return
	_mix(sound.subject, sound.director.cabin, sound.enclosure, delta)


func _mix(car: Car, cabin: float, enclosure: float, delta: float) -> void:
	var pickup := Vector2.ZERO
	var rush := 0.0
	if is_instance_valid(car):
		var speed := car.linear_velocity.length()
		rush = sqrt(smoothstep(0.4, 58.0, speed))
		for wheel in car.wheels:
			if not wheel.grounded or (wheel.surface_kind != RaceTrack.Surface.ROAD and wheel.surface_kind != RaceTrack.Surface.CURB):
				continue
			var slide := smoothstep(0.03, 0.22, absf(wheel.slip_angle) + absf(wheel.slip_ratio))
			var weight := sqrt(clampf(wheel.load / Car.NOMINAL_LOAD, 0.0, 2.0))
			# Spinning tread can throw water into one wheel well before the car
			# picks up speed. A locked wheel still displaces water at road speed.
			var flow := rush
			if wheel.driven:
				var excess := absf(wheel.spin) * wheel.radius - speed
				flow += (1.0 - rush) * 0.5 * smoothstep(1.0, 24.0, excess)
			pickup[0 if wheel.left else 1] += flow * weight * (0.23 + 0.09 * slide)
	for side in 2:
		var pitch := 0.73 + 0.39 * rush + 0.018 * side
		_level(spray[side], pickup[side] * (0.58 - 0.16 * cabin), pitch, delta)
	# Hear drops on the body even when parked outside. Bridges and tunnel
	# portals shelter the roof progressively while the pavement stays wet.
	var exposed := 1.0 - smoothstep(0.2, 0.9, enclosure)
	var drops := lerpf(0.112 - 0.048 * rush, 0.12 + 0.095 * rush, cabin)
	_level(roof, exposed * drops, 1.0 + 0.13 * rush, delta)


func _level(player: AudioStreamPlayer, value: float, pitch: float, delta: float) -> void:
	var current := player.volume_linear
	var tau := 0.025 if value > current else 0.10
	player.volume_linear = lerpf(current, value, 1.0 - exp(-delta / tau))
	player.pitch_scale = pitch
