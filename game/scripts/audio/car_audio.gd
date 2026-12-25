class_name CarAudio
extends Node

const TUNING_PATH := "res://tuning/audio.tres"
const ROWS := [
	["Sound", "audio", "volume", 0.05, 0.0, 2.0],
	["Sound", "audio", "engine_volume", 0.05, 0.0, 2.0],
	["Sound", "audio", "tire_volume", 0.05, 0.0, 2.0],
	["Sound", "audio", "wind_road_volume", 0.05, 0.0, 2.0],
	["Sound", "audio", "impact_volume", 0.05, 0.0, 2.0],
	["Sound", "audio", "slide_ducking", 0.05, 0.0, 0.8],
	["Sound", "audio", "reverb", 0.01, 0.0, 0.3],
	["Sound", "audio", "opponent_volume", 0.05, 0.0, 2.0],
]
const ENGINE_ROWS := [
	["Engine sound", "engine", "cylinders", 1.0, 3.0, 12.0],
	["Engine sound", "engine", "flat", 1.0, 0.0, 1.0],
	["Engine sound", "engine", "engine_burble", 0.05, 0.0, 1.0],
	["Engine sound", "engine", "exhaust_tone", 0.05, 0.6, 1.6],
	["Engine sound", "engine", "engine_rasp", 0.05, 0.0, 1.0],
	["Engine sound", "engine", "intake_roar", 0.05, 0.0, 1.5],
	["Engine sound", "engine", "overrun_crackle", 0.05, 0.0, 1.5],
	["Engine sound", "engine", "scream", 0.05, 0.0, 1.0],
	["Electric sound", "engine", "motor_whine", 0.05, 0.0, 2.0],
	["Electric sound", "engine", "gear_rush", 0.05, 0.0, 2.0],
	["Electric sound", "engine", "inverter_sing", 0.05, 0.0, 2.0],
	["Electric sound", "engine", "fan_hum", 0.05, 0.0, 2.0],
]
const BUSES := [
	["Car", "Master"], ["Own", "Car"], ["Engine", "Own"], ["Tires", "Own"], ["Ambience", "Own"], ["Impacts", "Own"],
	["TiresL", "Tires"], ["TiresR", "Tires"], ["Surface", "Tires"], ["Opponents", "Car"],
]
const MAX_LISTENER_SPEED := 120.0
const OWN_REF_DISTANCE := 6.0
const OWN_PAN_OUTSIDE := 0.7
const OWN_PAN_INSIDE := 0.45
const OWN_FRONT_CUTOFF := 3500.0
const OWN_OPEN_CUTOFF := 20000.0
const SIDE_PAN := 0.5
const EVENT_BUSES := ["Engine", "Tires", "Impacts"]
const RERENDER_DELAY := 0.5
## Height of a car's engine and tyres (the sound sources) above the road, and the nearest
## they count as being to the listener: a car's noise comes from all over it (exhaust,
## four tyres), so even from the driver's seat it is a couple of metres away on average.
const SOURCE_HEIGHT := 0.45
const SOURCE_SPREAD := 2.0
## The cockpit hears the cabin's muffled engine, but a tunnel sends back the car's outside
## noise, which comes in through the glass: in-car recordings lift 2-4 kHz by 5-8 dB.
const COCKPIT_WET := 2.2
## Where the tunnel listener sits along the track: at the car's nose, plus how far the car
## goes in this long. The chase camera trails the car by several metres and audio reaches
## the speakers a few blocks late, so a fast car was well inside before the echo began.
const LISTENER_LEAD := 0.06
## Fades for pausing and rewinding. The players keep running under a muted Car bus: when
## the tree paused them, every voice stopped and restarted mid-waveform (pops), and a
## paused playback could fail to come back.
const PAUSE_FADE_OUT := 0.08
const PAUSE_FADE_IN := 0.15


