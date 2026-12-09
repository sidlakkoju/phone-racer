use crate::limits::{clampf, maxf, minf, CarLimits};
use crate::rng::Rng;
use crate::track::{Track, HALF_WIDTH, START_SHIFT};
use crate::track_tune::{fmt_f32, fmt_float_prop, parse_tres, TresValue};
use glam::{DVec2, DVec3, Vec2};
use std::f64::consts::{PI, TAU};
use std::path::Path;
use std::sync::Arc;
use std::time::{Duration, Instant};

pub const DEFAULT_CACHE: &str = "res://ai/racing_line.tres";
pub const LINE_MARGIN: f64 = 0.9;
pub const EDGE_MARGIN: f64 = 1.2;
pub const CURB_REACH: f64 = 0.2;
pub const LANE_EDGE: f64 = 0.3;
pub const STATION: usize = 5;
pub const DELTAS: [f64; 11] = [-10.0, -8.0, -6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0, 8.0, 10.0];
pub const ZERO_LANE: usize = 5;
pub const DEFAULT_LAMBDA: f64 = 0.002;

const LINE_DATA_HEADER: &str = "[gd_resource type=\"Resource\" script_class=\"RacingLineData\" format=3]";
const LINE_DATA_SCRIPT: &str = "res://scripts/ai/racing_line_data.gd";
const LINE_DATA_ID: &str = "1_gpbwf";

#[derive(Clone, Debug)]
pub struct RacingLine {
    pub track: Arc<Track>,
    pub limits: Arc<CarLimits>,
    pub n: usize,
    pub length: f64,
    pub wmax: f64,
    pub wmax_at: Vec<f64>,
    pub pts: Vec<DVec2>,
    pub tan2: Vec<DVec2>,
    pub side2: Vec<DVec2>,
    pub s_at: Vec<f64>,
    pub seg: Vec<f64>,
    pub line_d: Vec<f64>,
    pub line_kappa: Vec<f64>,
    pub line_v: Vec<f64>,
    pub line_t: Vec<f64>,
    pub lap_time: f64,
    pub lane_v: Vec<Vec<f64>>,
    pub lane_t: Vec<Vec<f64>>,
    pub lane_ok: Vec<Vec<u8>>,
    pub lane_d: Vec<Vec<f64>>,
    pub lambda_used: f64,
    pub edge_margin: f64,
    pub curb_reach: f64,
    pub stations: usize,
    pub station_loss: Vec<Vec<f64>>,
    pub apexes: Vec<usize>,
    pub zone_of: Vec<usize>,
    pub control_hash: u32,
    pub line_seed: i64,
}

#[inline]
fn r32(x: f64) -> f64 {
    x as f32 as f64
}

#[inline]
pub fn signf(x: f64) -> f64 {
    if x > 0.0 {
        1.0
    } else if x < 0.0 {
        -1.0
    } else {
        0.0
    }
}

#[inline]
pub fn is_equal_approx(a: f64, b: f64) -> bool {
    if a == b {
        return true;
    }
    let mut tol = 0.00001 * a.abs();
    if tol < 0.00001 {
        tol = 0.00001;
    }
    (a - b).abs() < tol
}

#[inline]
pub fn wrapf(value: f64, min: f64, max: f64) -> f64 {
    let range = max - min;
    if range.abs() < 0.00001 {
        return min;
    }
    let result = value - range * ((value - min) / range).floor();
    if is_equal_approx(result, max) {
        return min;
    }
    result
}

#[inline]
pub fn snappedf(value: f64, step: f64) -> f64 {
    if step != 0.0 {
        (value / step + 0.5).floor() * step
    } else {
        value
    }
}

#[inline]
pub fn gd_normalized(v: Vec2) -> Vec2 {
    let l = v.x * v.x + v.y * v.y;
    if l != 0.0 {
        let l = l.sqrt();
        Vec2::new(v.x / l, v.y / l)
    } else {
        v
    }
}

