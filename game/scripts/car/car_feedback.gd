class_name CarFeedback
extends Node

const BUMP_THRESHOLD := 0.45
const BUMP_COOLDOWN := 0.06
const CURB_RIDGE_SPACING := 0.5

var car: Car

var speed_kmh := 0.0
var speed_norm := 0.0
var rpm := 0.0
var rpm_norm := 0.0
var throttle := 0.0
var engine_load := 0.0
var gear := 1
var limiter := false
var shifting := false
var shift_count := 0
var last_shift_up := true

var steer_weight := 0.0
var understeer := 0.0
var front_slip := 0.0
var rear_slip := 0.0
var wheelspin := 0.0
var lock := 0.0
var abs_active := false
var tc_active := false

var curb := 0.0
var curb_hz := 0.0
var grass := 0.0
var gravel := 0.0
var sand := 0.0
## How much the wheels and the hull are ploughing through water, 0 to 1.
var water := 0.0
var splash_count := 0
var splash := 0.0
var road_texture := 0.0
var airborne := false

var curb_hits := 0
var offtrack_count := 0
var rejoin_count := 0

var bump := 0.0
var bump_count := 0
var landing := 0.0
var landing_count := 0

var _bump_cooldown := 0.0
var _prev_kind: Array[int] = [0, 0, 0, 0]
var _on_grass_before := false
var _edge_cooldown := 0.0
var _air_time := 0.0
var _vertical_speed := 0.0
var _contacts_seen := 0


func _ready() -> void:
	process_physics_priority = 10


