class_name TrackTune
extends Resource

const DIR := "res://ai/%s"

@export var signature := ""
@export var line_offsets := PackedFloat32Array()
@export var corner_speed := PackedFloat32Array()
@export var corner_brake := PackedFloat32Array()
@export var mu := 0.99
@export var brake := 1.0
@export var omega := 2.6
@export var kr := 0.12
@export var slip_ok := 1.0
@export var front_alpha := 1.05
@export var edge_grip := 0.95
@export var best_lap := 0.0
@export var edge_margin := 1.2
@export var curb_reach := 0.2
@export var level_factors := PackedFloat32Array([0.80, 0.86, 0.91, 0.955, 1.0])
@export var reference_laps := PackedFloat32Array()
@export var tire_grip := 1.15


func level_factor(lvl: float) -> float:
	var x := clampf(lvl, 1.0, float(level_factors.size())) - 1.0
	var lo := int(floorf(x))
	var hi := mini(lo + 1, level_factors.size() - 1)
	return lerpf(level_factors[lo], level_factors[hi], x - lo)


func reference_lap(lvl: float) -> float:
	if reference_laps.size() < level_factors.size():
		return 0.0
	var x := clampf(lvl, 1.0, float(reference_laps.size())) - 1.0
	var lo := int(floorf(x))
	var hi := mini(lo + 1, reference_laps.size() - 1)
	return lerpf(reference_laps[lo], reference_laps[hi], x - lo)


static func base_path(car_id: String) -> String:
	# A drawn track has no shipped tune; TRACK_TUNE points at one made for it by racer_tune.
	var override := OS.get_environment("TRACK_TUNE")
	if override != "":
		return override
	return (DIR % car_id) + "/track_tune.tres"


static func grip_dir(car_id: String) -> String:
	return (DIR % car_id) + "/grip"


static func load_for(line: RacingLine, car_id := "gt3rs") -> TrackTune:
	var path := base_path(car_id)
	if not ResourceLoader.exists(path):
		return null
	var t: TrackTune = load(path)
	if t == null or t.signature != line.signature() or t.line_offsets.size() != line.n:
		return null
	return t


static var _tables := {}


static func grip_table(line: RacingLine, car_id := "gt3rs") -> Array[TrackTune]:
	var sig := line.signature()
	var key := car_id + "|" + sig
	if _tables.has(key):
		return _tables[key]
	var table: Array[TrackTune] = []
	var base := load_for(line, car_id)
	if base != null:
		table.append(base)
	var dir := grip_dir(car_id)
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			f = f.trim_suffix(".remap")
			if not f.ends_with(".tres"):
				continue
			var t: TrackTune = load(dir + "/" + f)
			if t != null and t.signature == sig and t.line_offsets.size() == line.n:
				table.append(t)
	table.sort_custom(func(a: TrackTune, b: TrackTune) -> bool: return a.tire_grip < b.tire_grip)
	_tables[key] = table
	return table


static func load_for_grip(line: RacingLine, grip: float, car_id := "gt3rs") -> TrackTune:
	var table := grip_table(line, car_id)
	if table.is_empty():
		return null
	if grip <= table[0].tire_grip:
		return table[0]
	if grip >= table[-1].tire_grip:
		return table[-1]
	for i in table.size() - 1:
		var a := table[i]
		var b := table[i + 1]
		if grip <= b.tire_grip:
			return blend(a, b, (grip - a.tire_grip) / maxf(b.tire_grip - a.tire_grip, 1e-4))
	return table[-1]


static func blend(a: TrackTune, b: TrackTune, t: float) -> TrackTune:
	var r := TrackTune.new()
	r.signature = a.signature
	r.line_offsets = _mix(a.line_offsets, b.line_offsets, t)
	r.corner_speed = _mix(a.corner_speed, b.corner_speed, t)
	r.corner_brake = _mix(a.corner_brake, b.corner_brake, t)
	r.level_factors = _mix(a.level_factors, b.level_factors, t)
	r.reference_laps = _mix(a.reference_laps, b.reference_laps, t)
	r.mu = lerpf(a.mu, b.mu, t)
	r.brake = lerpf(a.brake, b.brake, t)
	r.omega = lerpf(a.omega, b.omega, t)
	r.kr = lerpf(a.kr, b.kr, t)
	r.slip_ok = lerpf(a.slip_ok, b.slip_ok, t)
	r.front_alpha = lerpf(a.front_alpha, b.front_alpha, t)
	r.edge_grip = lerpf(a.edge_grip, b.edge_grip, t)
	r.best_lap = lerpf(a.best_lap, b.best_lap, t)
	r.edge_margin = lerpf(a.edge_margin, b.edge_margin, t)
	r.curb_reach = lerpf(a.curb_reach, b.curb_reach, t)
	r.tire_grip = lerpf(a.tire_grip, b.tire_grip, t)
	return r


static func _mix(a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> PackedFloat32Array:
	if a.size() != b.size():
		return a if t < 0.5 else b
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = lerpf(a[i], b[i], t)
	return out
