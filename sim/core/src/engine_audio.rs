use std::f32::consts::TAU;
use std::sync::Arc;

pub mod cold_gas;
use cold_gas::{GasVoice, Jets};

pub const MAX_CYL: usize = 12;
const NF: usize = 7;
const NI: usize = 3;
const CAL_N: usize = 9;
const CAL_L: usize = 3;
const STEP: usize = 16;
const CROSS_BANKS: [f32; 8] = [0.0, 1.0, 1.0, 0.0, 1.0, 0.0, 0.0, 1.0];
const EXHAUST_F: [f32; NF] = [88.0, 168.0, 262.0, 330.0, 655.0, 1010.0, 1700.0];
const EXHAUST_Q: [f32; NF] = [3.0, 3.5, 4.0, 4.0, 4.5, 4.0, 3.0];
const EXHAUST_G: [f32; NF] = [1.5, 1.3, 1.6, 1.5, 1.6, 0.45, 0.18];
const BANK_SPLIT: [f32; NF] = [0.0, 0.0, 0.4, -0.4, 0.0, 0.0, 0.0];
const COMB_F: [f32; 2] = [265.0, 172.0];
const COMB_FB: [f32; 2] = [1.3, 0.7];
const INTAKE_F: [f32; NI] = [330.0, 610.0, 1000.0];
const INTAKE_Q: [f32; NI] = [3.0, 4.0, 4.0];
const INTAKE_G: [f32; NI] = [2.0, 1.5, 0.9];
const DIFFUSION: f32 = 0.55;
const DIFFUSION_S: [f32; 3] = [0.0031, 0.0053, 0.0089];
const PULSE_NORM: f32 = 9.481;
const INTAKE_NORM: f32 = 6.75;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct EngineProfile {
    pub cylinders: usize,
    pub flat: bool,
    pub burble: f32,
    pub tone: f32,
    pub rasp: f32,
    pub intake: f32,
    pub crackle: f32,
    pub scream: f32,
    pub idle: f32,
    pub redline: f32,
    pub electric: bool,
    pub whine: f32,
    pub inverter: f32,
    pub fan: f32,
    pub rush: f32,
}

impl Default for EngineProfile {
    fn default() -> Self {
        EngineProfile { cylinders: 8, flat: false, burble: 1.0, tone: 1.0, rasp: 0.5, intake: 0.6, crackle: 0.5, scream: 0.0, idle: 900.0, redline: 7200.0, electric: false, whine: 1.0, inverter: 0.5, fan: 0.0, rush: 1.0 }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct EngineControl {
    pub rpm: f32,
    pub load: f32,
    pub throttle: f32,
    pub limit: f32,
    pub gain: f32,
    pub interior: f32,
    pub cabin: f32,
    /// How hard the ground-effect fans run, 0 (switched off) to 1 (normal). The
    /// voice eases towards it, so the hum spins down and up rather than cutting.
    pub fans: f32,
}

impl Default for EngineControl {
    fn default() -> Self {
        EngineControl { rpm: 900.0, load: 0.0, throttle: 0.0, limit: 0.0, gain: 1.0, interior: 0.0, cabin: 0.0, fans: 1.0 }
    }
}

#[derive(Clone, Copy, Default)]
struct Biquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: f32,
    z2: f32,
}

impl Biquad {
    fn bandpass(freq: f32, q: f32, rate: f32) -> Biquad {
        let w = TAU * (freq / rate).min(0.45);
        let alpha = w.sin() / (2.0 * q);
        let a0 = 1.0 + alpha;
        Biquad { b0: alpha / a0, b1: 0.0, b2: -alpha / a0, a1: -2.0 * w.cos() / a0, a2: (1.0 - alpha) / a0, z1: 0.0, z2: 0.0 }
    }

    fn highpass(freq: f32, q: f32, rate: f32) -> Biquad {
        let w = TAU * (freq / rate).min(0.45);
        let alpha = w.sin() / (2.0 * q);
        let c = w.cos();
        let a0 = 1.0 + alpha;
        Biquad { b0: (1.0 + c) * 0.5 / a0, b1: -(1.0 + c) / a0, b2: (1.0 + c) * 0.5 / a0, a1: -2.0 * c / a0, a2: (1.0 - alpha) / a0, z1: 0.0, z2: 0.0 }
    }

    fn lowpass(freq: f32, q: f32, rate: f32) -> Biquad {
        let w = TAU * (freq / rate).min(0.45);
        let alpha = w.sin() / (2.0 * q);
        let c = w.cos();
        let a0 = 1.0 + alpha;
        Biquad { b0: (1.0 - c) * 0.5 / a0, b1: (1.0 - c) / a0, b2: (1.0 - c) * 0.5 / a0, a1: -2.0 * c / a0, a2: (1.0 - alpha) / a0, z1: 0.0, z2: 0.0 }
    }

    #[inline(always)]
    fn run(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }
}

struct Allpass {
    buf: Vec<f32>,
    at: usize,
}

impl Allpass {
    fn new(seconds: f32, rate: f32) -> Allpass {
        Allpass { buf: vec![0.0; ((seconds * rate).round() as usize).max(2)], at: 0 }
    }

    #[inline(always)]
    fn run(&mut self, x: f32) -> f32 {
        let d = self.buf[self.at];
        let y = d - DIFFUSION * x;
        self.buf[self.at] = x + DIFFUSION * y + 1e-18;
        self.at += 1;
        if self.at >= self.buf.len() {
            self.at = 0;
        }
        y
    }
}

#[derive(Clone, Copy)]
struct Rng(u32);

impl Rng {
    #[inline(always)]
    fn next(&mut self) -> u32 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.0 = x;
        x
    }

    #[inline(always)]
    fn unit(&mut self) -> f32 {
        (self.next() >> 8) as f32 * (1.0 / 16_777_216.0)
    }

    #[inline(always)]
    fn bipolar(&mut self) -> f32 {
        self.unit() * 2.0 - 1.0
    }

    fn gauss(&mut self) -> f32 {
        (self.unit() + self.unit() + self.unit() + self.unit() - 2.0) * 1.732
    }
}

pub struct EngineModel {
    pub profile: EngineProfile,
    pub rate: f32,
    n: usize,
    offs: [f32; MAX_CYL],
    delay: [f32; MAX_CYL],
    bank: [f32; MAX_CYL],
    gain: [f32; MAX_CYL],
    delta: [f32; MAX_CYL],
    two_banks: bool,
    calibrated: bool,
    rush_norm: [f32; RUSH_N],
    rumble_norm: f32,
    pre: [[f32; CAL_N]; CAL_L],
    noise: [[f32; CAL_N]; CAL_L],
    intake: [[f32; CAL_N]; CAL_L],
    mech: [[f32; CAL_N]; CAL_L],
    out: [[f32; CAL_N]; CAL_L],
}

fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn smooth(from: f32, to: f32, x: f32) -> f32 {
    let s = ((x - from) / (to - from)).clamp(0.0, 1.0);
    s * s * (3.0 - 2.0 * s)
}

