use glam::{DVec2, Vec2};
use godot::prelude::*;
use racer_core::limits::G;
use racer_core::line::RacingLine;

/// Scratch space for one RacingLine._solve. Use the game's actual samples, limits
/// and float-array rounding: the native race planner deliberately uses a different
/// model (including grade, banking and active aero) from the flat line search.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeLineSearch {
    pts: Vec<DVec2>,
    side: Vec<DVec2>,
    width: Vec<f64>,
    seg: Vec<f64>,
    mu_lat: f64,
    mu_brake: f64,
    normal_g: f64,
    downforce: f64,
    drag: f64,
    rolling: f64,
    top: f64,
    accel: Vec<f64>,
    last: Vec<f32>,
    kappa: Vec<f64>,
    corner: Vec<f64>,
    braking: [Vec<f64>; 2],
    driving: [Vec<f64>; 2],
}

fn doubles(a: &PackedFloat32Array) -> Vec<f64> {
    a.as_slice().iter().map(|&v| v as f64).collect()
}

#[godot_api]
impl NativeLineSearch {
    #[func]
    fn setup(&mut self, pts: PackedVector2Array, side: PackedVector2Array, width: PackedFloat32Array, seg: PackedFloat32Array, limits: Gd<RefCounted>) {
        let vectors = |a: PackedVector2Array| a.as_slice().iter().map(|p| DVec2::new(p.x as f64, p.y as f64)).collect();
        self.pts = vectors(pts);
        self.side = vectors(side);
        self.width = doubles(&width);
        self.seg = doubles(&seg);
        self.mu_lat = limits.get("mu_lat").to();
        self.mu_brake = limits.get("mu_brake").to();
        self.normal_g = limits.get("normal_g").to();
        self.downforce = limits.get("downforce_k").to();
        self.drag = limits.get("drag_k").to();
        self.rolling = limits.get("rolling").to();
        self.top = limits.get("top_speed").to();
        self.accel = doubles(&limits.get("_accel_table").to());
        let n = self.pts.len();
        self.last = vec![f32::NAN; n];
        self.kappa.resize(n, 0.0);
        self.corner.resize(n, 0.0);
        self.braking = std::array::from_fn(|_| vec![0.0; n]);
        self.driving = std::array::from_fn(|_| vec![0.0; n]);
    }

    #[func]
    fn smooth(&self, offsets: PackedFloat32Array, h: i64, sweeps: i64) -> PackedFloat32Array {
        let mut d = doubles(&offsets);
        RacingLine::smooth_offsets(&self.pts, &self.side, &self.width, &mut d, h as usize, sweeps as usize);
        d.iter().map(|&x| x as f32).collect()
    }

    /// Each trial changes a small window. Compare with the last trial (even a
    /// rejected one), then propagate the changed speeds until each sweep rejoins
    /// its previous result. Retain both laps in each direction across calls.
    #[func]
    fn lap_time(&mut self, offsets: PackedFloat32Array) -> f64 {
        let d = offsets.as_slice();
        let n = d.len();
        let changed = || d.iter().zip(&self.last);
        let Some(mut lo) = changed().position(|(x, y)| x != y) else {
            return self.total();
        };
        let mut hi = changed().rposition(|(x, y)| x != y).unwrap() + 1;
        self.last[lo..hi].copy_from_slice(&d[lo..hi]);

        // Curvature looks two tangents away, each tangent one more point.
        // Include that halo on both sides. Rebuild the whole loop at the seam.
        let closed = lo < 6 || hi + 6 > n;
        let range = if closed {
            lo = 0;
            hi = n;
            0..n
        } else {
            lo -= 3;
            hi += 3;
            lo - 3..hi + 3
        };
        let points: Vec<Vec2> = range.map(|i| self.pts[i].as_vec2() + self.side[i].as_vec2() * d[i]).collect();
        let k = RacingLine::curvature(&points, closed);
        let start = if closed { 0 } else { 3 };
        self.kappa[lo..hi].copy_from_slice(&k[start..start + hi - lo]);
        for i in lo..hi {
            let denom = self.kappa[i].abs() - self.mu_lat * self.downforce;
            let v = if denom <= 1e-6 { self.top } else { (self.mu_lat * G / denom).sqrt().min(self.top) };
            self.corner[i] = v as f32 as f64;
        }

        let available = |v: f64, i: usize| {
            let load = self.normal_g + self.downforce * v * v;
            let u = (v * v * self.kappa[i].abs() / (self.mu_lat * load)).clamp(0.0, 1.0);
            (load, (1.0 - u * u).sqrt())
        };
        let mut input = &self.corner;
        for output in &mut self.braking {
            // The first step uses the input speed at 0 before it's overwritten.
            if lo == 0 {
                hi = n;
            }
            for i in (0..hi).rev() {
                let v = input[i];
                let next = if i + 1 == n { input[0] } else { output[i + 1] };
                let (load, room) = available(v, i);
                let b = (self.mu_brake * load + self.drag * v * v + self.rolling) * room;
                let speed = v.min((next * next + 2.0 * b * self.seg[i]).sqrt()) as f32 as f64;
                if i < lo && output[i] == speed {
                    break;
                }
                output[i] = speed;
                lo = lo.min(i);
            }
            input = output;
        }
        for output in &mut self.driving {
            // The output order is 1..n then 0. Start one earlier to include
            // the changed speed cap at lo, and carry a wrap to the next lap.
            let end = hi;
            for i in lo.saturating_sub(1)..n {
                let j = (i + 1) % n;
                let v = if i == 0 { input[0] } else { output[i] };
                let x = v.clamp(0.0, self.accel.len() as f64 - 1.001);
                let at = x as usize;
                let a = (self.accel[at] + (self.accel[at + 1] - self.accel[at]) * (x - at as f64)) * available(v, i).1;
                let speed = input[j].min((v * v + 2.0 * a * self.seg[i]).max(0.0).sqrt()) as f32 as f64;
                if i >= end && output[j] == speed {
                    break;
                }
                output[j] = speed;
                if j == 0 {
                    lo = 0;
                } else {
                    hi = hi.max(j + 1);
                }
            }
            input = output;
        }
        self.total()
    }
}

impl NativeLineSearch {
    // Accumulate in the original order, then round once as times_of(v)[n] does.
    fn total(&self) -> f64 {
        let v = &self.driving[1];
        let mut t = 0.0;
        for i in 0..v.len() {
            t += self.seg[i] / ((v[i] + v[(i + 1) % v.len()]) * 0.5).max(0.5);
        }
        t as f32 as f64
    }
}
