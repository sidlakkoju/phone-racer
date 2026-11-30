class_name SteeringShaper
extends Resource

@export_range(10.0, 120.0, 1.0) var max_tilt_deg := 70.0
@export_range(0.0, 0.3, 0.005) var deadzone := 0.03
@export_range(0.5, 3.0, 0.05) var exponent := 1.4


func shape(angle_rad: float) -> float:
	var x := clampf(angle_rad / deg_to_rad(max_tilt_deg), -1.0, 1.0)
	var magnitude := absf(x)
	if magnitude <= deadzone:
		return 0.0
	magnitude = (magnitude - deadzone) / (1.0 - deadzone)
	return signf(x) * pow(magnitude, exponent)
