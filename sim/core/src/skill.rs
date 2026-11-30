use crate::limits::{clampf, minf};
use crate::line::snappedf;
use crate::track_tune::TrackTune;

pub const LEVEL_NAMES: [&str; 5] = ["Rookie", "Amateur", "Pro", "Expert", "Alien"];
pub const MU_CAP: f64 = 0.995;
pub const SPREAD_RANGE: f64 = 0.06;
pub const TOP_MARGIN: f64 = 0.99;
pub const BRAKE_CAP: f64 = 1.0;
pub const REFERENCE_LAPS: [f64; 5] = [68.9, 65.9, 63.5, 61.7, 59.9];

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SkillLevel {
    pub mu: f64,
    pub brake: f64,
    pub accel: f64,
    pub noise: f64,
    pub mistakes: f64,
    pub steer_rate: f64,
    pub omega: f64,
    pub aggression: f64,
    pub defend: f64,
    pub replan: f64,
    pub slip_ok: f64,
}

const fn lv(mu: f64, brake: f64, accel: f64, noise: f64, mistakes: f64, steer_rate: f64, omega: f64, aggression: f64, defend: f64, replan: f64, slip_ok: f64) -> SkillLevel {
    SkillLevel { mu, brake, accel, noise, mistakes, steer_rate, omega, aggression, defend, replan, slip_ok }
}

pub const LEVELS: [SkillLevel; 5] = [
    lv(0.74, 0.66, 0.95, 0.030, 0.9, 3.0, 1.8, 0.30, 0.0, 0.20, 0.80),
    lv(0.82, 0.78, 0.97, 0.022, 0.6, 3.5, 2.0, 0.45, 0.3, 0.16, 0.85),
    lv(0.88, 0.85, 1.0, 0.016, 0.35, 4.0, 2.2, 0.6, 0.6, 0.13, 0.90),
    lv(0.94, 0.93, 1.0, 0.010, 0.18, 4.5, 2.4, 0.75, 0.85, 0.11, 0.95),
    lv(0.99, 1.0, 1.0, 0.005, 0.06, 5.0, 2.6, 0.9, 1.0, 0.10, 1.0),
];

#[derive(Clone, Debug)]
pub struct AiSkill {
    pub level: i64,
    pub level_value: f64,
    pub mu: f64,
    pub brake: f64,
    pub accel: f64,
    pub noise: f64,
    pub mistakes: f64,
    pub steer_rate: f64,
    pub omega: f64,
    pub aggression: f64,
    pub defend: f64,
    pub replan: f64,
    pub slip_ok: f64,
    pub racecraft: bool,
    pub kr: f64,
    pub front_alpha: f64,
    pub edge_grip: f64,
    pub corner_speed: Vec<f64>,
    pub corner_brake: Vec<f64>,
    pub follows: bool,
}

impl Default for AiSkill {
    fn default() -> Self {
        AiSkill {
            level: 3,
            level_value: 3.0,
            mu: 0.92,
            brake: 0.86,
            accel: 0.96,
            noise: 0.016,
            mistakes: 0.045,
            steer_rate: 4.0,
            omega: 2.2,
            aggression: 0.6,
            defend: 0.6,
            replan: 0.13,
            slip_ok: 1.1,
            racecraft: true,
            kr: 0.12,
            front_alpha: 1.05,
            edge_grip: 0.95,
            corner_speed: Vec::new(),
            corner_brake: Vec::new(),
            follows: true,
        }
    }
}

#[inline]
fn lerpf(a: f64, b: f64, t: f64) -> f64 {
    a + (b - a) * t
}

impl AiSkill {
    pub fn new() -> AiSkill {
        AiSkill::default()
    }

    pub fn blend(lvl: f64) -> SkillLevel {
        let x = clampf(lvl, 1.0, LEVELS.len() as f64) - 1.0;
        let lo = x.floor() as usize;
        let hi = (lo + 1).min(LEVELS.len() - 1);
        let u = x - lo as f64;
        let a = LEVELS[lo];
        let b = LEVELS[hi];
        SkillLevel {
            mu: lerpf(a.mu, b.mu, u),
            brake: lerpf(a.brake, b.brake, u),
            accel: lerpf(a.accel, b.accel, u),
            noise: lerpf(a.noise, b.noise, u),
            mistakes: lerpf(a.mistakes, b.mistakes, u),
            steer_rate: lerpf(a.steer_rate, b.steer_rate, u),
            omega: lerpf(a.omega, b.omega, u),
            aggression: lerpf(a.aggression, b.aggression, u),
            defend: lerpf(a.defend, b.defend, u),
            replan: lerpf(a.replan, b.replan, u),
            slip_ok: lerpf(a.slip_ok, b.slip_ok, u),
        }
    }

