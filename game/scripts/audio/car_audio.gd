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
	["Engine sound", "audio", "cylinders", 1.0, 3.0, 12.0],
	["Engine sound", "audio", "engine_burble", 0.05, 0.0, 1.0],
	["Engine sound", "audio", "exhaust_tone", 0.05, 0.6, 1.6],
	["Engine sound", "audio", "engine_rasp", 0.05, 0.0, 1.0],
	["Engine sound", "audio", "intake_roar", 0.05, 0.0, 1.5],
	["Engine sound", "audio", "overrun_crackle", 0.05, 0.0, 1.5],
]
const BUSES := [
	["Car", "Master"], ["Engine", "Car"], ["Tires", "Car"], ["Ambience", "Car"], ["Impacts", "Car"],
	["TiresL", "Tires"], ["TiresR", "Tires"], ["Surface", "Tires"],
]
const SIDE_PAN := 0.5
const EVENT_BUSES := ["Engine", "Tires", "Impacts"]
const RERENDER_DELAY := 0.5

var car: Car
var feedback: CarFeedback
var tuning: AudioTuning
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
var _volumes := PackedFloat32Array([-1.0, -1.0, -1.0, -1.0, -1.0, -1.0])
var _engine_params := {}
var _pending: AudioBank
var _change_timer := 0.0


func _ready() -> void:
	process_physics_priority = 15
	if tuning == null:
		tuning = load(TUNING_PATH) if ResourceLoader.exists(TUNING_PATH) else AudioTuning.new()
	director = AudioDirector.new()
	director.tuning = tuning
	if car != null and car.tuning != null:
		director.redline = car.tuning.redline_rpm
	_engine_params = _params()
	bank = AudioBank.new()
	bank.keep_float = offline
	bank.start(_engine_params, true)
	if offline:
		bank.finish()
		director.set_anchors(bank)
		ready_to_play = true
		return
	_setup_buses()
	_last_gain.resize(AudioDirector.COUNT)
	_last_pitch.resize(AudioDirector.COUNT)
	_last_gain.fill(-1.0)


func _exit_tree() -> void:
	if bank != null:
		bank.finish()
	if _pending != null:
		_pending.finish()
	if offline:
		return
	for i in range(BUSES.size() - 1, -1, -1):
		var index := AudioServer.get_bus_index(BUSES[i][0])
		if index > 0:
			AudioServer.remove_bus(index)


func _params() -> Dictionary:
	var idle := 900.0
	var redline := 7200.0
	if car != null and car.tuning != null:
		idle = car.tuning.idle_rpm
		redline = car.tuning.redline_rpm
	return AudioBank.engine_params(tuning, idle, redline)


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


func _stream(clip_name: String) -> AudioStreamWAV:
	if not _streams.has(clip_name):
		_streams[clip_name] = bank.clips[clip_name].to_stream()
	return _streams[clip_name]


func _start_players() -> void:
	director.set_anchors(bank)
	for clip_name in bank.clips:
		_stream(clip_name)
	for i in AudioDirector.COUNT:
		var player := AudioStreamPlayer.new()
		player.stream = _stream(director.clip_names[i])
		player.bus = director.bus_names[i]
		player.volume_linear = 0.0
		add_child(player)
		_players.append(player)
	for bus in EVENT_BUSES:
		var player := AudioStreamPlayer.new()
		var poly := AudioStreamPolyphonic.new()
		poly.polyphony = 12
		player.stream = poly
		player.bus = bus
		add_child(player)
		player.play()
		_event_playbacks[bus] = player.get_stream_playback()
	for i in AudioDirector.COUNT:
		var clip: AudioClip = bank.clips[director.clip_names[i]]
		_players[i].play(director.offsets[i] * clip.frames / clip.rate)
	ready_to_play = true


func _swap_engine() -> void:
	for clip_name in _pending.clips:
		bank.clips[clip_name] = _pending.clips[clip_name]
		_streams.erase(clip_name)
	_pending = null
	director.set_anchors(bank)
	for i in range(AudioDirector.ENG_ON, AudioDirector.ENG_LIM + 1):
		_players[i].stream = _stream(director.clip_names[i])
	for i in range(AudioDirector.ENG_ON, AudioDirector.ENG_LIM + 1):
		_players[i].play()
	_last_pitch.fill(0.0)


func _physics_process(delta: float) -> void:
	if feedback == null or not ready_to_play:
		return
	var t0 := Time.get_ticks_usec()
	var first := director.events.size()
	director.step(feedback, car, delta)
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
	var hood_target := 1.0 if camera != null and camera.mode == 2 else 0.0
	director.hood = move_toward(director.hood, hood_target, delta * 4.0)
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
	_set_volume(0, "Car", t.volume)
	_set_volume(1, "Engine", t.engine_volume)
	_set_volume(2, "Tires", t.tire_volume)
	_set_volume(3, "Ambience", t.wind_road_volume)
	_set_volume(4, "Impacts", t.impact_volume)
	if _volumes[5] != t.reverb:
		_volumes[5] = t.reverb
		_reverb.wet = t.reverb
	if _pending != null:
		if _pending.poll():
			_swap_engine()
		return
	var params := _params()
	if params == _engine_params:
		_change_timer = 0.0
		return
	_change_timer += delta
	if _change_timer >= RERENDER_DELAY:
		_change_timer = 0.0
		_engine_params = params
		_pending = AudioBank.new()
		_pending.start(params, false)


func _set_volume(slot: int, bus: String, value: float) -> void:
	if _volumes[slot] == value:
		return
	_volumes[slot] = value
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus), linear_to_db(maxf(value, 0.0001)))