## Sets the Car bus: the tuned master volume, faded out while the tree is paused. It runs
## while paused, which CarAudio can't.
class PauseGate extends Node:
	var level := 1.0
	var volume := 1.0:
		set(value):
			if volume != value:
				volume = value
				_apply()

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_apply()

	func _process(delta: float) -> void:
		var target := 0.0 if get_tree().paused else 1.0
		if level == target:
			return
		level = move_toward(level, target, delta / (PAUSE_FADE_OUT if target < level else PAUSE_FADE_IN))
		_apply()

	func _apply() -> void:
		var bus := AudioServer.get_bus_index("Car")
		if bus > 0:
			AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(level * level * volume, 0.0001)))

var car: Car
var subject: Car
var race: RaceDirector
## Everyone at this computer, whose cars are heard outside a race too.
var players: LocalPlayers
var feedback: CarFeedback
var tuning: AudioTuning
var engine: EngineSound
var director: AudioDirector
var bank: AudioBank
var timeline: AudioTimeline
var offline := false
var ready_to_play := false
var frame_usec := 0.0
var frame_usec_max := 0.0
var physics_usec := 0.0
var frame_count := 0
var slow_frames := 0

var _players: Array[AudioStreamPlayer] = []
var _streams := {}
var _event_playbacks := {}
var _last_gain := PackedFloat32Array()
var _last_pitch := PackedFloat32Array()
var _surface_panner: AudioEffectPanner
var _reverb: AudioEffectReverb
var _tire_filter: AudioEffectLowPassFilter
var _volumes := PackedFloat32Array([-1.0, -1.0, -1.0, -1.0, -1.0])
var _pause_gate: PauseGate
var _engine_params := {}
var _pending: AudioBank
var _change_timer := 0.0
var _engine_def: CarDefinition
var _mixer: NativeSpatialMixer
var _opponent_player: AudioStreamPlayer
var _engine_synth: NativeEngineSynth
var _engine_player: AudioStreamPlayer
var _had_jets := false
var _listener_prev := Vector3.ZERO
var _listener_velocity := Vector3.ZERO
var _listener_valid := false
var _subject_feedback: CarFeedback
var _own_panner: AudioEffectPanner
var _own_filter: AudioEffectLowPassFilter
var _own_gain := 1.0
## Tunnels and bridges (drawn tracks only; nothing is added on the built-in circuit).
var acoustics: TunnelAcoustics
var tunnel_own: NativeTunnelEffect
var tunnel_opponents: NativeTunnelEffect
## The listener's enclosure (0 in the open), and the enclosure of the opponent the
## Opponents bus is tuned to, weighted by its share of what is heard of the opponents.
var enclosure := 0.0
var opponent_enclosure := 0.0
var _acoustics_track: RaceTrack
var _subject_index := -1
var _listener_height := 2.0
var _tunnel_open := true
var _opponents_open := true


func _ready() -> void:
	process_physics_priority = 15
	subject = car
	if tuning == null:
		var saved := SavePath.read(TUNING_PATH)
		tuning = load(saved) if ResourceLoader.exists(saved) else AudioTuning.new()
	_resolve_engine()
	director = AudioDirector.new()
	director.tuning = tuning
	director.engine = engine
	if car != null and car.tuning != null:
		director.redline = car.tuning.redline_rpm
	_engine_params = _params()
	bank = AudioBank.new()
	bank.keep_float = offline
	bank.start(_engine_params, true)
	if offline:
		bank.finish()
		ready_to_play = true
		return
	_setup_buses()
	_engine_synth = NativeEngineSynth.new()
	_engine_synth.use_mix_rate()
	_engine_synth.configure_async(_engine_params)
	_mixer = NativeSpatialMixer.new()
	_mixer.use_mix_rate()
	_mixer.configure_engine_async(_engine_params)
	_last_gain.resize(AudioDirector.COUNT)
	_last_pitch.resize(AudioDirector.COUNT)
	_last_gain.fill(-1.0)


