use glam::Vec3;
use std::f32::consts::{PI, TAU};

pub const SPEED_OF_SOUND: f32 = 343.0;
pub const HEAD_RADIUS: f32 = 0.0875;
const RING: usize = 256;
const REF_DISTANCE: f32 = 3.0;
const ALPHA_MIN: f32 = 0.1;
const THETA_MIN_DEG: f32 = 150.0;
const PINNA_RHO: [f32; 5] = [0.5, -1.0, 0.5, -0.25, 0.25];
const PINNA_A: [f32; 5] = [1.0, 5.0, 5.0, 5.0, 5.0];
const PINNA_B: [f32; 5] = [2.0, 4.0, 7.0, 11.0, 13.0];
const PINNA_D: [f32; 5] = [1.0, 0.5, 0.5, 0.5, 0.5];
const PINNA_MIX: f32 = 0.35;
const REAR_CUT: f32 = 0.55;
const REAR_SPLIT_HZ: f32 = 2500.0;
const BROADBAND_ILD: f32 = 0.5;

pub struct Clip {
    pub data: Vec<f32>,
    pub rate: f32,
    pub anchor: f32,
}

impl Clip {
    fn read(&self, phase: f64) -> f32 {
        let n = self.data.len();
        if n == 0 {
            return 0.0;
        }
        let i = phase.floor() as usize % n;
        let f = (phase - phase.floor()) as f32;
        let a = self.data[i];
        let b = self.data[(i + 1) % n];
        a + (b - a) * f
    }
}

#[derive(Clone, Copy, Default)]
pub struct Target {
    pub position: Vec3,
    pub relative_velocity: Vec3,
    pub rpm: f32,
    pub load: f32,
    pub throttle: f32,
    pub limiter: bool,
    pub squeal: f32,
    pub speed: f32,
    pub active: bool,
}

#[derive(Clone, Copy, Default)]
struct Ear {
    delay: f32,
    b0: f32,
    b1: f32,
    a1: f32,
    x1: f32,
    y1: f32,
    rear_lp: f32,
}

impl Ear {
    fn shadow(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.b1 * self.x1 - self.a1 * self.y1;
        self.x1 = x;
        self.y1 = y;
        y
    }
}

#[derive(Clone, Copy, Default)]
struct EarShape {
    delay: f32,
    b0: f32,
    b1: f32,
    a1: f32,
    pinna: [f32; 5],
    level: f32,
}

#[derive(Clone, Copy)]
struct Shape {
    gain: f32,
    air: f32,
    rear: f32,
    ears: [EarShape; 2],
}

struct Voice {
    target: Target,
    rpm: f32,
    load: f32,
    limit: f32,
    doppler: f32,
    phases: Vec<f64>,
    gains: Vec<f32>,
    shape: Option<Shape>,
    air_z: f32,
    ring: [f32; RING],
    shaped: [f32; RING],
    write: usize,
    ears: [Ear; 2],
}

impl Voice {
    fn new(clips: usize) -> Voice {
        Voice {
            target: Target::default(),
            rpm: 1000.0,
            load: 0.0,
            limit: 0.0,
            doppler: 1.0,
            phases: (0..clips).map(|k| k as f64 * 7919.0).collect(),
            gains: vec![0.0; clips],
            shape: None,
            air_z: 0.0,
            ring: [0.0; RING],
            shaped: [0.0; RING],
            write: 0,
            ears: [Ear::default(); 2],
        }
    }

    fn tap(ring: &[f32; RING], write: usize, delay: f32) -> f32 {
        let d = delay.clamp(0.0, (RING - 2) as f32);
        let base = write as f32 + RING as f32 - d;
        let i = base.floor();
        let f = base - i;
        let i = i as usize;
        let a = ring[i % RING];
        let b = ring[(i + 1) % RING];
        a + (b - a) * f
    }
}