impl EngineModel {
    pub fn new(profile: EngineProfile, rate: f32) -> Arc<EngineModel> {
        let mut p = profile;
        p.cylinders = p.cylinders.clamp(3, MAX_CYL);
        p.burble = p.burble.clamp(0.0, 1.0);
        p.tone = p.tone.clamp(0.5, 2.0);
        p.rasp = p.rasp.clamp(0.0, 1.0);
        p.intake = p.intake.max(0.0);
        p.crackle = p.crackle.max(0.0);
        p.scream = p.scream.clamp(0.0, 1.0);
        p.idle = p.idle.max(300.0);
        p.redline = p.redline.max(p.idle * 2.0);
        p.whine = p.whine.clamp(0.0, 2.0);
        p.inverter = p.inverter.clamp(0.0, 2.0);
        p.fan = p.fan.clamp(0.0, 2.0);
        p.rush = p.rush.clamp(0.0, 2.0);
        let n = p.cylinders;
        let two_banks = n >= 6 && n % 2 == 0;
        let mut rng = Rng(7919 + n as u32 * 2654435);
        let mut m = EngineModel {
            profile: p,
            rate,
            n,
            offs: [0.0; MAX_CYL],
            delay: [0.0; MAX_CYL],
            bank: [0.0; MAX_CYL],
            gain: [1.0; MAX_CYL],
            delta: [0.0; MAX_CYL],
            two_banks,
            calibrated: false,
            rush_norm: [1.0; RUSH_N],
            rumble_norm: 1.0,
            pre: [[1.0; CAL_N]; CAL_L],
            noise: [[1.0; CAL_N]; CAL_L],
            intake: [[1.0; CAL_N]; CAL_L],
            mech: [[1.0; CAL_N]; CAL_L],
            out: [[1.0; CAL_N]; CAL_L],
        };
        for k in 0..n {
            let mut angle = k as f32 / n as f32;
            if two_banks {
                m.bank[k] = (k % 2) as f32;
                if n == 8 {
                    m.bank[k] = lerp(m.bank[k], CROSS_BANKS[k], p.burble);
                } else if k % 2 == 1 {
                    angle += p.burble * 0.022 / n as f32 * 6.0;
                }
            } else if k % 2 == 1 {
                m.gain[k] *= 1.0 - 0.3 * p.burble;
                m.delay[k] = 0.0011 * p.burble;
            }
            m.gain[k] *= 1.0 + 0.04 * rng.gauss();
            angle += 0.0010 * rng.gauss();
            m.offs[k] = angle.rem_euclid(1.0);
            let side = if m.bank[k] > 0.5 { 1.0 } else { -1.0 };
            m.delta[k] = 0.2 * side * if two_banks { 1.0 } else { 0.0 } + 0.9 * rng.gauss();
        }
        if n == 8 && p.burble > 0.0 {
            for k in 0..8 {
                let mut gap = 1.0;
                for back in 1..8 {
                    if CROSS_BANKS[(k + 8 - back) % 8] == CROSS_BANKS[k] {
                        gap = back as f32 / 8.0;
                        break;
                    }
                }
                m.gain[k] *= 1.0 + p.burble * 0.6 * (gap / 0.25 - 1.0);
            }
        }
        if p.electric {
            // The mixer creates audible opponents on demand. Run the three-second
            // noise probes once per model, outside that first audio callback.
            m.rush_norm = rush_filters(rate).map(|filter| noise_norm(&mut [filter], rate));
            m.rumble_norm = noise_norm(&mut rumble_filters(rate), rate);
            m.calibrated = true;
            return Arc::new(m);
        }
        let probe = Arc::new(m.clone_tables());
        let mut measured = m.clone_tables();
        for pass in 0..2 {
            let source = if pass == 0 { probe.clone() } else { Arc::new(measured.clone_tables()) };
            for l in 0..CAL_L {
                for i in 0..CAL_N {
                    let load = l as f32 / (CAL_L - 1) as f32;
                    let norm = i as f32 / (CAL_N - 1) as f32;
                    let rpm = p.idle * (p.redline / p.idle).powf(norm);
                    let mut voice = EngineVoice::new(source.clone(), 977 + (i * 31 + l * 7) as u32);
                    let total = (0.34 * rate) as usize;
                    let skip = (0.06 * rate) as usize;
                    let mut buf = [0.0f32; 128];
                    let mut done = 0;
                    while done < total {
                        let t = done as f32 / total as f32;
                        let ctl = EngineControl { rpm: rpm * lerp(0.94, 1.06, t), load, throttle: load, limit: 0.0, gain: 1.0, interior: 0.0, cabin: 0.0, fans: 1.0 };
                        voice.render_mono(&ctl, &mut buf);
                        done += buf.len();
                        if done <= skip {
                            voice.acc = [0.0; 5];
                            voice.acc_n = 0.0;
                        }
                    }
                    let rms = |k: usize| ((voice.acc[k] / voice.acc_n.max(1.0)) as f32).sqrt().max(1e-6);
                    if pass == 0 {
                        measured.pre[l][i] = rms(0);
                        measured.noise[l][i] = rms(1);
                        measured.intake[l][i] = rms(2);
                        measured.mech[l][i] = rms(3);
                    } else {
                        measured.out[l][i] = level_target(load, norm, rpm / p.redline) / rms(4);
                    }
                }
            }
            measured.calibrated = true;
        }
        Arc::new(measured)
    }

    fn clone_tables(&self) -> EngineModel {
        EngineModel {
            profile: self.profile,
            rate: self.rate,
            n: self.n,
            offs: self.offs,
            delay: self.delay,
            bank: self.bank,
            gain: self.gain,
            delta: self.delta,
            two_banks: self.two_banks,
            calibrated: self.calibrated,
            rush_norm: self.rush_norm,
            rumble_norm: self.rumble_norm,
            pre: self.pre,
            noise: self.noise,
            intake: self.intake,
            mech: self.mech,
            out: self.out,
        }
    }

    fn table(&self, t: &[[f32; CAL_N]; CAL_L], norm: f32, load: f32) -> f32 {
        let x = norm.clamp(0.0, 1.0) * (CAL_N - 1) as f32;
        let i = (x as usize).min(CAL_N - 2);
        let fx = x - i as f32;
        let y = load.clamp(0.0, 1.0) * (CAL_L - 1) as f32;
        let j = (y as usize).min(CAL_L - 2);
        let fy = y - j as f32;
        lerp(lerp(t[j][i], t[j][i + 1], fx), lerp(t[j + 1][i], t[j + 1][i + 1], fx), fy)
    }
}

pub fn level_target(load: f32, norm: f32, lin: f32) -> f32 {
    let low = (1.0 - norm / 0.28).clamp(0.0, 1.0);
    let on = 0.2 * lerp(0.42, 1.0, lin.clamp(0.0, 1.0).powf(1.1));
    let off = 0.2 * lerp(0.28, 0.56, norm) * (1.0 + 0.1 * low);
    (on * on * load.powf(1.2) + off * off * (1.0 - load).powf(2.8)).sqrt()
}

pub struct EngineVoice {
    model: Arc<EngineModel>,
    rng: Rng,
    started: bool,
    phase: f64,
    inc: f32,
    rpm: f32,
    load: f32,
    throttle: f32,
    limit: f32,
    gain: f32,
    interior: f32,
    cabin: f32,
    diffuse: [[Allpass; 3]; 2],
    soft: [f32; 2],
    soft_k: f32,
    cabin_lp: [Biquad; 2],
    boom: [Biquad; 2],
    wander_slow: f32,
    wander_fast: f32,
    drift: [f32; 4],
    bank_trim: [f32; 2],
    offs: [f32; MAX_CYL],
    prev: [f32; MAX_CYL],
    amp: [f32; MAX_CYL],
    jitter: [f32; MAX_CYL],
    intake_amp: [f32; MAX_CYL],
    wa: [f32; MAX_CYL],
    wb: [f32; MAX_CYL],
    gate_left: i32,
    gate_fire: bool,
    after_cut: bool,
    comb: [Vec<f32>; 2],
    comb_at: [usize; 2],
    comb_lp: [f32; 2],
    comb_k: f32,
    comb_mix: [f32; 2],
    direct: [Biquad; 2],
    formants: [[Biquad; NF]; 2],
    intake_direct: Biquad,
    intake_bp: [Biquad; NI],
    noise_bp: Biquad,
    roar_bp: Biquad,
    mech_bp: [Biquad; 2],
    tone_lp: [Biquad; 2],
    tick_env: f32,
    tick_decay: f32,
    tick_slot: i32,
    dc: [f32; 2],
    dc_prev: [f32; 2],
    dc_k: f32,
    width: f32,
    width_inv: f32,
    spike_width: f32,
    spike_inv: f32,
    spike: f32,
    intake_width: f32,
    intake_inv: f32,
    amp_sigma: f32,
    time_sigma: f32,
    imbalance: f32,
    misfire: f32,
    pop: f32,
    exhaust_amp: f32,
    formant_gain: [[f32; NF]; 2],
    split: f32,
    intake_gain: [f32; NI],
    direct_gain: f32,
    comb_feedback: f32,
    drive: f32,
    noise_gain: f32,
    intake_level: f32,
    mech_level: f32,
    whine_level: f32,
    out_gain: f32,
    exhaust_mix: f32,
    acc: [f64; 5],
    acc_n: f64,
    motor: Option<Box<MotorVoice>>,
}

