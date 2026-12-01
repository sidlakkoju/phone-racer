use godot::prelude::*;

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeLineScan {
    speeds: Vec<f64>,
    horizon: i64,
    step: f64,
    max_brake: f64,
    accel_max: f64,
    accel_fall: f64,
    accel_min: f64,
    rise: f64,
}

#[godot_api]
impl NativeLineScan {
    #[func]
    fn configure(&mut self, speeds: PackedFloat32Array, horizon: i64, step: f64, max_brake: f64, accel_max: f64, accel_fall: f64, accel_min: f64, rise: f64) {
        self.speeds = speeds.as_slice().iter().map(|&v| v as f64).collect();
        self.horizon = horizon;
        self.step = step;
        self.max_brake = max_brake;
        self.accel_max = accel_max;
        self.accel_fall = accel_fall;
        self.accel_min = accel_min;
        self.rise = rise;
    }

    fn need(&self, k_start: usize, v: f64) -> f64 {
        let n = self.speeds.len();
        let v2 = v * v;
        let mut need: f64 = 0.0;
        let mut j = 2;
        while j <= self.horizon {
            let env = self.speeds[(k_start + j as usize) % n];
            if env < v {
                need = need.max((v2 - env * env) / (2.0 * j as f64 * self.step));
            }
            j += 2;
        }
        need
    }

    #[func]
    fn project(&self, start: i64, speed: f64, count: i64) -> PackedFloat32Array {
        let n = self.speeds.len();
        let mut out = vec![0f32; count.max(0) as usize * 2];
        if n == 0 {
            return PackedFloat32Array::from(out.as_slice());
        }
        let mut v = speed;
        let mut need = 0.0;
        for k in 0..count.max(0) as usize {
            let m = (start.max(0) as usize + k) % n;
            if k % 2 == 0 {
                need = self.need(m, v);
            }
            let env = self.speeds[m];
            let r = need / self.max_brake;
            let rising = self.speeds[(m + 2) % n] > env + self.rise;
            out[k * 2] = r as f32;
            out[k * 2 + 1] = if v >= env * 0.98 && !rising { 1.0 } else { 0.0 };
            if r >= 0.9 {
                v = (v * v - 2.0 * self.max_brake * self.step).max(0.0).sqrt();
            } else {
                let accel = (self.accel_max - self.accel_fall * v).clamp(self.accel_min, self.accel_max);
                v = (v * v + 2.0 * accel * self.step).sqrt().min(env.max(v - self.max_brake * self.step / v.max(1.0)));
            }
        }
        PackedFloat32Array::from(out.as_slice())
    }
}
