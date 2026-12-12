use crate::aero::{Gt3Aero, LOW_LOAD, RETRACT_SPEED};
use crate::car::AIR_DENSITY;
use crate::tuning::{torque_at, CarTuning};
use std::f64::consts::TAU;

pub const G: f64 = 9.81;
pub const LAT_FACTOR: f64 = 0.84;
pub const BRAKE_FACTOR: f64 = 0.91;
pub const TRACTION_FACTOR: f64 = 0.62;
pub const TABLE_STEP: f64 = 1.0;

#[derive(Clone, Debug)]
pub struct CarLimits {
    pub mu_lat: f64,
    pub mu_brake: f64,
    pub normal_g: f64,
    pub downforce_k: f64,
    pub lateral_df_k: f64,
    pub aero_front_share: f64,
    pub front_weight: f64,
    pub drag_k: f64,
    brake_drag_k: f64,
    low_speed_load: f64,
    pub rolling: f64,
    pub brake_full: f64,
    pub top_speed: f64,
    pub mass: f64,
    pub accel_table: Vec<f64>,
}

impl CarLimits {
    pub fn new(t: &CarTuning) -> CarLimits {
        let downforce_k = 0.5 * AIR_DENSITY * t.downforce_area() / t.mass;
        let area = t.downforce_area();
        let aero_front_share = if area > 1e-9 { t.front_area() / area } else { t.front_weight() };
        let front_weight = t.front_weight();
        let lateral_df_k = downforce_k * minf(aero_front_share / front_weight, (1.0 - aero_front_share) / (1.0 - front_weight));
        let traction_df_k = downforce_k * (1.0 - aero_front_share) / (1.0 - front_weight);
        let drag_k = 0.5 * AIR_DENSITY * t.total_drag_area() / t.mass;
        // Plan the braking zone conservatively at the corner setting.
        // The air brake still has to traverse the stroke after a DRS straight.
        let brake_drag_k = if t.gt3rs_aero { 0.5 * AIR_DENSITY * Gt3Aero::high().drag_area(t) / t.mass } else { drag_k };
        let low_speed_load = if t.gt3rs_aero { LOW_LOAD } else { 1.0 };
        let rolling = t.rolling_resistance * G;
        let normal_g = G * (1.0 + t.fan_downforce / t.mass).powf(t.load_sensitivity);
        let mut table = vec![0.0f64; 121];
        let mut top_speed = 0.0;
        for (i, slot) in table.iter_mut().enumerate() {
            let v = i as f64 * TABLE_STEP;
            let mut best = 0.0f64;
            let mut best_rpm = 0.0;
            for &r in &t.gear_ratios {
                let ratio = r as f32 as f64;
                let rpm = v / t.wheel_radius_rear * ratio * t.final_drive * 60.0 / TAU;
                if rpm > t.shift_up_rpm + 150.0 || rpm > t.redline_rpm {
                    continue;
                }
                let force = torque_at(t, maxf(rpm, t.launch_rpm)) * ratio * t.final_drive * t.drivetrain_efficiency / t.wheel_radius_rear;
                if force > best {
                    best = force;
                    best_rpm = rpm;
                }
            }
            let (load, drag) = if t.gt3rs_aero {
                let aero = Gt3Aero::straight(v, best_rpm);
                (aero.load_scale(), 0.5 * AIR_DENSITY * aero.drag_area(t) / t.mass)
            } else {
                (1.0, drag_k)
            };
            let traction = t.tire_grip * TRACTION_FACTOR * (normal_g + traction_df_k * load * v * v);
            let a = minf(best / t.mass, traction) - drag * v * v - rolling;
            *slot = a as f32 as f64;
            if a > 0.05 {
                top_speed = v;
            }
        }
        CarLimits {
            mu_lat: t.tire_grip * LAT_FACTOR,
            mu_brake: t.tire_grip * BRAKE_FACTOR,
            normal_g,
            downforce_k,
            lateral_df_k,
            aero_front_share,
            front_weight,
            drag_k,
            brake_drag_k,
            low_speed_load,
            rolling,
            brake_full: t.brake_torque / (0.5 * (t.wheel_radius_front + t.wheel_radius_rear)) / t.mass,
            top_speed,
            mass: t.mass,
            accel_table: table,
        }
    }

    #[inline]
    pub fn lateral(&self, v: f64) -> f64 {
        self.mu_lat * (self.normal_g + self.lateral_df_k * v * v)
    }

    #[inline]
    pub fn braking(&self, v: f64) -> f64 {
        let (load, drag) = if v > RETRACT_SPEED { (1.0, self.brake_drag_k) } else { (self.low_speed_load, self.drag_k) };
        self.mu_brake * (self.normal_g + self.downforce_k * load * v * v) + drag * v * v + self.rolling
    }

    #[inline]
    pub fn accel(&self, v: f64) -> f64 {
        let x = clampf(v / TABLE_STEP, 0.0, self.accel_table.len() as f64 - 1.001);
        let i = x as usize;
        let a = self.accel_table[i];
        a + (self.accel_table[i + 1] - a) * (x - i as f64)
    }

    #[inline]
    pub fn corner_speed(&self, kappa: f64, scale: f64) -> f64 {
        self.corner_speed_with(kappa, scale, self.lateral_df_k)
    }

    pub fn lateral_df_in_wake(&self, front_loss: f64, rear_loss: f64) -> f64 {
        let front = self.aero_front_share * (1.0 - front_loss) / self.front_weight;
        let rear = (1.0 - self.aero_front_share) * (1.0 - rear_loss) / (1.0 - self.front_weight);
        self.downforce_k * minf(front, rear)
    }

    #[inline]
    pub fn corner_speed_with(&self, kappa: f64, scale: f64, df_k: f64) -> f64 {
        let k = kappa.abs();
        let mu = self.mu_lat * scale;
        let denom = k - mu * df_k;
        if denom <= 1e-6 {
            return self.top_speed;
        }
        minf((mu * self.normal_g / denom).sqrt(), self.top_speed)
    }
}

#[inline]
pub fn minf(a: f64, b: f64) -> f64 {
    if a < b {
        a
    } else {
        b
    }
}

#[inline]
pub fn maxf(a: f64, b: f64) -> f64 {
    if a > b {
        a
    } else {
        b
    }
}

#[inline]
pub fn clampf(v: f64, lo: f64, hi: f64) -> f64 {
    if v < lo {
        lo
    } else if v > hi {
        hi
    } else {
        v
    }
}