impl EngineVoice {
    pub fn new(model: Arc<EngineModel>, seed: u32) -> EngineVoice {
        let rate = model.rate;
        let p = model.profile;
        let tone = p.tone;
        let contrast = if model.n == 8 { 0.4 } else { 1.0 };
        let mut formants = [[Biquad::default(); NF]; 2];
        let mut comb = [Vec::new(), Vec::new()];
        for b in 0..2 {
            let detune = if b == 0 { 1.0 } else { 1.0 + 0.015 * (0.4 + 0.6 * p.burble.max(if p.flat { 0.6 } else { 0.0 })) };
            for k in 0..NF {
                formants[b][k] = Biquad::bandpass(EXHAUST_F[k] * tone * detune, EXHAUST_Q[k], rate);
            }
            let comb_f = if !model.two_banks { COMB_F[1] } else if b == 0 { COMB_F[0] } else { lerp(COMB_F[0], COMB_F[1], contrast) };
            let len = (rate / (comb_f * tone)).round().max(4.0) as usize;
            comb[b] = vec![0.0; len];
        }
        let intake_tone = lerp(1.0, tone, 0.5);
        let mut intake_bp = [Biquad::default(); NI];
        for k in 0..NI {
            intake_bp[k] = Biquad::bandpass(INTAKE_F[k] * intake_tone, INTAKE_Q[k], rate);
        }
        let mut wa = [0.0; MAX_CYL];
        let mut wb = [0.0; MAX_CYL];
        for i in 0..model.n {
            if model.two_banks {
                wa[i] = 1.0 - model.bank[i];
                wb[i] = model.bank[i];
            } else {
                wa[i] = 1.0;
            }
        }
        EngineVoice {
            rng: Rng(seed.wrapping_mul(2654435761).max(1)),
            started: false,
            phase: (seed % 97) as f64 / 97.0,
            inc: 0.0,
            rpm: p.idle,
            load: 0.0,
            throttle: 0.0,
            limit: 0.0,
            gain: 0.0,
            interior: 0.0,
            cabin: 0.0,
            diffuse: [DIFFUSION_S.map(|t| Allpass::new(t, rate)), DIFFUSION_S.map(|t| Allpass::new(t, rate))],
            soft: [0.0; 2],
            soft_k: 1.0,
            cabin_lp: [Biquad::lowpass(900.0, 0.6, rate); 2],
            boom: [Biquad::bandpass(58.0, 2.2, rate), Biquad::bandpass(118.0, 2.0, rate)],
            wander_slow: 0.0,
            wander_fast: 0.0,
            drift: [0.0; 4],
            bank_trim: [1.0; 2],
            offs: model.offs,
            prev: [0.0; MAX_CYL],
            amp: [1.0; MAX_CYL],
            jitter: [0.0; MAX_CYL],
            intake_amp: [1.0; MAX_CYL],
            wa,
            wb,
            gate_left: 0,
            gate_fire: true,
            after_cut: false,
            comb,
            comb_at: [0; 2],
            comb_lp: [0.0; 2],
            comb_k: 1.0 - (-TAU * 2600.0 / rate).exp(),
            comb_mix: if model.two_banks { [COMB_FB[0], lerp(COMB_FB[0], COMB_FB[1], contrast)] } else { [1.0, 1.0] },
            direct: [Biquad::highpass(35.0, 0.7, rate); 2],
            formants,
            intake_direct: Biquad::highpass(70.0, 0.7, rate),
            intake_bp,
            noise_bp: Biquad::bandpass(1700.0 * tone, 0.8, rate),
            roar_bp: Biquad::bandpass(520.0 * tone, 0.6, rate),
            mech_bp: [Biquad::bandpass(2800.0, 2.0, rate), Biquad::bandpass(4600.0, 2.0, rate)],
            tone_lp: [Biquad::lowpass(7000.0, 0.6, rate); 2],
            tick_env: 0.0,
            tick_decay: (-1.0 / (0.0006 * rate)).exp(),
            tick_slot: 0,
            dc: [0.0; 2],
            dc_prev: [0.0; 2],
            dc_k: 1.0 - TAU * 22.0 / rate,
            width: 0.05,
            width_inv: 20.0,
            spike_width: 0.01,
            spike_inv: 100.0,
            spike: 0.0,
            intake_width: 0.2,
            intake_inv: 5.0,
            amp_sigma: 0.05,
            time_sigma: 0.0,
            imbalance: 0.0,
            misfire: 0.0,
            pop: 0.0,
            exhaust_amp: 1.0,
            formant_gain: [EXHAUST_G; 2],
            split: if model.two_banks { contrast * (0.5 + 0.5 * p.burble.max(if p.flat { 0.6 } else { 0.0 })) } else { 0.0 },
            intake_gain: INTAKE_G,
            direct_gain: 1.0,
            comb_feedback: 0.3,
            drive: 1.0,
            noise_gain: 0.0,
            intake_level: 0.0,
            mech_level: 0.0,
            whine_level: 0.0,
            out_gain: 0.0,
            exhaust_mix: 1.0,
            acc: [0.0; 5],
            acc_n: 0.0,
            motor: if p.electric { Some(Box::new(MotorVoice::new(&model, seed))) } else { None },
            model,
        }
    }

    pub fn model(&self) -> &Arc<EngineModel> {
        &self.model
    }

    fn update(&mut self, ctl: &EngineControl, samples: usize) -> f32 {
        let model = self.model.clone();
        let m = &*model;
        let p = m.profile;
        let rate = m.rate;
        let dt = samples as f32 / rate;
        let want_rpm = ctl.rpm.clamp(250.0, p.redline * 1.25);
        if !self.started {
            self.started = true;
            self.rpm = want_rpm;
            self.load = ctl.load.clamp(0.0, 1.0);
            self.throttle = ctl.throttle.clamp(0.0, 1.0);
            self.limit = ctl.limit.clamp(0.0, 1.0);
            self.gain = ctl.gain;
            self.interior = ctl.interior;
            self.cabin = ctl.cabin;
            self.inc = self.rpm / (120.0 * rate);
        }
        let k = 1.0 - (-dt / 0.008).exp();
        self.rpm += (want_rpm - self.rpm) * k;
        self.load += (ctl.load.clamp(0.0, 1.0) - self.load) * k;
        self.throttle += (ctl.throttle.clamp(0.0, 1.0) - self.throttle) * k;
        self.limit += (ctl.limit.clamp(0.0, 1.0) - self.limit) * k;
        self.gain += (ctl.gain - self.gain) * (1.0 - (-dt / 0.012).exp());
        self.interior += (ctl.interior - self.interior) * k;
        self.cabin += (ctl.cabin.clamp(0.0, 1.0) - self.cabin) * k;

        let rpm = self.rpm;
        let cycle = 120.0 / rpm;
        let norm = ((rpm / p.idle).max(1.0).ln() / (p.redline / p.idle).ln()).clamp(0.0, 1.0);
        let lin = (rpm / p.redline).clamp(0.0, 1.0);
        let low = (1.0 - norm / 0.28).clamp(0.0, 1.0);
        let load = self.load;
        let on = load.powf(0.6);
        let off = 1.0 - on;

        let wander = lerp(0.006, 0.0012, (norm * 3.0).min(1.0)) * (1.0 + 1.5 * off * (1.0 - low));
        let ks = (dt / 0.30).min(1.0);
        let kf = (dt / 0.035).min(1.0);
        self.wander_slow += (self.rng.bipolar() * 1.732 * (2.0 / ks).sqrt() - self.wander_slow) * ks;
        self.wander_fast += (self.rng.bipolar() * 0.866 * (2.0 / kf).sqrt() - self.wander_fast) * kf;
        let rpm_now = rpm * (1.0 + wander * (self.wander_slow + self.wander_fast).clamp(-2.5, 2.5));
        let target_inc = rpm_now / (120.0 * rate);

        let sharp = (0.6 + 0.8 * p.rasp) * (0.8 + 0.85 * p.scream * lin * lin);
        let t_on = (0.00030 + 0.020 * cycle.min(0.04) + 0.004 * (cycle - 0.04).max(0.0)) / sharp;
        let t_off = (0.00070 + 0.002 * cycle + 0.0004 * low) * 1.3 / (0.6 + 0.5 * p.rasp + 0.3 * p.scream);
        let kd = (dt / 0.045).min(1.0);
        for d in self.drift.iter_mut() {
            *d += (self.rng.bipolar() * 1.732 * (2.0 / kd).sqrt() - *d) * kd;
            *d = d.clamp(-2.5, 2.5);
        }
        let depth = 1.0 + 1.2 * off * (1.0 - 0.7 * low);
        let t_pulse = lerp(t_off, t_on, on) * (1.0 + 0.12 * depth * self.drift[1]);
        self.bank_trim = [1.0 + 0.05 * depth * self.drift[2], 1.0 - 0.05 * depth * self.drift[2]];
        self.width = (t_pulse / cycle).clamp(0.002, 0.45);
        self.width_inv = 1.0 / self.width;
        self.spike_width = self.width * 0.28;
        self.spike_inv = 1.0 / self.spike_width;
        self.spike = on * (0.25 + 0.75 * p.rasp) * 0.9 * lerp(1.0, lin.powf(2.2) * 1.2, 0.5 + 0.5 * p.scream) + 0.1 * low * off;
        self.intake_width = lerp(0.30, 0.24, lin);
        self.intake_inv = 1.0 / self.intake_width;
        self.amp_sigma = lerp(lerp(0.20, 0.045, low), 0.05, on);
        self.time_sigma = lerp(lerp(0.0030, 0.0008, low), 0.0006, on) * lerp(1.0, 0.45, lin);
        self.imbalance = lerp(lerp(0.26, 0.07, low), 0.20, on);
        self.misfire = off * 0.05 * (1.0 - low);
        self.pop = off * p.crackle * 0.012 * norm;
        self.exhaust_amp = lerp(0.3, 1.0, on) * (1.0 + 0.03 * depth * self.drift[0]);
        for i in 0..m.n {
            self.offs[i] = m.offs[i] + m.delay[i] / cycle;
        }

        let calm = (1.0 - norm / 0.5).clamp(0.0, 1.0) * off;
        let top = 1.0 - 0.3 * norm * (1.0 - p.scream) + 4.6 * p.scream * lin.powf(3.0) * on;
        for k in 0..NF {
            let f = EXHAUST_F[k];
            let mut g = EXHAUST_G[k];
            if f > 800.0 {
                g *= top * lerp(0.45, 1.0, on);
            } else if f > 500.0 {
                g *= 1.0 + 0.55 * p.scream * lin.powf(3.0) * on;
            }
            if f > 500.0 {
                g *= 1.0 - 0.1 * calm;
            } else if f > 240.0 {
                g *= 1.0 - 0.35 * calm;
            } else if f > 150.0 {
                g *= 1.0 + 0.5 * calm;
            } else {
                g *= 1.0 + 1.2 * calm;
            }
            let split = self.split * BANK_SPLIT[k] * (1.0 - 0.7 * low);
            self.formant_gain[0][k] = g * (1.0 + split);
            self.formant_gain[1][k] = g * (1.0 - split);
        }
        self.direct_gain = lerp(0.7, 1.0, on);
        self.comb_feedback = lerp(0.42, 0.34, on) * (1.0 - 0.6 * low);
        let flap = p.scream * smooth(0.62, 0.9, lin) * on;
        self.intake_gain[0] = INTAKE_G[0] * (1.0 + 0.6 * low);
        self.intake_gain[1] = INTAKE_G[1] * (1.0 + 1.4 * flap) * (1.0 - 0.3 * low);
        self.intake_gain[2] = INTAKE_G[2] * (1.0 + 2.2 * flap) * (1.0 - 0.4 * low);

        let pre = m.table(&m.pre, norm, load);
        let d = lerp(0.5 + 0.3 * low, 1.0, on);
        self.drive = d / (3.0 * pre);
        let sat = (d / 3.0) / (1.0 + (d / 3.0) * (d / 3.0)).sqrt();
        let flow_rel = (0.045 + 0.10 * norm * norm) * (0.4 + 1.2 * p.rasp) * lerp(0.9, 1.0, on) * (1.0 - 0.92 * low);
        let intake_rel = p.intake * (0.22 + (0.3 + 0.28 * p.scream) * lin.powf(1.5) + 0.3 * flap) * on * (1.0 + 0.5 * self.interior + 0.7 * self.cabin) + 0.05 * off * (1.0 + 1.5 * self.cabin);
        let mech_rel = lerp(0.07 + 0.05 * norm, 0.025 + 0.02 * norm, on) * (1.0 - 0.8 * low) * (1.0 + 0.8 * self.interior + 1.0 * self.cabin);
        let whine_rel = (0.006 + 0.012 * norm) * (1.0 - low);
        self.exhaust_mix = 1.0 - 0.25 * self.interior;
        let soft_hz = 16000.0 * (4800.0f32 / 16000.0).powf(calm);
        self.soft_k = 1.0 - (-TAU * soft_hz / rate).exp();
        if m.calibrated {
            self.noise_gain = flow_rel * pre / m.table(&m.noise, norm, load);
            self.intake_level = intake_rel * sat / m.table(&m.intake, norm, load) * (1.0 + 0.12 * self.drift[3]);
            self.mech_level = mech_rel * sat / m.table(&m.mech, norm, load);
            self.whine_level = whine_rel * sat;
            let lim = smooth(0.1, 0.6, self.limit);
            self.out_gain = m.table(&m.out, norm, load) * self.gain * (1.0 - 0.45 * self.cabin) * lerp(1.0, 0.5 + 0.5 * self.throttle, lim);
        } else {
            self.noise_gain = 0.0;
            self.intake_level = 0.0;
            self.mech_level = 0.0;
            self.whine_level = 0.0;
            self.out_gain = 1.0;
        }
        target_inc
    }

