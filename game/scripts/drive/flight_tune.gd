extends RefCounted

# Display units are also the saved units. Convert to SI at the input boundary.
const PATH := "user://flight_controls.cfg"
# key, label, units, default, minimum, maximum, step
const ROWS := [
	["lift", "Lift", "kN", 34.0, 10.0, 80.0, 1.0],
	["pitch", "Pitch rate", "°/s", 140.0, 30.0, 720.0, 10.0],
	["roll", "Roll rate", "°/s", 300.0, 30.0, 900.0, 10.0],
	["yaw", "Yaw rate", "°/s", 150.0, 30.0, 540.0, 10.0],
	["response", "Rate response", "/s", 16.0, 2.0, 40.0, 1.0],
	["coast", "Coast control", "%", 100.0, 0.0, 100.0, 5.0],
	["tilt", "Full input", "°", 24.0, 10.0, 60.0, 1.0],
	["deadzone", "Deadzone", "°", 2.0, 0.0, 8.0, 0.5],
	["margin", "Catch margin", "m", 5.0, 0.0, 15.0, 0.5],
	["braking", "Braking", "m/s²", 9.0, 2.0, 22.0, 0.5],
	["touchdown", "Touchdown", "m/s", 0.4, 0.1, 3.0, 0.1],
	["leveling", "Level response", "/s", 6.0, 1.0, 12.0, 0.5],
]

var values := {}


func _init() -> void:
	reset()
	var file := ConfigFile.new()
	if OS.get_environment("PHONE_RACER_NO_SAVE") == "1" or file.load(PATH) != OK:
		return
	for i in ROWS.size():
		var key: String = ROWS[i][0]
		var v: Variant = file.get_value("flight", key, values[key])
		if (v is float or v is int) and is_finite(v):
			set_value(i, v)


func reset() -> void:
	for row in ROWS:
		values[row[0]] = row[3]


func set_value(i: int, value: float) -> void:
	var row: Array = ROWS[i]
	values[row[0]] = clampf(snappedf(value, row[6]), row[4], row[5])


func save() -> Error:
	if OS.get_environment("PHONE_RACER_NO_SAVE") == "1":
		return ERR_UNAVAILABLE
	var file := ConfigFile.new()
	for key in values:
		file.set_value("flight", key, values[key])
	return file.save(PATH)


func phone_input(angles: Vector3) -> Vector3:
	var input := Vector3.ZERO
	for i in 3:
		var angle := rad_to_deg(wrapf(angles[i], -PI, PI))
		input[i] = signf(angle) * clampf(inverse_lerp(values.deadzone, values.tilt, absf(angle)), 0.0, 1.0)
	return input


func rates(input: Vector3) -> Vector3:
	return input * Vector3(values.pitch, values.yaw, values.roll) * (PI / 180.0)
