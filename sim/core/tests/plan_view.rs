use racer_core::limits::CarLimits;
use racer_core::line::{RacingLine, DELTAS};
use racer_core::plan_view::*;
use racer_core::race::{Race, State};
use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use std::path::PathBuf;
use std::sync::Arc;

const DT: f64 = 1.0 / 120.0;

fn race() -> Race {
    let game = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../game");
    let track = Arc::new(Track::default_elevated());
    let tuning = CarTuning::default();
    let mut line = RacingLine::new(track.clone(), Arc::new(CarLimits::new(&tuning)));
    line.build(Some(&game.join("ai/racing_line.tres")));
    let tune = TrackTune::read_tres(&game.join("ai/gt3rs/track_tune.tres")).unwrap();
    // A tune from another layout would send the cars off this one.
    let tune = (tune.signature == line.signature() && tune.line_offsets.len() == line.n).then_some(tune);
    if let Some(t) = &tune {
        line.set_margins(t.edge_margin, t.curb_reach);
        line.line_d = t.line_offsets.clone();
        line.refresh();
    }
    let mut r = Race::new(track, Arc::new(line), tune);
    r.base_tuning = tuning;
    r.settings.opponents = 6.0;
    r.settings.laps = 2.0;
    r.settings.ai_level = 3.0;
    r.seed_value = 3;
    r.start_race(None);
    r
}

#[test]
fn planner_view_matches_planner_and_does_not_disturb_it() {
    let mut a = race();
    let mut b = race();
    let mut out = Vec::new();
    let mut checked = 0usize;
    let mut accel_checked = 0usize;
    let mut stamps = vec![-1i64; a.competitors.len()];
    let mut t = 0.0;
    while t < 45.0 && a.state != State::Done {
        a.step(DT);
        b.step(DT);
        t += DT;
        for i in 0..a.competitors.len() {
            let st = stamp(&a, i);
            if st == stamps[i] {
                continue;
            }
            stamps[i] = st;
            if !export(&a, i, &mut out) {
                continue;
            }
            let d = a.drivers[i].as_ref().unwrap();
            let lanes = out[H_LANES] as usize;
            let stations = out[H_STATIONS] as usize;
            let samples = out[H_SAMPLES] as usize;
            assert_eq!(lanes, DELTAS.len());
            assert!(stations > 0 && stations <= 24);
            let st_at = out[H_STATION_AT] as usize;
            let node_at = out[H_NODE_AT] as usize;
            let sample_at = out[H_SAMPLE_AT] as usize;
            assert_eq!(out.len(), sample_at + samples * SAMPLE_STRIDE);
            assert_eq!(node_at, st_at + stations * STATION_STRIDE);
            let chosen = out[H_CHOSEN] as usize;
            let lat = d.lattice();
            for k in 0..chosen {
                let j = out[st_at + k * STATION_STRIDE + 2] as usize;
                assert!((lat.node_d[k * lanes + j] - lat.chosen[k]).abs() < 1e-9, "chosen lane mismatch");
                assert_eq!(out[node_at + (k * lanes + j) * NODE_STRIDE + 4], NODE_REACHED);
                if k > 0 {
                    let pj = out[st_at + (k - 1) * STATION_STRIDE + 2] as u32;
                    let mask = out[node_at + (k * lanes + j) * NODE_STRIDE + 5] as u32;
                    assert!(mask & (1 << pj) != 0, "chosen edge not in feasible mask");
                }
            }
            for k in 0..samples.saturating_sub(1) {
                let b0 = sample_at + k * SAMPLE_STRIDE;
                let b1 = b0 + SAMPLE_STRIDE;
                let (v0, v1, acc) = (out[b0 + 4], out[b1 + 4], out[b0 + 5]);
                if (v1 - v0).abs() > 0.05 {
                    assert_eq!(acc > 0.0, v1 > v0, "accel sign disagrees with speed plan");
                    accel_checked += 1;
                }
                assert!(out[b0 + 4] <= out[b0 + 3] + 1e-3);
            }
            checked += 1;
        }
    }
    let mut agree = 0;
    let mut total = 0;
    for i in 0..a.competitors.len() {
        let c = &a.competitors[i];
        let car = &a.cars[i];
        if c.idx < 0 || car.linear_velocity.length() < 10.0 {
            continue;
        }
        let side = a.line.side2[c.idx as usize];
        let right = car.right();
        total += 1;
        if side.x * right.x + side.y * right.z > 0.5 {
            agree += 1;
        }
    }
    assert!(total > 0 && agree == total, "positive lateral offset should be the driver's right ({agree}/{total})");
    assert!(checked > 200, "only {checked} plans checked");
    assert!(accel_checked > 1000);
    for i in 0..a.competitors.len() {
        assert_eq!(a.cars[i].position, b.cars[i].position, "exporting changed the race");
    }
}

#[test]
fn rewind_shares_plans_until_replanning_and_replays_exactly() {
    let mut live = race();
    for _ in 0..1200 {
        live.step(DT);
    }
    let snapshot = live.clone();
    let id = live.drivers.iter().position(Option::is_some).unwrap();
    let saved = snapshot.drivers[id].as_ref().unwrap();
    assert!(Arc::ptr_eq(&saved.plan_d, &live.drivers[id].as_ref().unwrap().plan_d));
    let mut before = Vec::new();
    assert!(export(&snapshot, id, &mut before));

    for _ in 0..600 {
        live.step(DT);
    }
    assert!(!Arc::ptr_eq(&saved.plan_d, &live.drivers[id].as_ref().unwrap().plan_d));
    let mut after = Vec::new();
    assert!(export(&snapshot, id, &mut after));
    assert_eq!(before, after);

    let mut replay = snapshot;
    for _ in 0..600 {
        replay.step(DT);
    }
    for i in 0..live.cars.len() {
        assert_eq!(live.cars[i].position, replay.cars[i].position);
        assert_eq!(live.cars[i].linear_velocity, replay.cars[i].linear_velocity);
    }
}