    #[inline(always)]
    fn fire(&mut self, i: usize) {
        let base = self.model.gain[i] * (1.0 + self.imbalance * self.model.delta[i]).max(0.1);
        let cylinders = self.model.n;
        let g = self.rng.gauss();
        let mut amp = base * (1.0 + self.amp_sigma * g).max(0.05);
        let mut intake = 1.0 + 0.03 * g;
        let chance = self.rng.unit();
        if chance < self.misfire {
            amp *= 0.15;
        } else if chance < self.misfire + self.pop {
            amp *= 2.4;
        }
        if self.limit > 0.35 {
            if self.gate_left <= 0 {
                self.gate_fire = !self.gate_fire;
                let span = (self.rng.next() % 4) as i32;
                let scale = cylinders as f32 / 6.0;
                self.gate_left = (((if self.gate_fire { 9 } else { 8 }) + span) as f32 * scale).round() as i32;
            }
            self.gate_left -= 1;
            if !self.gate_fire {
                amp *= 0.1;
                intake *= 0.75;
                self.after_cut = true;
            } else if self.after_cut {
                amp *= 1.4;
                self.after_cut = false;
            }
        } else {
            self.gate_fire = true;
            self.gate_left = 0;
            self.after_cut = false;
        }
        self.amp[i] = amp * self.exhaust_amp;
        self.intake_amp[i] = intake;
        self.jitter[i] = self.time_sigma * (self.rng.unit() + self.rng.unit());
    }

    fn render_block(&mut self, ctl: &EngineControl, frames: usize, mut emit: impl FnMut(usize, f32, f32)) {
        if let Some(motor) = self.motor.as_mut() {
            motor.render(ctl, frames, &mut emit);
            return;
        }
        let n = self.model.n;
        let two = self.model.two_banks;
        let tick_slots = (2 * n) as f32;
        let mut at = 0;
        while at < frames {
            let count = STEP.min(frames - at);
            let target = self.update(ctl, count);
            let dinc = (target - self.inc) / count as f32;
            for s in 0..count {
                self.inc += dinc;
                self.phase += self.inc as f64;
                if self.phase >= 1.0 {
                    self.phase -= 1.0;
                }
                let p = self.phase as f32;
                let mut ea = 0.0f32;
                let mut eb = 0.0f32;
                let mut it = 0.0f32;
                for i in 0..n {
                    let mut x = p - self.offs[i];
                    if x < 0.0 {
                        x += 1.0;
                    }
                    if x < self.prev[i] - 0.5 {
                        self.fire(i);
                    }
                    self.prev[i] = x;
                    let xe = x - self.jitter[i];
                    if xe >= 0.0 && xe < self.width {
                        let u = xe * self.width_inv;
                        let v = 1.0 - u;
                        let mut sh = u * v * v * v;
                        if xe < self.spike_width {
                            let u2 = xe * self.spike_inv;
                            let v2 = 1.0 - u2;
                            sh += self.spike * u2 * v2 * v2 * v2;
                        }
                        let sh = sh * self.amp[i] * PULSE_NORM;
                        ea += sh * self.wa[i];
                        eb += sh * self.wb[i];
                    }
                    let mut xi = x - 0.31;
                    if xi < 0.0 {
                        xi += 1.0;
                    }
                    if xi < self.intake_width {
                        let u = xi * self.intake_inv;
                        let v = 1.0 - u;
                        it += self.intake_amp[i] * u * v * v * INTAKE_NORM;
                    }
                }
                let white = self.rng.bipolar();
                let slot = (p * tick_slots + 0.37) as i32;
                if slot != self.tick_slot {
                    self.tick_slot = slot;
                    self.tick_env = 0.4 + 0.6 * self.rng.unit();
                }
                self.tick_env *= self.tick_decay;
                let tick = self.rng.bipolar() * self.tick_env;
                let mech = self.mech_bp[0].run(tick) + 0.6 * self.mech_bp[1].run(tick);
                let breath = white * (ea + eb) + 1e-18;
                let flow = self.noise_bp.run(breath) + 0.9 * self.roar_bp.run(breath);

                let mut y = [0.0f32; 2];
                let banks = if two { 2 } else { 1 };
                let input = [ea * self.bank_trim[0], eb * self.bank_trim[1]];
                for b in 0..banks {
                    let len = self.comb[b].len();
                    let idx = self.comb_at[b];
                    let delayed = self.comb[b][idx];
                    self.comb_lp[b] += (delayed - self.comb_lp[b]) * self.comb_k;
                    let c = input[b] + self.comb_feedback * self.comb_mix[b] * self.comb_lp[b] + 1e-18;
                    self.comb[b][idx] = c;
                    self.comb_at[b] = if idx + 1 >= len { 0 } else { idx + 1 };
                    let mut acc = self.direct_gain * self.direct[b].run(c);
                    for k in 0..NF {
                        acc += self.formant_gain[b][k] * self.formants[b][k].run(c);
                    }
                    y[b] = acc;
                }
                if !two {
                    y[1] = y[0];
                }
                let second = if two { 0.8 } else { 1.0 };
                let noise = flow * self.noise_gain;
                let mut xa = (y[0] + noise) * self.drive;
                xa /= (1.0 + xa * xa).sqrt();
                let mut xb = (y[1] + noise * second) * self.drive;
                xb /= (1.0 + xb * xb).sqrt();
                let mut intake = 0.5 * self.intake_direct.run(it + 1e-18);
                for k in 0..NI {
                    intake += self.intake_gain[k] * self.intake_bp[k].run(it);
                }
                let whine = fast_sin(p * 23.0) + 0.5 * fast_sin(p * 37.0);
                let mid = intake * self.intake_level + mech * self.mech_level + whine * self.whine_level;
                let ex = self.exhaust_mix;
                let mut el = (xa * 0.8 + xb * 0.5) * ex;
                let mut er = (xa * 0.5 + xb * 0.8) * ex;
                if self.cabin > 0.002 {
                    let boom = self.boom[0].run(el + er) * 0.9 + self.boom[1].run(el + er) * 0.5;
                    el += (self.cabin_lp[0].run(el) * 0.8 + boom - el) * self.cabin;
                    er += (self.cabin_lp[1].run(er) * 0.8 + boom - er) * self.cabin;
                }
                let mut l = self.tone_lp[0].run(el + mid);
                let mut r = self.tone_lp[1].run(er + mid);
                for k in 0..3 {
                    l = self.diffuse[0][k].run(l);
                    r = self.diffuse[1][k].run(r);
                }
                self.soft[0] += (l - self.soft[0]) * self.soft_k;
                self.soft[1] += (r - self.soft[1]) * self.soft_k;
                let l = self.soft[0];
                let r = self.soft[1];
                let ol = l - self.dc_prev[0] + self.dc_k * self.dc[0];
                self.dc_prev[0] = l;
                self.dc[0] = ol;
                let or = r - self.dc_prev[1] + self.dc_k * self.dc[1];
                self.dc_prev[1] = r;
                self.dc[1] = or;
                self.acc[0] += (y[0] * y[0] + y[1] * y[1]) as f64 * 0.5;
                self.acc[1] += (flow * flow) as f64;
                self.acc[2] += (intake * intake) as f64;
                self.acc[3] += (mech * mech) as f64;
                self.acc[4] += (ol * ol + or * or) as f64 * 0.5;
                emit(at + s, ol * self.out_gain, or * self.out_gain);
            }
            self.acc_n += count as f64;
            at += count;
        }
        if self.acc_n > 1e9 {
            self.acc = [0.0; 5];
            self.acc_n = 0.0;
        }
    }

