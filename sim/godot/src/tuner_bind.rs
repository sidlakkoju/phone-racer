use crate::race_bind::read_tune;
use crate::{read_tuning, NativeTrack};
use godot::classes::Resource;
use godot::prelude::*;
use racer_core::track_tune::TrackTune;
use racer_tune::par::Control;
use racer_tune::{calibrate_levels, run_stage, verify, Ctx, Log, Stage};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

/// Cancelled workers finishing their last simulation.
static STOPPING: Mutex<Vec<JoinHandle<()>>> = Mutex::new(Vec::new());

/// Waits for cancelled workers. Their code goes away when the library unloads.
pub fn join_stopping() {
    let handles = std::mem::take(&mut *STOPPING.lock().unwrap());
    for h in handles {
        let _ = h.join();
    }
}

#[derive(Default)]
struct Status {
    phase: String,
    finished: bool,
    ok: bool,
    best_lap: f64,
    phases: Vec<(String, f64, usize)>,
    current: usize,
    phase_start: usize,
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeTuner {
    control: Option<Arc<Control>>,
    status: Arc<Mutex<Status>>,
    handle: Option<JoinHandle<()>>,
}

fn stage(name: &str, gens: usize, laps: usize, seeds: usize, checks: Vec<f64>, traffic: usize, noise: f64, off: f64) -> Stage {
    Stage {
        name: name.to_string(),
        edge: None,
        curb: None,
        knots: 40,
        pop: 16,
        elite: 5,
        gens,
        eval_laps: laps,
        eval_seeds: seeds,
        level_checks: checks,
        traffic,
        noise,
        off_penalty: off,
        optimizer: "cma".to_string(),
        islands: 2,
    }
}

fn set_phase(status: &Arc<Mutex<Status>>, control: &Control, phase: &str) {
    let mut s = status.lock().unwrap();
    s.phase = phase.to_string();
    s.current = s.phases.iter().position(|p| p.0 == phase).unwrap_or(0);
    s.phase_start = control.done();
}

fn finish(status: &Arc<Mutex<Status>>, ok: bool, phase: &str, lap: f64) {
    let mut s = status.lock().unwrap();
    s.finished = true;
    s.ok = ok;
    s.phase = phase.to_string();
    s.best_lap = lap;
}

fn run(ctx: Ctx, base: TrackTune, out: PathBuf, line_gens: usize, robust_gens: usize, status: Arc<Mutex<Status>>) {
    let mut log = Log::quiet();
    let line_stage = stage("adapt_line", line_gens, 1, 1, Vec::new(), 0, 0.0, 2.0);
    let robust_stage = stage("adapt_robust", robust_gens, 2, 3, vec![0.75, 0.88], 4, 0.005, 4.0);
    set_phase(&status, &ctx.control, "line");
    let Some((line_tune, _)) = run_stage(&ctx, &line_stage, Some(&base), 21, &mut log) else {
        return finish(&status, false, "cancelled", 0.0);
    };
    set_phase(&status, &ctx.control, "robust");
    let Some((mut tune, _)) = run_stage(&ctx, &robust_stage, Some(&line_tune), 22, &mut log) else {
        return finish(&status, false, "cancelled", 0.0);
    };
    set_phase(&status, &ctx.control, "verify");
    let Some(checks) = verify(&ctx, &tune, 6, 2, 0.0, 1.0) else {
        return finish(&status, false, "cancelled", 0.0);
    };
    let clean = checks.iter().all(|(laps, off, spins, resets)| laps.len() == 2 && *off == 0 && *spins == 0 && *resets == 0);
    if !clean {
        return finish(&status, false, "verification laps were not clean", 0.0);
    }
    set_phase(&status, &ctx.control, "levels");
    match calibrate_levels(&ctx, &mut tune, &mut log) {
        None => return finish(&status, false, "cancelled", 0.0),
        Some(false) => return finish(&status, false, "level calibration failed", 0.0),
        Some(true) => {}
    }
    if ctx.control.cancelled() {
        return finish(&status, false, "cancelled", 0.0);
    }
    tune.signature = base.signature.clone();
    tune.tire_grip = ctx.tuning.tire_grip;
    match tune.write_tres(&out) {
        Ok(()) => finish(&status, true, "done", tune.best_lap),
        Err(e) => finish(&status, false, &format!("could not save: {e}"), 0.0),
    }
}

#[godot_api]
impl NativeTuner {
    #[func]
    fn start(&mut self, track: Gd<NativeTrack>, tuning: Gd<Resource>, base_tune: Gd<Resource>, line_cache: GString, out_path: GString, threads: i64, budget: f64) -> bool {
        self.cancel();
        // The tuner needs worker threads, which the single-threaded web build lacks.
        if cfg!(target_family = "wasm") {
            return false;
        }
        let Some(tr) = track.bind().track.clone() else {
            return false;
        };
        let control = Arc::new(Control::new(threads.max(1) as usize));
        let line_gens = ((30.0 * budget).round() as usize).max(4);
        let robust_gens = ((25.0 * budget).round() as usize).max(4);
        let costs = [("line", 32.0 * line_gens as f64, 32 * line_gens), ("robust", 32.0 * robust_gens as f64 * 18.0, 32 * robust_gens), ("verify", 12.0, 6), ("levels", 18.0, 18)];
        let sum: f64 = costs.iter().map(|c| c.1).sum();
        let phases: Vec<(String, f64, usize)> = costs.iter().map(|c| (c.0.to_string(), c.1 / sum, c.2)).collect();
        control.set_background(true);
        let ctx = Ctx {
            track: tr,
            tuning: read_tuning(&tuning),
            line_cache: if line_cache.is_empty() { None } else { Some(PathBuf::from(line_cache.to_string())) },
            control: control.clone(),
        };
        let base = read_tune(&base_tune);
        let out = PathBuf::from(out_path.to_string());
        self.status = Arc::new(Mutex::new(Status { phase: "starting".to_string(), phases, ..Default::default() }));
        let status = self.status.clone();
        self.control = Some(control);
        self.handle = Some(std::thread::spawn(move || run(ctx, base, out, line_gens, robust_gens, status)));
        true
    }

