pub mod opt;
pub mod par;

use opt::{Bounds, Cem, CmaEs, Optimizer};
use par::Control;
use racer_core::limits::CarLimits;
use racer_core::line::RacingLine;
use racer_core::race::Race;
use racer_core::rng::Rng;
use racer_core::skill::AiSkill;
use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use std::io::Write;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;

pub struct Ctx {
    pub track: Arc<Track>,
    pub tuning: CarTuning,
    pub line_cache: Option<PathBuf>,
    pub control: Arc<Control>,
}

pub const DT: f64 = 1.0 / 120.0;
pub const LEVEL_SWEEP: [f64; 9] = [0.72, 0.76, 0.80, 0.84, 0.88, 0.92, 0.95, 0.98, 1.0];
pub const LEVEL_GAPS: [f64; 5] = [0.15, 0.10, 0.06, 0.03, 0.0];

pub struct Log {
    pub file: Option<std::fs::File>,
    pub start: Instant,
    pub echo: bool,
}

impl Log {
    pub fn quiet() -> Log {
        Log { file: None, start: Instant::now(), echo: false }
    }

    pub fn line(&mut self, text: &str) {
        let stamp = format!("[{:7.1}s] {}", self.start.elapsed().as_secs_f64(), text);
        if self.echo {
            println!("{stamp}");
        }
        if let Some(f) = self.file.as_mut() {
            let _ = writeln!(f, "{stamp}");
        }
    }
}

#[derive(Clone, Debug)]
pub struct Stage {
    pub name: String,
    pub edge: Option<f64>,
    pub curb: Option<f64>,
    pub knots: usize,
    pub pop: usize,
    pub elite: usize,
    pub gens: usize,
    pub eval_laps: usize,
    pub eval_seeds: usize,
    pub level_checks: Vec<f64>,
    pub traffic: usize,
    pub noise: f64,
    pub off_penalty: f64,
    pub optimizer: String,
    pub islands: usize,
}

#[derive(Clone)]
pub struct Base {
    pub track: Arc<Track>,
    pub tuning: CarTuning,
    pub line: RacingLine,
}

#[derive(Clone, Debug, Default)]
pub struct Eval {
    pub fitness: f64,
    pub lap: f64,
    pub off: i64,
    pub spins: i64,
    pub resets: i64,
}

pub struct Genome<'a> {
    pub base: &'a Base,
    pub knots: usize,
    pub apexes: usize,
}

impl<'a> Genome<'a> {
    pub fn dims(&self) -> usize {
        self.knots + self.apexes * 2 + 7
    }

    pub fn g(&self) -> usize {
        self.knots + self.apexes * 2
    }

