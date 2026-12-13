use racer_core::limits::CarLimits;
use racer_core::line::{LineSolve, RacingLine};
use racer_core::track::Track;
use racer_core::tuning::CarTuning;
use std::sync::Arc;

/// The web build solves a drawn track's line a few steps a frame (`NativeLineSolver`);
/// run to the end, it must give exactly the line one `solve` call gives.
#[test]
fn stepped_solve_matches_one_call() {
    let limits = Arc::new(CarLimits::new(&CarTuning::default()));
    let line = RacingLine::new(Arc::new(Track::default_elevated()), limits);
    let whole = line.solve(0.002);
    let mut job = LineSolve::new(&line);
    let mut steps = 1;
    let mut last = 0.0;
    while !job.step(&line) {
        let p = job.progress();
        assert!(p >= last && p <= 1.0, "progress {p} after {last}");
        last = p;
        steps += 1;
    }
    assert!(job.step(&line), "a finished solve stays finished");
    let bits = |v: &[f64]| v.iter().map(|x| x.to_bits()).collect::<Vec<u64>>();
    assert_eq!(bits(&whole), bits(&job.d), "line offsets");
    println!("{steps} steps, lap {:.4}", line.lap_time_for(&job.d));
}
