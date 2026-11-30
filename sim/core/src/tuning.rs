#[derive(Clone, Debug)]
pub struct CarTuning {
    pub mass: f64,
    pub com_height: f64,
    pub com_forward: f64,
    pub drag_area: f64,
    pub downforce_area: f64,
    pub rolling_resistance: f64,
    pub spring_front: f64,
    pub spring_rear: f64,
    pub damper_bump: f64,
    pub damper_rebound: f64,
    pub rest_length: f64,
    pub max_compression: f64,
    pub anti_roll_front: f64,
    pub anti_roll_rear: f64,
    pub tire_grip: f64,
    pub rear_grip_scale: f64,
    pub peak_slip_ratio: f64,
    pub peak_slip_angle_deg: f64,
    pub tire_falloff: f64,
    pub load_sensitivity: f64,
    pub low_speed_slip_floor: f64,
    pub max_steer_deg: f64,
    pub high_speed_steer_deg: f64,
    pub steer_speed_ref: f64,
    pub steer_smoothing: f64,
    pub countersteer_assist: f64,
    pub keyboard_steer_rate: f64,
    pub idle_rpm: f64,
    pub redline_rpm: f64,
    pub peak_torque: f64,
    pub peak_torque_rpm: f64,
    pub engine_braking: f64,
    pub launch_rpm: f64,
    pub final_drive: f64,
    pub gear_ratios: Vec<f64>,
    pub reverse_ratio: f64,
    pub drivetrain_efficiency: f64,
    pub shift_time: f64,
    pub shift_up_rpm: f64,
    pub shift_down_rpm: f64,
    pub lsd_stiffness: f64,
    pub lsd_preload: f64,
    pub reverse_engage_kmh: f64,
    pub brake_torque: f64,
    pub brake_bias_front: f64,
    pub abs_enabled: f64,
    pub tc_enabled: f64,
    pub tc_slip_limit: f64,
    pub tc_min_speed: f64,
}

impl Default for CarTuning {
    fn default() -> Self {
        CarTuning {
            mass: 1450.0,
            com_height: 0.08,
            com_forward: 0.05,
            drag_area: 0.72,
            downforce_area: 0.35,
            rolling_resistance: 0.012,
            spring_front: 42000.0,
            spring_rear: 38000.0,
            damper_bump: 3000.0,
            damper_rebound: 4200.0,
            rest_length: 0.30,
            max_compression: 0.24,
            anti_roll_front: 22000.0,
            anti_roll_rear: 12000.0,
            tire_grip: 1.15,
            rear_grip_scale: 1.0,
            peak_slip_ratio: 0.10,
            peak_slip_angle_deg: 7.0,
            tire_falloff: 1.45,
            load_sensitivity: 0.85,
            low_speed_slip_floor: 3.0,
            max_steer_deg: 34.0,
            high_speed_steer_deg: 8.0,
            steer_speed_ref: 45.0,
            steer_smoothing: 0.035,
            countersteer_assist: 0.6,
            keyboard_steer_rate: 3.5,
            idle_rpm: 900.0,
            redline_rpm: 7200.0,
            peak_torque: 520.0,
            peak_torque_rpm: 4800.0,
            engine_braking: 70.0,
            launch_rpm: 2800.0,
            final_drive: 3.7,
            gear_ratios: vec![3.3, 2.2, 1.6, 1.25, 1.02, 0.84],
            reverse_ratio: 3.2,
            drivetrain_efficiency: 0.88,
            shift_time: 0.16,
            shift_up_rpm: 6900.0,
            shift_down_rpm: 3000.0,
            lsd_stiffness: 45.0,
            lsd_preload: 120.0,
            reverse_engage_kmh: 3.0,
            brake_torque: 7500.0,
            brake_bias_front: 0.64,
            abs_enabled: 1.0,
            tc_enabled: 1.0,
            tc_slip_limit: 1.5,
            tc_min_speed: 40.0,
        }
    }
}

pub fn smoothstep(from: f64, to: f64, x: f64) -> f64 {
    if from == to {
        return if x < from { 0.0 } else { 1.0 };
    }
    let s = ((x - from) / (to - from)).clamp(0.0, 1.0);
    s * s * (3.0 - 2.0 * s)
}

pub fn lerp(a: f64, b: f64, t: f64) -> f64 {
    a + (b - a) * t
}

pub fn move_toward(from: f64, to: f64, delta: f64) -> f64 {
    if (to - from).abs() <= delta {
        to
    } else {
        from + (to - from).signum() * delta
    }
}

pub fn torque_at(t: &CarTuning, rpm: f64) -> f64 {
    let f = if rpm <= t.peak_torque_rpm {
        lerp(0.55, 1.0, smoothstep(t.idle_rpm, t.peak_torque_rpm, rpm))
    } else {
        lerp(1.0, 0.78, ((rpm - t.peak_torque_rpm) / (t.redline_rpm - t.peak_torque_rpm)).clamp(0.0, 1.0))
    };
    t.peak_torque * f
}
