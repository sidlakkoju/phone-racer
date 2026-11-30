class_name TrackTune
extends Resource

const PATH := "res://ai/track_tune.tres"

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


static func load_for(line: RacingLine) -> TrackTune:
	if not ResourceLoader.exists(PATH):
		return null
	var t: TrackTune = load(PATH)
	if t == null or t.signature != line.signature() or t.line_offsets.size() != line.n:
		return null
	return t
