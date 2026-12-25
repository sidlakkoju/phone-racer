use racer_core::car::Car;
use racer_core::limits::CarLimits;
use racer_core::line::RacingLine;
use racer_core::race::{ground_pose, Competitor, Race};
use racer_core::track::Track;
use racer_core::tuning::CarTuning;
use std::sync::Arc;

const DT: f64 = 1.0 / 120.0;

/// Carries the car along the line and spends `seconds` on the way.
fn carry(r: &mut Race, from: f64, to: f64, seconds: f64) {
    let ticks = (seconds / DT).round() as usize;
    for k in 1..=ticks {
        let s = (from + (to - from) * k as f64 / ticks as f64).rem_euclid(r.line.length);
        let idx = r.line.index_at(s);
        let (pos, rot) = ground_pose(&r.track, idx, r.line.point(idx, 0.0), r.line.tan2[idx]);
        r.cars[0].reset_to(pos, rot);
        r.competitors[0].idx = idx as i64;
        r.update_logic(DT);
    }
}

#[test]
fn rolling_back_over_the_line_does_not_record_a_short_lap() {
    let track = Arc::new(Track::default_elevated());
    let tuning = CarTuning::default();
    let mut line = RacingLine::new(track.clone(), Arc::new(CarLimits::new(&tuning)));
    line.build(None);
    let length = line.length;
    let mut r = Race::new(track, Arc::new(line), None);
    r.add(Competitor::new("Player"), Car::new(tuning), None);
    r.begin_ghost_run();
    carry(&mut r, -20.0, length + 20.0, 60.0);
    assert_eq!(r.competitors[0].lap_times.len(), 1);
    let lap = r.competitors[0].best_lap;
    carry(&mut r, length + 20.0, length - 20.0, 2.0);
    carry(&mut r, length - 20.0, length + 20.0, 2.0);
    let c = &r.competitors[0];
    assert_eq!((c.crossings, c.lap_times.len(), c.best_lap), (2, 1, lap));
    carry(&mut r, length + 20.0, length * 2.0 + 20.0, 60.0);
    let c = &r.competitors[0];
    assert_eq!((c.crossings, c.lap_times.len()), (3, 2));
    assert!(c.last_lap > 55.0);
}