#[inline]
fn angle_to(a: Vec2, b: Vec2) -> f32 {
    (a.x * b.y - a.y * b.x).atan2(a.x * b.x + a.y * b.y)
}

fn murmur3_one_32(input: u32, seed: u32) -> u32 {
    let mut k = input.wrapping_mul(0xcc9e2d51);
    k = k.rotate_left(15);
    k = k.wrapping_mul(0x1b873593);
    let mut h = seed ^ k;
    h = h.rotate_left(13);
    h.wrapping_mul(5).wrapping_add(0xe6546b64)
}

fn fmix32(mut h: u32) -> u32 {
    h ^= h >> 16;
    h = h.wrapping_mul(0x85ebca6b);
    h ^= h >> 13;
    h = h.wrapping_mul(0xc2b2ae35);
    h ^= h >> 16;
    h
}

fn murmur3_one_float(f: f32, seed: u32) -> u32 {
    let v = if f == 0.0 { 0.0f32 } else if f.is_nan() { f32::NAN } else { f };
    murmur3_one_32(v.to_bits(), seed)
}

pub fn control_points_hash(cps: &[(f64, f64)]) -> u32 {
    const SEED: u32 = 0x7F07C65;
    const VARIANT_ARRAY: u32 = 28;
    let mut h = murmur3_one_32(VARIANT_ARRAY, SEED);
    for &(x, y) in cps {
        let e = fmix32(murmur3_one_float(y as f32, murmur3_one_float(x as f32, SEED)));
        h = murmur3_one_32(e, h);
    }
    fmix32(h)
}

impl RacingLine {
    pub fn new(target: Arc<Track>, car_limits: Arc<CarLimits>) -> RacingLine {
        let control_hash = control_points_hash(&target.control_points);
        let n = target.points.len();
        let mut pts = vec![DVec2::ZERO; n];
        let mut tan2 = vec![DVec2::ZERO; n];
        let mut side2 = vec![DVec2::ZERO; n];
        for i in 0..n {
            let p = target.points[i];
            pts[i] = DVec2::new(r32(p.x), r32(p.z));
            let t = target.tangents[i].as_vec3();
            tan2[i] = gd_normalized(Vec2::new(t.x, t.z)).as_dvec2();
            let sx = t.y * 0.0 - t.z;
            let sz = t.x - t.y * 0.0;
            let l2 = sx * sx + sz * sz;
            let sd = if l2 == 0.0 {
                Vec2::ZERO
            } else {
                let l = l2.sqrt();
                Vec2::new(sx / l, sz / l)
            };
            side2[i] = sd.as_dvec2();
        }
        let mut s_at = vec![0.0f64; n + 1];
        let mut seg = vec![0.0f64; n];
        let mut acc = 0.0f64;
        for i in 0..n {
            s_at[i] = r32(acc);
            seg[i] = pts[i].as_vec2().distance(pts[(i + 1) % n].as_vec2()) as f64;
            acc += seg[i];
        }
        s_at[n] = r32(acc);
        let mut line = RacingLine {
            track: target,
            limits: car_limits,
            n,
            length: acc,
            wmax: HALF_WIDTH - LINE_MARGIN,
            wmax_at: Vec::new(),
            pts,
            tan2,
            side2,
            s_at,
            seg,
            line_d: Vec::new(),
            line_kappa: Vec::new(),
            line_v: Vec::new(),
            line_t: Vec::new(),
            lap_time: 0.0,
            lane_v: Vec::new(),
            lane_t: Vec::new(),
            lane_ok: Vec::new(),
            lane_d: Vec::new(),
            lambda_used: DEFAULT_LAMBDA,
            edge_margin: EDGE_MARGIN,
            curb_reach: CURB_REACH,
            stations: 0,
            station_loss: Vec::new(),
            apexes: Vec::new(),
            zone_of: Vec::new(),
            control_hash,
            line_seed: 0,
        };
        line.compute_wmax();
        line
    }

