class_name AiSkill
extends RefCounted

const LEVEL_NAMES := ["Rookie", "Amateur", "Pro", "Expert", "Alien"]
const MU_CAP := 0.995
const SPREAD_RANGE := 0.06
const TOP_MARGIN := 0.99
const BRAKE_CAP := 1.0
const REFERENCE_LAPS := [68.9, 65.9, 63.5, 61.7, 59.9]
const LEVELS := [
	{"mu": 0.74, "brake": 0.66, "accel": 0.95, "noise": 0.030, "mistakes": 0.9, "steer_rate": 3.0, "omega": 1.8, "aggression": 0.30, "defend": 0.0, "replan": 0.20, "slip_ok": 0.80},
	{"mu": 0.82, "brake": 0.78, "accel": 0.97, "noise": 0.022, "mistakes": 0.6, "steer_rate": 3.5, "omega": 2.0, "aggression": 0.45, "defend": 0.3, "replan": 0.16, "slip_ok": 0.85},
	{"mu": 0.88, "brake": 0.85, "accel": 1.0, "noise": 0.016, "mistakes": 0.35, "steer_rate": 4.0, "omega": 2.2, "aggression": 0.6, "defend": 0.6, "replan": 0.13, "slip_ok": 0.90},
	{"mu": 0.94, "brake": 0.93, "accel": 1.0, "noise": 0.010, "mistakes": 0.18, "steer_rate": 4.5, "omega": 2.4, "aggression": 0.75, "defend": 0.85, "replan": 0.11, "slip_ok": 0.95},
	{"mu": 0.99, "brake": 1.0, "accel": 1.0, "noise": 0.005, "mistakes": 0.06, "steer_rate": 5.0, "omega": 2.6, "aggression": 0.9, "defend": 1.0, "replan": 0.10, "slip_ok": 1.0},
]

var level := 3
var level_value := 3.0
var mu := 0.92
var brake := 0.86
var accel := 0.96
var noise := 0.016
var mistakes := 0.045
var steer_rate := 4.0
var omega := 2.2
var aggression := 0.6
var defend := 0.6
var replan := 0.13
var slip_ok := 1.1
var racecraft := true
var kr := 0.12
var front_alpha := 1.05
var edge_grip := 0.95
var corner_speed := PackedFloat32Array()
var corner_brake := PackedFloat32Array()
var follows := true


static func blend(lvl: float) -> Dictionary:
	var x := clampf(lvl, 1.0, float(LEVELS.size())) - 1.0
	var lo := int(floorf(x))
	var hi := mini(lo + 1, LEVELS.size() - 1)
	var u := x - lo
	var a: Dictionary = LEVELS[lo]
	var b: Dictionary = LEVELS[hi]
	var out := {}
	for key in a:
		out[key] = lerpf(a[key], b[key], u)
	return out


static func make(lvl: float, spread := 0.0, tune: TrackTune = null) -> AiSkill:
	var s := AiSkill.new()
	s.level = clampi(roundi(lvl), 1, LEVELS.size())
	s.level_value = clampf(lvl, 1.0, float(LEVELS.size()))
	var p := blend(lvl)
	s.mu = p["mu"] * (1.0 + spread)
	s.brake = p["brake"] * (1.0 + spread)
	s.accel = minf(p["accel"] * (1.0 + spread * 0.5), 1.0)
	s.noise = p["noise"]
	s.mistakes = p["mistakes"]
	s.steer_rate = p["steer_rate"]
	s.omega = p["omega"]
	s.aggression = p["aggression"]
	s.defend = p["defend"]
	s.replan = p["replan"]
	s.slip_ok = p["slip_ok"]
	if tune != null:
		var f := tune.level_factor(lvl)
		var top := f * (1.0 + SPREAD_RANGE)
		var shift := minf(TOP_MARGIN - top, 0.0)
		s.mu = tune.mu * (f * (1.0 + spread) + shift)
		s.brake = tune.brake * (f * (1.0 + spread) + shift)
		s.omega = tune.omega
		s.kr = tune.kr
		s.slip_ok = minf(s.slip_ok, tune.slip_ok)
		s.corner_speed = tune.corner_speed
		s.corner_brake = tune.corner_brake
		s.front_alpha = tune.front_alpha
		s.edge_grip = tune.edge_grip
		s.mu = minf(s.mu, tune.mu)
		s.brake = minf(s.brake, tune.brake)
	else:
		s.mu = minf(s.mu, MU_CAP)
		s.brake = minf(s.brake, BRAKE_CAP)
	var mu_env := OS.get_environment("AI_MU")
	if mu_env != "":
		s.mu = float(mu_env) * (1.0 + spread)
	var brake_env := OS.get_environment("AI_BRAKE")
	if brake_env != "":
		s.brake = float(brake_env) * (1.0 + spread)
	return s


static func level_name(lvl: float) -> String:
	var name: String = LEVEL_NAMES[clampi(roundi(lvl), 1, LEVEL_NAMES.size()) - 1]
	if absf(lvl - roundf(lvl)) > 0.01:
		return "%s (%.2f)" % [name, lvl]
	return name


static func reference_lap(lvl: float) -> float:
	var x := clampf(lvl, 1.0, float(REFERENCE_LAPS.size())) - 1.0
	var lo := int(floorf(x))
	var hi := mini(lo + 1, REFERENCE_LAPS.size() - 1)
	return lerpf(REFERENCE_LAPS[lo], REFERENCE_LAPS[hi], x - lo)


static func suggest(best_lap: float, refs: PackedFloat32Array = PackedFloat32Array()) -> float:
	var r := refs if refs.size() == LEVELS.size() else PackedFloat32Array(REFERENCE_LAPS)
	if best_lap >= r[0]:
		return 1.0
	for i in r.size() - 1:
		var a: float = r[i]
		var b: float = r[i + 1]
		if best_lap <= a and best_lap >= b:
			return snappedf(i + 1 + (a - best_lap) / (a - b), 0.25)
	return float(r.size())
