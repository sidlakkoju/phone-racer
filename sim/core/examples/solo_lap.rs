use racer_core::limits::CarLimits;
use racer_core::line::RacingLine;
use racer_core::race::{ghost_skill, Race, State};
use racer_core::rng::Rng;
use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;

const DT: f64 = 1.0 / 120.0;

fn game_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../game")
}

fn solo(label: &str, track: Arc<Track>, line: Arc<RacingLine>, tune: Option<&TrackTune>, laps: usize) {
    let tuning = CarTuning::default();
    let mut race = Race::new(track, line.clone(), None);
    let mut rng = Rng::new(std::env::var("GSEED").ok().and_then(|v| v.parse().ok()).unwrap_or(1));
    let skill = ghost_skill(tune, line.apexes.len());
    let start_s = line.length - 70.0;
    let id = race.add_ghost("G0", line.clone(), skill, rng.randi() as u64, start_s, &tuning);
    race.begin_ghost_run();
    if let Some(r0) = std::env::var("REPLAN0").ok().and_then(|v| v.parse::<f64>().ok()) {
        race.drivers[id].as_mut().unwrap().replan_timer = r0;
    }
    let limit = (line.lap_time * 1.15 * 1.35 + 4.0) * laps as f64;
    let trace_path = std::env::var("TRACE").ok().filter(|_| tune.is_some());
    let mut rows: Vec<String> = Vec::new();
    let mut tick = 0u64;
    let mut t = 0.0;
    let wall = Instant::now();
    while race.competitors[id].lap_times.len() < laps && t < limit {
        if trace_path.is_some() && tick % 12 == 0 {
            let c = &race.competitors[id];
            let car = &race.cars[id];
            let d = race.drivers[id].as_ref().unwrap();
            rows.push(format!(
                "{:.4},{:.3},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{:.4},{},{}",
                tick as f64 * DT,
                c.s,
                c.d,
                car.linear_velocity.length(),
                car.input_throttle,
                car.input_brake,
                car.input_steer,
                d.target_speed,
                car.body_slip.to_degrees(),
                car.gear,
                d.plan_lane
            ));
        }
        let w0: i64 = std::env::var("WIN0").ok().and_then(|v| v.parse().ok()).unwrap_or(-1);
        if trace_path.is_some() && w0 >= 0 && (tick as i64) >= w0 && (tick as i64) < w0 + 120 {
            let c = &race.competitors[id];
            let car = &race.cars[id];
            let d = race.drivers[id].as_ref().unwrap();
            let surf = car.wheels.iter().filter(|w| w.grounded).map(|w| w.surface).fold(1.0f64, f64::min);
            println!(
                "W {} s={:.4} d={:.5} v={:.5} st={:.5} thr={:.4} brk={:.4} i0={} len={} pv={:.4} pd={:.5} pk={:.6} e={:.5} tgt={:.4} bl={:.3} rt={:.4} surf={:.2}",
                tick, c.s, c.d, car.linear_velocity.length(), car.input_steer, car.input_throttle, car.input_brake, d.plan_i0, d.plan_len,
                d.plan_value(&d.plan_v, c.s, -1.0), d.plan_value(&d.plan_d, c.s, -1.0), d.plan_value(&d.plan_k, c.s, -1.0),
                d.lateral_error, d.target_speed, d.blend, d.replan_timer, surf
            );
        }
        tick += 1;
        race.step(DT);
        t += DT;
    }
    let secs = wall.elapsed().as_secs_f64();
    if let Some(p) = trace_path {
        std::fs::write(p, format!("t,s,d,v,thr,brk,steer,tgt,slip,gear,lane\n{}", rows.join("\n"))).unwrap();
    }
    let c = &race.competitors[id];
    let lap_str: Vec<String> = c.lap_times.iter().map(|x| format!("{:.3}", x)).collect();
    println!(
        "{label}: model {:.3}  laps [{}]  off {}  spins {}  resets {}  sim {:.0}s in {:.3}s wall ({:.0}x)",
        line.lap_time,
        lap_str.join(", "),
        c.off_track_count,
        c.spins,
        c.resets,
        t,
        secs,
        t / secs
    );
}

fn race4(track: Arc<Track>, line: Arc<RacingLine>, tune: Option<TrackTune>, level: f64, seed: u64) {
    let mut race = Race::new(track, line, tune);
    race.settings.opponents = std::env::var("CARS").ok().and_then(|v| v.parse().ok()).unwrap_or(4.0);
    race.settings.laps = 3.0;
    race.settings.ai_level = level;
    race.seed_value = seed;
    race.start_race(None);
    let wall = Instant::now();
    let mut t = 0.0;
    while race.state != State::Done && t < 900.0 {
        race.step(DT);
        t += DT;
    }
    let secs = wall.elapsed().as_secs_f64();
    println!("race level {level} seed {seed}: sim {:.0}s in {:.3}s wall ({:.0}x)  contacts {}", t, secs, t / secs, race.contacts);
    for id in race.standings() {
        let c = &race.competitors[id];
        let d = race.drivers[id].as_ref().unwrap();
        let laps: Vec<String> = c.lap_times.iter().map(|x| format!("{:.2}", x)).collect();
        println!(
            "  P{} {:<7} grid {} mu {:.3}  finish {:>7.2}  laps [{}]  off {} resets {} spins {} contacts {}  passes {}/{}/{}  mistakes {}",
            c.position,
            c.name,
            c.grid_slot + 1,
            d.skill.mu,
            if c.finished { c.finish_time } else { -1.0 },
            laps.join(", "),
            c.off_track_count,
            c.resets,
            c.spins,
            c.contact_count,
            d.passes_tried,
            d.passes_done,
            d.passes_aborted,
            d.mistakes_made
        );
    }
}

fn main() {
    let laps: usize = std::env::var("LAPS").ok().and_then(|v| v.parse().ok()).unwrap_or(3);
    let track = Arc::new(Track::default());
    let tuning = CarTuning::default();
    let cache = game_dir().join("ai/racing_line.tres");
    let tune_path = game_dir().join("ai/track_tune.tres");
    let limits = Arc::new(CarLimits::new(&tuning));
    let mut base = RacingLine::new(track.clone(), limits);
    let built = Instant::now();
    base.build(Some(&cache));
    println!("line n {} length {:.3} model lap {:.3} apexes {} (built in {:.2}s)", base.n, base.length, base.lap_time, base.apexes.len(), built.elapsed().as_secs_f64());
    let base = Arc::new(base);
    solo("default margins", track.clone(), base.clone(), None, laps);
    let tune = TrackTune::load_for(&base, &tune_path);
    match &tune {
        Some(t) => {
            let mut tuned = (*base).clone();
            tuned.set_margins(t.edge_margin, t.curb_reach);
            tuned.line_d = t.line_offsets.clone();
            tuned.refresh();
            solo("track_tune", track.clone(), Arc::new(tuned), Some(t), laps);
        }
        None => println!("track_tune.tres missing or signature mismatch"),
    }
    let (line, tune) = Race::build_line(track.clone(), &tuning, Some(&cache), Some(&tune_path));
    let level: f64 = std::env::var("LEVEL").ok().and_then(|v| v.parse().ok()).unwrap_or(5.0);
    let seed: u64 = std::env::var("SEED").ok().and_then(|v| v.parse().ok()).unwrap_or(1);
    race4(track, line, tune, level, seed);
}