    pub fn defaults(&self) -> (Vec<f64>, Vec<f64>, Bounds) {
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

    pub fn seed_from(&self, t: &TrackTune, mean: &mut [f64], sigma: &mut [f64]) {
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

    pub fn line_for(&self, x: &[f64]) -> RacingLine {
        let b = &self.base.line;
        let step = b.n / self.knots;
        let shift = b.expand(&x[..self.knots], step);
        let mut l = b.clone();
        let raw: Vec<f64> = (0..b.n).map(|i| b.line_d[i] + shift[i]).collect();
        let d: Vec<f64> = smooth_periodic(&raw, LINE_SMOOTH).iter().enumerate().map(|(i, v)| v.clamp(-b.wmax_at[i], b.wmax_at[i])).collect();
        l.line_d = d;
        l.refresh();
        l
    }

    pub fn skill_for(&self, x: &[f64], noise: f64) -> AiSkill {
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

    pub fn tune_for(&self, x: &[f64], line: &RacingLine, lap: f64) -> TrackTune {
        let g = self.g();
        let mut t = TrackTune::default();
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
        t.tire_grip = self.base.tuning.tire_grip;
        t
    }
}

pub fn run_ghost(base: &Base, line: RacingLine, skill: AiSkill, seed: u64, laps: usize, limit: f64) -> (Vec<f64>, i64, i64, i64, f64) {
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

pub fn evaluate(genome: &Genome, x: &[f64], stage: &Stage, seed: u64, best_lap: f64) -> Eval {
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
    for (k, f) in stage.level_checks.iter().enumerate() {
        let mut y = x.to_vec();
        let g = genome.g();
        y[g] *= f;
        y[g + 1] *= f;
        let skill = genome.skill_for(&y, 0.0);
        let lim = (base.line.lap_time * 1.15 / f) * 1.35 + 4.0;
        let (laps, off, spins, resets, _) = run_ghost(base, line.clone(), skill, seed.wrapping_add(7919 * (k as u64 + 1)), 1, lim);
        if laps.is_empty() {
            out.fitness += 30.0;
        }
        out.fitness += stage.off_penalty * off as f64 + 4.0 * spins as f64 + 20.0 * resets as f64;
        out.off += off;
        out.spins += spins;
        out.resets += resets;
    }
    if stage.traffic > 1 {
        let mut tune = genome.tune_for(x, &line, 0.0);
        tune.level_factors = vec![0.76, 0.84, 0.9, 0.95, 1.0];
        tune.reference_laps = vec![0.0; 5];
        let mut race = Race::new(base.track.clone(), Arc::new(line.clone()), Some(tune));
        race.base_tuning = base.tuning.clone();
        race.settings.opponents = (stage.traffic - 1) as f64;
        race.settings.laps = 2.0;
        race.settings.ai_level = 5.0;
        race.seed_value = seed;
        race.start_race(None);
        let limit = base.line.lap_time * 1.35 * 2.5 + 20.0;
        let mut t = 0.0;
        while race.state != racer_core::race::State::Done && t < limit {
            race.step(DT);
            t += DT;
        }
        let spins: u32 = race.competitors.iter().map(|c| c.spins as u32).sum();
        let resets: u32 = race.competitors.iter().map(|c| c.resets as u32).sum();
        let offs: u32 = race.competitors.iter().map(|c| c.off_track_count as u32).sum();
        out.fitness += 1.5 * race.contacts as f64 + 4.0 * spins as f64 + 10.0 * resets as f64 + 0.5 * offs as f64;
        out.spins += spins as i64;
        out.resets += resets as i64;
    }
    out
}

pub fn build_base(ctx: &Ctx, edge: Option<f64>, curb: Option<f64>, seed_tune: Option<&TrackTune>) -> Base {
    let track = ctx.track.clone();
    let tuning = ctx.tuning.clone();
    let limits = Arc::new(CarLimits::new(&tuning));
    let mut line = RacingLine::new(track.clone(), limits);
    line.build(ctx.line_cache.as_deref());
    if let Some(t) = seed_tune {
        if t.line_offsets.len() == line.n {
            line.set_margins(edge.unwrap_or(t.edge_margin), curb.unwrap_or(t.curb_reach));
            line.line_d = t.line_offsets.clone();
            line.refresh();
        }
    } else if edge.is_some() || curb.is_some() {
        line.set_margins(edge.unwrap_or(line.edge_margin), curb.unwrap_or(line.curb_reach));
        let d = line.solve();
        line.line_d = d;
        line.refresh();
    }
    Base { track, tuning, line }
}

pub fn run_stage(ctx: &Ctx, stage: &Stage, start: Option<&TrackTune>, seed: u64, log: &mut Log) -> Option<(TrackTune, f64)> {
    let base = build_base(ctx, stage.edge, stage.curb, start);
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
        let results = par::map(&ctx.control, &jobs, |&(i, k, s)| evaluate(&genome, &batches[i][k], stage, s, best_lap))?;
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
    Some((genome.tune_for(&best.1, &line, best.2), best.0))
}

pub fn verify(ctx: &Ctx, tune: &TrackTune, seeds: usize, laps: usize, noise: f64, factor: f64) -> Option<Vec<(Vec<f64>, i64, i64, i64)>> {
    let base = build_base(ctx, None, None, Some(tune));
    let genome = Genome { base: &base, knots: 1, apexes: base.line.apexes.len() };
    let (mut x, mut sigma, _) = genome.defaults();
    genome.seed_from(tune, &mut x, &mut sigma);
    let g = genome.g();
    x[g] *= factor;
    x[g + 1] *= factor;
    let jobs: Vec<u64> = (0..seeds as u64).collect();
    par::map(&ctx.control, &jobs, |&s| {
        let mut line = base.line.clone();
        line.line_d = tune.line_offsets.clone();
        line.refresh();
        let skill = genome.skill_for(&x, noise);
        let (l, off, spins, resets, _) = run_ghost(&base, line, skill, s * 7919 + 1, laps, (tune.best_lap.max(50.0) * 1.35 + 4.0) * laps as f64);
        (l, off, spins, resets)
    })
}

/// Whether every verification run finished its laps without leaving the track, a spin or a reset.
pub fn clean(checks: &[(Vec<f64>, i64, i64, i64)], laps: usize) -> bool {
    checks.iter().all(|(l, off, spins, resets)| l.len() == laps && *off == 0 && *spins == 0 && *resets == 0)
}

pub fn calibrate_levels(ctx: &Ctx, tune: &mut TrackTune, log: &mut Log) -> Option<bool> {
    let jobs: Vec<f64> = LEVEL_SWEEP.to_vec();
    let rows: Vec<(Vec<f64>, i64, i64, i64)> = par::map(&ctx.control, &jobs, |&f| verify(ctx, tune, 1, 1, 0.0, f).map(|mut v| v.remove(0)))?.into_iter().collect::<Option<Vec<_>>>()?;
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
        return Some(false);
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
    Some(true)
}

pub const LINE_SMOOTH: f64 = 1.5;

pub fn smooth_periodic(d: &[f64], sigma: f64) -> Vec<f64> {
    let n = d.len();
    let reach = (sigma * 3.0).ceil() as i64;
    let w: Vec<f64> = (-reach..=reach).map(|k| (-((k * k) as f64) / (2.0 * sigma * sigma)).exp()).collect();
    let total: f64 = w.iter().sum();
    (0..n)
        .map(|i| (-reach..=reach).enumerate().map(|(j, k)| w[j] * d[(i as i64 + k).rem_euclid(n as i64) as usize]).sum::<f64>() / total)
        .collect()
}

