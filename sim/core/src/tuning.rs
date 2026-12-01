use crate::car::{AIR_DENSITY, GRAVITY};
use glam::DVec3;

pub const AERO_REF_SPEED: f64 = 200.0 / 3.6;
pub const AERO_KGF: f64 = 9.81;
pub const WING_LD_FRONT: f64 = 12.0;
pub const WING_LD_REAR: f64 = 5.0;

#[derive(Clone, Debug)]
pub struct CarTuning {
    pub wheelbase: f64,
    pub track_front: f64,
    pub track_rear: f64,
    pub wheel_radius_front: f64,
    pub wheel_radius_rear: f64,
    pub wheel_width_front: f64,
    pub wheel_width_rear: f64,
    pub mount_height: f64,
    pub body_length: f64,
    pub body_width: f64,
    pub body_height: f64,
    pub body_center_y: f64,
    pub inertia_length: f64,
    pub inertia_width: f64,
    pub inertia_height: f64,
    pub mass: f64,
    pub com_height: f64,
    pub com_forward: f64,
    pub drag_area: f64,
    pub downforce_front: f64,
    pub downforce_rear: f64,
    pub aero_ride_sensitivity: f64,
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
            wheelbase: 2.457,
            track_front: 1.63,
            track_rear: 1.582,
            wheel_radius_front: 0.35,
            wheel_radius_rear: 0.367,
            wheel_width_front: 0.275,
            wheel_width_rear: 0.335,
            mount_height: 0.12,
            body_length: 4.572,
            body_width: 1.9,
            body_height: 1.16,
            body_center_y: 0.28,
            inertia_length: 3.85,
            inertia_width: 1.7,
            inertia_height: 0.55,
            mass: 1450.0,
            com_height: -0.02,
            com_forward: -0.2703,
            drag_area: 0.52,
            downforce_front: 135.0,
            downforce_rear: 275.0,
            aero_ride_sensitivity: 1.0,
            rolling_resistance: 0.012,
            spring_front: 42000.0,
            spring_rear: 65000.0,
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

impl CarTuning {
    pub fn front_area(&self) -> f64 {
        self.downforce_front * AERO_KGF / (0.5 * AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)
    }

    pub fn rear_area(&self) -> f64 {
        self.downforce_rear * AERO_KGF / (0.5 * AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED)
    }

    pub fn downforce_area(&self) -> f64 {
        self.front_area() + self.rear_area()
    }

    pub fn total_drag_area(&self) -> f64 {
        self.drag_area + self.front_area() / WING_LD_FRONT + self.rear_area() / WING_LD_REAR
    }

    pub fn axle_front(&self) -> f64 {
        -self.wheelbase * 0.5
    }

    pub fn axle_rear(&self) -> f64 {
        self.wheelbase * 0.5
    }

    pub fn front_weight(&self) -> f64 {
        (self.axle_rear() + self.com_forward) / self.wheelbase
    }

    pub fn body_size(&self) -> DVec3 {
        DVec3::new(self.body_width, self.body_height, self.body_length)
    }

    pub fn wheel_mount(&self, front: bool, left: bool) -> DVec3 {
        let half = if front { self.track_front } else { self.track_rear } * 0.5;
        DVec3::new(if left { -half } else { half }, self.mount_height, if front { self.axle_front() } else { self.axle_rear() })
    }

    pub fn wheel_radius(&self, front: bool) -> f64 {
        if front {
            self.wheel_radius_front
        } else {
            self.wheel_radius_rear
        }
    }

    pub fn classic() -> CarTuning {
        CarTuning {
            wheelbase: 2.7,
            track_front: 1.6,
            track_rear: 1.6,
            wheel_radius_front: 0.33,
            wheel_radius_rear: 0.33,
            wheel_width_front: 0.24,
            wheel_width_rear: 0.24,
            mount_height: 0.12,
            body_length: 4.2,
            body_width: 1.8,
            body_height: 0.4,
            body_center_y: 0.0,
            inertia_length: 0.0,
            inertia_width: 0.0,
            inertia_height: 0.0,
            com_height: 0.08,
            com_forward: 0.05,
            spring_rear: 38000.0,
            downforce_front: 185.0,
            downforce_rear: 225.0,
            ..CarTuning::default()
        }
    }

    pub fn ride_reference(&self) -> (f64, f64) {
        let q = 0.5 * AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED;
        let wf = self.front_weight();
        let g = -GRAVITY.y;
        let front = (self.mass * g * wf + q * self.front_area()) * 0.5 / self.spring_front.max(1.0);
        let rear = (self.mass * g * (1.0 - wf) + q * self.rear_area()) * 0.5 / self.spring_rear.max(1.0);
        (front, rear)
    }

    pub fn read_tres(path: &std::path::Path) -> Option<CarTuning> {
        let text = std::fs::read_to_string(path).ok()?;
        let mut t = CarTuning::default();
        for line in text.lines() {
            let Some((key, value)) = line.split_once(" = ") else {
                continue;
            };
            let key = key.trim();
            if key == "gear_ratios" {
                if let Some(inner) = value.strip_prefix("PackedFloat32Array(").and_then(|v| v.strip_suffix(')')) {
                    let ratios: Vec<f64> = inner.split(',').filter_map(|v| v.trim().parse().ok()).collect();
                    if !ratios.is_empty() {
                        t.gear_ratios = ratios;
                    }
                }
                continue;
            }
            let Ok(v) = value.trim().parse::<f64>() else {
                continue;
            };
            macro_rules! set {
                ($($field:ident),*) => {
                    match key {
                        $(stringify!($field) => t.$field = v,)*
                        _ => {}
                    }
                };
            }
            set!(
                wheelbase, track_front, track_rear, wheel_radius_front, wheel_radius_rear, wheel_width_front, wheel_width_rear, mount_height, body_length, body_width, body_height, body_center_y, inertia_length, inertia_width, inertia_height,
                mass, com_height, com_forward, drag_area, downforce_front, downforce_rear, aero_ride_sensitivity, rolling_resistance, spring_front, spring_rear,
                damper_bump, damper_rebound, rest_length, max_compression, anti_roll_front, anti_roll_rear, tire_grip,
                rear_grip_scale, peak_slip_ratio, peak_slip_angle_deg, tire_falloff, load_sensitivity, low_speed_slip_floor,
                max_steer_deg, high_speed_steer_deg, steer_speed_ref, steer_smoothing, countersteer_assist, keyboard_steer_rate,
                idle_rpm, redline_rpm, peak_torque, peak_torque_rpm, engine_braking, launch_rpm, final_drive, reverse_ratio,
                drivetrain_efficiency, shift_time, shift_up_rpm, shift_down_rpm, lsd_stiffness, lsd_preload, reverse_engage_kmh,
                brake_torque, brake_bias_front, abs_enabled, tc_enabled, tc_slip_limit, tc_min_speed
            );
        }
        Some(t)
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