    pub fn set_margins(&mut self, edge: f64, curb: f64) {
        self.edge_margin = edge;
        self.curb_reach = curb;
        self.compute_wmax();
    }

    pub fn compute_wmax(&mut self) {
        let n = self.n;
        let c = &self.track.curbed;
        self.wmax_at.resize(n, 0.0);
        for i in 0..n {
            let curbed = c[i] == 1 && c[(i + 3) % n] == 1 && c[(i + n - 3) % n] == 1;
            self.wmax_at[i] = r32(HALF_WIDTH + if curbed { self.curb_reach } else { -self.edge_margin });
        }
        let mut copy = self.wmax_at.clone();
        for _ in 0..6 {
            copy.copy_from_slice(&self.wmax_at);
            for i in 0..n {
                self.wmax_at[i] = r32(minf(copy[i], minf(copy[(i + n - 1) % n], copy[(i + 1) % n]) + 0.15));
            }
        }
    }

    pub fn signature(&self) -> String {
        format!("{}:{:.3}:{:.3}:{}:{:.1}:v5", self.n, self.length, self.wmax, self.control_hash, START_SHIFT)
    }

    pub fn build(&mut self, cache: Option<&Path>) {
        let loaded = cache.map_or(false, |p| self.load_cache(p));
        if !loaded {
            self.line_d = self.solve(DEFAULT_LAMBDA);
            self.lambda_used = DEFAULT_LAMBDA;
        }
        self.refresh();
    }

    pub fn load_cache(&mut self, path: &Path) -> bool {
        let Ok(text) = std::fs::read_to_string(path) else {
            return false;
        };
        let props = parse_tres(&text);
        let sig = match props.get("signature") {
            Some(TresValue::Str(s)) => s.clone(),
            _ => String::new(),
        };
        if sig != self.signature() {
            return false;
        }
        let offsets = match props.get("offsets") {
            Some(TresValue::Floats(v)) => v.clone(),
            _ => Vec::new(),
        };
        let lambda = match props.get("lambda") {
            Some(TresValue::Float(x)) => *x,
            _ => 0.0,
        };
        self.line_d = offsets;
        self.lambda_used = lambda;
        self.line_d.len() == self.n
    }

    pub fn save_cache(&self, path: &Path) -> std::io::Result<()> {
        let mut out = String::new();
        out.push_str(LINE_DATA_HEADER);
        out.push_str("\n\n");
        out.push_str(&format!("[ext_resource type=\"Script\" path=\"{}\" id=\"{}\"]\n\n", LINE_DATA_SCRIPT, LINE_DATA_ID));
        out.push_str("[resource]\n");
        out.push_str(&format!("script = ExtResource(\"{}\")\n", LINE_DATA_ID));
        let sig = self.signature();
        if !sig.is_empty() {
            out.push_str(&format!("signature = \"{}\"\n", sig));
        }
        if !self.line_d.is_empty() {
            let items: Vec<String> = self.line_d.iter().map(|&x| fmt_f32(x as f32)).collect();
            out.push_str(&format!("offsets = PackedFloat32Array({})\n", items.join(", ")));
        }
        if self.lambda_used != 0.0 {
            out.push_str(&format!("lambda = {}\n", fmt_float_prop(self.lambda_used)));
        }
        if let Some(dir) = path.parent() {
            if !dir.as_os_str().is_empty() {
                std::fs::create_dir_all(dir)?;
            }
        }
        std::fs::write(path, out)
    }

