class_name SpeedUnits
extends RefCounted

## Which unit the game shows speeds in. Set from RaceSettings.units.

const MPH := "mph"
const KMH := "kmh"
const IDS := [MPH, KMH]
const NAMES := ["MPH", "KM/H"]
const MPS_TO_MPH := 2.23694
const MPS_TO_KMH := 3.6

static var metric := false


static func apply(id: String) -> void:
	metric = id == KMH


static func id() -> String:
	return KMH if metric else MPH


## Converts metres per second to the shown unit.
static func from_mps(v: float, in_metric := metric) -> float:
	return v * (MPS_TO_KMH if in_metric else MPS_TO_MPH)


static func label(in_metric := metric) -> String:
	return "km/h" if in_metric else "mph"