    /// The followed car shares engine volume, distance, reverb and pause fades.
    pub fn render_drive(&mut self, ctl: &EngineControl, jets: Jets, out: &mut [[f32; 2]]) {
        self.render_stereo(ctl, out);
        if let Some(motor) = &mut self.motor {
            motor.gas.mix(jets, ctl, out);
        }
    }

    pub fn render_stereo(&mut self, ctl: &EngineControl, out: &mut [[f32; 2]]) {
        let frames = out.len();
        self.render_block(ctl, frames, |i, l, r| out[i] = [l, r]);
    }

    pub fn render_mono(&mut self, ctl: &EngineControl, out: &mut [f32]) {
        let frames = out.len();
        self.render_block(ctl, frames, |i, l, r| out[i] = (l + r) * 0.5);
    }
}

// Electric drive. Keep the gear mesh and motor orders locked to their shafts.
// Modulating the whole gearbox at wheel speed gave both the whine and the
// surrounding noise a very audible periodic chop, especially under acceleration.
// The housing resonances instead bring out different orders as speed rises.
const MESH_1: f32 = 21.0;
const MESH_2: f32 = 25.0 / 2.905;
const EM: usize = 0;
const M1: usize = 1;
const M2: usize = 2;
const MOTOR_N: usize = 13;
// (family, order as a multiple of the family's base, gain)
// The shaft and its second harmonic carry the launch through the mounts.
// The electrical orders and two reduction meshes take over higher up.
const PARTIALS: [(usize, f32, f32); MOTOR_N] = [
    (EM, 1.0, 0.86),
    (EM, 2.0, 0.76),
    (EM, 3.0, 0.62),
    (EM, 6.0, 0.52),
    (EM, 12.0, 0.42),
    (EM, 18.0, 0.17),
    (EM, 24.0, 0.20),
    (EM, 36.0, 0.30),
    (EM, 48.0, 0.24),
    (M1, MESH_1, 0.71),
    (M1, MESH_1 * 2.0, 0.53),
    (M2, 1.0, 0.61),
    (M2, 2.0, 0.21),
];
const FAMILY_LEVEL: [f32; 3] = [0.69, 0.54, 0.76];
const FAMILY_PAN: [[f32; 2]; 3] = [[1.0, 1.0], [1.12, 0.9], [0.9, 1.12]];
// Housing resonances (Hz, Q, gain).
const BODY: [(f32, f32, f32); 6] = [(112.0, 1.8, 0.90), (215.0, 2.3, 0.55), (410.0, 2.6, 0.58), (740.0, 3.0, 0.56), (1320.0, 3.0, 0.64), (2250.0, 3.4, 0.42)];
const BODY_FLOOR: f32 = 0.25;
const BODY_LOW_CUT_HZ: f32 = 52.0;
const BODY_TOP_HZ: f32 = 3250.0;
const BODY_TOP_CABIN_HZ: f32 = 2000.0;
const MOTOR_LEVEL: f32 = 0.12;
const MOTOR_COAST: f32 = 0.10;
const MOTOR_REGEN: f32 = 0.46;
// Broadband mechanical noise and low, structure-borne vibration.
const RUSH_N: usize = 4;
const RUSH: [(f32, f32, f32); RUSH_N] = [(420.0, 1.35, 0.93), (850.0, 1.3, 0.73), (1740.0, 1.8, 0.67), (3170.0, 1.8, 0.75)];
const RUSH_LEVEL: f32 = 0.54;
const RUMBLE_LOW_HZ: f32 = 40.0;
const RUMBLE_HIGH_HZ: f32 = 140.0;
const RUMBLE_LEVEL: f32 = 0.66;
const PWM_HZ: f32 = 4800.0;
const PWM_ORDER: f32 = 12.0;
const PWM_LEVEL: f32 = 0.07;
const FAN_BODY_HZ: f32 = 420.0;
const FAN_AIR_HZ: f32 = 1500.0;
const FAN_AIR_MIX: f32 = 0.35;
const FAN_LOW_CUT_HZ: f32 = 140.0;
const FAN_TAME_HZ: f32 = 2600.0;
const FAN_BLADE_HZ: f32 = 190.0;
const FAN_LEVEL: f32 = 0.068;
const FAN_NOISE_GAIN: f32 = 3.9;
const FAN_BLADE_MIX: f32 = 0.1;

// How strongly the housing radiates a tone at f: resonant peaks over a floor,
// with a low cut so the first orders off the line don't thump and a steep top
// so nothing turns shrill. The cabin hears much less of the top.
fn body(f: f32, cabin: f32) -> f32 {
    let mut h = BODY_FLOOR;
    for (f0, q, g) in BODY {
        let d = q * (f / f0 - f0 / f.max(1.0));
        h += g / (1.0 + d * d).sqrt();
    }
    let low = (f / BODY_LOW_CUT_HZ) * (f / BODY_LOW_CUT_HZ);
    let x = f / lerp(BODY_TOP_HZ, BODY_TOP_CABIN_HZ, cabin);
    h * low / (1.0 + low) / (1.0 + x * x * x * x).sqrt()
}

fn rolloff(f: f32) -> f32 {
    let x = f / BODY_TOP_HZ;
    1.0 / (1.0 + x * x * x * x).sqrt()
}

#[inline(always)]
fn wrap(turns: f32) -> f32 {
    if turns >= 1.0 {
        turns - turns.floor()
    } else {
        turns
    }
}

fn rush_filters(rate: f32) -> [Biquad; RUSH_N] {
    RUSH.map(|(freq, q, _)| Biquad::bandpass(freq, q, rate))
}

fn rumble_filters(rate: f32) -> [Biquad; 2] {
    [Biquad::highpass(RUMBLE_LOW_HZ, 0.7, rate), Biquad::lowpass(RUMBLE_HIGH_HZ, 0.6, rate)]
}

// The gain that brings a filter chain's output on uniform white noise to unit
// variance.
fn noise_norm(chain: &mut [Biquad], rate: f32) -> f32 {
    let mut rng = Rng(12345);
    let n = (rate * 3.0) as usize;
    let mut acc = 0.0f64;
    for i in 0..n {
        let mut y = rng.bipolar();
        for b in chain.iter_mut() {
            y = b.run(y);
        }
        if i > n / 3 {
            acc += (y * y) as f64;
        }
    }
    1.0 / ((acc / (n - n / 3) as f64).sqrt() as f32).max(1e-6)
}

struct MotorVoice {
    gas: GasVoice,
    rate: f32,
    p: EngineProfile,
    rng: Rng,
    started: bool,
    rpm: f32,
    rpm_lag: f32,
    drive: f32,
    mount_load: f32,
    regen: f32,
    gain: f32,
    cabin: f32,
    fan_speed: f32,
    fans: f32,
    rot: f64,
    mesh: f32,
    inc: f32,
    side: [f32; 3],
    blade: f32,
    amp: [f32; MOTOR_N],
    pwm_amp: [f32; 3],
    rush_amp: [f32; RUSH_N],
    rumble_amp: f32,
    fan_amp: f32,
    out: f32,
    wobble: [f32; MOTOR_N + 1],
    rush: [Biquad; RUSH_N],
    rush_norm: [f32; RUSH_N],
    rumble: [Biquad; 2],
    rumble_norm: f32,
    fan_body: [Biquad; 2],
    fan_air: [Biquad; 2],
    fan_low_cut: [Biquad; 2],
    fan_tame: [Biquad; 2],
}

impl MotorVoice {
    fn new(model: &EngineModel, seed: u32) -> MotorVoice {
        let rate = model.rate;
        let mut v = MotorVoice {
            gas: GasVoice::new(rate),
            rate,
            p: model.profile,
            rng: Rng(seed.wrapping_mul(2246822519).max(1)),
            started: false,
            rpm: 0.0,
            rpm_lag: 0.0,
            drive: 0.0,
            mount_load: 0.0,
            regen: 0.0,
            gain: 0.0,
            cabin: 0.0,
            fan_speed: 1.0,
            fans: 1.0,
            rot: (seed % 89) as f64 / 89.0,
            mesh: (seed % 31) as f32 / 31.0,
            inc: 0.0,
            side: [0.0; 3],
            blade: 0.0,
            amp: [0.0; MOTOR_N],
            pwm_amp: [0.0; 3],
            rush_amp: [0.0; RUSH_N],
            rumble_amp: 0.0,
            fan_amp: 0.0,
            out: 0.0,
            wobble: [0.0; MOTOR_N + 1],
            rush: rush_filters(rate),
            rush_norm: model.rush_norm,
            rumble: rumble_filters(rate),
            rumble_norm: model.rumble_norm,
            fan_body: [Biquad::default(); 2],
            fan_air: [Biquad::default(); 2],
            fan_low_cut: [Biquad::highpass(FAN_LOW_CUT_HZ, 0.7, rate); 2],
            fan_tame: [Biquad::lowpass(FAN_TAME_HZ, 0.6, rate); 2],
        };
        v.tune_fan(1.0, 0.0);
        v
    }

