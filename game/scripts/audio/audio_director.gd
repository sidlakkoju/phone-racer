class_name AudioDirector
extends RefCounted

const ENG_ON := 0
const ENG_OFF := 8
const ENG_LIM := 16
const SCRUB_L := 17
const SCRUB_R := 18
const SQUEAL_L := 19
const SQUEAL_R := 20
const SKID := 21
const SPIN := 22
const HISS := 23
const GRASS := 24
const CURB := 25
const WIND_LOW := 28
const WIND_HIGH := 29
const ROAD := 30
const COUNT := 31

const ENGINE_LEVEL := 0.85
const SCRUB_LEVEL := 0.48
const SQUEAL_LEVEL := 0.5
const SKID_LEVEL := 0.65
const SPIN_LEVEL := 0.55
const HISS_LEVEL := 0.45
const GRASS_LEVEL := 0.7
const CURB_LEVEL := 0.8
const WIND_LOW_LEVEL := 0.8
const WIND_HIGH_LEVEL := 0.6
const ROAD_LEVEL := 0.6
const SLIDE_SUSTAIN := 0.32
const GRIP_BREAK := 0.25
const GRIP_RETURN := 0.1
const TIRE_BRIGHT_HZ := 7000.0
const TIRE_DARK_HZ := 2300.0

var tuning: AudioTuning
var engine: EngineSound
var clip_names: PackedStringArray = []
var bus_names: PackedStringArray = []
var offsets := PackedFloat32Array()
var gain := PackedFloat32Array()
var pitch := PackedFloat32Array()
var events: Array = []
var surface_pan := 0.0
var tire_cutoff := 7000.0
var hood := 0.0
var anchors := PackedFloat32Array()
var limiter_anchor := 7200.0
var redline := 7200.0

var rpm := 900.0
var load_mix := 0.0
var limit := 0.0
var slide := 0.0
var heat := 0.0

var _time := 0.0
var _blip := 0.0
var _pop_timer := -1.0
var _pop_gain := 0.0
var _air := 0.0
var _scrub_avg := 0.0
var _squeal_avg := 0.0
var _spin_avg := 0.0
var _sliding := false
var _slip_prev := 0.0
var _slide_time := 0.0
var _hold := 0.0
var _edge_cooldown := 0.0
var _synced := false
var _shift_count := 0
var _bump_count := 0
var _landing_count := 0
var _curb_hits := 0
var _offtrack_count := 0
var _rejoin_count := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 4242
	for i in EngineSynth.ANCHORS:
		_add("eng_on_%d" % i, "Engine", 0.0)
	for i in EngineSynth.ANCHORS:
		_add("eng_off_%d" % i, "Engine", 0.0)
	_add("eng_lim", "Engine", 0.0)
	_add("tire_scrub", "TiresL", 0.0)
	_add("tire_scrub", "TiresR", 0.43)
	_add("tire_squeal", "TiresL", 0.0)
	_add("tire_squeal", "TiresR", 0.57)
	_add("tire_skid", "Tires", 0.0)
	_add("tire_spin", "Tires", 0.0)
	_add("hiss", "Tires", 0.0)
	_add("grass", "Surface", 0.0)
	for i in 3:
		_add("curb_%d" % i, "Surface", 0.0)
	_add("wind_low", "Ambience", 0.0)
	_add("wind_high", "Ambience", 0.0)
	_add("road", "Ambience", 0.0)
	gain.resize(COUNT)
	pitch.resize(COUNT)
	pitch.fill(1.0)
	anchors = EngineSynth.anchor_rpms(900.0, 7200.0)


func _add(clip: String, bus: String, offset: float) -> void:
	clip_names.append(clip)
	bus_names.append(bus)
	offsets.append(offset)


func set_anchors(bank: AudioBank) -> void:
	for i in EngineSynth.ANCHORS:
		anchors[i] = bank.clips["eng_on_%d" % i].anchor
	limiter_anchor = bank.clips["eng_lim"].anchor


func _event(clip: String, level: float, rate: float, bus: String) -> void:
	if events.size() < 24:
		events.append([clip, level, rate, bus])


