use glam::DVec3;
use racer_core::car::{looking_at, Car, WHEEL_RADIUS};
use racer_core::tuning::CarTuning;

fn run(grip: f64, v0: f64, steer: f64) -> (f64, bool) {
    let mut t = CarTuning::default();
    t.tire_grip = grip;
    let mut car = Car::new(t);
    car.reset_to(DVec3::new(0.0, 0.55, 0.0), looking_at(DVec3::NEG_Z, DVec3::Y));
    car.linear_velocity = DVec3::new(0.0, 0.0, -v0);
    for w in car.wheels.iter_mut() {
        w.spin = v0 / WHEEL_RADIUS;
    }
    car.gear = 4;
    let mut max_roll: f64 = 0.0;
    for k in 0..(4 * 120) {
        car.input_throttle = 0.5;
        car.input_steer = if k > 30 { steer } else { 0.0 };
        car.step(1.0 / 120.0, None);
        max_roll = max_roll.max(car.up().y.clamp(-1.0, 1.0).acos().to_degrees());
    }
    (max_roll, car.up().y < 0.3)
}

fn main() {
    for grip in [1.6, 1.7, 1.8, 1.9] {
        for v in [30.0, 40.0] {
            let (roll, flipped) = run(grip, v, 1.0);
            println!("grip {grip:.2}  {v:.0} m/s full lock: max roll {roll:5.1} deg  {}", if flipped { "FLIPPED" } else { "stays upright" });
        }
    }
}
