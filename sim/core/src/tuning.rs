use crate::car::{AIR_DENSITY, GRAVITY};
use glam::DVec3;

pub const AERO_REF_SPEED: f64 = 200.0 / 3.6;
pub const AERO_KGF: f64 = 9.81;
pub const WING_LD_FRONT: f64 = 12.0;
pub const WING_LD_REAR: f64 = 5.0;
// Stock dyno shape, normalised to the factory peaks. Keep car_tuning.gd in sync.
pub const GT3RS_TORQUE: [f64; 42] = [
    1000.0, 180.0, 1600.0, 225.0, 2000.0, 282.0, 2500.0, 305.0, 3000.0, 331.0, 3300.0, 344.0,
    3700.0, 335.0, 4000.0, 347.0, 4500.0, 395.0, 5000.0, 440.0, 5350.0, 460.0, 6000.0, 463.0,
    6300.0, 465.0, 6550.0, 454.0, 6800.0, 460.0, 7000.0, 459.0, 7500.0, 453.0, 7800.0, 452.0,
    8000.0, 448.0, 8500.0, 434.0, 9000.0, 403.0,
];
pub const REAR_STEER_LOW_KMH: f64 = 50.0;
pub const REAR_STEER_HIGH_KMH: f64 = 80.0;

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
    pub gt3rs_aero: bool,
    pub drag_area: f64,
    pub downforce_front: f64,
    pub downforce_rear: f64,
    pub fan_downforce: f64,
    pub aero_ride_sensitivity: f64,
    pub rolling_resistance: f64,
    pub spring_front: f64,
    pub spring_rear: f64,
    pub damper_bump: f64,
    pub damper_rebound: f64,
    pub rest_length: f64,
    pub max_compression: f64,
    pub bump_travel_front: f64,
    pub bump_travel_rear: f64,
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
    pub torque_curve: Vec<f64>,
    pub reverse_ratio: f64,
    pub drivetrain_efficiency: f64,
    pub shift_time: f64,
    pub shift_up_rpm: f64,
    pub shift_down_rpm: f64,
    pub lsd_stiffness: f64,
    pub lsd_preload: f64,
    pub torque_vectoring: f64,
    pub reverse_engage_kmh: f64,
    pub brake_torque: f64,
    pub brake_bias_front: f64,
    pub abs_enabled: f64,
    pub tc_enabled: f64,
    pub tc_slip_limit: f64,
    pub tc_min_speed: f64,
    pub rear_steer_low: f64,
    pub rear_steer_high: f64,
    pub rear_steer_max_deg: f64,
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
            gt3rs_aero: true,
            downforce_front: 123.0,
            downforce_rear: 286.0,
            fan_downforce: 0.0,
            aero_ride_sensitivity: 1.0,
            rolling_resistance: 0.012,
            spring_front: 42000.0,
            spring_rear: 65000.0,
            damper_bump: 3000.0,
            damper_rebound: 4200.0,
            rest_length: 0.30,
            max_compression: 0.24,
            bump_travel_front: 0.0,
            bump_travel_rear: 0.0,
            anti_roll_front: 22000.0,
            anti_roll_rear: 12000.0,
            tire_grip: 1.3,
            rear_grip_scale: 1.0,
            peak_slip_ratio: 0.10,
            peak_slip_angle_deg: 7.0,
            tire_falloff: 1.45,
            load_sensitivity: 0.85,
            low_speed_slip_floor: 3.0,
            max_steer_deg: 31.0,
            high_speed_steer_deg: 8.0,
            steer_speed_ref: 45.0,
            steer_smoothing: 0.035,
            countersteer_assist: 0.6,
            keyboard_steer_rate: 3.5,
            idle_rpm: 950.0,
            redline_rpm: 9000.0,
            peak_torque: 465.0,
            peak_torque_rpm: 6300.0,
            engine_braking: 90.0,
            launch_rpm: 5500.0,
            final_drive: 4.27,
            gear_ratios: vec![3.75, 2.38, 1.72, 1.34, 1.11, 0.96, 0.84],
            torque_curve: GT3RS_TORQUE.to_vec(),
            reverse_ratio: 3.42,
            drivetrain_efficiency: 0.88,
            shift_time: 0.06,
            shift_up_rpm: 8850.0,
            shift_down_rpm: 4800.0,
            lsd_stiffness: 45.0,
            lsd_preload: 120.0,
            torque_vectoring: 0.0,
            reverse_engage_kmh: 3.0,
            brake_torque: 7500.0,
            brake_bias_front: 0.64,
            abs_enabled: 1.0,
            tc_enabled: 1.0,
            tc_slip_limit: 1.5,
            tc_min_speed: 0.0,
            rear_steer_low: -0.113,
            rear_steer_high: 0.169,
            rear_steer_max_deg: 2.0,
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

    /// Spring compression with the car at rest (weight plus fan downforce).
    pub fn static_compression(&self, front: bool) -> f64 {
        let wf = self.front_weight();
        let share = if front { wf } else { 1.0 - wf };
        (self.mass + self.fan_downforce) * -GRAVITY.y * share * 0.5 / if front { self.spring_front } else { self.spring_rear }.max(1.0)
    }

    /// Bump stop: compression where the wheel meets its stop (just short of
    /// the wheel arch), or None when the car has no bump stop set.
    pub fn bump_stop(&self, front: bool) -> Option<f64> {
        let travel = if front { self.bump_travel_front } else { self.bump_travel_rear };
        (travel > 0.0).then(|| self.static_compression(front) + travel)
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
            gt3rs_aero: false,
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
            mass: 1450.0,
            drag_area: 0.52,
            tire_grip: 1.15,
            idle_rpm: 900.0,
            redline_rpm: 7200.0,
            peak_torque: 520.0,
            peak_torque_rpm: 4800.0,
            engine_braking: 70.0,
            launch_rpm: 2800.0,
            final_drive: 3.7,
            gear_ratios: vec![3.3, 2.2, 1.6, 1.25, 1.02, 0.84],
            torque_curve: Vec::new(),
            reverse_ratio: 3.2,
            drivetrain_efficiency: 0.88,
            shift_time: 0.16,
            shift_up_rpm: 6900.0,
            shift_down_rpm: 3000.0,
            lsd_stiffness: 45.0,
            lsd_preload: 120.0,
            brake_torque: 7500.0,
            brake_bias_front: 0.64,
            rear_steer_low: 0.0,
            rear_steer_high: 0.0,
            rear_steer_max_deg: 0.0,
            tc_min_speed: 40.0,
            max_steer_deg: 34.0,
            ..CarTuning::default()
        }
    }

    pub fn rear_steer_ratio(&self, speed: f64) -> f64 {
        let kmh = speed.abs() * 3.6;
        lerp(self.rear_steer_low, self.rear_steer_high, smoothstep(REAR_STEER_LOW_KMH, REAR_STEER_HIGH_KMH, kmh))
    }

    pub fn rear_steer(&self, front: f64, speed: f64) -> f64 {
        let max = self.rear_steer_max_deg.to_radians();
        (front * self.rear_steer_ratio(speed)).clamp(-max, max)
    }

    pub fn effective_wheelbase(&self, speed: f64) -> f64 {
        self.wheelbase / (1.0 - self.rear_steer_ratio(speed)).max(0.2)
    }

    pub fn ride_reference(&self) -> (f64, f64) {
        let q = 0.5 * AIR_DENSITY * AERO_REF_SPEED * AERO_REF_SPEED;
        let wf = self.front_weight();
        let g = -GRAVITY.y;
        let weight = (self.mass + self.fan_downforce) * g;
        let front = (weight * wf + q * self.front_area()) * 0.5 / self.spring_front.max(1.0);
        let rear = (weight * (1.0 - wf) + q * self.rear_area()) * 0.5 / self.spring_rear.max(1.0);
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
            if key == "car_id" {
                t.gt3rs_aero = value.trim().trim_matches('"') == "gt3rs";
                continue;
            }
            if key == "gear_ratios" || key == "torque_curve" {
                if let Some(inner) = value.strip_prefix("PackedFloat32Array(").and_then(|v| v.strip_suffix(')')) {
                    let values: Vec<f64> = inner.split(',').filter_map(|v| v.trim().parse().ok()).collect();
                    if key == "torque_curve" {
                        t.torque_curve = values;
                    } else if !values.is_empty() {
                        t.gear_ratios = values;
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
                mass, com_height, com_forward, drag_area, downforce_front, downforce_rear, fan_downforce, aero_ride_sensitivity, rolling_resistance, spring_front, spring_rear,
                damper_bump, damper_rebound, rest_length, max_compression, bump_travel_front, bump_travel_rear, anti_roll_front, anti_roll_rear, tire_grip,
                rear_grip_scale, peak_slip_ratio, peak_slip_angle_deg, tire_falloff, load_sensitivity, low_speed_slip_floor,
                max_steer_deg, high_speed_steer_deg, steer_speed_ref, steer_smoothing, countersteer_assist, keyboard_steer_rate,
                idle_rpm, redline_rpm, peak_torque, peak_torque_rpm, engine_braking, launch_rpm, final_drive, reverse_ratio,
                drivetrain_efficiency, shift_time, shift_up_rpm, shift_down_rpm, lsd_stiffness, lsd_preload, torque_vectoring, reverse_engage_kmh,
                brake_torque, brake_bias_front, abs_enabled, tc_enabled, tc_slip_limit, tc_min_speed, rear_steer_low, rear_steer_high,
                rear_steer_max_deg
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
    let c = &t.torque_curve;
    if c.len() >= 4 {
        let n = c.len() / 2;
        let peak = (0..n).map(|k| c[2 * k + 1]).fold(1.0, f64::max);
        let mut v = c[2 * n - 1];
        if rpm <= c[0] {
            v = c[1];
        } else {
            for k in 1..n {
                let (r0, r1) = (c[2 * k - 2], c[2 * k]);
                if rpm <= r1 {
                    v = lerp(c[2 * k - 1], c[2 * k + 1], (rpm - r0) / (r1 - r0).max(1.0));
                    break;
                }
            }
        }
        return v * t.peak_torque / peak;
    }
    let f = if rpm <= t.peak_torque_rpm {
        lerp(0.55, 1.0, smoothstep(t.idle_rpm, t.peak_torque_rpm, rpm))
    } else {
        lerp(1.0, 0.78, ((rpm - t.peak_torque_rpm) / (t.redline_rpm - t.peak_torque_rpm)).clamp(0.0, 1.0))
    };
    t.peak_torque * f
}