    fn tune_fan(&mut self, speed: f32, cabin: f32) {
        let rate = self.rate;
        for c in 0..2 {
            let mut body = Biquad::bandpass(FAN_BODY_HZ * speed, 0.7, rate);
            body.z1 = self.fan_body[c].z1;
            body.z2 = self.fan_body[c].z2;
            self.fan_body[c] = body;
            let mut air = Biquad::lowpass(FAN_AIR_HZ * speed * (1.0 - 0.3 * cabin), 0.6, rate);
            air.z1 = self.fan_air[c].z1;
            air.z2 = self.fan_air[c].z2;
            self.fan_air[c] = air;
        }
    }

    fn update(&mut self, ctl: &EngineControl, samples: usize) -> Targets {
        let p = self.p;
        let dt = samples as f32 / self.rate;
        let want_rpm = ctl.rpm.clamp(0.0, p.redline * 1.25);
        // Full throttle is full power on an electric car, even where the torque
        // curve has fallen away, so the pedal keeps the whine up at speed.
        let load = ctl.load.clamp(0.0, 1.0).max(0.9 * ctl.throttle.clamp(0.0, 1.0)) * (1.0 - 0.6 * ctl.limit.clamp(0.0, 1.0));
        if !self.started {
            self.started = true;
            self.rpm = want_rpm;
            self.rpm_lag = want_rpm;
            self.drive = load;
            self.mount_load = load * smooth(0.006, 0.014, want_rpm / p.redline);
            self.gain = ctl.gain;
            self.cabin = ctl.cabin.clamp(0.0, 1.0);
            self.fans = ctl.fans.clamp(0.0, 1.0);
            self.inc = want_rpm / (60.0 * self.rate);
        }
        // Wheelspin under traction control makes rpm hunt at several hertz,
        // which a whine shows as vibrato. Two short lags smooth that out while
        // the pitch still tracks the car.
        let k = 1.0 - (-dt / 0.008).exp();
        let lag = lerp(0.035, 0.07, smooth(0.025, 0.13, self.rpm / p.redline));
        let kp = 1.0 - (-dt / lag).exp();
        self.rpm_lag += (want_rpm - self.rpm_lag) * kp;
        self.rpm += (self.rpm_lag - self.rpm) * kp;
        self.drive += (load - self.drive) * (1.0 - (-dt / if load > self.drive { 0.022 } else { 0.075 }).exp());
        self.gain += (ctl.gain - self.gain) * (1.0 - (-dt / 0.012).exp());
        self.cabin += (ctl.cabin.clamp(0.0, 1.0) - self.cabin) * k;
        let lin = (self.rpm / p.redline).clamp(0.0, 1.0);
        let regen = (1.0 - ctl.throttle.clamp(0.0, 1.0) / 0.08).clamp(0.0, 1.0) * smooth(0.02, 0.08, lin);
        self.regen += (regen - self.regen) * (1.0 - (-dt / 0.15).exp());

        let kw = (dt / 0.25).min(1.0);
        for w in self.wobble.iter_mut() {
            *w += (self.rng.bipolar() * 1.732 * (2.0 / kw).sqrt() - *w) * kw;
            *w = w.clamp(-2.5, 2.5);
        }
        let rot_hz = self.rpm / 60.0;
        let cabin = self.cabin;

        // Torque loads the gear teeth and drives current through the windings,
        // so it raises every family and brightens each one's upper harmonics.
        // Regen does the same from the other flank, a little softer. Coasting
        // leaves the meshes turning unloaded and the windings nearly silent.
        let torque = self.drive;
        let w_regen = self.regen * (1.0 - torque);
        let pull = MOTOR_COAST + (1.0 - MOTOR_COAST) * torque.powf(0.8);
        let moving = smooth(0.006, 0.027, lin);
        // On the grid the pedal may already be down. Let the mounts take
        // up the load when the shaft starts turning, then again on tip-in.
        let transmitted = torque * smooth(0.006, 0.014, self.rpm_lag / p.redline);
        self.mount_load += (transmitted - self.mount_load) * (1.0 - (-dt / 0.18).exp());
        let take_up = (transmitted - self.mount_load).max(0.0);
        let level = lerp(pull, MOTOR_REGEN, w_regen) * moving * p.whine * MOTOR_LEVEL;
        let dull = 1.0 + 0.75 * (1.0 - torque.max(0.85 * w_regen));
        let current = 0.3 + 0.7 * torque.max(w_regen);
        // Current is strongest low in the speed range. In the cabin the
        // structural tones come through while airborne whine falls away.
        let low_speed = 1.0 - smooth(0.08, 0.49, lin);
        // Let the fast pinion sing as the car pulls away. As its pitch
        // climbs, hand the lead to the motor. On lift the slower reduction
        // mesh carries a distinct falling note through the road noise.
        let attack = 1.0 + 0.65 * take_up;
        let mesh = level * (1.0 - 0.26 * cabin) * attack;
        // The difference between the two pitch filters gives the smoothed
        // rate of deceleration as a fraction of redline per second.
        let braking = smooth(0.04, 0.16, (self.rpm - self.rpm_lag) / (lag * p.redline));
        let family = [
            level * FAMILY_LEVEL[EM] * current,
            mesh * FAMILY_LEVEL[M1] * (1.0 + 0.16 * low_speed * torque),
            mesh * FAMILY_LEVEL[M2] * (1.0 + (0.45 + 0.36 * braking) * w_regen),
        ];
        let mut amp = [0.0; MOTOR_N];
        for i in 0..MOTOR_N {
            let (fam, order, gain) = PARTIALS[i];
            let f = rot_hz * order * if fam == M2 { MESH_2 } else { 1.0 };
            let through_mounts = if fam == EM && order <= 3.0 {
                (0.82 + 0.30 * low_speed + 0.23 * cabin) * (1.0 - 0.46 * w_regen)
            } else if fam == EM {
                (1.0 + torque * (0.17 + 0.50 * low_speed)) * attack
            } else {
                1.0
            };
            amp[i] = family[fam] * gain.powf(dull) * body(f, cabin) * through_mounts * (1.0 + 0.025 * self.wobble[i]);
        }

        let work = 0.22 + 0.78 * torque.max(0.42 * w_regen);
        let rush = p.rush * RUSH_LEVEL * MOTOR_LEVEL * moving * (0.56 + 0.26 * lin.sqrt()) * work * (1.0 - 0.42 * cabin);
        let mut rush_amp = [0.0; RUSH_N];
        for i in 0..RUSH_N {
            let top = RUSH[i].0 / lerp(BODY_TOP_HZ, BODY_TOP_CABIN_HZ, cabin);
            // A short burst of tooth noise carries pedal changes on small
            // speakers. A steady pull leaves room for the rising harmonics.
            let teeth = if i < 2 { 1.0 + 1.8 * take_up } else { 1.0 + 0.45 * (low_speed + take_up) };
            rush_amp[i] = teeth * rush * RUSH[i].2 * self.rush_norm[i] / (1.0 + top * top * top * top).sqrt();
        }
        let vibration = moving * (0.80 + 0.26 * low_speed) * work;
        let rumble_amp = p.rush * RUMBLE_LEVEL * MOTOR_LEVEL * (vibration + 2.8 * take_up.powi(2)) * self.rumble_norm;

        let sweep = PWM_ORDER * rot_hz;
        let launch = smooth(0.01, 0.03, lin) * (1.0 - smooth(0.1, 0.4, lin));
        let pwm = p.inverter * PWM_LEVEL * MOTOR_LEVEL * torque.powf(0.7) * launch * (1.0 - 0.67 * cabin);
        let pwm_amp = [0.12 * pwm * rolloff(PWM_HZ), pwm * rolloff(PWM_HZ + sweep), pwm * rolloff((PWM_HZ - sweep).abs())];

        // Switched off, the fans spin down over a second or so: the pitch falls
        // with the speed and the hum fades with it.
        let fans = ctl.fans.clamp(0.0, 1.0);
        self.fans += (fans - self.fans) * (1.0 - (-dt / if fans > self.fans { 0.5 } else { 0.9 }).exp());
        let run = self.fans;
        let speed = (0.9 + 0.2 * lin + 0.05 * torque) * (0.35 + 0.65 * run);
        let fk = 1.0 - (-dt / 0.6).exp();
        self.fan_speed += (speed - self.fan_speed) * fk;
        let fan_speed = self.fan_speed;
        self.tune_fan(fan_speed, cabin);
        let fan = p.fan * FAN_LEVEL * run * run * (0.85 + 0.2 * lin) * (1.0 - 0.15 * cabin) * (1.0 + 0.08 * self.wobble[MOTOR_N]);
        Targets { amp, pwm_amp, rush_amp, rumble_amp, fan, inc: rot_hz / self.rate }
    }