func _follow(i: int, target: float, dt: float, up: float, down: float) -> float:
	var g := gain[i]
	g += (target - g) * (1.0 - exp(-dt / (up if target > g else down)))
	gain[i] = g
	return g


func _adapt(value: float, average: float, dt: float) -> float:
	return average + (value - average) * (1.0 - exp(-dt / (0.8 if value > average else 0.25)))


func step(f: CarFeedback, car: Car, dt: float) -> void:
	_time += dt
	var sn := f.speed_norm
	var ducking := tuning.slide_ducking if tuning else 0.4
	var crackle := engine.overrun_crackle if engine else 0.5
	if not _synced:
		_synced = true
		_shift_count = f.shift_count
		_bump_count = f.bump_count
		_landing_count = f.landing_count
		_curb_hits = f.curb_hits
		_offtrack_count = f.offtrack_count
		_rejoin_count = f.rejoin_count
		rpm = f.rpm

	var slew := (22000.0 if f.shifting else 12000.0) * dt
	var target_rpm := lerpf(rpm, minf(f.rpm, redline * 1.015), 1.0 - exp(-dt / 0.03))
	rpm = clampf(target_rpm, rpm - slew, rpm + slew)
	var rpm_norm := clampf(rpm / redline, 0.0, 1.0)
	if f.limiter:
		limit += (1.0 - limit) * (1.0 - exp(-dt / 0.012))
	else:
		limit *= exp(-dt / 0.09)
	var limit_mix := smoothstep(0.1, 0.6, limit)

	if f.shift_count != _shift_count:
		_shift_count = f.shift_count
		_event("shift_up" if f.last_shift_up else "shift_down", 0.45 + 0.25 * f.throttle, _rng.randf_range(0.94, 1.06), "Engine")
		if f.last_shift_up:
			if f.throttle > 0.5:
				_pop_timer = 0.15
				_pop_gain = (0.2 + 0.4 * rpm_norm) * minf(1.0, crackle * 2.0)
		elif f.throttle < 0.3:
			_blip = 0.7
	if _pop_timer > 0.0:
		_pop_timer -= dt
		if _pop_timer <= 0.0 and _pop_gain > 0.02:
			_event("pop_%d" % (_rng.randi() % 6), _pop_gain, _rng.randf_range(0.9, 1.15), "Engine")

	var raw := clampf(f.engine_load, 0.0, 1.0)
	if f.tc_active:
		raw *= 0.6 + 0.4 * float(sin(TAU * 21.0 * _time) > 0.0)
	raw = maxf(raw, _blip)
	_blip *= exp(-dt / 0.07)
	load_mix += (raw - load_mix) * (1.0 - exp(-dt / (0.02 if raw > load_mix else 0.06)))

	var overrun := f.engine_load < -0.01 and f.throttle < 0.05
	if overrun:
		var rate := crackle * heat * 14.0 * smoothstep(0.35, 0.6, rpm_norm)
		if _rng.randf() < rate * dt:
			_event("pop_%d" % (_rng.randi() % 6), _rng.randf_range(0.12, 0.5) * (0.4 + 0.6 * heat), _rng.randf_range(0.85, 1.25), "Engine")
		heat *= exp(-dt / 0.9)
	else:
		heat += (f.throttle * rpm_norm - heat) * (1.0 - exp(-dt / 1.0))

	var right_front := 0.5
	var right_rear := 0.5
	var lateral := 1.0 - 0.7 * maxf(f.wheelspin, f.lock)
	var lateral_front := 1.0 - 0.7 * f.lock
	var road_front := 1.0 - f.grass
	var road_rear := 1.0 - f.grass
	var slip_speed := f.wheelspin * 14.0
	var side := 0.0
	if car != null and car.wheels.size() == 4:
		var w := car.wheels
		var u := [0.0, 0.0, 0.0, 0.0]
		var road := [0.0, 0.0, 0.0, 0.0]
		var off_left := 0.0
		var off_right := 0.0
		for i in 4:
			var wheel: Car.Wheel = w[i]
			if wheel.grounded:
				road[i] = 1.0 if wheel.surface_kind == 0 else (0.6 if wheel.surface_kind == 1 else 0.0)
				if wheel.surface_kind != 0:
					if wheel.left:
						off_left += 1.0
					else:
						off_right += 1.0
			u[i] = clampf((wheel.grip_usage - 0.85) / 0.9, 0.0, 1.0) * road[i]
		right_front = (u[1] + 0.02) / (u[0] + u[1] + 0.04)
		right_rear = (u[3] + 0.02) / (u[2] + u[3] + 0.04)
		road_front = maxf(road[0], road[1])
		road_rear = maxf(road[2], road[3])
		var peak := car.tuning.peak_slip_ratio
		var shares := [0.0, 0.0]
		for i in 4:
			var wheel: Car.Wheel = w[i]
			var sx := wheel.slip_ratio / peak
			shares[i / 2] += clampf(1.0 - sx * sx / maxf(wheel.grip_usage * wheel.grip_usage, 0.01), 0.0, 1.0) * 0.5
		lateral_front = shares[0]
		lateral = shares[1]
		slip_speed = maxf((w[2].spin + w[3].spin) * 0.5 * car.tuning.wheel_radius_rear - car.speed, 0.0)
		if off_left + off_right > 0.0:
			side = (off_right - off_left) / (off_left + off_right)
	surface_pan += (side * 0.6 - surface_pan) * (1.0 - exp(-dt / 0.05))

	var speed_gain := 0.55 + 0.45 * sqrt(clampf(sn * 2.0, 0.0, 1.0))
	var scrub_x := f.front_slip * lateral_front * road_front
	var squeal_x := f.rear_slip * lateral * road_rear
	var spin_x := f.wheelspin * road_rear
	_scrub_avg = _adapt(scrub_x, _scrub_avg, dt)
	_squeal_avg = _adapt(squeal_x, _squeal_avg, dt)
	_spin_avg = _adapt(spin_x, _spin_avg, dt)
	var scrub_level := clampf(SLIDE_SUSTAIN * scrub_x + maxf(scrub_x - _scrub_avg, 0.0), 0.0, 1.0)
	var squeal_level := clampf(SLIDE_SUSTAIN * squeal_x + maxf(squeal_x - _squeal_avg, 0.0), 0.0, 1.0)
	var spin_level := clampf(0.6 * spin_x + 0.7 * maxf(spin_x - _spin_avg, 0.0), 0.0, 1.0)
	var any_slip := maxf(maxf(scrub_x, squeal_x), maxf(spin_x, f.lock))
	if any_slip > 0.12:
		_hold += dt
	else:
		_hold = maxf(_hold - dt * 3.0, 0.0)
	var settle := smoothstep(0.6, 5.0, _hold)
	var onset := clampf(maxf(maxf(scrub_x - _scrub_avg, squeal_x - _squeal_avg), spin_x - _spin_avg) * 2.5, 0.0, 1.0)
	var dark := clampf(0.35 + 0.65 * settle - onset, 0.0, 1.0) if any_slip > 0.02 else 0.0
	var cutoff_target := TIRE_BRIGHT_HZ * pow(TIRE_DARK_HZ / TIRE_BRIGHT_HZ, dark)
	tire_cutoff += (cutoff_target - tire_cutoff) * (1.0 - exp(-dt / (0.03 if cutoff_target > tire_cutoff else 0.35)))
	var calm := 1.0 - 0.25 * settle
	var scrub_g := pow(scrub_level, 0.8) * speed_gain * calm
	var squeal_g := pow(squeal_level, 0.8) * speed_gain * calm
	var tire_cut := 1.0 - 0.2 * hood
	var s_l := _follow(SCRUB_L, scrub_g * sqrt(2.0 * (1.0 - right_front)) * SCRUB_LEVEL * tire_cut, dt, 0.02, 0.09)
	var s_r := _follow(SCRUB_R, scrub_g * sqrt(2.0 * right_front) * SCRUB_LEVEL * tire_cut, dt, 0.02, 0.09)
	var q_l := _follow(SQUEAL_L, squeal_g * sqrt(2.0 * (1.0 - right_rear)) * SQUEAL_LEVEL * tire_cut, dt, 0.02, 0.09)
	var q_r := _follow(SQUEAL_R, squeal_g * sqrt(2.0 * right_rear) * SQUEAL_LEVEL * tire_cut, dt, 0.02, 0.09)
	var scrub_pitch := 0.97 + 0.08 * sn - 0.08 * f.understeer
	pitch[SCRUB_L] = scrub_pitch * 0.985
	pitch[SCRUB_R] = scrub_pitch * 1.02
	var squeal_pitch := 0.96 + 0.1 * sn - 0.06 * squeal_x
	pitch[SQUEAL_L] = squeal_pitch * 1.015
	pitch[SQUEAL_R] = squeal_pitch * 0.98

	var chop := 1.0
	if f.abs_active:
		chop = 0.45 + 0.55 * float(sin(TAU * 14.0 * _time) > 0.0)
	var brake_x := maxf(f.lock, 0.9 * f.front_slip * (1.0 - lateral_front) * float(f.throttle < 0.05 or f.gear < 0))
	var skid_g := _follow(SKID, pow(brake_x, 0.7) * maxf(road_front, road_rear) * chop * SKID_LEVEL * tire_cut, dt, 0.008, 0.03)
	pitch[SKID] = 0.9 + 0.16 * clampf(f.speed_kmh / 160.0, 0.0, 1.0)
	var spin_g := _follow(SPIN, pow(spin_level, 0.7) * calm * SPIN_LEVEL * tire_cut, dt, 0.02, 0.08)
	pitch[SPIN] = 0.92 + 0.14 * clampf(slip_speed / 25.0, 0.0, 1.0)
	var hiss_x := maxf(maxf(0.4 * scrub_x + 0.6 * scrub_level, 0.4 * squeal_x + 0.6 * squeal_level), maxf(0.7 * spin_level, brake_x))
	_follow(HISS, sqrt(hiss_x) * (0.5 + 0.5 * speed_gain) * (1.0 - 0.25 * settle) * HISS_LEVEL * tire_cut, dt, 0.04, 0.12)
	pitch[HISS] = 0.9 + 0.2 * sn

	var slip_now := maxf(scrub_x, squeal_x)
	var slip_before := _slip_prev
	_slip_prev += (slip_now - _slip_prev) * (1.0 - exp(-dt / 0.08))
	_edge_cooldown = maxf(_edge_cooldown - dt, 0.0)
	if not _sliding:
		if _slip_prev > GRIP_BREAK and f.lock < 0.15:
			_sliding = true
			_slide_time = 0.0
			if _edge_cooldown <= 0.0:
				var rise := clampf((_slip_prev - slip_before) / dt / 3.0, 0.0, 1.0)
				_event("chirp_%d" % (_rng.randi() % 3), (0.25 + 0.35 * rise) * speed_gain, (0.82 if scrub_x > squeal_x else 1.08) * _rng.randf_range(0.95, 1.05), "Tires")
				_edge_cooldown = 0.8
	else:
		_slide_time += dt
		if _slip_prev < GRIP_RETURN:
			_sliding = false
			if _slide_time > 0.35:
				_event("grip_tick", 0.3 * speed_gain, _rng.randf_range(0.95, 1.05), "Tires")

	var grass_g := sqrt(f.grass) * (0.45 + 0.55 * minf(1.0, sn * 3.0)) * (1.0 + 0.5 * maxf(f.front_slip, f.rear_slip))
	_follow(GRASS, grass_g * GRASS_LEVEL, dt, 0.03, 0.12)
	pitch[GRASS] = 0.75 + 0.6 * minf(1.0, f.speed_kmh / 150.0)
	var curb_g := minf(1.0, sqrt(f.curb * 2.0)) * CURB_LEVEL
	var hz := clampf(f.curb_hz, 4.0, 260.0)
	var rates := SfxSynth.CURB_RATES
	var ci := 0
	if hz > rates[1]:
		ci = 1
	var cw := clampf(log(hz / rates[ci]) / log(rates[ci + 1] / rates[ci]), 0.0, 1.0)
	for i in 3:
		var part := 0.0
		if i == ci:
			part = cos(cw * PI * 0.5)
		elif i == ci + 1:
			part = sin(cw * PI * 0.5)
		_follow(CURB + i, curb_g * part, dt, 0.008, 0.04)
		pitch[CURB + i] = clampf(hz / rates[i], 0.25, 4.0)

	_air += (float(f.airborne) - _air) * (1.0 - exp(-dt / 0.06))
	slide += (clampf(maxf(maxf(s_l, s_r) / SCRUB_LEVEL, maxf(maxf(q_l, q_r) / SQUEAL_LEVEL, maxf(skid_g / SKID_LEVEL, spin_g / SPIN_LEVEL * 0.8))), 0.0, 1.0) - slide) * (1.0 - exp(-dt / 0.06))
	var ambience_duck := 1.0 - 0.5 * ducking * slide
	_follow(WIND_LOW, pow(sn, 1.4) * (1.0 + 0.25 * hood) * WIND_LOW_LEVEL * ambience_duck, dt, 0.1, 0.1)
	pitch[WIND_LOW] = 0.8 + 0.55 * sn
	_follow(WIND_HIGH, pow(sn, 2.1) * (1.0 + 0.25 * hood) * WIND_HIGH_LEVEL * ambience_duck, dt, 0.1, 0.1)
	pitch[WIND_HIGH] = 0.75 + 0.6 * sn
	_follow(ROAD, pow(f.road_texture, 0.75) * (1.0 - _air) * (1.0 - 0.7 * f.grass) * (1.0 + 0.2 * hood) * ROAD_LEVEL * ambience_duck, dt, 0.05, 0.05)
	pitch[ROAD] = 0.55 + 1.2 * f.road_texture

	var i0 := 0
	while i0 < EngineSynth.ANCHORS - 2 and rpm > anchors[i0 + 1]:
		i0 += 1
	var w01 := clampf(log(rpm / anchors[i0]) / log(anchors[i0 + 1] / anchors[i0]), 0.0, 1.0)
	var g0 := cos(w01 * PI * 0.5)
	var g1 := sin(w01 * PI * 0.5)
	var level := ENGINE_LEVEL * (1.0 - ducking * slide) * (1.0 + 0.12 * hood)
	var on_amount := pow(load_mix, 0.6) * (1.0 - limit_mix) * level
	var off_amount := pow(1.0 - load_mix, 1.4) * (1.0 - limit_mix) * level
	for i in EngineSynth.ANCHORS:
		var part := 0.0
		if i == i0:
			part = g0
		elif i == i0 + 1:
			part = g1
		gain[ENG_ON + i] = part * on_amount
		gain[ENG_OFF + i] = part * off_amount
		var p := rpm / anchors[i]
		pitch[ENG_ON + i] = p
		pitch[ENG_OFF + i] = p
	gain[ENG_LIM] = limit_mix * (0.45 + 0.55 * f.throttle) * level
	pitch[ENG_LIM] = rpm / limiter_anchor

	if f.bump_count != _bump_count:
		_bump_count = f.bump_count
		_event("bump_%d" % (_rng.randi() % 3), 0.3 + 0.7 * f.bump, _rng.randf_range(0.92, 1.08), "Impacts")
	if f.landing_count != _landing_count:
		_landing_count = f.landing_count
		_event("land_%d" % (_rng.randi() % 2), 0.45 + 0.55 * f.landing, _rng.randf_range(0.94, 1.06), "Impacts")
		_event("chirp_%d" % (_rng.randi() % 3), 0.25 + 0.3 * f.landing, _rng.randf_range(0.9, 1.0), "Tires")
	if f.curb_hits != _curb_hits:
		_curb_hits = f.curb_hits
		_event("curb_hit_%d" % (_rng.randi() % 3), 0.5 + 0.5 * clampf(sn * 2.5, 0.0, 1.0), _rng.randf_range(0.94, 1.06), "Impacts")
	if f.offtrack_count != _offtrack_count:
		_offtrack_count = f.offtrack_count
		_event("offtrack", 0.6 + 0.4 * clampf(sn * 2.5, 0.0, 1.0), _rng.randf_range(0.95, 1.05), "Impacts")
	if f.rejoin_count != _rejoin_count:
		_rejoin_count = f.rejoin_count
		_event("rejoin", 0.55, _rng.randf_range(0.95, 1.05), "Impacts")
		_event("chirp_%d" % (_rng.randi() % 3), 0.2 * speed_gain, 1.0, "Tires")
