mod opt;
mod par;

use opt::{Bounds, Cem, CmaEs, Optimizer};
use racer_core::limits::CarLimits;
use racer_core::line::RacingLine;
use racer_core::race::Race;
use racer_core::rng::Rng;
use racer_core::skill::AiSkill;
use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

const DT: f64 = 1.0 / 120.0;
const LEVEL_SWEEP: [f64; 9] = [0.72, 0.76, 0.80, 0.84, 0.88, 0.92, 0.95, 0.98, 1.0];
const LEVEL_GAPS: [f64; 5] = [0.15, 0.10, 0.06, 0.03, 0.0];

fn env_or<T: std::str::FromStr>(key: &str, fallback: T) -> T {
    std::env::var(key).ok().and_then(|v| v.parse().ok()).unwrap_or(fallback)
}

struct Log {
    file: Option<std::fs::File>,
    start: Instant,
}

impl Log {
    fn line(&mut self, text: &str) {
        let stamp = format!("[{:7.1}s] {}", self.start.elapsed().as_secs_f64(), text);
        println!("{stamp}");
        if let Some(f) = self.file.as_mut() {
            let _ = writeln!(f, "{stamp}");
        }
    }
}

#[derive(Clone, Debug)]
struct Stage {
    name: String,
    edge: Option<f64>,
    curb: Option<f64>,
    knots: usize,
    pop: usize,
    elite: usize,
    gens: usize,
    eval_laps: usize,
    eval_seeds: usize,
    noise: f64,
    off_penalty: f64,
    optimizer: String,
    islands: usize,
}

#[derive(Clone)]
struct Base {
    track: Arc<Track>,
    tuning: CarTuning,
    line: RacingLine,
}

#[derive(Clone, Debug, Default)]
struct Eval {
    fitness: f64,
    lap: f64,
    off: i64,
    spins: i64,
    resets: i64,
}

struct Genome<'a> {
    base: &'a Base,
    knots: usize,
    apexes: usize,
}

impl<'a> Genome<'a> {
    fn dims(&self) -> usize {
        self.knots + self.apexes * 2 + 7
    }

    fn g(&self) -> usize {
        self.knots + self.apexes * 2
    }

    fn defaults(&self) -> (Vec<f64>, Vec<f64>, Bounds) {
        let dims = self.dims();
        let mut mean = vec![0.0; dims];
        let mut sigma = vec![0.0; dims];
        let mut lo = vec![0.0; dims];
        let mut hi = vec![0.0; dims];
        let mut set = |i: usize, m: f64, s: f64, a: f64, b: f64| {
            mean[i] = m;
            sigma[i] = s;
            lo[i] = a;
            hi[i] = b;
        };
        for i in 0..self.knots {
            set(i, 0.0, 0.7, -3.0, 3.0);
        }
        for a in 0..self.apexes {
            set(self.knots + a, 1.0, 0.03, 0.85, 1.15);
            set(self.knots + self.apexes + a, 1.0, 0.05, 0.8, 1.25);
        }
        let g = self.g();
        set(g, 0.99, 0.02, 0.85, 1.08);
        set(g + 1, 1.0, 0.03, 0.85, 1.2);
        set(g + 2, 2.6, 0.25, 1.6, 3.6);
        set(g + 3, 0.12, 0.03, 0.0, 0.3);
        set(g + 4, 1.0, 0.1, 0.7, 1.6);
        set(g + 5, 1.05, 0.05, 0.9, 1.4);
        set(g + 6, 0.95, 0.02, 0.85, 1.02);
        (mean, sigma, Bounds { lo, hi })
    }

    fn seed_from(&self, t: &TrackTune, mean: &mut [f64], sigma: &mut [f64]) {
        for i in 0..self.knots {
            mean[i] = 0.0;
        }
        for a in 0..self.apexes.min(t.corner_speed.len()) {
            mean[self.knots + a] = t.corner_speed[a];
            mean[self.knots + self.apexes + a] = t.corner_brake[a];
        }
        let g = self.g();
        mean[g] = t.mu;
        mean[g + 1] = t.brake;
        mean[g + 2] = t.omega;
        mean[g + 3] = t.kr;
        mean[g + 4] = t.slip_ok;
        mean[g + 5] = if t.front_alpha > 0.0 { t.front_alpha } else { 1.05 };
        mean[g + 6] = if t.edge_grip > 0.0 { t.edge_grip } else { 0.95 };
        for s in sigma.iter_mut() {
            *s *= 0.5;
        }
    }

