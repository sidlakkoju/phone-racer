use glam::{DQuat, DVec3};
use racer_core::limits::CarLimits;
use racer_core::line::RacingLine;
use racer_core::race::{ghost_skill, Race};
use racer_core::track::Track;
use racer_core::tuning::CarTuning;
use std::sync::Arc;

const DT: f64 = 1.0 / 120.0;

#[test]
fn an_ai_car_drives_off_at_race_pace_after_a_spin() {
    let track = Arc::new(Track::default_elevated());
    let tuning = CarTuning::default();
    let mut line = RacingLine::new(track.clone(), Arc::new(CarLimits::new(&tuning)));
    line.build(None);
    let line = Arc::new(line);
    let skill = ghost_skill(None, line.apexes.len());
    let mut r = Race::new(track, line.clone(), None);
    let id = r.add_ghost("Spinner", line, skill, 1, 100.0, &tuning);
    r.begin_ghost_run();
    // Stopped across the road: far enough round to recover, not enough for a rescue.
    let car = &mut r.cars[id];
    let across = DQuat::from_rotation_y(100f64.to_radians()) * car.rotation;
    car.reset_to(car.position, across);
    car.gear = 1;
    let (mut t, mut recovered, mut distance) = (0.0, f64::INFINITY, 0.0);
    while t < recovered + 20.0 && t < 40.0 {
        r.step(DT);
        t += DT;
        let fwd = r.cars[id].rotation * DVec3::NEG_Z;
        let along = r.line.tan2[r.competitors[id].idx as usize];
        if recovered.is_infinite() && fwd.x * along.x + fwd.z * along.y > 0.9 {
            recovered = t;
        }
        if recovered.is_finite() {
            distance += r.cars[id].linear_velocity.length() * DT;
        }
    }
    println!("facing ahead after {recovered:.1} s, then {distance:.0} m in 20 s");
    assert!(recovered.is_finite(), "never recovered");
    assert_eq!(r.competitors[id].resets, 0, "rescued instead of recovering");
    assert!(distance > 450.0, "only {distance:.0} m in the 20 s after recovering");
}
