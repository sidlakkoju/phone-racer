class_name CarTuning
extends Resource

const AERO_REF_SPEED := 200.0 / 3.6
const AERO_KGF := 9.81
const WING_LD_FRONT := 12.0
const WING_LD_REAR := 5.0

@export_group("Body")
@export var mass := 1450.0
@export var com_height := 0.08
@export var com_forward := 0.05
@export var drag_area := 0.52
@export var downforce_front := 185.0
@export var downforce_rear := 225.0
@export var aero_ride_sensitivity := 1.0
@export var rolling_resistance := 0.012

@export_group("Suspension")
@export var spring_front := 42000.0
@export var spring_rear := 38000.0
@export var damper_bump := 3000.0
@export var damper_rebound := 4200.0
@export var rest_length := 0.30
@export var max_compression := 0.24
@export var anti_roll_front := 22000.0
@export var anti_roll_rear := 12000.0

@export_group("Tires")
@export var tire_grip := 1.15
@export var rear_grip_scale := 1.0
@export var peak_slip_ratio := 0.10
@export var peak_slip_angle_deg := 7.0
@export var tire_falloff := 1.45
@export var load_sensitivity := 0.85
@export var low_speed_slip_floor := 3.0

@export_group("Steering")
@export var max_steer_deg := 34.0
@export var high_speed_steer_deg := 8.0
@export var steer_speed_ref := 45.0
@export var steer_smoothing := 0.035
@export var countersteer_assist := 0.6
@export var keyboard_steer_rate := 3.5

@export_group("Engine")
@export var idle_rpm := 900.0
@export var redline_rpm := 7200.0
@export var peak_torque := 520.0
@export var peak_torque_rpm := 4800.0
@export var engine_braking := 70.0
@export var launch_rpm := 2800.0
@export var final_drive := 3.7
@export var gear_ratios := PackedFloat32Array([3.3, 2.2, 1.6, 1.25, 1.02, 0.84])
@export var reverse_ratio := 3.2
@export var drivetrain_efficiency := 0.88
@export var shift_time := 0.16
@export var shift_up_rpm := 6900.0
@export var shift_down_rpm := 3000.0
@export var lsd_stiffness := 45.0
@export var lsd_preload := 120.0
@export var reverse_engage_kmh := 3.0

@export_group("Brakes")
@export var brake_torque := 7500.0
@export var brake_bias_front := 0.64

@export_group("Assists")
@export var abs_enabled := 1.0
@export var tc_enabled := 1.0
@export var tc_slip_limit := 1.5
@export var tc_min_speed := 40.0


func downforce_area() -> float:
	return (downforce_front + downforce_rear) * AERO_KGF / (0.5 * Car.AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)


func total_drag_area() -> float:
	var per_kg := AERO_KGF / (0.5 * Car.AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)
	return drag_area + downforce_front * per_kg / WING_LD_FRONT + downforce_rear * per_kg / WING_LD_REAR