pub struct SpatialMixer {
    pub rate: f32,
    pub volume: f32,
    clips: Vec<Clip>,
    on: Vec<usize>,
    off: Vec<usize>,
    limiter: Option<usize>,
    squeal: Option<usize>,
    road: Option<usize>,
    voices: Vec<Voice>,
}

pub fn azimuth_elevation(p: Vec3) -> (f32, f32) {
    let d = p.length().max(1e-4);
    (p.x.atan2(-p.z), (p.y / d).clamp(-1.0, 1.0).asin())
}

pub fn woodworth_itd(azimuth: f32, elevation: f32) -> f32 {
    let lateral = (azimuth.sin() * elevation.cos()).clamp(-1.0, 1.0).asin();
    HEAD_RADIUS / SPEED_OF_SOUND * (lateral.abs() + lateral.abs().sin())
}

pub fn shadow_alpha(theta_ear: f32) -> f32 {
    let t = theta_ear.to_degrees().clamp(0.0, 180.0);
    (1.0 + ALPHA_MIN * 0.5) + (1.0 - ALPHA_MIN * 0.5) * (t / THETA_MIN_DEG * PI).cos()
}

pub fn shadow_coefficients(alpha: f32, rate: f32) -> (f32, f32, f32) {
    let w0 = SPEED_OF_SOUND / HEAD_RADIUS;
    let tk = rate / w0;
    let norm = 1.0 + tk;
    ((1.0 + alpha * tk) / norm, (1.0 - alpha * tk) / norm, (1.0 - tk) / norm)
}

pub fn pinna_delays(azimuth: f32, elevation: f32, rate: f32) -> [f32; 5] {
    let mut out = [0.0; 5];
    let scale = rate / 44100.0;
    for n in 0..5 {
        let tau = PINNA_A[n] * (azimuth * 0.5).cos() * (PINNA_D[n] * (PI * 0.5 - elevation)).sin() + PINNA_B[n];
        out[n] = tau.max(0.5) * scale;
    }
    out
}

fn one_pole(cutoff: f32, rate: f32) -> f32 {
    1.0 - (-TAU * cutoff / rate).exp()
}

impl SpatialMixer {
    pub fn new(rate: f32) -> SpatialMixer {
        SpatialMixer { rate, volume: 1.0, clips: Vec::new(), on: Vec::new(), off: Vec::new(), limiter: None, squeal: None, road: None, voices: Vec::new() }
    }

    pub fn clear_clips(&mut self) {
        self.clips.clear();
        self.on.clear();
        self.off.clear();
        self.limiter = None;
        self.squeal = None;
        self.road = None;
        self.voices.clear();
    }

    pub fn add_clip(&mut self, clip: Clip) -> usize {
        self.clips.push(clip);
        self.voices.clear();
        self.clips.len() - 1
    }

    pub fn set_engine(&mut self, on: Vec<usize>, off: Vec<usize>, limiter: Option<usize>) {
        self.on = on;
        self.off = off;
        self.limiter = limiter;
    }

    pub fn set_extras(&mut self, squeal: Option<usize>, road: Option<usize>) {
        self.squeal = squeal;
        self.road = road;
    }

    pub fn set_voice_count(&mut self, n: usize) {
        let clips = self.clips.len();
        self.voices.resize_with(n, || Voice::new(clips));
    }

    pub fn set_target(&mut self, i: usize, target: Target) {
        if i >= self.voices.len() {
            self.set_voice_count(i + 1);
        }
        self.voices[i].target = target;
    }

