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
var _seen := [0, 0]
var _muted := [0, 0]
var _prev := {}
var _retry := 0.0
var _slip_slow := 0.0
var _slip_broken := false
var _curb_phase := 0.0
var _chatter_phase := 0.0
var _limiter_phase := 0.0
var _grass_timer := 0.0
var _next_grass := 0.1

static var _shared: NativeHaptics
static var _supported := -1


func _ready() -> void:
	process_physics_priority = 20
	if tuning == null:
		var saved := SavePath.read(TUNING_PATH)
		tuning = load(saved) if ResourceLoader.exists(saved) else HapticsTuning.new()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_DISABLED or what == NOTIFICATION_EXIT_TREE:
		_quiet()


func _physics_process(delta: float) -> void:
	if receiver != null and feedback != null and receiver.local:
		_tick_local(delta)
		return
	_accum += delta
	if _accum < 1.0 / RATE_HZ:
		return
	_accum = fmod(_accum, 1.0 / RATE_HZ)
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
	p.encode_u32(52, _felt(0, f.bump_count))
	p.encode_float(56, f.bump * tuning.bump_feel * m)
	p.encode_u32(60, _felt(1, f.landing_count))
	p.encode_float(64, f.landing * tuning.bump_feel * m)
	p.encode_u32(68, f.shift_count)
	var flags := int(f.limiter) | int(f.abs_active) << 1 | int(f.tc_active) << 2 | int(f.airborne) << 3 | int(f.last_shift_up) << 4
	p.encode_u32(72, flags)
	p.encode_float(76, m)
	p.encode_u32(80, f.curb_hits)
	p.encode_u32(84, f.offtrack_count)
	p.encode_u32(88, f.rejoin_count)
	receiver.send_message(receiver.peer_ip, receiver.peer_port, TYPE_HAPTICS, p)


# The phone plays a bump or landing whenever its count changes, at no less than a
# fixed strength. Leave out the ones that happen while they are tuned to 0.
func _felt(which: int, count: int) -> int:
	if tuning.bump_feel * tuning.master <= 0.0:
		_muted[which] += count - _seen[which]
	_seen[which] = count
	return count - _muted[which]


func _gravel_hz() -> float:
	return _rng.randf_range(38.0, 64.0)


static func native() -> NativeHaptics:
	if not OS.has_feature("mobile") or _supported == 0:
		return null
	if _shared == null:
		_shared = NativeHaptics.new()
		_supported = 1 if _shared.available() else 0
		if _supported == 0:
			return null
		_shared.start()
	return _shared


static func tap() -> void:
	var n := native()
	if n != null and (n.is_ready() or n.start()):
		n.transient(0.45, 0.8, 0.0)
	elif OS.has_feature("mobile"):
		Input.vibrate_handheld(10, 0.45)


func _quiet() -> void:
	var n := _shared
	if n != null and n.is_ready():
		n.set_continuous(0, 0.0, 0.0)
		n.set_continuous(1, 0.0, 0.0)


func frame() -> Dictionary:
	var f := feedback
	var m := tuning.master
	var gravel_buzz := f.gravel * (1.0 - f.curb)
	return {
		"load": f.steer_weight * tuning.load_feel * m,
		"understeer": f.understeer * tuning.load_feel * m,
		"front_slip": f.front_slip * tuning.slip_feel * m,
		"rear_slip": f.rear_slip * tuning.slip_feel * m,
		"wheelspin": f.wheelspin * tuning.slip_feel * m,
		"lock": f.lock * tuning.slip_feel * m,
		"curb": maxf(f.curb, gravel_buzz * 0.7) * tuning.curb_feel * m,
		"curb_hz": f.curb_hz if f.curb >= gravel_buzz * 0.7 else _gravel_hz(),
		"grass": maxf(f.grass, f.gravel) * tuning.curb_feel * m,
		"rpm": f.rpm_norm,
		"engine": tuning.engine_feel * m * (0.25 + 0.75 * f.throttle) if f.speed_kmh > 0.5 or f.throttle > 0.05 else tuning.engine_feel * m * 0.15,
		"bump_count": _felt(0, f.bump_count),
		"bump": f.bump * tuning.bump_feel * m,
		"landing_count": _felt(1, f.landing_count),
		"landing": f.landing * tuning.bump_feel * m,
		"shift_count": f.shift_count,
		"limiter": f.limiter,
		"abs": f.abs_active,
		"shift_up": f.last_shift_up,
		"master": m,
		"curb_hits": f.curb_hits,
		"offtrack_count": f.offtrack_count,
		"rejoin_count": f.rejoin_count,
	}


