class_name HapticsLink
extends Node

const TYPE_HAPTICS := 5
const RATE_HZ := 60.0
const PAYLOAD_SIZE := 92
const TUNING_PATH := "res://tuning/haptics.tres"
const ROWS := [
	["Haptics", "haptics", "master", 0.05, 0.0, 2.0],
	["Haptics", "haptics", "load_feel", 0.05, 0.0, 2.0],
	["Haptics", "haptics", "slip_feel", 0.05, 0.0, 2.0],
	["Haptics", "haptics", "bump_feel", 0.05, 0.0, 2.0],
	["Haptics", "haptics", "curb_feel", 0.05, 0.0, 2.0],
	["Haptics", "haptics", "engine_feel", 0.05, 0.0, 1.0],
]

var receiver: PhoneReceiver
var feedback: CarFeedback
var tuning: HapticsTuning

var _seq := 0
var _rng := RandomNumberGenerator.new()
var _accum := 0.0
var _seen := {}
var _buzz_left := 0.0


func _ready() -> void:
	process_physics_priority = 20
	if tuning == null:
		var saved := SavePath.read(TUNING_PATH)
		tuning = load(saved) if ResourceLoader.exists(saved) else HapticsTuning.new()


func _physics_process(delta: float) -> void:
	_accum += delta
	if _accum < 1.0 / RATE_HZ:
		return
	_accum = fmod(_accum, 1.0 / RATE_HZ)
	if receiver != null and feedback != null and receiver.local:
		_play_local(1.0 / RATE_HZ)
		return
	if receiver == null or feedback == null or not receiver.connected or receiver.peer_ip == "":
		return
	var f := feedback
	var m := tuning.master
	var p := PackedByteArray()
	p.resize(PAYLOAD_SIZE)
	_seq += 1
	p.encode_u32(0, _seq)
	p.encode_float(4, f.steer_weight * tuning.load_feel * m)
	p.encode_float(8, f.understeer * tuning.load_feel * m)
	p.encode_float(12, f.front_slip * tuning.slip_feel * m)
	p.encode_float(16, f.rear_slip * tuning.slip_feel * m)
	p.encode_float(20, f.wheelspin * tuning.slip_feel * m)
	p.encode_float(24, f.lock * tuning.slip_feel * m)
	var gravel_buzz := f.gravel * (1.0 - f.curb)
	p.encode_float(28, maxf(f.curb, gravel_buzz * 0.7) * tuning.curb_feel * m)
	p.encode_float(32, f.curb_hz if f.curb >= gravel_buzz * 0.7 else _gravel_hz())
	p.encode_float(36, maxf(f.grass, f.gravel) * tuning.curb_feel * m)
	p.encode_float(40, f.road_texture * tuning.bump_feel * m)
	p.encode_float(44, f.rpm_norm)
	p.encode_float(48, tuning.engine_feel * m * (0.25 + 0.75 * f.throttle) if f.speed_kmh > 0.5 or f.throttle > 0.05 else tuning.engine_feel * m * 0.15)
	p.encode_u32(52, f.bump_count)
	p.encode_float(56, f.bump * tuning.bump_feel * m)
	p.encode_u32(60, f.landing_count)
	p.encode_float(64, f.landing * tuning.bump_feel * m)
	p.encode_u32(68, f.shift_count)
	var flags := int(f.limiter) | int(f.abs_active) << 1 | int(f.tc_active) << 2 | int(f.airborne) << 3 | int(f.last_shift_up) << 4
	p.encode_u32(72, flags)
	p.encode_float(76, m)
	p.encode_u32(80, f.curb_hits)
	p.encode_u32(84, f.offtrack_count)
	p.encode_u32(88, f.rejoin_count)
	receiver.send_message(receiver.peer_ip, receiver.peer_port, TYPE_HAPTICS, p)


func _gravel_hz() -> float:
	return _rng.randf_range(38.0, 64.0)


func _play_local(step: float) -> void:
	if not OS.has_feature("mobile"):
		return
	var f := feedback
	var m := tuning.master
	if m <= 0.0:
		return
	var hits := {"bump": [f.bump_count, f.bump * tuning.bump_feel, 30], "landing": [f.landing_count, f.landing * tuning.bump_feel, 45], "shift": [f.shift_count, 0.45, 18], "curb": [f.curb_hits, 0.6 * tuning.curb_feel, 22], "offtrack": [f.offtrack_count, 0.7 * tuning.curb_feel, 40]}
	for key: String in hits:
		var h: Array = hits[key]
		var count := int(h[0])
		if count != int(_seen.get(key, count)):
			Input.vibrate_handheld(int(h[2]), clampf(float(h[1]) * m, 0.15, 1.0))
		_seen[key] = count
	var buzz := maxf(f.curb, maxf(f.gravel, f.grass) * 0.6) * tuning.curb_feel * m
	_buzz_left -= step
	if buzz > 0.15 and _buzz_left <= 0.0:
		Input.vibrate_handheld(24, clampf(buzz, 0.15, 0.8))
		_buzz_left = 0.07
