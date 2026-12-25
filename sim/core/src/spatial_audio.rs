use crate::engine_audio::{EngineControl, EngineModel, EngineVoice};
use glam::Vec3;
use std::f32::consts::{PI, TAU};
use std::sync::Arc;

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
const CULL_GAIN: f32 = 0.005;

pub struct Clip {
    pub data: Vec<f32>,
    pub rate: f32,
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
    engine: Option<EngineVoice>,
    feed: Vec<f32>,
    feed_at: f32,
    phases: [f64; 2],
    gains: [f32; 2],
    shape: Option<Shape>,
    air_z: f32,
    ring: [f32; RING],
    shaped: [f32; RING],
    write: usize,
    ears: [Ear; 2],
}

impl Voice {
    fn new(seed: usize) -> Voice {
        Voice {
            target: Target::default(),
            rpm: 1000.0,
            load: 0.0,
            limit: 0.0,
            doppler: 1.0,
            engine: None,
            feed: Vec::new(),
            feed_at: 0.0,
            phases: [seed as f64 * 7919.0, seed as f64 * 104729.0],
            gains: [0.0; 2],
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
    model: Option<Arc<EngineModel>>,
    squeal: Option<Arc<Clip>>,
    road: Option<Arc<Clip>>,
    voices: Vec<Voice>,
    scratch: Vec<f32>,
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
        SpatialMixer { rate, volume: 1.0, model: None, squeal: None, road: None, voices: Vec::new(), scratch: Vec::new() }
    }

    pub fn set_engine(&mut self, model: Option<Arc<EngineModel>>) {
        self.model = model;
        for v in &mut self.voices {
            v.engine = None;
            v.feed.clear();
            v.feed_at = 0.0;
        }
    }

    pub fn set_extras(&mut self, squeal: Option<Arc<Clip>>, road: Option<Arc<Clip>>) {
        self.squeal = squeal;
        self.road = road;
    }

    pub fn set_voice_count(&mut self, n: usize) {
        let mut seed = self.voices.len();
        self.voices.resize_with(n, || {
            seed += 1;
            Voice::new(seed)
        });
    }

    pub fn voice_count(&self) -> usize {
        self.voices.len()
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
        if frames == 0 {
            return;
        }
        let dt = frames as f32 / self.rate;
        let rear_k = one_pole(REAR_SPLIT_HZ, self.rate);
        let clips = [self.squeal.clone(), self.road.clone()];
        for vi in 0..self.voices.len() {
            let t = self.voices[vi].target;
            let shape = self.shape_for(&t);
            let volume = self.volume;
            let rate = self.rate;
            let v = &mut self.voices[vi];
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

            let from = v.shape.unwrap_or(shape);
            v.shape = Some(shape);
            let audible = t.active && from.gain.max(shape.gain) * volume > CULL_GAIN;
            let mut targets = [0.0f32; 2];
            let mut steps = [0.0f64; 2];
            if audible {
                if let Some(c) = &clips[0] {
                    targets[0] = t.squeal.clamp(0.0, 1.0).powf(0.8) * 0.5;
                    steps[0] = ((0.96 + 0.1 * (t.speed / 70.0).clamp(0.0, 1.0)) * v.doppler * c.rate / rate) as f64;
                }
                if let Some(c) = &clips[1] {
                    let sn = (t.speed / 80.0).clamp(0.0, 1.0);
                    targets[1] = sn.powf(1.4) * 0.55;
                    steps[1] = ((0.6 + 0.8 * sn) * v.doppler * c.rate / rate) as f64;
                }
            }
            let start_gains = v.gains;
            v.gains = targets;
            let engine_on = audible && self.model.is_some();
            if !engine_on {
                v.feed.clear();
                v.feed_at = 0.0;
                if !audible && start_gains[0] < 1e-5 && start_gains[1] < 1e-5 {
                    continue;
                }
            } else {
                let model = self.model.as_ref().unwrap();
                if v.engine.is_none() {
                    v.engine = Some(EngineVoice::new(model.clone(), 101 + vi as u32 * 37));
                }
                let step = v.doppler * model.rate / rate;
                let need = (v.feed_at + frames as f32 * step) as usize + 3;
                if need > v.feed.len() {
                    let extra = need - v.feed.len();
                    self.scratch.resize(extra, 0.0);
                    let ctl = EngineControl { rpm: v.rpm, load: v.load, throttle: t.throttle, limit: v.limit, gain: 1.0, interior: 0.0, cabin: 0.0, fans: 1.0 };
                    v.engine.as_mut().unwrap().render_mono(&ctl, &mut self.scratch);
                    v.feed.extend_from_slice(&self.scratch);
                }
            }
            let engine_step = if engine_on { v.doppler * self.model.as_ref().unwrap().rate / rate } else { 0.0 };
            let inv = 1.0 / frames as f32;
            for (n, frame) in out.iter_mut().enumerate() {
                let a = (n as f32 + 1.0) * inv;
                let mut s = 0.0;
                if engine_on {
                    let i = v.feed_at as usize;
                    let f = v.feed_at - i as f32;
                    s = v.feed[i] + (v.feed[i + 1] - v.feed[i]) * f;
                    v.feed_at += engine_step;
                }
                for c in 0..2 {
                    if let Some(clip) = &clips[c] {
                        let g = start_gains[c] + (targets[c] - start_gains[c]) * a;
                        if g > 1e-5 {
                            s += g * clip.read(v.phases[c]);
                        }
                        v.phases[c] += steps[c].max(0.0);
                        let len = clip.data.len() as f64;
                        if v.phases[c] >= len {
                            v.phases[c] -= len;
                        }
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
            if engine_on {
                let used = (v.feed_at as usize).min(v.feed.len().saturating_sub(2));
                v.feed.drain(..used);
                v.feed_at -= used as f32;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine_audio::EngineProfile;

    fn mixer() -> SpatialMixer {
        let mut m = SpatialMixer::new(48000.0);
        let profile = EngineProfile { cylinders: 6, flat: true, burble: 0.15, tone: 1.3, rasp: 0.8, intake: 1.1, crackle: 0.25, scream: 1.0, idle: 950.0, redline: 9000.0, ..Default::default() };
        m.set_engine(Some(EngineModel::new(profile, 48000.0)));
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
        let mut best = f64::MAX;
        for _ in 0..120 {
            let start = std::time::Instant::now();
            m.render(400, &mut out);
            best = best.min(start.elapsed().as_secs_f64());
        }
        // The fastest block, so a busy machine can't fail it.
        let per_frame = best * 1e6;
        println!("11 voices: {per_frame:.0} us per 400-frame block");
        assert!(per_frame < 1500.0);
    }
}
