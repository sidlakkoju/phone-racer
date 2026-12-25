use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use racer_tune::par::Control;
use racer_tune::{calibrate_levels, clean, run_stage, verify, Ctx, Log, Stage};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

fn env_or<T: std::str::FromStr>(key: &str, fallback: T) -> T {
    std::env::var(key).ok().and_then(|v| v.parse().ok()).unwrap_or(fallback)
}

fn stage(name: &str, edge: Option<f64>, curb: Option<f64>, knots: usize, gens: usize, laps: usize, seeds: usize, noise: f64, off: f64) -> Stage {
    Stage {
        name: name.to_string(),
        edge,
        curb,
        knots,
        pop: env_or("POP", 16),
        elite: env_or("ELITE", 5),
        gens: (gens as f64 * env_or("GEN_SCALE", 1.0)).round().max(1.0) as usize,
        eval_laps: laps,
        eval_seeds: seeds,
        level_checks: Vec::new(),
        traffic: 0,
        noise,
        off_penalty: off,
        optimizer: env_or("OPT", "cma".to_string()),
        islands: env_or("ISLANDS", 4),
    }
}

fn car_id() -> String {
    env_or("CAR", "gt3rs".to_string())
}

fn car_tuning(game: &Path) -> CarTuning {
    let mut t = CarTuning::read_tres(&game.join(format!("cars/{}/factory_tuning.tres", car_id()))).unwrap_or_default();
    if let Some(g) = std::env::var("GRIP").ok().and_then(|v| v.parse().ok()) {
        t.tire_grip = g;
    }
    t
}

