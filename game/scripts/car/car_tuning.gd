class_name CarTuning
extends Resource

const AERO_REF_SPEED := 200.0 / 3.6
const AERO_KGF := 9.81
const WING_LD_FRONT := 12.0
const WING_LD_REAR := 5.0

@export var car_id := "gt3rs"

@export_group("Geometry")
@export var wheelbase := 2.457
@export var track_front := 1.630
@export var track_rear := 1.582
@export var wheel_radius_front := 0.350
@export var wheel_radius_rear := 0.367
@export var wheel_width_front := 0.275
@export var wheel_width_rear := 0.335
@export var mount_height := 0.12
@export var body_length := 4.572
@export var body_width := 1.90
@export var body_height := 1.16
@export var body_center_y := 0.28
@export var inertia_length := 3.85
@export var inertia_width := 1.70
@export var inertia_height := 0.55

@export_group("Body")
@export var mass := 1450.0
@export var com_height := -0.02
@export var com_forward := -0.2703
@export var drag_area := 0.52
@export var downforce_front := 123.0
@export var downforce_rear := 286.0
@export var fan_downforce := 0.0
@export var aero_ride_sensitivity := 1.0
@export var rolling_resistance := 0.012

@export_group("Suspension")
@export var spring_front := 42000.0
@export var spring_rear := 65000.0
@export var damper_bump := 3000.0
@export var damper_rebound := 4200.0
@export var rest_length := 0.30
@export var max_compression := 0.24
# Bump stops: how far each wheel can rise above its resting position before
# it meets its stop, set just short of the wheel arch in the car's model so
# heavy loads can't push the tyre through the body. 0 = no bump stop.
@export var bump_travel_front := 0.0
@export var bump_travel_rear := 0.0
@export var anti_roll_front := 22000.0
@export var anti_roll_rear := 12000.0

@export_group("Tires")
@export var tire_grip := 1.3
@export var rear_grip_scale := 1.0
@export var peak_slip_ratio := 0.10
@export var peak_slip_angle_deg := 7.0
@export var tire_falloff := 1.45
@export var load_sensitivity := 0.85
@export var low_speed_slip_floor := 3.0

@export_group("Steering")
@export var max_steer_deg := 31.0
@export var high_speed_steer_deg := 8.0
@export var steer_speed_ref := 45.0
@export var steer_smoothing := 0.035
@export var countersteer_assist := 0.6
@export var keyboard_steer_rate := 3.5
@export var rear_steer_low := -0.113
@export var rear_steer_high := 0.169
@export var rear_steer_max_deg := 2.0

@export_group("Engine")
@export var idle_rpm := 950.0
@export var redline_rpm := 9000.0
@export var peak_torque := 465.0
@export var peak_torque_rpm := 6300.0
@export var engine_braking := 90.0
@export var launch_rpm := 5500.0
@export var final_drive := 4.27
@export var gear_ratios := PackedFloat32Array([3.75, 2.38, 1.72, 1.34, 1.11, 0.96, 0.84])
# Stock dyno shape, normalised to the factory peaks. See sim/core/src/tuning.rs.
@export var torque_curve := PackedFloat32Array([
	1000, 180, 1600, 225, 2000, 282, 2500, 305, 3000, 331, 3300, 344,
	3700, 335, 4000, 347, 4500, 395, 5000, 440, 5350, 460, 6000, 463,
	6300, 465, 6550, 454, 6800, 460, 7000, 459, 7500, 453, 7800, 452,
	8000, 448, 8500, 434, 9000, 403,
])
@export var reverse_ratio := 3.42
@export var drivetrain_efficiency := 0.88
@export var shift_time := 0.06
@export var shift_up_rpm := 8850.0
@export var shift_down_rpm := 4800.0
@export var lsd_stiffness := 45.0
@export var lsd_preload := 120.0
@export var torque_vectoring := 0.0
@export var reverse_engage_kmh := 3.0

@export_group("Brakes")
@export var brake_torque := 7500.0
@export var brake_bias_front := 0.64

@export_group("Assists")
@export var abs_enabled := 1.0
@export var tc_enabled := 1.0
@export var tc_slip_limit := 1.5
@export var tc_min_speed := 0.0


func downforce_area() -> float:
	return (downforce_front + downforce_rear) * AERO_KGF / (0.5 * Car.AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)


func total_drag_area() -> float:
	var per_kg := AERO_KGF / (0.5 * Car.AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)
	return drag_area + downforce_front * per_kg / WING_LD_FRONT + downforce_rear * per_kg / WING_LD_REAR


func wheel_mount(front: bool, left: bool) -> Vector3:
	var half := (track_front if front else track_rear) * 0.5
	return Vector3(-half if left else half, mount_height, -wheelbase * 0.5 if front else wheelbase * 0.5)


func rear_steer(front_angle: float, speed: float) -> float:
	var ratio := lerpf(rear_steer_low, rear_steer_high, smoothstep(50.0, 80.0, absf(speed) * 3.6))
	var limit := deg_to_rad(rear_steer_max_deg)
	return clampf(front_angle * ratio, -limit, limit)


func wheel_radius(front: bool) -> float:
	return wheel_radius_front if front else wheel_radius_rear


func wheel_width(front: bool) -> float:
	return wheel_width_front if front else wheel_width_rear


func static_compression(front: bool) -> float:
	var wf := (wheelbase * 0.5 + com_forward) / wheelbase
	var share := wf if front else 1.0 - wf
	return (mass + fan_downforce) * 9.8 * share * 0.5 / (spring_front if front else spring_rear)


func ground_offset() -> float:
	var f := mount_height - rest_length + static_compression(true) - wheel_radius_front
	var r := mount_height - rest_length + static_compression(false) - wheel_radius_rear
	return (f + r) * 0.5