func _physics_process(delta: float) -> void:
	if car == null:
		return
	var t := car.tuning
	var spd := car.linear_velocity.length()
	speed_kmh = absf(car.speed) * 3.6
	speed_norm = clampf(speed_kmh / 250.0, 0.0, 1.0)
	rpm = car.engine_rpm
	rpm_norm = clampf(rpm / t.redline_rpm, 0.0, 1.0)
	throttle = car.input_brake if car.gear < 0 else car.input_throttle
	engine_load = car.engine_load
	gear = car.gear
	limiter = car.limiter
	shifting = car.shifting > 0.0
	shift_count = car.shift_count
	last_shift_up = car.last_shift_up
	abs_active = car.abs_active
	tc_active = car.tc_active

	var wheels := car.wheels
	var peak_tan := tan(deg_to_rad(t.peak_slip_angle_deg))
	var front_usage := (_lateral_usage(wheels[0], peak_tan) + _lateral_usage(wheels[1], peak_tan)) * 0.5
	var rear_usage := (_lateral_usage(wheels[2], peak_tan) + _lateral_usage(wheels[3], peak_tan)) * 0.5
	var moving := clampf(spd / 8.0, 0.0, 1.0)
	steer_weight = _aligning_feel(front_usage) * moving * float(wheels[0].grounded or wheels[1].grounded)
	understeer = clampf((front_usage - 1.0) / 0.8, 0.0, 1.0) * moving
	front_slip = clampf((front_usage - 0.85) / 0.9, 0.0, 1.0) * moving
	rear_slip = clampf((rear_usage - 0.85) / 0.9, 0.0, 1.0) * moving

	var spin := 0.0
	var locked := 0.0
	var on_curb := 0
	var on_grass := 0
	var on_gravel := 0
	var on_sand := 0.0
	var deep := 0.0
	var grounded := 0
	for w in wheels:
		var ratio := w.slip_ratio / t.peak_slip_ratio
		if w.driven:
			spin = maxf(spin, clampf((ratio - 1.0) / 3.0, 0.0, 1.0))
		locked = maxf(locked, clampf((-ratio - 1.0) / 3.0, 0.0, 1.0))
		deep = maxf(deep, w.depth)
		if w.grounded:
			grounded += 1
			if w.depth <= 0.0:
				on_sand += w.sand
			if w.surface_kind == RaceTrack.Surface.CURB:
				on_curb += 1
			elif w.surface_kind == RaceTrack.Surface.GRASS:
				on_grass += 1
			elif w.surface_kind == RaceTrack.Surface.GRAVEL:
				on_gravel += 1
	wheelspin = spin * clampf(spd / 2.0 + 0.3, 0.0, 1.0)
	lock = locked * moving
	curb = float(on_curb) / 4.0 * clampf(spd / 5.0, 0.0, 1.0)
	curb_hz = spd / CURB_RIDGE_SPACING
	grass = float(on_grass) / 4.0 * clampf(spd / 4.0, 0.0, 1.0)
	gravel = float(on_gravel) / 4.0 * clampf(spd / 2.0, 0.0, 1.0)
	sand = on_sand / 4.0 * clampf(spd / 3.0, 0.0, 1.0)
	water = clampf(deep / 0.18, 0.0, 1.0) * clampf(maxf(spd / 14.0, wheelspin * 0.5), 0.0, 1.0)
	var kick := car.kickup()
	if kick != null:
		splash_count = kick.splashes
		splash = kick.splash_size
	road_texture = clampf(spd / 60.0, 0.0, 1.0)

	_edge_cooldown = maxf(_edge_cooldown - delta, 0.0)
	var any_grass := false
	for i in wheels.size():
		var w: Car.Wheel = wheels[i]
		var kind := w.surface_kind if w.grounded else _prev_kind[i]
		if w.grounded and kind != _prev_kind[i] and spd > 2.0:
			if kind == RaceTrack.Surface.CURB and _edge_cooldown <= 0.0:
				curb_hits += 1
				_edge_cooldown = 0.12
			elif _is_off(kind) and not _is_off(_prev_kind[i]) and not _on_grass_before:
				offtrack_count += 1
		_prev_kind[i] = kind
		any_grass = any_grass or _is_off(kind)
	if _on_grass_before and not any_grass and spd > 2.0:
		rejoin_count += 1
	_on_grass_before = any_grass

	_bump_cooldown = maxf(_bump_cooldown - delta, 0.0)
	var strongest := 0.0
	for w in wheels:
		if w.grounded:
			strongest = maxf(strongest, absf(w.compression_rate))
	bump = clampf((strongest - BUMP_THRESHOLD) / 2.0, 0.0, 1.0)
	if bump > 0.0 and _bump_cooldown <= 0.0:
		bump_count += 1
		_bump_cooldown = BUMP_COOLDOWN
	if car.contact_count != _contacts_seen:
		_contacts_seen = car.contact_count
		bump = clampf(0.35 + car.contact_speed / 8.0, 0.35, 1.0)
		bump_count += 1
		_bump_cooldown = BUMP_COOLDOWN

	var was_airborne := airborne
	airborne = grounded == 0
	if airborne:
		_air_time += delta
		_vertical_speed = car.linear_velocity.y
	elif was_airborne:
		if _air_time > 0.15:
			landing = clampf(-_vertical_speed / 6.0, 0.15, 1.0)
			landing_count += 1
		_air_time = 0.0
	else:
		landing = move_toward(landing, 0.0, delta * 4.0)


## Rough ground under the wheels, for the phone to feel. Sand is soft.
func loose() -> float:
	return maxf(maxf(grass, gravel), sand * 0.4)


static func _is_off(kind: int) -> bool:
	return kind == RaceTrack.Surface.GRASS or kind == RaceTrack.Surface.GRAVEL or kind == RaceTrack.Surface.SAND


static func _lateral_usage(w: Car.Wheel, peak_tan: float) -> float:
	if not w.grounded:
		return 0.0
	return absf(tan(w.slip_angle)) / peak_tan


static func _aligning_feel(usage: float) -> float:
	if usage <= 0.75:
		return usage / 0.75
	return clampf(1.0 - (usage - 0.75) / 0.9, 0.3, 1.0)