fn level_checks() -> Vec<f64> {
    env_or("LEVEL_CHECKS", "0.75,0.88".to_string())
        .split(',')
        .filter_map(|v| v.trim().parse().ok())
        .collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).cloned().unwrap_or_else(|| "pipeline".to_string());
    let game = PathBuf::from(env_or("GAME_DIR", format!("{}/../../game", env!("CARGO_MANIFEST_DIR"))));
    // SKETCH=stroke.json tunes a drawn track instead (JSON array of [x, y] points).
    let sketch = std::env::var("SKETCH").ok().map(|path| {
        let text = std::fs::read_to_string(&path).expect("SKETCH file");
        let nums: Vec<f64> = text.split(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-')).filter_map(|v| v.parse().ok()).collect();
        // Round like the game does (it passes the stroke as 32-bit floats), so the layout hash matches.
        let stroke: Vec<(f64, f64)> = nums.chunks(2).map(|c| (c[0] as f32 as f64, c[1] as f32 as f64)).collect();
        let clean = racer_core::sketch::clean_sketch(&stroke, &Default::default()).expect("sketch");
        Track::with_elevation(&clean.control_points, (0.0, 0.0, 240.0), &Default::default())
    });
    let drawn = sketch.is_some();
    let ctx = Ctx {
        track: Arc::new(sketch.unwrap_or_else(Track::default_elevated)),
        tuning: car_tuning(&game),
        line_cache: if drawn { None } else { Some(game.join("ai/racing_line.tres")) },
        control: Arc::new(Control::new(env_or("THREADS", std::thread::available_parallelism().map(|n| n.get()).unwrap_or(8)))),
    };
    let work = PathBuf::from(env_or("WORK", format!("{}/../../logs/tune_native", env!("CARGO_MANIFEST_DIR"))));
    std::fs::create_dir_all(&work).unwrap();
    let mut log = Log { file: std::fs::File::create(work.join(format!("{mode}.log"))).ok(), start: Instant::now(), echo: true };
    let seed: u64 = env_or("SEED", 1);
    log.line(&format!("racer_tune {mode}  threads {}  game {}  tire grip {}", ctx.control.threads(), game.display(), ctx.tuning.tire_grip));
    match mode.as_str() {
        "pipeline" => {
            let stages = vec![
                stage("s1", Some(1.2), Some(0.2), 28, 40, 1, 1, 0.0, 1.0),
                stage("s2", Some(0.95), Some(0.45), 28, 40, 1, 1, 0.0, 1.0),
                stage("s3", Some(0.9), Some(0.55), 40, 60, 1, 1, 0.0, 1.0),
                Stage { level_checks: level_checks(), traffic: env_or("TRAFFIC", 4), ..stage("s4", None, None, 40, 40, 2, env_or("ROBUST_SEEDS", 4), 0.005, 3.0) },
            ];
            let mut current: Option<TrackTune> = None;
            for (k, st) in stages.iter().enumerate() {
                let (t, fit) = run_stage(&ctx, st, current.as_ref(), seed + k as u64 * 10, &mut log).unwrap();
                log.line(&format!("{} done  fitness {:.3}  lap {:.3}", st.name, fit, t.best_lap));
                t.write_tres(&work.join(format!("{}.tres", st.name))).unwrap();
                current = Some(t);
            }
            let mut t = current.unwrap();
            let checks = verify(&ctx, &t, env_or("VERIFY_SEEDS", 10), 3, 0.0, 1.0).unwrap();
            for (l, off, spins, resets) in &checks {
                log.line(&format!("VERIFY laps {:?} off {} spins {} resets {}", l.iter().map(|v| format!("{v:.3}")).collect::<Vec<_>>(), off, spins, resets));
            }
            let calibrated = calibrate_levels(&ctx, &mut t, &mut log) == Some(true);
            let out = work.join("track_tune.tres");
            t.write_tres(&out).unwrap();
            log.line(&format!("wrote {}", out.display()));
            if !clean(&checks, 3) || !calibrated {
                log.line(if calibrated { "FAILED verification laps were not clean, not installed" } else { "FAILED level calibration, not installed" });
                std::process::exit(1);
            }
            if env_or("INSTALL", 0) == 1 {
                let dest = game.join(format!("ai/{}/track_tune.tres", car_id()));
                if dest.exists() {
                    std::fs::copy(&dest, work.join("previous_track_tune.tres")).unwrap();
                }
                std::fs::copy(&out, &dest).unwrap();
                log.line(&format!("installed {}", dest.display()));
            }
        }
        "stage" => {
            let start = std::env::var("START").ok().map(|p| TrackTune::read_tres(Path::new(&p)).unwrap());
            let st = stage(
                &env_or("NAME", "stage".to_string()),
                std::env::var("LINE_EDGE").ok().and_then(|v| v.parse().ok()),
                std::env::var("LINE_CURB").ok().and_then(|v| v.parse().ok()),
                env_or("KNOTS", 28),
                env_or("GENS", 30),
                env_or("EVAL_LAPS", 1),
                env_or("EVAL_SEEDS", 1),
                env_or("NOISE", 0.0),
                env_or("OFF_PENALTY", 1.0),
            );
            let st = Stage { level_checks: level_checks(), traffic: env_or("TRAFFIC", 0), ..st };
            let (t, fit) = run_stage(&ctx, &st, start.as_ref(), seed, &mut log).unwrap();
            let out = PathBuf::from(env_or("OUT", work.join(format!("{}.tres", st.name)).display().to_string()));
            t.write_tres(&out).unwrap();
            log.line(&format!("done fitness {:.3} lap {:.3} -> {}", fit, t.best_lap, out.display()));
        }
        "verify" => {
            let path = env_or("START", game.join(format!("ai/{}/track_tune.tres", car_id())).display().to_string());
            let t = TrackTune::read_tres(Path::new(&path)).unwrap();
            let started = Instant::now();
            let laps = env_or("LAPS", 3);
            let checks = verify(&ctx, &t, env_or("SEEDS", 5), laps, env_or("NOISE", 0.0), env_or("FACTOR", 1.0)).unwrap();
            for (l, off, spins, resets) in &checks {
                log.line(&format!("VERIFY laps {:?} off {} spins {} resets {}", l.iter().map(|v| format!("{v:.3}")).collect::<Vec<_>>(), off, spins, resets));
            }
            log.line(&format!("verify took {:.2}s", started.elapsed().as_secs_f64()));
            if !clean(&checks, laps) {
                std::process::exit(1);
            }
        }
        "levels" => {
            let path = env_or("START", game.join(format!("ai/{}/track_tune.tres", car_id())).display().to_string());
            let mut t = TrackTune::read_tres(Path::new(&path)).unwrap();
            if calibrate_levels(&ctx, &mut t, &mut log) == Some(true) {
                t.write_tres(Path::new(&env_or("OUT", path.clone()))).unwrap();
            } else {
                std::process::exit(1);
            }
        }
        _ => {
            eprintln!("usage: racer_tune [pipeline|stage|verify|levels]");
            std::process::exit(2);
        }
    }
}