    pub fn refresh(&mut self) {
        let n = self.n;
        self.line_kappa = self.curvature_of(&self.line_d);
        self.line_v = self.speed_profile(&self.line_kappa, 1.0, 1.0, 1.0);
        self.line_t = self.times_of(&self.line_v);
        self.lap_time = self.line_t[n];
        self.lane_v.clear();
        self.lane_t.clear();
        self.lane_ok.clear();
        self.lane_d.clear();
        let last = DELTAS[DELTAS.len() - 1];
        for &delta in DELTAS.iter() {
            let mut d = vec![0.0f64; n];
            let mut ok = vec![0u8; n];
            for i in 0..n {
                let room = if delta != 0.0 { (self.wmax_at[i] - LANE_EDGE) - self.line_d[i] * signf(delta) } else { 0.0 };
                let reach = delta.abs() / last;
                let raw = self.line_d[i] + signf(delta) * maxf(room, 0.0) * reach;
                ok[i] = if delta == 0.0 || room > 1.6 { 1 } else { 0 };
                d[i] = r32(clampf(raw, -self.wmax_at[i], self.wmax_at[i]));
            }
            let kappa = self.curvature_of(&d);
            let v = self.speed_profile(&kappa, 1.0, 1.0, 1.0);
            let t = self.times_of(&v);
            self.lane_d.push(d);
            self.lane_v.push(v);
            self.lane_t.push(t);
            self.lane_ok.push(ok);
        }
        self.stations = (n + STATION - 1) / STATION;
        self.station_loss.clear();
        for j in 0..DELTAS.len() {
            let mut loss = vec![0.0f64; self.stations];
            let lt = &self.lane_t[j];
            for (st, slot) in loss.iter_mut().enumerate() {
                let a = st * STATION;
                let b = (a + STATION).min(n);
                *slot = r32((lt[b] - lt[a]) - (self.line_t[b] - self.line_t[a]));
            }
            self.station_loss.push(loss);
        }
        self.find_apexes();
    }

    pub fn find_apexes(&mut self) {
        let n = self.n as i64;
        self.apexes.clear();
        for i in 0..n {
            let v = self.line_v[i as usize];
            if v > self.limits.top_speed * 0.92 {
                continue;
            }
            let mut is_min = true;
            for k in -15i64..16 {
                if k != 0 && self.line_v[(i + k + n).rem_euclid(n) as usize] < v {
                    is_min = false;
                    break;
                }
            }
            if is_min && (self.apexes.is_empty() || i - *self.apexes.last().unwrap() as i64 > 15) {
                self.apexes.push(i as usize);
            }
        }
        self.zone_of.resize(self.n, 0);
        for i in 0..self.n {
            let mut best = 0usize;
            let mut best_d = f64::INFINITY;
            for (a, &ap) in self.apexes.iter().enumerate() {
                let dist = self.ds(self.s_at[i], self.s_at[ap]).abs();
                if dist < best_d {
                    best_d = dist;
                    best = a;
                }
            }
            self.zone_of[i] = best;
        }
    }

    pub fn solve(&self, _lam: f64) -> Vec<f64> {
        let mut job = LineSolve::new(self);
        while !job.step(self) {}
        job.d
    }

    pub fn smooth(&self, d: &mut [f64], h: usize, sweeps: usize) {
        let n = self.n;
        for _ in 0..sweeps {
            for i in 0..n {
                let im2 = (i + n * 4 - 2 * h) % n;
                let im1 = (i + n * 4 - h) % n;
                let ip1 = (i + h) % n;
                let ip2 = (i + 2 * h) % n;
                let pm2 = self.point32(im2, d[im2]);
                let pm1 = self.point32(im1, d[im1]);
                let pp1 = self.point32(ip1, d[ip1]);
                let pp2 = self.point32(ip2, d[ip2]);
                let ci = self.pts[i].as_vec2();
                let nk = self.side2[i].as_vec2();
                let a1 = pm2 - 2.0 * pm1 + ci;
                let a0 = pm1 - 2.0 * ci + pp1;
                let a2 = ci - 2.0 * pp1 + pp2;
                let target = -(2.0 * nk.dot(a1) as f64 + 2.0 * nk.dot(a2) as f64 - 4.0 * nk.dot(a0) as f64) / 12.0;
                let x = d[i] + (target - d[i]) * 0.9;
                d[i] = r32(clampf(x, -self.wmax_at[i], self.wmax_at[i]));
            }
        }
    }