    fn line_for(&self, x: &[f64]) -> RacingLine {
        let b = &self.base.line;
        let step = b.n / self.knots;
        let shift = b.expand(&x[..self.knots], step);
        let mut l = b.clone();
        let d: Vec<f64> = (0..b.n).map(|i| (b.line_d[i] + shift[i]).clamp(-b.wmax_at[i], b.wmax_at[i])).collect();
        l.line_d = d;
        l.refresh();
        l
    }

    fn skill_for(&self, x: &[f64], noise: f64) -> AiSkill {
        let mut s = AiSkill::make(5.0, 0.0, None);
        let g = self.g();
        s.mu = x[g];
        s.brake = x[g + 1];
        s.omega = x[g + 2];
        s.kr = x[g + 3];
        s.slip_ok = x[g + 4];
        s.front_alpha = x[g + 5];
        s.edge_grip = x[g + 6];
        s.noise = noise;
        s.mistakes = 0.0;
        s.racecraft = false;
        s.follows = false;
        s.corner_speed = x[self.knots..self.knots + self.apexes].to_vec();
        s.corner_brake = x[self.knots + self.apexes..g].to_vec();
        s
    }

    fn tune_for(&self, x: &[f64], line: &RacingLine, lap: f64) -> TrackTune {
        let g = self.g();
        let mut t = TrackTune::new();
        t.signature = self.base.line.signature();
        t.line_offsets = line.line_d.clone();
        t.corner_speed = x[self.knots..self.knots + self.apexes].to_vec();
        t.corner_brake = x[self.knots + self.apexes..g].to_vec();
        t.mu = x[g];
        t.brake = x[g + 1];
        t.omega = x[g + 2];
        t.kr = x[g + 3];
        t.slip_ok = x[g + 4];
        t.front_alpha = x[g + 5];
        t.edge_grip = x[g + 6];
        t.best_lap = lap;
        t.edge_margin = self.base.line.edge_margin;
        t.curb_reach = self.base.line.curb_reach;
        t
    }
}

fn run_ghost(base: &Base, line: RacingLine, skill: AiSkill, seed: u64, laps: usize, limit: f64) -> (Vec<f64>, i64, i64, i64, f64) {
    let line = Arc::new(line);
    let mut race = Race::new(base.track.clone(), line.clone(), None);
    let start_s = line.length - 70.0;
    let id = race.add_ghost("G", line.clone(), skill, seed, start_s, &base.tuning);
    race.begin_ghost_run();
    let mut t = 0.0;
    while race.competitors[id].lap_times.len() < laps && t < limit {
        race.step(DT);
        t += DT;
    }
    let c = &race.competitors[id];
    (c.lap_times.clone(), c.off_track_count as i64, c.spins as i64, c.resets as i64, c.progress)
}

fn evaluate(genome: &Genome, x: &[f64], stage: &Stage, seed: u64, best_lap: f64) -> Eval {
    let base = genome.base;
    let line = genome.line_for(x);
    let limit = ((if best_lap > 0.0 { best_lap } else { base.line.lap_time * 1.15 }) * 1.35 + 4.0) * stage.eval_laps as f64;
    let mut out = Eval { fitness: 0.0, lap: f64::INFINITY, off: 0, spins: 0, resets: 0 };
    let mut worst: f64 = 0.0;
    for k in 0..stage.eval_seeds.max(1) {
        let skill = genome.skill_for(x, stage.noise);
        let (laps, off, spins, resets, progress) = run_ghost(base, line.clone(), skill, seed.wrapping_add(k as u64 * 104729), stage.eval_laps, limit);
        if laps.len() < stage.eval_laps {
            return Eval { fitness: 999.0 + (progress / base.line.length) * -100.0, lap: -1.0, off, spins, resets };
        }
        worst = laps.iter().take(stage.eval_laps).cloned().fold(worst, f64::max);
        out.lap = out.lap.min(laps[0]);
        out.off += off;
        out.spins += spins;
        out.resets += resets;
    }
    out.fitness = worst + stage.off_penalty * out.off as f64 + 4.0 * out.spins as f64 + 20.0 * out.resets as f64;
    out
}