    fn shape_for(&self, t: &Target) -> Shape {
        let p = t.position;
        let d = p.length().max(0.3);
        let (az, el) = azimuth_elevation(p);
        let itd = woodworth_itd(az, el) * self.rate;
        let dir = p / d;
        let pinna = pinna_delays(az, el, self.rate);
        let mut ears = [EarShape::default(); 2];
        for (k, side) in [-1.0f32, 1.0].iter().enumerate() {
            let facing = (dir.x * side).clamp(-1.0, 1.0);
            let (b0, b1, a1) = shadow_coefficients(shadow_alpha(facing.acos()), self.rate);
            let far = facing < 0.0;
            ears[k] = EarShape { delay: if far { itd } else { 0.0 }, b0, b1, a1, pinna, level: 1.0 - BROADBAND_ILD * (-facing).max(0.0) };
        }
        let rear = ((-az.cos()).max(0.0)).powf(0.7) * REAR_CUT;
        let air = one_pole((18000.0 / (1.0 + d / 90.0)).min(self.rate * 0.45), self.rate);
        Shape { gain: (REF_DISTANCE / d).min(1.0), air, rear, ears }
    }

    pub fn render(&mut self, frames: usize, out: &mut Vec<[f32; 2]>) {
        out.clear();
        out.resize(frames, [0.0, 0.0]);
        if frames == 0 || self.clips.is_empty() || self.on.len() < 2 || self.on.len() != self.off.len() {
            return;
        }
        let dt = frames as f32 / self.rate;
        let rear_k = one_pole(REAR_SPLIT_HZ, self.rate);
        let n_clips = self.clips.len();
        let mut targets = vec![0.0f32; n_clips];
        let mut steps = vec![0.0f64; n_clips];
        for vi in 0..self.voices.len() {
            let t = self.voices[vi].target;
            let shape = self.shape_for(&t);
            let v = &mut self.voices[vi];
            if v.phases.len() != n_clips {
                *v = Voice::new(n_clips);
                v.target = t;
            }
            let slew = 22000.0 * dt;
            let want = t.rpm.max(300.0);
            let follow = v.rpm + (want - v.rpm) * (1.0 - (-dt / 0.03).exp());
            v.rpm = follow.clamp(v.rpm - slew, v.rpm + slew);
            let raw = t.load.clamp(0.0, 1.0);
            v.load += (raw - v.load) * (1.0 - (-dt / if raw > v.load { 0.02 } else { 0.06 }).exp());
            let lim_target = if t.limiter { 1.0 } else { 0.0 };
            v.limit += (lim_target - v.limit) * (1.0 - (-dt / if t.limiter { 0.012 } else { 0.09 }).exp());
            let radial = if t.position.length() > 1e-3 { t.relative_velocity.dot(t.position.normalize()) } else { 0.0 };
            let doppler = (SPEED_OF_SOUND / (SPEED_OF_SOUND + radial.clamp(-150.0, 150.0))).clamp(0.5, 2.0);
            v.doppler += (doppler - v.doppler) * (1.0 - (-dt / 0.05).exp());

            targets.iter_mut().for_each(|g| *g = 0.0);
            steps.iter_mut().for_each(|s| *s = 0.0);
            if t.active {
                let anchors: Vec<f32> = self.on.iter().map(|&c| self.clips[c].anchor).collect();
                let mut i0 = 0;
                while i0 < anchors.len() - 2 && v.rpm > anchors[i0 + 1] {
                    i0 += 1;
                }
                let w = ((v.rpm / anchors[i0]).ln() / (anchors[i0 + 1] / anchors[i0]).ln()).clamp(0.0, 1.0);
                let lim_mix = smooth(0.1, 0.6, v.limit);
                let on_amt = v.load.powf(0.6) * (1.0 - lim_mix);
                let off_amt = (1.0 - v.load).powf(1.4) * (1.0 - lim_mix);
                for (k, part) in [(i0, (w * PI * 0.5).cos()), (i0 + 1, (w * PI * 0.5).sin())] {
                    targets[self.on[k]] = part * on_amt;
                    targets[self.off[k]] = part * off_amt;
                }
                for (k, &c) in self.on.iter().enumerate() {
                    let s = (v.rpm / anchors[k] * v.doppler) as f64;
                    steps[c] = s;
                    steps[self.off[k]] = s;
                }
                if let Some(c) = self.limiter {
                    targets[c] = lim_mix * (0.45 + 0.55 * t.throttle);
                    steps[c] = (v.rpm / self.clips[c].anchor * v.doppler) as f64;
                }
                if let Some(c) = self.squeal {
                    targets[c] = t.squeal.clamp(0.0, 1.0).powf(0.8) * 0.5;
                    steps[c] = ((0.96 + 0.1 * (t.speed / 70.0).clamp(0.0, 1.0)) * v.doppler) as f64;
                }
                if let Some(c) = self.road {
                    let sn = (t.speed / 80.0).clamp(0.0, 1.0);
                    targets[c] = sn.powf(1.4) * 0.55;
                    steps[c] = ((0.6 + 0.8 * sn) * v.doppler) as f64;
                }
            }
            for c in 0..n_clips {
                steps[c] *= (self.clips[c].rate / self.rate) as f64;
            }
            let from = v.shape.unwrap_or(shape);
            v.shape = Some(shape);
            let start_gains = v.gains.clone();
            let inv = 1.0 / frames as f32;
            let audible = (0..n_clips).any(|c| start_gains[c] > 1e-5 || targets[c] > 1e-5);
            if !audible {
                v.gains.copy_from_slice(&targets);
                continue;
            }
            let volume = self.volume;
            let live: Vec<usize> = (0..n_clips).filter(|&c| start_gains[c] > 1e-5 || targets[c] > 1e-5).collect();
            for (n, frame) in out.iter_mut().enumerate() {
                let a = (n as f32 + 1.0) * inv;
                let mut s = 0.0;
                for &c in &live {
                    let g = start_gains[c] + (targets[c] - start_gains[c]) * a;
                    s += g * self.clips[c].read(v.phases[c]);
                    v.phases[c] += steps[c].max(0.0);
                    let len = self.clips[c].data.len() as f64;
                    if v.phases[c] >= len {
                        v.phases[c] -= len;
                    }
                }
                let air = from.air + (shape.air - from.air) * a;
                v.air_z += (s - v.air_z) * air;
                let gain = (from.gain + (shape.gain - from.gain) * a) * volume;
                v.ring[v.write] = v.air_z * gain;
                let mut pinna = 0.0;
                for k in 0..5 {
                    let tau = from.ears[0].pinna[k] + (shape.ears[0].pinna[k] - from.ears[0].pinna[k]) * a;
                    pinna += PINNA_RHO[k] * Voice::tap(&v.ring, v.write, tau);
                }
                v.shaped[v.write] = v.ring[v.write] + PINNA_MIX * pinna;
                v.write = (v.write + 1) % RING;
                let rear = from.rear + (shape.rear - from.rear) * a;
                for e in 0..2 {
                    let f = from.ears[e];
                    let g = shape.ears[e];
                    let delay = f.delay + (g.delay - f.delay) * a;
                    let x = Voice::tap(&v.shaped, v.write, delay + 1.0) * (f.level + (g.level - f.level) * a);
                    let ear = &mut v.ears[e];
                    ear.delay = delay;
                    ear.b0 = f.b0 + (g.b0 - f.b0) * a;
                    ear.b1 = f.b1 + (g.b1 - f.b1) * a;
                    ear.a1 = f.a1 + (g.a1 - f.a1) * a;
                    let y = ear.shadow(x);
                    ear.rear_lp += (y - ear.rear_lp) * rear_k;
                    frame[e] += ear.rear_lp + (y - ear.rear_lp) * (1.0 - rear);
                }
            }
            v.gains.copy_from_slice(&targets);
        }
    }
}