    pub fn refine(&self, start: &[f64], seconds: f64) -> Vec<f64> {
        let mut job = LineSolve::refining(self, start.to_vec(), seconds);
        while !job.step(self) {}
        job.d
    }

    pub fn knot_cost(&self, knots: &[f64], knot_step: usize, lam: f64) -> f64 {
        let d = self.expand(knots, knot_step);
        let mut reg = 0.0;
        let m = knots.len();
        for k in 0..m {
            let second = knots[(k + m - 1) % m] - 2.0 * knots[k] + knots[(k + 1) % m];
            reg += second * second;
        }
        self.lap_time_for(&d) + lam * reg
    }

    pub fn expand(&self, knots: &[f64], knot_step: usize) -> Vec<f64> {
        let n = self.n;
        let m = knots.len();
        let mut out = vec![0.0f64; n];
        for (i, slot) in out.iter_mut().enumerate() {
            let k = (i / knot_step).min(m - 1);
            let base = k * knot_step;
            let span = if k < m - 1 { knot_step } else { n - base };
            let u = (i - base) as f64 / span as f64;
            let y0 = knots[(k + m - 1) % m];
            let y1 = knots[k];
            let y2 = knots[(k + 1) % m];
            let y3 = knots[(k + 2) % m];
            let u2 = u * u;
            let u3 = u2 * u;
            let x = 0.5 * ((2.0 * y1) + (-y0 + y2) * u + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * u2 + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * u3);
            *slot = r32(clampf(x, -self.wmax, self.wmax));
        }
        out
    }

    #[inline]
    fn point32(&self, i: usize, d: f64) -> Vec2 {
        self.pts[i].as_vec2() + self.side2[i].as_vec2() * (d as f32)
    }

    #[inline]
    pub fn point(&self, i: usize, d: f64) -> DVec2 {
        self.point32(i, d).as_dvec2()
    }

    pub fn curvature_of(&self, d: &[f64]) -> Vec<f64> {
        let p: Vec<Vec2> = (0..self.n).map(|i| self.point32(i, d[i])).collect();
        Self::curvature(&p, true)
    }

    pub fn curvature(p: &[Vec2], closed: bool) -> Vec<f64> {
        let m = p.len();
        let mut k = vec![0.0f64; m];
        let mut tangents = vec![Vec2::ZERO; m];
        for i in 0..m {
            let a = if closed || i > 0 { p[(i + m - 1) % m] } else { p[i] };
            let b = if closed || i < m - 1 { p[(i + 1) % m] } else { p[i] };
            tangents[i] = gd_normalized(b - a);
        }
        for i in 0..m {
            let ia = if closed { (i + m - 2) % m } else { i.saturating_sub(2) };
            let ib = if closed { (i + 2) % m } else { (i + 2).min(m - 1) };
            let mut arc = 0.0f64;
            let mut j = ia;
            while j != ib {
                let jn = (j + 1) % m;
                arc += p[j].distance(p[jn]) as f64;
                j = jn;
            }
            let ang = -(angle_to(tangents[ia], tangents[ib]) as f64);
            k[i] = r32(ang / maxf(arc, 0.5));
        }
        k
    }

    pub fn speed_profile(&self, kappa: &[f64], mu_scale: f64, brake_scale: f64, accel_scale: f64) -> Vec<f64> {
        if self.track.terrain.is_some() {
            return self.speed_profile_3d(kappa, mu_scale, brake_scale, accel_scale);
        }
        let n = self.n;
        let lim = &*self.limits;
        let mut v: Vec<f64> = kappa.iter().map(|&k| r32(lim.corner_speed(k, mu_scale))).collect();
        for _ in 0..2 {
            for step in 0..n {
                let i = n - 1 - step;
                let j = (i + 1) % n;
                let b = self.avail(lim.braking(v[i]) * brake_scale, v[i], kappa[i], mu_scale);
                v[i] = r32(minf(v[i], (v[j] * v[j] + 2.0 * b * self.seg[i]).sqrt()));
            }
        }
        for _ in 0..2 {
            for i in 0..n {
                let j = (i + 1) % n;
                let a = self.avail(lim.accel(v[i]) * accel_scale, v[i], kappa[i], mu_scale);
                v[j] = r32(minf(v[j], maxf(v[i] * v[i] + 2.0 * a * self.seg[i], 0.0).sqrt()));
            }
        }
        v
    }