fn build_base(game: &Path, edge: Option<f64>, curb: Option<f64>, seed_tune: Option<&TrackTune>) -> Base {
    let track = Arc::new(Track::default());
    let tuning = CarTuning::default();
    let limits = Arc::new(CarLimits::new(&tuning));
    let mut line = RacingLine::new(track.clone(), limits);
    line.build(Some(&game.join("ai/racing_line.tres")));
    if let Some(t) = seed_tune {
        if t.line_offsets.len() == line.n {
            line.set_margins(edge.unwrap_or(t.edge_margin), curb.unwrap_or(t.curb_reach));
            line.line_d = t.line_offsets.clone();
            line.refresh();
        }
    } else if edge.is_some() || curb.is_some() {
        line.set_margins(edge.unwrap_or(line.edge_margin), curb.unwrap_or(line.curb_reach));
        let d = line.solve(0.0);
        line.line_d = d;
        line.refresh();
    }
    Base { track, tuning, line }
}

fn run_stage(game: &Path, stage: &Stage, start: Option<&TrackTune>, seed: u64, log: &mut Log) -> (TrackTune, f64) {
    let base = build_base(game, stage.edge, stage.curb, start);
    let genome = Genome { base: &base, knots: stage.knots, apexes: base.line.apexes.len() };
    let (mut mean0, mut sigma0, bounds) = genome.defaults();
    if let Some(t) = start {
        genome.seed_from(t, &mut mean0, &mut sigma0);
    }
    log.line(&format!(
        "stage {}  edge {:.2} curb {:.2}  model lap {:.3}  apexes {}  dims {}  {} x {} {} for {} gens  laps {} noise {} off {}",
        stage.name,
        base.line.edge_margin,
        base.line.curb_reach,
        base.line.lap_time,
        genome.apexes,
        genome.dims(),
        stage.islands,
        stage.pop,
        stage.optimizer,
        stage.gens,
        stage.eval_laps,
        stage.noise,
        stage.off_penalty
    ));
    let mut islands: Vec<Box<dyn Optimizer>> = (0..stage.islands)
        .map(|_| -> Box<dyn Optimizer> {
            if stage.optimizer == "cem" {
                Box::new(Cem { mean: mean0.clone(), sigma: sigma0.clone(), bounds: bounds.clone(), pop: stage.pop, elite: stage.elite, include_mean: true })
            } else {
                Box::new(CmaEs::new(mean0.clone(), sigma0.clone(), bounds.clone(), stage.pop, true))
            }
        })
        .collect();
    let mut rngs: Vec<Rng> = (0..stage.islands).map(|i| Rng::new(seed * 1000 + i as u64 + 1)).collect();
    let mut best = (f64::INFINITY, Vec::new(), -1.0);
    let mut evals = 0usize;
    let started = Instant::now();
    for gen in 0..stage.gens {
        let batches: Vec<Vec<Vec<f64>>> = islands.iter_mut().zip(rngs.iter_mut()).map(|(o, r)| o.ask(r)).collect();
        let mut jobs: Vec<(usize, usize, u64)> = Vec::new();
        for (i, b) in batches.iter().enumerate() {
            for k in 0..b.len() {
                jobs.push((i, k, rngs[i].randi() as u64));
            }
        }
        let best_lap = best.2;
        let results = par::map(&jobs, |&(i, k, s)| evaluate(&genome, &batches[i][k], stage, s, best_lap));
        evals += jobs.len();
        let mut per_island: Vec<Vec<f64>> = batches.iter().map(|b| vec![0.0; b.len()]).collect();
        let mut gen_best = (f64::INFINITY, 0usize, 0usize);
        for (j, &(i, k, _)) in jobs.iter().enumerate() {
            per_island[i][k] = results[j].fitness;
            if results[j].fitness < gen_best.0 {
                gen_best = (results[j].fitness, i, k);
            }
        }
        let r = &results[jobs.iter().position(|&(i, k, _)| i == gen_best.1 && k == gen_best.2).unwrap()];
        if gen_best.0 < best.0 {
            best = (gen_best.0, batches[gen_best.1][gen_best.2].clone(), r.lap);
        }
        for (i, o) in islands.iter_mut().enumerate() {
            o.tell(&batches[i], &per_island[i]);
        }
        let island_best: Vec<String> = per_island.iter().map(|f| format!("{:.2}", f.iter().cloned().fold(f64::INFINITY, f64::min))).collect();
        log.line(&format!(
            "{} gen {:3}  best {:.3} (lap {:.3} off {} spins {})  overall {:.3}  islands [{}]  {} evals  {:.0} evals/s",
            stage.name,
            gen,
            gen_best.0,
            r.lap,
            r.off,
            r.spins,
            best.0,
            island_best.join(" "),
            evals,
            evals as f64 / started.elapsed().as_secs_f64()
        ));
    }
    let line = genome.line_for(&best.1);
    (genome.tune_for(&best.1, &line, best.2), best.0)
}