    pub fn make(lvl: f64, spread: f64, tune: Option<&TrackTune>) -> AiSkill {
        AiSkill::make_with_overrides(lvl, spread, tune, None, None)
    }

    pub fn make_with_overrides(lvl: f64, spread: f64, tune: Option<&TrackTune>, ai_mu: Option<f64>, ai_brake: Option<f64>) -> AiSkill {
        let mut s = AiSkill::new();
        s.level = (lvl.round() as i64).clamp(1, LEVELS.len() as i64);
        s.level_value = clampf(lvl, 1.0, LEVELS.len() as f64);
        let p = AiSkill::blend(lvl);
        s.mu = p.mu * (1.0 + spread);
        s.brake = p.brake * (1.0 + spread);
        s.accel = minf(p.accel * (1.0 + spread * 0.5), 1.0);
        s.noise = p.noise;
        s.mistakes = p.mistakes;
        s.steer_rate = p.steer_rate;
        s.omega = p.omega;
        s.aggression = p.aggression;
        s.defend = p.defend;
        s.replan = p.replan;
        s.slip_ok = p.slip_ok;
        if let Some(tune) = tune {
            let f = tune.level_factor(lvl);
            let top = f * (1.0 + SPREAD_RANGE);
            let shift = minf(TOP_MARGIN - top, 0.0);
            s.mu = tune.mu * (f * (1.0 + spread) + shift);
            s.brake = tune.brake * (f * (1.0 + spread) + shift);
            s.omega = tune.omega;
            s.kr = tune.kr;
            s.slip_ok = minf(s.slip_ok, tune.slip_ok);
            s.corner_speed = tune.corner_speed.clone();
            s.corner_brake = tune.corner_brake.clone();
            s.front_alpha = tune.front_alpha;
            s.edge_grip = tune.edge_grip;
            s.mu = minf(s.mu, tune.mu);
            s.brake = minf(s.brake, tune.brake);
        } else {
            s.mu = minf(s.mu, MU_CAP);
            s.brake = minf(s.brake, BRAKE_CAP);
        }
        if let Some(m) = ai_mu {
            s.mu = m * (1.0 + spread);
        }
        if let Some(b) = ai_brake {
            s.brake = b * (1.0 + spread);
        }
        s
    }

    pub fn level_name(lvl: f64) -> String {
        let idx = (lvl.round() as i64).clamp(1, LEVEL_NAMES.len() as i64) as usize - 1;
        let name = LEVEL_NAMES[idx];
        if (lvl - lvl.round()).abs() > 0.01 {
            return format!("{} ({:.2})", name, lvl);
        }
        name.to_string()
    }

    pub fn reference_lap(lvl: f64) -> f64 {
        let x = clampf(lvl, 1.0, REFERENCE_LAPS.len() as f64) - 1.0;
        let lo = x.floor() as usize;
        let hi = (lo + 1).min(REFERENCE_LAPS.len() - 1);
        lerpf(REFERENCE_LAPS[lo], REFERENCE_LAPS[hi], x - lo as f64)
    }

    pub fn suggest(best_lap: f64, refs: &[f64]) -> f64 {
        let r: Vec<f64> = if refs.len() == LEVELS.len() {
            refs.iter().map(|&x| x as f32 as f64).collect()
        } else {
            REFERENCE_LAPS.iter().map(|&x| x as f32 as f64).collect()
        };
        if best_lap >= r[0] {
            return 1.0;
        }
        for i in 0..r.len() - 1 {
            let a = r[i];
            let b = r[i + 1];
            if best_lap <= a && best_lap >= b {
                return snappedf((i + 1) as f64 + (a - best_lap) / (a - b), 0.25);
            }
        }
        r.len() as f64
    }
}