fn smooth(from: f32, to: f32, x: f32) -> f32 {
    let s = ((x - from) / (to - from)).clamp(0.0, 1.0);
    s * s * (3.0 - 2.0 * s)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone_clip(freq: f32, rate: f32, anchor: f32) -> Clip {
        let n = rate as usize;
        Clip { data: (0..n).map(|i| (TAU * freq * i as f32 / rate).sin() * 0.5).collect(), rate, anchor }
    }

    fn mixer() -> SpatialMixer {
        let mut m = SpatialMixer::new(48000.0);
        let mut on = Vec::new();
        let mut off = Vec::new();
        for (k, a) in [1000.0, 3000.0, 9000.0].iter().enumerate() {
            on.push(m.add_clip(tone_clip(200.0 + 300.0 * k as f32, 24000.0, *a)));
            off.push(m.add_clip(tone_clip(150.0 + 300.0 * k as f32, 24000.0, *a)));
        }
        m.set_engine(on, off, None);
        m.set_voice_count(1);
        m
    }

    fn energy(m: &mut SpatialMixer, target: Target) -> (f32, f32) {
        m.set_target(0, target);
        let mut out = Vec::new();
        for _ in 0..20 {
            m.render(480, &mut out);
        }
        let mut l = 0.0;
        let mut r = 0.0;
        for _ in 0..10 {
            m.render(480, &mut out);
            for f in &out {
                l += f[0] * f[0];
                r += f[1] * f[1];
            }
        }
        (l, r)
    }

    fn car_at(position: Vec3) -> Target {
        Target { position, rpm: 5000.0, load: 1.0, throttle: 1.0, active: true, ..Default::default() }
    }

    #[test]
    fn source_on_the_right_is_louder_in_the_right_ear() {
        let (l, r) = energy(&mut mixer(), car_at(Vec3::new(5.0, 0.0, 0.0)));
        assert!(r > l * 1.5, "left {l} right {r}");
        let (l, r) = energy(&mut mixer(), car_at(Vec3::new(-5.0, 0.0, 0.0)));
        assert!(l > r * 1.5, "left {l} right {r}");
    }

    #[test]
    fn distance_attenuates() {
        let (l1, r1) = energy(&mut mixer(), car_at(Vec3::new(0.0, 0.0, -5.0)));
        let (l2, r2) = energy(&mut mixer(), car_at(Vec3::new(0.0, 0.0, -50.0)));
        assert!((l1 + r1) > (l2 + r2) * 30.0);
    }

    #[test]
    fn inactive_voice_is_silent() {
        let mut t = car_at(Vec3::new(0.0, 0.0, -5.0));
        t.active = false;
        let (l, r) = energy(&mut mixer(), t);
        assert!(l + r < 1e-6);
    }

    #[test]
    fn itd_is_zero_ahead_and_largest_to_the_side() {
        assert!(woodworth_itd(0.0, 0.0).abs() < 1e-6);
        let side = woodworth_itd(PI * 0.5, 0.0);
        assert!((side - 0.000655).abs() < 0.00003, "{side}");
    }

    #[test]
    fn approaching_car_is_pitched_up() {
        let mut m = mixer();
        let mut t = car_at(Vec3::new(0.0, 0.0, -30.0));
        t.relative_velocity = Vec3::new(0.0, 0.0, 30.0);
        m.set_target(0, t);
        let mut out = Vec::new();
        for _ in 0..40 {
            m.render(480, &mut out);
        }
        assert!(m.voices[0].doppler > 1.05);
    }

    #[test]
    fn eleven_cars_render_quickly() {
        let mut m = mixer();
        m.set_voice_count(11);
        for i in 0..11 {
            m.set_target(i, car_at(Vec3::new(i as f32 * 3.0 - 15.0, 0.0, -10.0)));
        }
        let mut out = Vec::new();
        let start = std::time::Instant::now();
        for _ in 0..120 {
            m.render(400, &mut out);
        }
        let per_frame = start.elapsed().as_secs_f64() / 120.0 * 1e6;
        println!("11 voices: {per_frame:.0} us per 400-frame block");
        assert!(per_frame < 400.0);
    }
}