    fn render(&mut self, ctl: &EngineControl, frames: usize, emit: &mut impl FnMut(usize, f32, f32)) {
        let mut at = 0;
        let inv_rate = 1.0 / self.rate;
        while at < frames {
            let count = STEP.min(frames - at);
            let t = self.update(ctl, count);
            let inv = 1.0 / count as f32;
            let dinc = (t.inc - self.inc) * inv;
            let mut damp = [0.0; MOTOR_N];
            for i in 0..MOTOR_N {
                damp[i] = (t.amp[i] - self.amp[i]) * inv;
            }
            let mut dpwm = [0.0; 3];
            for i in 0..3 {
                dpwm[i] = (t.pwm_amp[i] - self.pwm_amp[i]) * inv;
            }
            let mut drush = [0.0; RUSH_N];
            for i in 0..RUSH_N {
                drush[i] = (t.rush_amp[i] - self.rush_amp[i]) * inv;
            }
            let drumble = (t.rumble_amp - self.rumble_amp) * inv;
            let dfan = (t.fan - self.fan_amp) * inv;
            let dout = (self.gain * (1.0 - 0.15 * self.cabin) - self.out) * inv;
            let blade_inc = FAN_BLADE_HZ * self.fan_speed * (1.0 + 0.012 * self.wobble[MOTOR_N]) * inv_rate;
            for s in 0..count {
                self.inc += dinc;
                self.rot += self.inc as f64;
                if self.rot >= 1.0 {
                    self.rot -= self.rot.floor();
                }
                self.mesh = wrap(self.mesh + self.inc * MESH_2);
                for i in 0..MOTOR_N {
                    self.amp[i] += damp[i];
                }
                for i in 0..3 {
                    self.pwm_amp[i] += dpwm[i];
                }
                for i in 0..RUSH_N {
                    self.rush_amp[i] += drush[i];
                }
                self.rumble_amp += drumble;
                self.fan_amp += dfan;
                self.out += dout;
                let out = self.out;

                // The motor and first pinion turn together. Accumulate the
                // second mesh separately to keep its phase across rotor wraps.
                let base = [self.rot as f32, self.rot as f32, self.mesh];
                let mut tone = [0.0f32; 3];
                for i in 0..MOTOR_N {
                    let (fam, order, _) = PARTIALS[i];
                    tone[fam] += self.amp[i] * fast_sin(base[fam] * order);
                }

                let sweep_inc = self.inc * PWM_ORDER;
                let pwm_inc = PWM_HZ * inv_rate;
                self.side[0] = wrap(self.side[0] + pwm_inc);
                self.side[1] = wrap(self.side[1] + pwm_inc + sweep_inc);
                self.side[2] = wrap(self.side[2] + (pwm_inc - sweep_inc).abs());
                let mut pwm = 0.0;
                for i in 0..3 {
                    pwm += self.pwm_amp[i] * fast_sin(self.side[i]);
                }

                // The rush: two noise sources through alternate resonances, so
                // the two channels differ without modulating the noise bed.
                let source = [self.rng.bipolar(), self.rng.bipolar()];
                let mut hiss = [0.0f32; 2];
                for i in 0..RUSH_N {
                    hiss[i % 2] += self.rush_amp[i] * self.rush[i].run(source[i % 2]);
                }
                let low = self.rumble[0].run(source[0] + source[1]);
                let rumble = self.rumble[1].run(low) * self.rumble_amp * 0.707;
                let rush = [(hiss[0] + 0.4 * hiss[1]) + rumble, (hiss[1] + 0.4 * hiss[0]) + rumble];

                self.blade = wrap(self.blade + blade_inc);
                let blade = fast_sin(self.blade) + 0.25 * fast_sin(self.blade * 2.0);

                let mut y = [0.0f32; 2];
                for c in 0..2 {
                    let body = self.rng.bipolar();
                    let air = self.rng.bipolar();
                    let whoosh = self.fan_body[c].run(body) + FAN_AIR_MIX * self.fan_air[c].run(air);
                    let whoosh = self.fan_low_cut[c].run(self.fan_tame[c].run(whoosh));
                    let fan = self.fan_amp * (whoosh * FAN_NOISE_GAIN + FAN_BLADE_MIX * blade);
                    let whine = tone[EM] * FAMILY_PAN[EM][c] + tone[M1] * FAMILY_PAN[M1][c] + tone[M2] * FAMILY_PAN[M2][c];
                    y[c] = (whine + rush[c] + pwm + fan) * out;
                }
                emit(at + s, y[0], y[1]);
            }
            at += count;
        }
    }
}

struct Targets {
    amp: [f32; MOTOR_N],
    pwm_amp: [f32; 3],
    rush_amp: [f32; RUSH_N],
    rumble_amp: f32,
    fan: f32,
    inc: f32,
}