    fn speed_profile_3d(&self, kappa: &[f64], mu_scale: f64, brake_scale: f64, accel_scale: f64) -> Vec<f64> {
        let n = self.n;
        let lim = &*self.limits;
        let t = &*self.track;
        let g = crate::limits::G;
        let mut v: Vec<f64> = (0..n)
            .map(|i| {
                let k = kappa[i].abs();
                let mu = lim.mu_lat * mu_scale;
                let help = t.bank[i] * kappa[i].signum();
                let denom = k - mu * (lim.lateral_df_k + t.vcurv[i]);
                let num = mu * lim.normal_g + g * help;
                if denom <= 1e-6 || num <= 0.0 {
                    lim.top_speed
                } else {
                    r32(minf((num / denom).sqrt(), lim.top_speed))
                }
            })
            .collect();
        let lat_cap = |i: usize, v: f64| -> f64 {
            let help = t.bank[i] * kappa[i].signum();
            maxf((lim.lateral(v) + lim.mu_lat * t.vcurv[i] * v * v) * mu_scale + g * help, 0.1)
        };
        let room = |i: usize, v: f64, a_max: f64| -> f64 {
            let u = clampf(v * v * kappa[i].abs() / lat_cap(i, v), 0.0, 1.0);
            a_max * (1.0 - u * u).sqrt()
        };
        for _ in 0..2 {
            for step in 0..n {
                let i = n - 1 - step;
                let j = (i + 1) % n;
                let grip = (lim.braking(v[i]) + lim.mu_brake * t.vcurv[i] * v[i] * v[i]) * brake_scale;
                let b = maxf(room(i, v[i], grip) + g * t.grade[i], 0.5);
                v[i] = r32(minf(v[i], (v[j] * v[j] + 2.0 * b * self.seg[i]).sqrt()));
            }
        }
        for _ in 0..2 {
            for i in 0..n {
                let j = (i + 1) % n;
                let a = room(i, v[i], lim.accel(v[i]) * accel_scale) - g * t.grade[i];
                v[j] = r32(minf(v[j], maxf(v[i] * v[i] + 2.0 * a * self.seg[i], 0.0).sqrt()));
            }
        }
        v
    }

    #[inline]
    pub fn avail(&self, a_max: f64, v: f64, kappa: f64, mu_scale: f64) -> f64 {
        let lat = self.limits.lateral(v) * mu_scale;
        let u = clampf(v * v * kappa.abs() / lat, 0.0, 1.0);
        a_max * (1.0 - u * u).sqrt()
    }

    pub fn times_of(&self, v: &[f64]) -> Vec<f64> {
        let n = self.n;
        let mut t = vec![0.0f64; n + 1];
        let mut acc = 0.0f64;
        for i in 0..n {
            t[i] = r32(acc);
            acc += self.seg[i] / maxf((v[i] + v[(i + 1) % n]) * 0.5, 0.5);
        }
        t[n] = r32(acc);
        t
    }

    pub fn lap_time_for(&self, d: &[f64]) -> f64 {
        let v = self.speed_profile(&self.curvature_of(d), 1.0, 1.0, 1.0);
        self.times_of(&v)[self.n]
    }

    #[inline]
    pub fn locate(&self, p: DVec3, hint: i64) -> usize {
        self.track.nearest(p, hint) as usize
    }