    /// Returns at once. The worker only stops between simulations, or after solving
    /// the racing line, which is too long to hold up a frame.
    #[func]
    fn cancel(&mut self) {
        if let Some(c) = self.control.take() {
            c.cancel();
        }
        if let Some(h) = self.handle.take() {
            let mut stopping = STOPPING.lock().unwrap();
            stopping.retain(|h| !h.is_finished());
            stopping.push(h);
        }
    }

    #[func]
    fn set_paused(&self, on: bool) {
        if let Some(c) = &self.control {
            c.set_paused(on);
        }
    }

    #[func]
    fn is_running(&self) -> bool {
        self.control.is_some() && !self.status.lock().unwrap().finished
    }

    #[func]
    fn is_finished(&self) -> bool {
        self.status.lock().unwrap().finished
    }

    #[func]
    fn succeeded(&self) -> bool {
        let s = self.status.lock().unwrap();
        s.finished && s.ok
    }

    #[func]
    fn progress(&self) -> f64 {
        let s = self.status.lock().unwrap();
        if s.finished {
            return 1.0;
        }
        let Some(c) = &self.control else {
            return 0.0;
        };
        let before: f64 = s.phases[..s.current].iter().map(|p| p.1).sum();
        let (_, weight, items) = &s.phases[s.current];
        let frac = ((c.done() - s.phase_start) as f64 / (*items).max(1) as f64).min(1.0);
        (before + weight * frac).min(0.99)
    }

    #[func]
    fn phase(&self) -> GString {
        GString::from(self.status.lock().unwrap().phase.as_str())
    }

    #[func]
    fn best_lap(&self) -> f64 {
        self.status.lock().unwrap().best_lap
    }
}

impl Drop for NativeTuner {
    fn drop(&mut self) {
        self.cancel();
    }
}