#[inline(always)]
fn fast_sin(turns: f32) -> f32 {
    let x = turns - turns.floor() - 0.5;
    let y = x * (8.0 - 16.0 * x.abs());
    -(y * (0.775 + 0.225 * y.abs()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gt3() -> EngineProfile {
        EngineProfile { cylinders: 6, flat: true, burble: 0.15, tone: 1.3, rasp: 0.8, intake: 1.1, crackle: 0.25, scream: 1.0, idle: 950.0, redline: 9000.0, ..Default::default() }
    }

    fn render(profile: EngineProfile, ctl: EngineControl, seconds: f32) -> Vec<f32> {
        let model = EngineModel::new(profile, 48000.0);
        let mut voice = EngineVoice::new(model, 1);
        let mut out = vec![0.0f32; (seconds * 48000.0) as usize];
        for chunk in out.chunks_mut(512) {
            voice.render_mono(&ctl, chunk);
        }
        out
    }

    fn rms(x: &[f32]) -> f32 {
        (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt()
    }

    fn tone_power(x: &[f32], freq: f32) -> f32 {
        let (mut re, mut im) = (0.0f64, 0.0f64);
        for (i, v) in x.iter().enumerate() {
            let w = 0.5 - 0.5 * (TAU * i as f32 / x.len() as f32).cos();
            let a = (TAU * freq * i as f32 / 48000.0) as f64;
            re += (*v * w) as f64 * a.cos();
            im += (*v * w) as f64 * a.sin();
        }
        ((re * re + im * im) as f32).sqrt() / x.len() as f32
    }

    #[test]
    fn output_is_finite_and_level_follows_the_target() {
        for profile in [gt3(), EngineProfile::default()] {
            for (rpm, load) in [(profile.idle, 0.0), (4000.0, 1.0), (profile.redline, 1.0), (profile.redline * 0.8, 0.0)] {
                let x = render(profile, EngineControl { rpm, load, throttle: load, ..Default::default() }, 1.0);
                assert!(x.iter().all(|v| v.is_finite() && v.abs() < 1.5));
                let norm = ((rpm / profile.idle).ln() / (profile.redline / profile.idle).ln()).clamp(0.0, 1.0);
                let want = level_target(load, norm, rpm / profile.redline);
                let got = rms(&x[12000..]);
                assert!(got > want * 0.6 && got < want * 1.6, "rpm {rpm} load {load}: rms {got} want {want}");
            }
        }
    }

    #[test]
    fn flat_six_is_dominated_by_its_firing_order() {
        let x = render(gt3(), EngineControl { rpm: 8000.0, load: 1.0, throttle: 1.0, ..Default::default() }, 1.5);
        let x = &x[24000..];
        let mut best = (0.0, 0.0);
        for k in 1..=36 {
            let order = k as f32 * 0.5;
            let mut peak = 0.0f32;
            for d in -6..=6 {
                peak = peak.max(tone_power(x, 8000.0 / 60.0 * order * (1.0 + d as f32 * 0.001)));
            }
            if peak > best.1 {
                best = (order, peak);
            }
        }
        assert!(best.0 == 3.0 || best.0 == 6.0, "strongest order {}", best.0);
    }

    #[test]
    fn limiter_cuts_and_restores() {
        let p = gt3();
        let open = render(p, EngineControl { rpm: 9000.0, load: 1.0, throttle: 1.0, ..Default::default() }, 1.0);
        let cut = render(p, EngineControl { rpm: 9000.0, load: 1.0, throttle: 1.0, limit: 1.0, ..Default::default() }, 1.0);
        assert!(rms(&cut[12000..]) < rms(&open[12000..]) * 0.95);
        assert!(rms(&cut[12000..]) > rms(&open[12000..]) * 0.3);
    }

    fn roadster() -> EngineProfile {
        EngineProfile { electric: true, fan: 1.0, crackle: 0.0, scream: 0.0, idle: 100.0, redline: 20500.0, ..Default::default() }
    }

    #[test]
    fn electric_motor_has_no_idle_but_the_fans_hum_at_a_standstill() {
        let stopped = EngineControl { rpm: 100.0, load: 0.0, throttle: 0.0, ..Default::default() };
        let silent = render(EngineProfile { fan: 0.0, ..roadster() }, stopped, 1.0);
        assert!(rms(&silent[12000..]) < 1e-4, "motor idles: {}", rms(&silent[12000..]));
        let fans = render(roadster(), stopped, 1.0);
        let level = rms(&fans[12000..]);
        assert!(level > 0.01 && level < 0.04, "fan bed {level}");
        let x = &fans[12000..];
        assert!(tone_power(x, 6000.0) < tone_power(x, 600.0) * 0.2, "fan bed hisses");
        assert!(tone_power(x, 80.0) < tone_power(x, 600.0), "fan bed rumbles");
    }

    #[test]
    fn fans_switched_off_go_quiet() {
        let stopped = EngineControl { rpm: 100.0, load: 0.0, throttle: 0.0, ..Default::default() };
        let on = rms(&render(roadster(), stopped, 4.0)[150000..]);
        let off = rms(&render(roadster(), EngineControl { fans: 0.0, ..stopped }, 4.0)[150000..]);
        assert!(off < on * 0.02, "fans off {off} vs on {on}");
    }

    fn band_share(x: &[f32], low: f32, high: f32) -> f32 {
        let mut chain = [Biquad::highpass(low, 0.7, 48000.0), Biquad::highpass(low, 0.7, 48000.0), Biquad::lowpass(high, 0.7, 48000.0), Biquad::lowpass(high, 0.7, 48000.0)];
        let y: Vec<f32> = x.iter().map(|v| chain.iter_mut().fold(*v, |acc, b| b.run(acc))).collect();
        (rms(&y[4800..]) / rms(&x[4800..])).powi(2)
    }

    #[test]
    fn electric_drivetrain_follows_torque() {
        let p = EngineProfile { fan: 0.0, ..roadster() };
        let rpm = 9000.0;
        let pull = render(p, EngineControl { rpm, load: 1.0, throttle: 1.0, ..Default::default() }, 1.0);
        let cruise = render(p, EngineControl { rpm, load: 0.05, throttle: 0.1, ..Default::default() }, 1.0);
        let regen = render(p, EngineControl { rpm, load: 0.0, throttle: 0.0, ..Default::default() }, 1.0);
        assert!(pull.iter().all(|v| v.is_finite() && v.abs() < 1.0));
        let (pull_rms, cruise_rms, regen_rms) = (rms(&pull[12000..]), rms(&cruise[12000..]), rms(&regen[12000..]));
        assert!(pull_rms > 0.05 && pull_rms < 0.2, "pull {pull_rms}");
        assert!(pull_rms > cruise_rms * 1.8, "pull {pull_rms} cruise {cruise_rms}");
        assert!(regen_rms > cruise_rms && regen_rms < pull_rms, "regen {regen_rms}");
    }

    #[test]
    fn electric_launch_waits_for_motion_even_with_the_pedal_down() {
        let p = EngineProfile { fan: 0.0, ..roadster() };
        let mut voice = EngineVoice::new(EngineModel::new(p, 48000.0), 1);
        let stopped = EngineControl { rpm: p.idle, ..Default::default() };
        let mut grid = [0.0; 12000];
        voice.render_mono(&stopped, &mut grid);
        voice.render_mono(&EngineControl { throttle: 1.0, ..stopped }, &mut grid);
        assert!(rms(&grid) < 1e-4, "motor sounded on the grid");

        let mut launch = [0.0; 9600];
        for (i, block) in launch.chunks_mut(400).enumerate() {
            let rpm = p.idle + 25.0 * (i + 1) as f32;
            voice.render_mono(&EngineControl { rpm, load: 1.0, throttle: 1.0, ..stopped }, block);
        }
        assert!(rms(&launch[4800..]) > 0.05, "missing launch with preloaded pedal");
    }

    #[test]
    fn electric_tip_in_carries_through_small_speakers() {
        let p = EngineProfile { fan: 0.0, ..roadster() };
        let mut voice = EngineVoice::new(EngineModel::new(p, 48000.0), 1);
        let coast = EngineControl { rpm: 8000.0, ..Default::default() };
        let mut x = vec![0.0; 48000];
        voice.render_mono(&coast, &mut x);
        voice.render_mono(&EngineControl { load: 1.0, throttle: 1.0, ..coast }, &mut x);
        // Isolate the pedal response from any change in pitch or bass.
        let mut high = Biquad::highpass(350.0, 0.7, 48000.0);
        let mut low = Biquad::lowpass(3200.0, 0.7, 48000.0);
        for v in &mut x {
            *v = low.run(high.run(*v));
        }
        let attack = rms(&x[2400..7200]);
        let steady = rms(&x[24000..]);
        assert!(attack > steady * 1.10, "weak tip-in {attack} vs sustained {steady}");
    }

    #[test]
    fn electric_mesh_does_not_pulse_at_axle_speed() {
        // A constant-speed pull isolates the whine. A gear chopped once per
        // wheel revolution has sidebands either side of its tooth frequency.
        let p = EngineProfile { fan: 0.0, rush: 0.0, inverter: 0.0, ..roadster() };
        for rpm in [3500.0, 6000.0, 9000.0] {
            let x = render(p, EngineControl { rpm, load: 1.0, throttle: 1.0, ..Default::default() }, 2.0);
            let x = &x[24000..];
            let shaft = rpm / 60.0;
            let gear = shaft * MESH_2;
            let wheel = shaft / 8.24;
            let carrier = tone_power(x, gear);
            assert!(carrier > 0.002, "missing reduction gear at {gear} Hz");
            for f in [gear - wheel, gear + wheel] {
                assert!(tone_power(x, f) < 0.03 * carrier, "gear pulses at {wheel} Hz");
            }
        }
    }

    #[test]
    fn electric_cabin_keeps_the_low_orders_under_power() {
        let p = EngineProfile { fan: 0.0, ..roadster() };
        let ctl = EngineControl { rpm: 3500.0, load: 1.0, throttle: 1.0, cabin: 1.0, ..Default::default() };
        let x = render(p, ctl, 1.0);
        let bass = band_share(&x, 45.0, 250.0);
        let whine = band_share(&x, 500.0, 3000.0);
        assert!(bass > 0.35, "thin launch: {bass} low band");
        assert!(whine > 0.025 && whine < bass, "cabin whine {whine} vs bass {bass}");
    }

    #[test]
    fn electric_drivetrain_is_broad_not_one_tone() {
        // Real drive units spread their energy over many faint tones and a
        // bed of mechanical noise. No single tone may carry the sound, and no
        // octave between 300 Hz and 5 kHz may be empty.
        let p = EngineProfile { fan: 0.0, ..roadster() };
        for rpm in [4000.0, 9000.0, 15000.0] {
            let x = render(p, EngineControl { rpm, load: 1.0, throttle: 1.0, ..Default::default() }, 1.5);
            let x = &x[24000..];
            let total = rms(x);
            for (fam, order, _) in PARTIALS {
                let f = rpm / 60.0 * order * if fam == M2 { MESH_2 } else { 1.0 };
                let tone = tone_power(x, f) * 2.0 * std::f32::consts::SQRT_2;
                assert!(tone < total * 0.6, "rpm {rpm}: the tone at {f:.0} Hz carries the sound ({tone} of {total})");
            }
            for (low, high) in [(300.0, 600.0), (600.0, 1200.0), (1200.0, 2400.0), (2400.0, 4800.0)] {
                let share = band_share(x, low, high);
                assert!(share > 0.02, "rpm {rpm}: only {share} of the energy in {low}-{high} Hz");
            }
            assert!(band_share(x, 6000.0, 20000.0) < 0.05, "rpm {rpm}: hissy");
        }
    }

    #[test]
    fn electric_grid_starts_within_one_audio_block() {
        let model = EngineModel::new(roadster(), 48000.0);
        // Exercise the cold callback independently of the sustained mix below.
        // Take the best of three to tolerate a preempted test thread.
        let mut buf = [0.0; 512];
        let ctl = EngineControl { rpm: 5000.0, load: 1.0, throttle: 1.0, ..Default::default() };
        let best = (0..3).map(|_| {
            let start = std::time::Instant::now();
            for seed in 1..=11 {
                EngineVoice::new(model.clone(), seed).render_mono(&ctl, &mut buf);
                std::hint::black_box(&buf);
            }
            start.elapsed()
        }).min().unwrap();
        assert!(best.as_secs_f32() < buf.len() as f32 / model.rate, "11 cold electric voices took {best:?}");
    }

    #[test]
    fn twelve_electric_voices_render_quickly() {
        let model = EngineModel::new(roadster(), 48000.0);
        let mut voices: Vec<EngineVoice> = (0..12).map(|i| EngineVoice::new(model.clone(), i + 1)).collect();
        let mut buf = vec![0.0f32; 512];
        let mut best = f64::MAX;
        for _ in 0..100 {
            let start = std::time::Instant::now();
            for (i, v) in voices.iter_mut().enumerate() {
                v.render_mono(&EngineControl { rpm: 9000.0 + 300.0 * i as f32, load: 1.0, throttle: 1.0, ..Default::default() }, &mut buf);
            }
            best = best.min(start.elapsed().as_secs_f64());
        }
        // The fastest block, so a busy machine can't fail it.
        let per_block = best * 1e6;
        println!("12 electric voices: {per_block:.0} us per 512-frame block");
        assert!(per_block < 2500.0);
    }

    #[test]
    fn twelve_voices_render_quickly() {
        let model = EngineModel::new(gt3(), 48000.0);
        let mut voices: Vec<EngineVoice> = (0..12).map(|i| EngineVoice::new(model.clone(), i + 1)).collect();
        let mut buf = vec![0.0f32; 512];
        let mut best = f64::MAX;
        for _ in 0..100 {
            let start = std::time::Instant::now();
            for (i, v) in voices.iter_mut().enumerate() {
                v.render_mono(&EngineControl { rpm: 5000.0 + 300.0 * i as f32, load: 1.0, throttle: 1.0, ..Default::default() }, &mut buf);
            }
            best = best.min(start.elapsed().as_secs_f64());
        }
        // The fastest block, so a busy machine can't fail it.
        let per_block = best * 1e6;
        println!("12 engine voices: {per_block:.0} us per 512-frame block");
        assert!(per_block < 2500.0);
    }
}
