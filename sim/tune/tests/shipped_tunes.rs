use racer_core::track::Track;
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use racer_tune::par::Control;
use racer_tune::{verify, Ctx};
use std::path::Path;
use std::sync::Arc;

/// A tune goes stale when its car or the track changes: the AI then spins, or laps
/// slower than the reference times its levels are based on.
#[test]
fn every_shipped_tune_laps_cleanly_at_its_reference_pace() {
    let game = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../game");
    let track = Arc::new(Track::default_elevated());
    let mut stale = Vec::new();
    let mut count = 0;
    for car in ["gt3rs", "roadster", "classic"] {
        let dir = game.join("ai").join(car);
        let mut files = vec![dir.join("track_tune.tres")];
        files.extend(std::fs::read_dir(dir.join("grip")).unwrap().map(|f| f.unwrap().path()));
        for file in files {
            let tune = TrackTune::read_tres(&file).unwrap();
            let mut tuning = CarTuning::read_tres(&game.join(format!("cars/{car}/factory_tuning.tres"))).unwrap();
            tuning.tire_grip = tune.tire_grip;
            let ctx = Ctx { track: track.clone(), tuning, line_cache: Some(game.join("ai/racing_line.tres")), control: Arc::new(Control::new(2)) };
            for (laps, off, spins, resets) in verify(&ctx, &tune, 2, 3, 0.0, 1.0).unwrap() {
                let clean = laps.len() == 3 && off + spins + resets == 0;
                if !clean || (laps[0] - tune.reference_laps[4]).abs() > 1.0 {
                    stale.push(format!("{car} grip {}: laps {laps:.2?}, reference {:.2}, off {off} spins {spins} resets {resets}", tune.tire_grip, tune.reference_laps[4]));
                }
            }
            count += 1;
        }
    }
    assert_eq!(count, 18);
    assert!(stale.is_empty(), "retune these:\n{}", stale.join("\n"));
}