fn verify(game: &Path, tune: &TrackTune, seeds: usize, laps: usize, noise: f64, factor: f64) -> Vec<(Vec<f64>, i64, i64, i64)> {
    let base = build_base(game, None, None, Some(tune));
    let genome = Genome { base: &base, knots: 1, apexes: base.line.apexes.len() };
    let mut x = vec![0.0; genome.dims()];
    let mut sigma = vec![0.0; genome.dims()];
    genome.seed_from(tune, &mut x, &mut sigma);
    let g = genome.g();
    x[g] *= factor;
    x[g + 1] *= factor;
    let jobs: Vec<u64> = (0..seeds as u64).collect();
    par::map(&jobs, |&s| {
        let mut line = base.line.clone();
        line.line_d = tune.line_offsets.clone();
        line.refresh();
        let skill = genome.skill_for(&x, noise);
        let (l, off, spins, resets, _) = run_ghost(&base, line, skill, s * 7919 + 1, laps, (tune.best_lap.max(50.0) * 1.35 + 4.0) * laps as f64);
        (l, off, spins, resets)
    })
}

fn calibrate_levels(game: &Path, tune: &mut TrackTune, log: &mut Log) -> bool {
    let jobs: Vec<f64> = LEVEL_SWEEP.to_vec();
    let rows = par::map(&jobs, |&f| verify(game, tune, 1, 1, 0.0, f).remove(0));
    let mut fs = Vec::new();
    let mut laps = Vec::new();
    for (k, (l, off, spins, resets)) in rows.iter().enumerate() {
        log.line(&format!("LEVEL f={:.2} lap {:.3} off {} spins {}", LEVEL_SWEEP[k], l.first().copied().unwrap_or(-1.0), off, spins));
        if !l.is_empty() && *spins == 0 && *resets == 0 {
            fs.push(LEVEL_SWEEP[k]);
            laps.push(l[0]);
        }
    }
    if fs.len() < 3 {
        log.line("not enough clean laps to calibrate");
        return false;
    }
    let best = laps.iter().cloned().fold(f64::INFINITY, f64::min);
    let mut factors = Vec::new();
    let mut refs = Vec::new();
    for gap in LEVEL_GAPS {
        let target = best * (1.0 + gap);
        let mut f = fs[fs.len() - 1];
        for i in 0..fs.len() - 1 {
            let (a, b) = (laps[i], laps[i + 1]);
            if (target <= a && target >= b) || (target >= a && target <= b) {
                f = fs[i] + (fs[i + 1] - fs[i]) * if (b - a).abs() > 1e-4 { (target - a) / (b - a) } else { 0.0 };
                break;
            }
            if target > laps[0] {
                f = fs[0] - (target - laps[0]) / ((laps[0] - laps[1]) / (fs[1] - fs[0]).max(1e-3)).max(1e-3);
            }
        }
        factors.push(f.clamp(0.5, 1.0));
        refs.push(target);
    }
    tune.level_factors = factors.clone();
    tune.reference_laps = refs.clone();
    tune.best_lap = best;
    log.line(&format!("CALIBRATED factors {:?} refs {:?}", factors.iter().map(|v| format!("{v:.4}")).collect::<Vec<_>>(), refs.iter().map(|v| format!("{v:.2}")).collect::<Vec<_>>()));
    true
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
        noise,
        off_penalty: off,
        optimizer: env_or("OPT", "cma".to_string()),
        islands: env_or("ISLANDS", 4),
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).cloned().unwrap_or_else(|| "pipeline".to_string());
    let game = PathBuf::from(env_or("GAME_DIR", format!("{}/../../game", env!("CARGO_MANIFEST_DIR"))));
    let work = PathBuf::from(env_or("WORK", format!("{}/../../logs/tune_native", env!("CARGO_MANIFEST_DIR"))));
    std::fs::create_dir_all(&work).unwrap();
    let mut log = Log { file: std::fs::File::create(work.join(format!("{mode}.log"))).ok(), start: Instant::now() };
    let seed: u64 = env_or("SEED", 1);
    log.line(&format!("racer_tune {mode}  threads {}  game {}", par::threads(), game.display()));
    match mode.as_str() {
        "pipeline" => {
            let stages = vec![
                stage("s1", Some(1.2), Some(0.2), 28, 40, 1, 1, 0.0, 1.0),
                stage("s2", Some(0.95), Some(0.45), 28, 40, 1, 1, 0.0, 1.0),
                stage("s3", Some(0.9), Some(0.55), 40, 60, 1, 1, 0.0, 1.0),
                stage("s4", None, None, 40, 40, 2, env_or("ROBUST_SEEDS", 4), 0.005, 3.0),
            ];
            let mut current: Option<TrackTune> = None;
            for (k, st) in stages.iter().enumerate() {
                let (t, fit) = run_stage(&game, st, current.as_ref(), seed + k as u64 * 10, &mut log);
                log.line(&format!("{} done  fitness {:.3}  lap {:.3}", st.name, fit, t.best_lap));
                t.write_tres(&work.join(format!("{}.tres", st.name))).unwrap();
                current = Some(t);
            }
            let mut t = current.unwrap();
            let checks = verify(&game, &t, env_or("VERIFY_SEEDS", 10), 3, 0.0, 1.0);
            for (l, off, spins, resets) in &checks {
                log.line(&format!("VERIFY laps {:?} off {} spins {} resets {}", l.iter().map(|v| format!("{v:.3}")).collect::<Vec<_>>(), off, spins, resets));
            }
            calibrate_levels(&game, &mut t, &mut log);
            let out = work.join("track_tune.tres");
            t.write_tres(&out).unwrap();
            log.line(&format!("wrote {}", out.display()));
            if env_or("INSTALL", 0) == 1 {
                let dest = game.join("ai/track_tune.tres");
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
            let (t, fit) = run_stage(&game, &st, start.as_ref(), seed, &mut log);
            let out = PathBuf::from(env_or("OUT", work.join(format!("{}.tres", st.name)).display().to_string()));
            t.write_tres(&out).unwrap();
            log.line(&format!("done fitness {:.3} lap {:.3} -> {}", fit, t.best_lap, out.display()));
        }
        "verify" => {
            let path = env_or("START", game.join("ai/track_tune.tres").display().to_string());
            let t = TrackTune::read_tres(Path::new(&path)).unwrap();
            let started = Instant::now();
            let checks = verify(&game, &t, env_or("SEEDS", 5), env_or("LAPS", 3), env_or("NOISE", 0.0), env_or("FACTOR", 1.0));
            for (l, off, spins, resets) in &checks {
                log.line(&format!("VERIFY laps {:?} off {} spins {} resets {}", l.iter().map(|v| format!("{v:.3}")).collect::<Vec<_>>(), off, spins, resets));
            }
            log.line(&format!("verify took {:.2}s", started.elapsed().as_secs_f64()));
        }
        "levels" => {
            let path = env_or("START", game.join("ai/track_tune.tres").display().to_string());
            let mut t = TrackTune::read_tres(Path::new(&path)).unwrap();
            if calibrate_levels(&game, &mut t, &mut log) {
                t.write_tres(Path::new(&env_or("OUT", path.clone()))).unwrap();
            }
        }
        _ => {
            eprintln!("usage: racer_tune [pipeline|stage|verify|levels]");
            std::process::exit(2);
        }
    }
}