func _exit_tree() -> void:
	for player in [_engine_player, _opponent_player]:
		if player != null:
			player.stop()
	if bank != null:
		bank.cancel()
	if _pending != null:
		_pending.cancel()
	if offline:
		return
	for i in range(BUSES.size() - 1, -1, -1):
		var index := AudioServer.get_bus_index(BUSES[i][0])
		if index > 0:
			AudioServer.remove_bus(index)


func _resolve_engine() -> bool:
	var heard := subject if subject != null else car
	var def: CarDefinition = heard.definition if heard != null else null
	if engine != null and def == _engine_def:
		return false
	_engine_def = def
	engine = def.load_engine_sound() if def != null else EngineSound.new()
	if director != null:
		director.engine = engine
	return true


func _params() -> Dictionary:
	var idle := 900.0
	var redline := 7200.0
	var heard := subject if subject != null else car
	if heard != null and heard.tuning != null:
		idle = heard.tuning.idle_rpm
		redline = heard.tuning.redline_rpm
	return AudioBank.engine_params(engine, idle, redline)


func _setup_buses() -> void:
	for entry in BUSES:
		var index := AudioServer.get_bus_index(entry[0])
		if index < 0:
			index = AudioServer.bus_count
			AudioServer.add_bus(index)
			AudioServer.set_bus_name(index, entry[0])
		AudioServer.set_bus_send(index, entry[1])
		while AudioServer.get_bus_effect_count(index) > 0:
			AudioServer.remove_bus_effect(index, 0)
	var compressor := AudioEffectCompressor.new()
	compressor.threshold = -14.0
	compressor.ratio = 2.5
	compressor.attack_us = 15000.0
	compressor.release_ms = 180.0
	compressor.gain = 1.0
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.pre_gain_db = 0.0
	limiter.release = 0.1
	var car_bus := AudioServer.get_bus_index("Car")
	AudioServer.add_bus_effect(car_bus, compressor)
	AudioServer.add_bus_effect(car_bus, limiter)
	_own_panner = AudioEffectPanner.new()
	_own_filter = AudioEffectLowPassFilter.new()
	_own_filter.cutoff_hz = OWN_OPEN_CUTOFF
	_own_filter.resonance = 0.5
	var own_bus := AudioServer.get_bus_index("Own")
	AudioServer.add_bus_effect(own_bus, _own_panner)
	AudioServer.add_bus_effect(own_bus, _own_filter)
	_reverb = AudioEffectReverb.new()
	_reverb.room_size = 0.3
	_reverb.damping = 0.7
	_reverb.spread = 1.0
	_reverb.hipass = 0.3
	_reverb.predelay_msec = 25.0
	_reverb.predelay_feedback = 0.0
	_reverb.dry = 1.0
	_reverb.wet = tuning.reverb
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Engine"), _reverb)
	_tire_filter = AudioEffectLowPassFilter.new()
	_tire_filter.cutoff_hz = AudioDirector.TIRE_BRIGHT_HZ
	_tire_filter.resonance = 0.5
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Tires"), _tire_filter)
	var left := AudioEffectPanner.new()
	left.pan = -SIDE_PAN
	AudioServer.add_bus_effect(AudioServer.get_bus_index("TiresL"), left)
	var right := AudioEffectPanner.new()
	right.pan = SIDE_PAN
	AudioServer.add_bus_effect(AudioServer.get_bus_index("TiresR"), right)
	_surface_panner = AudioEffectPanner.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Surface"), _surface_panner)
	var outdoor := AudioEffectReverb.new()
	outdoor.room_size = 0.6
	outdoor.damping = 0.5
	outdoor.spread = 1.0
	outdoor.hipass = 0.2
	outdoor.predelay_msec = 40.0
	outdoor.predelay_feedback = 0.15
	outdoor.dry = 1.0
	outdoor.wet = 0.08
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Opponents"), outdoor)


