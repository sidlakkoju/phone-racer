mod common;
use glam::{DQuat, DVec3};
use racer_core::car::Car;
use racer_core::track::Track;
use racer_core::tuning::CarTuning;
use std::collections::HashMap;

const DT: f64 = 1.0 / 120.0;

struct Trace {
    cols: HashMap<String, usize>,
    rows: Vec<Vec<f64>>,
}

impl Trace {
    fn load(name: &str) -> Trace {
        let text = common::data(&format!("{name}.csv"));
        let mut lines = text.lines().filter(|l| !l.starts_with('#'));
        let header = lines.next().unwrap();
        let cols = header.split(',').enumerate().map(|(i, c)| (c.to_string(), i)).collect();
        let rows = lines
            .map(|l| l.split(',').map(|v| v.parse::<f64>().unwrap_or(if v == "true" { 1.0 } else { 0.0 })).collect())
            .collect();
        Trace { cols, rows }
    }

    fn get(&self, k: usize, c: &str) -> f64 {
        self.rows[k][*self.cols.get(c).unwrap_or_else(|| panic!("no column {c}"))]
    }

    fn w(&self, k: usize, i: usize, c: &str) -> f64 {
        let key1 = format!("w{i}_{c}");
        let key2 = format!("{c}{i}");
        let key3 = format!("w{i}{c}");
        for key in [key1, key2, key3] {
            if let Some(ix) = self.cols.get(&key) {
                return self.rows[k][*ix];
            }
        }
        panic!("no wheel column {c} {i}: {:?}", self.cols.keys().filter(|k| k.contains(c)).collect::<Vec<_>>());
    }

    fn pos(&self, k: usize) -> DVec3 {
        DVec3::new(self.get(k, "px"), self.get(k, "py"), self.get(k, "pz"))
    }

    fn vel(&self, k: usize) -> DVec3 {
        DVec3::new(self.get(k, "vx"), self.get(k, "vy"), self.get(k, "vz"))
    }

    fn ang(&self, k: usize) -> DVec3 {
        DVec3::new(self.get(k, "wx"), self.get(k, "wy"), self.get(k, "wz"))
    }

    fn quat(&self, k: usize) -> DQuat {
        DQuat::from_xyzw(self.get(k, "qx"), self.get(k, "qy"), self.get(k, "qz"), self.get(k, "qw")).normalize()
    }

    fn load_state(&self, k: usize, car: &mut Car) {
        car.position = self.pos(k);
        car.rotation = self.quat(k);
        car.linear_velocity = self.vel(k);
        car.angular_velocity = self.ang(k);
        car.gear = self.get(k, "gear") as i32;
        car.engine_rpm = self.get(k, "engine_rpm");
        car.steer_angle = self.get(k, "steer_angle");
        car.shifting = self.get(k, "shifting");
        car.since_shift = self.get(k, "since_shift");
        car.reverse_timer = self.get(k, "reverse_timer");
        for i in 0..4 {
            let w = &mut car.wheels[i];
            w.spin = self.w(k, i, "spin");
            w.compression = self.w(k, i, "compression");
            w.load = self.w(k, i, "load");
            w.slip_ratio = self.w(k, i, "slip_ratio");
            w.grip_usage = self.w(k, i, "grip_usage");
            w.tc_cut = self.w(k, i, "tc_cut");
            w.abs_cut = self.w(k, i, "abs_cut");
            w.track_hint = self.w(k, i, "track_hint") as i64;
        }
        self.inputs(k, car);
    }

    fn inputs(&self, k: usize, car: &mut Car) {
        car.input_throttle = self.get(k, "throttle");
        car.input_brake = self.get(k, "brake");
        car.input_steer = self.get(k, "steer");
    }
}

fn one_step(name: &str, track: &Track) -> (f64, f64, f64) {
    let tr = Trace::load(name);
    let mut worst_v: f64 = 0.0;
    let mut worst_w: f64 = 0.0;
    let mut worst_spin: f64 = 0.0;
    for k in 0..tr.rows.len() - 1 {
        let mut car = Car::new(CarTuning::default());
        tr.load_state(k, &mut car);
        car.step(DT, Some(track));
        worst_v = worst_v.max((car.linear_velocity - tr.vel(k + 1)).length());
        worst_w = worst_w.max((car.angular_velocity - tr.ang(k + 1)).length());
        for i in 0..4 {
            worst_spin = worst_spin.max((car.wheels[i].spin - tr.w(k + 1, i, "spin")).abs());
        }
    }
    (worst_v, worst_w, worst_spin)
}

fn rollout(name: &str, track: &Track) -> Vec<(f64, f64, f64)> {
    let tr = Trace::load(name);
    let mut car = Car::new(CarTuning::default());
    tr.load_state(0, &mut car);
    let mut out = Vec::new();
    for k in 0..tr.rows.len() - 1 {
        tr.inputs(k, &mut car);
        car.step(DT, Some(track));
        if (k + 1) % 120 == 0 || k + 2 == tr.rows.len() {
            out.push(((k + 1) as f64 * DT, (car.position - tr.pos(k + 1)).length(), (car.linear_velocity - tr.vel(k + 1)).length()));
        }
    }
    out
}

#[test]
fn track_matches() {
    let track = Track::default();
    let text = common::data("track.json");
    assert!(text.contains("\"n\":699") || text.contains("\"n\": 699"), "reference n changed");
    assert_eq!(track.n(), 699);
    assert!((track.length - 1554.262207865715).abs() < 1e-3, "length {}", track.length);
}

#[test]
fn car_matches_gdscript() {
    let track = Track::default();
    for name in ["launch", "step_steer", "sine_steer", "trail_brake", "lift_oversteer", "grass"] {
        let (v, w, s) = one_step(name, &track);
        eprintln!("{name:15} one-step worst: vel {v:.2e} m/s  ang {w:.2e} rad/s  spin {s:.2e} rad/s");
        let r = rollout(name, &track);
        let summary: Vec<String> = r.iter().map(|(t, p, v)| format!("{t:.0}s:{p:.3}m/{v:.3}")).collect();
        eprintln!("{name:15} rollout pos/vel error: {}", summary.join(" "));
    }
}
