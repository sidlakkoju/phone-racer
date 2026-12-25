class_name AiSkill
extends RefCounted

const LEVEL_NAMES := ["Rookie", "Amateur", "Pro", "Expert", "Alien"]
const REFERENCE_LAPS := [68.9, 65.9, 63.5, 61.7, 59.9]

var level := 3
var level_value := 3.0
var mu := 0.92
var replan := 0.13


static func level_name(lvl: float) -> String:
	var name: String = LEVEL_NAMES[clampi(roundi(lvl), 1, LEVEL_NAMES.size()) - 1]
	if absf(lvl - roundf(lvl)) > 0.01:
		return "%s (%.2f)" % [name, lvl]
	return name


static func suggest(best_lap: float, refs: PackedFloat32Array = PackedFloat32Array()) -> float:
	var r := refs if refs.size() == REFERENCE_LAPS.size() else PackedFloat32Array(REFERENCE_LAPS)
	if best_lap >= r[0]:
		return 1.0
	for i in r.size() - 1:
		var a: float = r[i]
		var b: float = r[i + 1]
		if best_lap <= a and best_lap >= b:
			return snappedf(i + 1 + (a - best_lap) / (a - b), 0.25)
	return float(r.size())