func _stream(clip_name: String) -> AudioStreamWAV:
	if not _streams.has(clip_name):
		_streams[clip_name] = bank.clips[clip_name].to_stream()
	return _streams[clip_name]


## A player that keeps running while the tree is paused (see PAUSE_FADE_OUT).
func _add_player(stream: AudioStream, bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = bus
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	return player


func _start_players() -> void:
	for clip_name in bank.clips:
		_stream(clip_name)
	for i in AudioDirector.COUNT:
		var player := _add_player(_stream(director.clip_names[i]), director.bus_names[i])
		player.volume_linear = 0.0
		_players.append(player)
	for bus in EVENT_BUSES:
		var poly := AudioStreamPolyphonic.new()
		poly.polyphony = 12
		var player := _add_player(poly, bus)
		player.play()
		_event_playbacks[bus] = player.get_stream_playback()
	for i in AudioDirector.COUNT:
		var clip: AudioClip = bank.clips[director.clip_names[i]]
		_players[i].play(director.offsets[i] * clip.frames / clip.rate)
	_engine_player = _add_player(_engine_synth, "Engine")
	_engine_player.play()
	_start_opponents()
	_pause_gate = PauseGate.new()
	_pause_gate.volume = tuning.volume
	add_child(_pause_gate)
	ready_to_play = true


func _start_opponents() -> void:
	for slot in 2:
		var clip: AudioClip = bank.clips.get(["tire_squeal", "road"][slot])
		if clip != null:
			_mixer.set_clip(slot, clip.bytes, clip.rate, clip.stereo)
	_opponent_player = _add_player(_mixer, "Opponents")
	_opponent_player.play()


func _update_opponents(delta: float) -> void:
	_mixer.set_volume(tuning.opponent_volume)
	var camera := get_viewport().get_camera_3d()
	var others: Array[Car] = []
	var indices := PackedInt32Array()
	if race != null and camera != null:
		for c in race.competitors:
			if c.car != subject and is_instance_valid(c.car):
				others.append(c.car)
				indices.append(c.idx)
	if players != null and camera != null:
		for p in players.playing():
			if p.car != subject and not others.has(p.car):
				others.append(p.car)
				indices.append(p.track_index)
	if camera != null:
		var pos := camera.global_position
		if _listener_valid and delta > 0.0:
			var v := (pos - _listener_prev) / delta
			if v.length() > MAX_LISTENER_SPEED:
				v = _listener_velocity
			_listener_velocity = _listener_velocity.lerp(v, 1.0 - exp(-delta / 0.05))
		_listener_prev = pos
		_listener_valid = true
	_mixer.set_voice_count(others.size())
	var loudest := -1
	var loudest_value := 0.0
	var loudest_distance := 0.0
	var energy := 0.0
	var enclosures := PackedFloat32Array()
	var distances := PackedFloat32Array()
	if camera != null:
		var inv := camera.global_transform.affine_inverse()
		var basis_inv := camera.global_transform.basis.inverse()
		for i in others.size():
			var other := others[i]
			var source := other.global_transform * Vector3(0, SOURCE_HEIGHT, other.tuning.wheelbase * 0.5)
			var rel := basis_inv * (other.linear_velocity - _listener_velocity)
			var local := inv * source
			# Everyone at a split screen hears their own car from their own camera.
			var own := players.player_of(other) if players != null and players.splitting() else null
			if own != null:
				local = own.camera.global_transform.affine_inverse() * source
				rel = Vector3.ZERO
			_mixer.set_voice(i, local, rel, other.engine_rpm, other.engine_load, other.input_throttle, other.limiter, _squeal(other), absf(other.speed), other.visible)
			if acoustics != null:
				var distance := maxf(local.length(), 1.0)
				distances.append(distance)
				enclosures.append(acoustics.enclosure(indices[i]) if other.visible and indices[i] >= 0 else 0.0)
				if other.visible:
					energy += 1.0 / (distance * distance)
	# The Opponents bus has one tunnel effect: give it the enclosed opponent that makes up
	# most of what is heard of them, scaled by that share.
	for i in enclosures.size():
		var value := enclosures[i] / (distances[i] * distances[i] * maxf(energy, 1e-6))
		if value > loudest_value:
			loudest_value = value
			loudest = i
			loudest_distance = distances[i]
	_place_opponents(loudest, indices[loudest] if loudest >= 0 else -1, loudest_value, loudest_distance)


func _follow_subject() -> Car:
	var camera := get_viewport().get_camera_3d() as ChaseCamera
	var next: Car = car
	if camera != null and camera.target is Car and is_instance_valid(camera.target):
		next = camera.target
	if next == subject:
		return subject
	subject = next
	if _subject_feedback != null:
		_subject_feedback.queue_free()
		_subject_feedback = null
	if subject != car:
		_subject_feedback = CarFeedback.new()
		_subject_feedback.name = "SubjectFeedback"
		_subject_feedback.car = subject
		add_child(_subject_feedback)
	director.resync()
	return subject


func _update_own(camera: ChaseCamera, delta: float) -> void:
	if camera == null or not is_instance_valid(subject):
		return
	var inside := camera.is_inside()
	var xf := subject.global_transform
	var engine_at := xf * Vector3(0, SOURCE_HEIGHT, subject.tuning.wheelbase * 0.5)
	var local := camera.global_transform.affine_inverse() * engine_at
	var azimuth := atan2(local.x, -local.z)
	var pan := clampf(sin(azimuth) * (OWN_PAN_INSIDE if inside else OWN_PAN_OUTSIDE), -1.0, 1.0)
	var cutoff := OWN_OPEN_CUTOFF
	var gain := 1.0
	var mode := camera.mode if not camera.orbiting else ChaseCamera.CHASE
	if not inside and mode != ChaseCamera.HOOD and mode != ChaseCamera.BUMPER:
		var to_camera := camera.global_position - engine_at
		var facing := xf.basis.z.normalized().dot(to_camera.normalized())
		cutoff = lerpf(OWN_FRONT_CUTOFF, OWN_OPEN_CUTOFF, pow(clampf((facing + 1.0) * 0.5, 0.0, 1.0), 0.5))
		gain = clampf(OWN_REF_DISTANCE / maxf(to_camera.length(), 0.5), 0.2, 1.4) * lerpf(0.75, 1.0, clampf((facing + 1.0) * 0.5, 0.0, 1.0))
	var k := 1.0 - exp(-delta / 0.08)
	_own_panner.pan = lerpf(_own_panner.pan, pan, k)
	_own_filter.cutoff_hz = lerpf(_own_filter.cutoff_hz, cutoff, k)
	_own_gain = lerpf(_own_gain, gain, k)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Own"), linear_to_db(maxf(_own_gain, 0.0001)))


## Finds the tunnels and bridges of the track the car is on, and puts the tunnel effect
## on the buses the first time a track has any.
func _resolve_acoustics() -> void:
	var t: RaceTrack = car.track if car != null else null
	if t == _acoustics_track:
		return
	_acoustics_track = t
	acoustics = TunnelAcoustics.for_track(t)
	_subject_index = -1
	if acoustics == null:
		if tunnel_own != null:
			tunnel_own.open_air()
			tunnel_opponents.open_air()
		return
	if tunnel_own == null:
		# The listener's tunnel goes on the Car bus after the compressor, which would
		# otherwise pull the level back down: real tunnels make cars louder. Everything
		# the listener hears is in it, opponents included. The Opponents bus only adds the
		# tunnel an opponent is in while the listener is out in the open.
		tunnel_own = NativeTunnelEffect.new()
		tunnel_opponents = NativeTunnelEffect.new()
		var car_bus := AudioServer.get_bus_index("Car")
		AudioServer.add_bus_effect(car_bus, tunnel_own, AudioServer.get_bus_effect_count(car_bus) - 1)
		AudioServer.add_bus_effect(AudioServer.get_bus_index("Opponents"), tunnel_opponents)


## Puts the listener in the tunnel or under the bridge it is nearest. Along the track it
## is at the followed car's nose (see LISTENER_LEAD); across and above, at the camera.
func _update_tunnel(camera: ChaseCamera) -> void:
	_resolve_acoustics()
	enclosure = 0.0
	if acoustics == null or camera == null or not is_instance_valid(subject):
		return
	var t := acoustics.track
	_subject_index = t.nearest(subject.global_position, _subject_index)
	var i := _subject_index
	var forward := t.tangents[i].normalized()
	var side := forward.cross(Vector3.UP).normalized()
	var ahead := (subject.global_position - t.points[i]).dot(forward) + subject.tuning.wheelbase * 0.5
	ahead += maxf(subject.linear_velocity.dot(forward), 0.0) * LISTENER_LEAD
	var at := acoustics.locate(i, ahead)
	if at[0] < 0:
		if not _tunnel_open:
			_tunnel_open = true
			tunnel_own.open_air()
		return
	_tunnel_open = false
	var lateral := (camera.global_position - t.points[i]).dot(side)
	_listener_height = clampf(camera.global_position.y - t.points[i].y, 0.5, 6.0)
	var engine_at := subject.global_transform * Vector3(0, SOURCE_HEIGHT, subject.tuning.wheelbase * 0.5)
	var source_distance := maxf((camera.global_position - engine_at).length(), SOURCE_SPREAD)
	var cabin := camera.is_inside()
	enclosure = tunnel_own.place(acoustics.fields[at[0]], at[1], lateral, source_distance, _listener_height, SOURCE_HEIGHT, 1.0, COCKPIT_WET if cabin else 1.0)


## While the listener is in the open (or less enclosed than the loudest opponent), the
## Opponents bus hears the tunnel that opponent is in: amplified and ringing, from the
## portal. Inside, the listener's own tunnel on the Car bus covers the opponents too.
func _place_opponents(loudest: int, index: int, value: float, distance: float) -> void:
	opponent_enclosure = value
	if acoustics == null:
		return
	if loudest >= 0 and value > enclosure:
		var at := acoustics.locate(index)
		if at[0] >= 0:
			_opponents_open = false
			var share := value / maxf(NativeTunnelEffect.enclosure(acoustics.fields[at[0]], at[1]), 1e-3)
			tunnel_opponents.place(acoustics.fields[at[0]], at[1], 0.0, clampf(distance, SOURCE_SPREAD, 80.0), _listener_height, SOURCE_HEIGHT, share * (1.0 - enclosure), 1.0)
			return
	if not _opponents_open:
		_opponents_open = true
		tunnel_opponents.open_air()


func _squeal(other: Car) -> float:
	var worst := 0.0
	for w: Car.Wheel in other.wheels:
		if w.grounded and w.surface_kind == 0:
			worst = maxf(worst, clampf((w.grip_usage - 0.9) / 0.6, 0.0, 1.0))
	return maxf(worst, clampf((absf(other.body_slip) - 0.08) / 0.25, 0.0, 1.0))


func _swap_engine() -> void:
	for clip_name in _pending.clips:
		bank.clips[clip_name] = _pending.clips[clip_name]
		_streams.erase(clip_name)
	_pending = null


func _physics_process(delta: float) -> void:
	if feedback == null or not ready_to_play:
		return
	var t0 := Time.get_ticks_usec()
	var first := director.events.size()
	var heard := _follow_subject()
	# Include one empty frame on cutoff, reset or a change of watched car.
	if not offline and (_had_jets or not heard._jet_forces.is_empty()):
		_engine_synth.set_jets(heard._jet_forces)
		_had_jets = not heard._jet_forces.is_empty()
	director.step(_subject_feedback if heard != car and _subject_feedback != null else feedback, heard, delta)
	if timeline != null:
		timeline.push(director, first)
	if offline:
		director.events.clear()
	physics_usec += (Time.get_ticks_usec() - t0 - physics_usec) * 0.02


func _process(delta: float) -> void:
	if offline:
		return
	var t0 := Time.get_ticks_usec()
	if not ready_to_play:
		if bank.poll():
			_start_players()
		return
	_watch_tuning(delta)
	var camera := get_viewport().get_camera_3d() as ChaseCamera
	var view := camera.mode if camera != null and not camera.orbiting else ChaseCamera.CHASE
	director.hood = move_toward(director.hood, float(view == ChaseCamera.HOOD), delta * 4.0)
	director.cabin = move_toward(director.cabin, float(view == ChaseCamera.COCKPIT), delta * 4.0)
	director.bumper = move_toward(director.bumper, float(view == ChaseCamera.BUMPER), delta * 4.0)
	var gain := director.gain
	var pitch := director.pitch
	for i in AudioDirector.COUNT:
		var g := gain[i]
		if absf(g - _last_gain[i]) > 0.0004 or (g < 0.0004) != (_last_gain[i] < 0.0004):
			_last_gain[i] = g
			_players[i].volume_linear = g if g >= 0.0004 else 0.0
		var p := maxf(pitch[i], 0.02)
		if absf(p - _last_pitch[i]) > 0.0002 * p:
			_last_pitch[i] = p
			_players[i].pitch_scale = p
	_surface_panner.pan = director.surface_pan
	_engine_synth.set_control(director.rpm, director.load_mix, director.engine_throttle, director.limit, director.engine_gain, maxf(director.hood, 0.45 * director.bumper), director.cabin)
	var model := subject.model() if is_instance_valid(subject) else null
	_engine_synth.set_fans(model.actuators.fan_level() if model != null else 1.0)
	_update_own(camera, delta)
	_update_tunnel(camera)
	_update_opponents(delta)
	if absf(_tire_filter.cutoff_hz - director.tire_cutoff) > 20.0:
		_tire_filter.cutoff_hz = director.tire_cutoff
	for e in director.events:
		var playback: AudioStreamPlaybackPolyphonic = _event_playbacks.get(e[3])
		if playback != null:
			playback.play_stream(_stream(e[0]), 0.0, linear_to_db(maxf(e[1], 0.001)), e[2])
	director.events.clear()
	var took := float(Time.get_ticks_usec() - t0)
	frame_usec += (took - frame_usec) * 0.02
	frame_usec_max = maxf(frame_usec_max, took)
	frame_count += 1
	if took > 1000.0:
		slow_frames += 1


func _watch_tuning(delta: float) -> void:
	var t := tuning
	var heard := subject if subject != null else car
	if heard != null and heard.tuning != null:
		director.redline = heard.tuning.redline_rpm
	_pause_gate.volume = t.volume
	_set_volume(0, "Engine", t.engine_volume)
	_set_volume(1, "Tires", t.tire_volume)
	_set_volume(2, "Ambience", t.wind_road_volume)
	_set_volume(3, "Impacts", t.impact_volume)
	if _volumes[4] != t.reverb:
		_volumes[4] = t.reverb
		_reverb.wet = t.reverb
	if _pending != null:
		if _pending.poll():
			_swap_engine()
		return
	if _resolve_engine():
		_change_timer = RERENDER_DELAY
	var params := _params()
	if params == _engine_params:
		_change_timer = 0.0
		return
	_change_timer += delta
	if _change_timer >= RERENDER_DELAY:
		_change_timer = 0.0
		var pops: bool = params["tone"] != _engine_params["tone"]
		_engine_params = params
		_engine_synth.configure_async(params)
		_mixer.configure_engine_async(params)
		if pops:
			_pending = AudioBank.new()
			_pending.start(params, false)


func _set_volume(slot: int, bus: String, value: float) -> void:
	if _volumes[slot] == value:
		return
	_volumes[slot] = value
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus), linear_to_db(maxf(value, 0.0001)))
