use crate::car::{AIR_DENSITY, WHEEL_RADIUS};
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
    pub downforce_k: f64,
    pub drag_k: f64,
    pub rolling: f64,
    pub brake_full: f64,
    pub top_speed: f64,
    pub mass: f64,
    pub accel_table: Vec<f64>,
}

impl CarLimits {
    pub fn new(t: &CarTuning) -> CarLimits {
        let downforce_k = 0.5 * AIR_DENSITY * t.downforce_area / t.mass;
        let drag_k = 0.5 * AIR_DENSITY * t.drag_area / t.mass;
        let rolling = t.rolling_resistance * G;
        let mut table = vec![0.0f64; 121];
        let mut top_speed = 0.0;
        for (i, slot) in table.iter_mut().enumerate() {
            let v = i as f64 * TABLE_STEP;
            let mut best = 0.0f64;
            for &r in &t.gear_ratios {
                let ratio = r as f32 as f64;
                let rpm = v / WHEEL_RADIUS * ratio * t.final_drive * 60.0 / TAU;
                if rpm > t.shift_up_rpm + 150.0 {
                    continue;
                }
                let force = torque_at(t, maxf(rpm, t.launch_rpm)) * ratio * t.final_drive * t.drivetrain_efficiency / WHEEL_RADIUS;
                best = maxf(best, force);
            }
            let traction = t.tire_grip * TRACTION_FACTOR * (G + downforce_k * v * v);
            let a = minf(best / t.mass, traction) - drag_k * v * v - rolling;
            *slot = a as f32 as f64;
            if a > 0.05 {
                top_speed = v;
            }
        }
        CarLimits {
            mu_lat: t.tire_grip * LAT_FACTOR,
            mu_brake: t.tire_grip * BRAKE_FACTOR,
            downforce_k,
            drag_k,
            rolling,
            brake_full: t.brake_torque / WHEEL_RADIUS / t.mass,
            top_speed,
            mass: t.mass,
            accel_table: table,
        }
    }

    #[inline]
    pub fn lateral(&self, v: f64) -> f64 {
        self.mu_lat * (G + self.downforce_k * v * v)
    }

    #[inline]
    pub fn braking(&self, v: f64) -> f64 {
        self.mu_brake * (G + self.downforce_k * v * v) + self.drag_k * v * v + self.rolling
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
        let k = kappa.abs();
        let mu = self.mu_lat * scale;
        let denom = k - mu * self.downforce_k;
        if denom <= 1e-6 {
            return self.top_speed;
        }
        minf((mu * G / denom).sqrt(), self.top_speed)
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