    #[inline]
    pub fn s_of(&self, p: DVec3, idx: usize) -> f64 {
        let q = Vec2::new(p.x as f32, p.z as f32) - self.pts[idx].as_vec2();
        wrapf(self.s_at[idx] + q.dot(self.tan2[idx].as_vec2()) as f64, 0.0, self.length)
    }

    #[inline]
    pub fn d_of(&self, p: DVec3, idx: usize) -> f64 {
        (Vec2::new(p.x as f32, p.z as f32) - self.pts[idx].as_vec2()).dot(self.side2[idx].as_vec2()) as f64
    }

    #[inline]
    pub fn index_at(&self, s: f64) -> usize {
        let x = wrapf(s, 0.0, self.length);
        let mut lo = 0usize;
        let mut hi = self.n;
        while hi - lo > 1 {
            let mid = (lo + hi) >> 1;
            if self.s_at[mid] <= x {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        lo
    }

    #[inline]
    pub fn sample(&self, arr: &[f64], s: f64) -> f64 {
        let x = wrapf(s, 0.0, self.length);
        let i = self.index_at(x);
        let j = (i + 1) % self.n;
        let u = (x - self.s_at[i]) / maxf(self.seg[i], 0.01);
        arr[i] + (arr[j] - arr[i]) * u
    }

    #[inline]
    pub fn time_at(&self, s: f64) -> f64 {
        let x = wrapf(s, 0.0, self.length);
        let i = self.index_at(x);
        let u = (x - self.s_at[i]) / maxf(self.seg[i], 0.01);
        self.line_t[i] + (self.line_t[i + 1] - self.line_t[i]) * u
    }

    #[inline]
    pub fn s_after(&self, s: f64, dt: f64) -> f64 {
        let target = self.time_at(s) + dt;
        let laps = (target / self.lap_time).floor();
        let t = target - laps * self.lap_time;
        let mut lo = 0usize;
        let mut hi = self.n;
        while hi - lo > 1 {
            let mid = (lo + hi) >> 1;
            if self.line_t[mid] <= t {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        let u = (t - self.line_t[lo]) / maxf(self.line_t[lo + 1] - self.line_t[lo], 1e-4);
        wrapf(self.s_at[lo] + u * self.seg[lo], 0.0, self.length)
    }

    #[inline]
    pub fn ds(&self, a: f64, b: f64) -> f64 {
        let mut x = b - a;
        if x > self.length * 0.5 {
            x -= self.length;
        } else if x < -self.length * 0.5 {
            x += self.length;
        }
        x
    }
}

const SMOOTH_STEPS: [usize; 7] = [48, 32, 20, 12, 7, 4, 2];
const REFINE_WIDTHS: [i64; 4] = [40, 24, 14, 8];
const REFINE_AMPS: [f64; 3] = [1.0, 0.5, 0.25];

/// `RacingLine::solve` in steps: a step is one smoothing sweep, or one refine position (a
/// bump tried both ways). The web build has no threads, so it runs a few milliseconds of
/// steps a frame (`NativeLineSolver`). The refine's time cap counts only the time spent in
/// steps. Run to the end, it gives what one `solve` call gives.
pub struct LineSolve {
    /// The line so far; the solution once `step` has returned true.
    pub d: Vec<f64>,
    smooth: usize,
    sweep: usize,
    best: f64,
    trial: Vec<f64>,
    width: usize,
    amp: usize,
    pass: usize,
    c: i64,
    improved: bool,
    seconds: f64,
    busy: Duration,
}

impl LineSolve {
    pub fn new(line: &RacingLine) -> LineSolve {
        let n = line.n;
        let mut d = vec![0.0f64; n];
        let jitter = line.line_seed;
        if jitter > 0 {
            let mut r = Rng::new(jitter as u64);
            for i in 0..n {
                let u = (r.next_u32() as f32) * (1.0f32 / 4294967296.0);
                let rr = u * (2.5f32 - 0.5f32) + 0.5f32;
                let x = (i as f64 / n as f64 * TAU * (2 + jitter % 5) as f64).sin() * rr as f64;
                d[i] = r32(clampf(x, -line.wmax_at[i], line.wmax_at[i]));
            }
        }
        LineSolve { d, smooth: 0, sweep: 0, best: 0.0, trial: Vec::new(), width: 0, amp: 0, pass: 0, c: 0, improved: false, seconds: 40.0, busy: Duration::ZERO }
    }

    /// Starts at the refine, from `start`.
    pub fn refining(line: &RacingLine, start: Vec<f64>, seconds: f64) -> LineSolve {
        let mut job = LineSolve::new(line);
        job.d = start;
        job.smooth = SMOOTH_STEPS.len();
        job.seconds = seconds;
        job.start_refine(line);
        job
    }

    fn start_refine(&mut self, line: &RacingLine) {
        self.best = line.lap_time_for(&self.d);
        self.trial = self.d.clone();
    }

    pub fn done(&self) -> bool {
        self.width >= REFINE_WIDTHS.len()
    }

    /// 0..1: the smoothing is the first 15%, the refine passes the rest.
    pub fn progress(&self) -> f64 {
        if self.smooth < SMOOTH_STEPS.len() {
            return 0.15 * self.smooth as f64 / SMOOTH_STEPS.len() as f64;
        }
        let passes = (REFINE_WIDTHS.len() * REFINE_AMPS.len() * 2) as f64;
        let at = ((self.width * REFINE_AMPS.len() + self.amp) * 2 + self.pass) as f64;
        (0.15 + 0.85 * at / passes).min(1.0)
    }

    /// Does the next piece of work; true once the line is solved.
    pub fn step(&mut self, line: &RacingLine) -> bool {
        if self.done() {
            return true;
        }
        let started = Instant::now();
        if self.smooth < SMOOTH_STEPS.len() {
            let h = SMOOTH_STEPS[self.smooth];
            line.smooth(&mut self.d, h, 1);
            self.sweep += 1;
            if self.sweep >= if h > 4 { 400 } else { 200 } {
                self.sweep = 0;
                self.smooth += 1;
                if self.smooth == SMOOTH_STEPS.len() {
                    // The refine's clock starts here, as in `refine`.
                    self.start_refine(line);
                    return false;
                }
            }
        } else {
            self.refine_position(line, started);
        }
        self.busy += started.elapsed();
        self.done()
    }

    fn refine_position(&mut self, line: &RacingLine, started: Instant) {
        let n = line.n as i64;
        let w = REFINE_WIDTHS[self.width];
        let amp = REFINE_AMPS[self.amp];
        let c = self.c;
        for dir in [1.0f64, -1.0] {
            self.trial.copy_from_slice(&self.d);
            for k in -w..=w {
                let i = (c + k + n).rem_euclid(n) as usize;
                let b = 0.5 * (1.0 + (PI * k as f64 / w as f64).cos());
                self.trial[i] = r32(clampf(self.trial[i] + dir * amp * b, -line.wmax_at[i], line.wmax_at[i]));
            }
            let cost = line.lap_time_for(&self.trial);
            if cost < self.best - 1e-4 {
                self.best = cost;
                std::mem::swap(&mut self.d, &mut self.trial);
                self.improved = true;
                break;
            }
        }
        self.c += (w / 3).max(2);
        if self.c < n {
            return;
        }
        // A pass is done: another at this width and amount while it helps and time allows.
        let spent = (self.busy + started.elapsed()).as_millis() as f64;
        let stop = !self.improved || spent > self.seconds * 1000.0;
        self.c = 0;
        self.improved = false;
        self.pass += 1;
        if stop || self.pass >= 2 {
            self.pass = 0;
            self.amp += 1;
            if self.amp >= REFINE_AMPS.len() {
                self.amp = 0;
                self.width += 1;
            }
        }
    }
}