func _tick_local(dt: float) -> void:
	var n := native()
	if n == null:
		return
	if not n.is_ready():
		_retry -= dt
		if _retry > 0.0:
			return
		_retry = 1.0
		if not n.start():
			return
	tick_with(n, dt)


func tick_with(n: Object, dt: float) -> void:
	var f := frame()
	var m: float = f.master
	var load_hum: float = minf(0.22, f.load * 0.3) * (1.0 - 0.7 * minf(1.0, f.understeer))
	var engine_hum: float = f.engine * 0.15 * (0.3 + 0.7 * f.rpm)
	n.set_continuous(0, load_hum + engine_hum, -0.1)
	var slip: float = maxf(f.rear_slip, maxf(f.wheelspin, f.front_slip * 0.7))
	if slip > _slip_slow:
		_slip_slow += (slip - _slip_slow) * dt / 0.5
	else:
		_slip_slow = slip
	var onset: float = maxf(0.0, slip - _slip_slow)
	var rear: bool = maxf(f.rear_slip, f.wheelspin) >= f.front_slip * 0.7
	n.set_continuous(1, 0.1 * slip + 0.85 * onset, -0.05 if rear else -0.2)
	if not _slip_broken and slip > 0.25:
		_slip_broken = true
		n.transient(0.55 * m, 0.55, 0.0)
		n.transient(0.4 * m, 0.45, 0.045)
	elif _slip_broken and slip < 0.1:
		_slip_broken = false
		n.transient(0.3 * m, 0.3, 0.0)
	if f.curb > 0.02:
		_curb_phase += clampf(f.curb_hz / 4.0, 5.0, 16.0) * dt
		if _curb_phase >= 1.0:
			_curb_phase -= floorf(_curb_phase)
			n.transient(0.6 + 0.4 * minf(1.0, f.curb * 2.0), 0.9, 0.0)
	else:
		_curb_phase = 0.0
	if f.grass > 0.02:
		_grass_timer += dt
		if _grass_timer >= _next_grass:
			_grass_timer = 0.0
			_next_grass = _rng.randf_range(0.07, 0.15)
			n.transient((0.3 + 0.4 * minf(1.0, f.grass * 2.0)) * _rng.randf_range(0.7, 1.0), _rng.randf_range(0.2, 0.35), 0.0)
	else:
		_grass_timer = 0.0
	if f.lock > 0.15 or f.abs:
		_chatter_phase += 14.0 * dt
		if _chatter_phase >= 1.0:
			_chatter_phase -= floorf(_chatter_phase)
			n.transient(0.4 * m if f.abs else 0.3 + 0.3 * f.lock, 0.65, 0.0)
	else:
		_chatter_phase = 0.0
	if f.limiter:
		_limiter_phase += 12.0 * dt
		if _limiter_phase >= 1.0:
			_limiter_phase -= floorf(_limiter_phase)
			n.transient(0.3 * m, 0.95, 0.0)
	else:
		_limiter_phase = 0.0
	if not _prev.is_empty():
		var p := _prev
		if f.curb_hits != p.curb_hits:
			n.transient(1.0 * m, 0.95, 0.0)
			n.transient(0.7 * m, 0.9, 0.03)
		if f.offtrack_count != p.offtrack_count:
			n.transient(1.0 * m, 0.8, 0.0)
			n.transient(0.85 * m, 0.6, 0.06)
		if f.rejoin_count != p.rejoin_count:
			n.transient(0.7 * m, 0.85, 0.0)
		if f.bump_count != p.bump_count:
			n.transient(0.25 + 0.75 * f.bump, 0.45, 0.0)
		if f.landing_count != p.landing_count:
			n.thud(0.4 + 0.6 * f.landing, 0.12 + f.landing * 0.1)
		if f.shift_count != p.shift_count:
			if f.shift_up:
				n.transient(0.7 * m, 1.0, 0.0)
			else:
				n.transient(0.5 * m, 0.6, 0.0)
				n.transient(0.4 * m, 0.5, 0.07)
	_prev = f
