use glam::DVec3;
use racer_core::car::{looking_at, Car};
use racer_core::tuning::{CarTuning, WING_LD_FRONT, WING_LD_REAR};

const DT: f64 = 1.0 / 120.0;

fn legacy() -> CarTuning {
    let mut t = CarTuning::classic();
    t.aero_ride_sensitivity = 0.0;
    let per_kg = t.front_area() / t.downforce_front;
    let wf = t.front_weight();
    t.downforce_front = 0.35 * wf / per_kg;
    t.downforce_rear = 0.35 * (1.0 - wf) / per_kg;
    t.drag_area = 0.72 - (t.front_area() / WING_LD_FRONT + t.rear_area() / WING_LD_REAR);
    t
}

fn launch(t: &CarTuning, v0: f64) -> Car {
    let mut car = Car::new(t.clone());
    car.reset_to(DVec3::new(0.0, 0.55, 0.0), looking_at(DVec3::NEG_Z, DVec3::Y));
    car.linear_velocity = DVec3::new(0.0, 0.0, -v0);
    for w in car.wheels.iter_mut() {
        w.spin = v0 / w.radius;
    }
    let ratio_speed = |g: usize| t.redline_rpm * 0.8 / 60.0 * std::f64::consts::TAU * t.wheel_radius_rear / (t.gear_ratios[g] * t.final_drive);
    car.gear = 1 + (0..t.gear_ratios.len()).filter(|&g| ratio_speed(g) < v0).count().min(t.gear_ratios.len() - 1) as i32;
    for _ in 0..60 {
        car.input_throttle = 0.0;
        car.step(DT, None);
    }
    car
}

fn straight(t: &CarTuning) -> (f64, f64, f64) {
    let mut car = launch(t, 0.0);
    let mut t200 = f64::NAN;
    let mut top: f64 = 0.0;
    for k in 0..(120 * 120) {
        car.input_throttle = 1.0;
        car.step(DT, None);
        let v = car.speed * 3.6;
        if v >= 200.0 && t200.is_nan() {
            t200 = k as f64 * DT;
        }
        top = top.max(v);
    }
    let mut stop = launch(t, 250.0 / 3.6);
    let mut dist = 0.0;
    while stop.speed * 3.6 > 100.0 {
        stop.input_brake = 1.0;
        stop.step(DT, None);
        dist += stop.speed * DT;
    }
    (t200, top, dist)
}

fn hold(t: &CarTuning, kmh: f64) -> Car {
    let v = kmh / 3.6;
    let mut car = launch(t, v);
    for _ in 0..240 {
        car.input_throttle = ((v - car.speed) * 0.5 + 0.35).clamp(0.0, 1.0);
        car.step(DT, None);
    }
    car
}

fn skidpad(t: &CarTuning, kmh: f64) -> (f64, f64, &'static str) {
    let v = kmh / 3.6;
    let mut car = launch(t, v);
    let mut best: f64 = 0.0;
    let mut steer_at = 0.0;
    let mut end = "front";
    for k in 0..(120 * 25) {
        let err = v - car.speed;
        car.input_throttle = (err * 0.6 + 0.3).clamp(0.0, 1.0);
        car.input_brake = (-err * 0.3).clamp(0.0, 1.0);
        car.input_steer = (k as f64 / (120.0 * 25.0)).min(1.0);
        car.step(DT, None);
        if car.body_slip.abs() > 8f64.to_radians() || car.up().y < 0.7 {
            end = "rear";
            break;
        }
        if (car.speed - v).abs() < 1.5 {
            let lat = car.angular_velocity.y.abs() * car.speed;
            if lat > best {
                best = lat;
                steer_at = car.input_steer;
            }
        }
    }
    (best / 9.81, steer_at, end)
}

fn rollover(t: &CarTuning, v0: f64) -> (f64, bool) {
    let mut car = launch(t, v0);
    let mut max_roll: f64 = 0.0;
    for k in 0..(4 * 120) {
        car.input_throttle = 0.5;
        car.input_steer = if k > 30 { 1.0 } else { 0.0 };
        car.step(DT, None);
        max_roll = max_roll.max(car.up().y.clamp(-1.0, 1.0).acos().to_degrees());
    }
    (max_roll, car.up().y < 0.3)
}

fn main() {
    let cars = [("old", legacy()), ("classic", CarTuning::classic()), ("gt3rs", CarTuning::default())];
    for (name, t) in &cars {
        println!("{name}: total drag area {:.3} m2  downforce area {:.3} m2  front weight {:.1}%", t.total_drag_area(), t.downforce_area(), 100.0 * t.front_weight());
    }
    for (name, t) in &cars[1..] {
        for kmh in [100.0, 200.0, 285.0] {
            let car = hold(t, kmh);
            let (mf, mr) = car.ride_multipliers();
            let c = &car.wheels;
            println!(
                "{name} steady {:3.0} km/h: downforce {:4.0} kg ({:3.0}% front)  ride mult {:.3}/{:.3}  compression F {:.3} R {:.3} m  loads F {:.0} R {:.0} N",
                car.speed * 3.6,
                (car.aero_front + car.aero_rear) / 9.81,
                100.0 * car.aero_front / (car.aero_front + car.aero_rear).max(1e-9),
                mf,
                mr,
                (c[0].compression + c[1].compression) * 0.5,
                (c[2].compression + c[3].compression) * 0.5,
                c[0].load + c[1].load,
                c[2].load + c[3].load
            );
        }
    }
    for (name, t) in &cars {
        let (t200, top, dist) = straight(t);
        println!("{name}: 0-200 {t200:.1} s  top speed {top:.0} km/h  braking 250->100 {dist:.0} m");
    }
    for kmh in [60.0, 100.0, 140.0, 180.0, 220.0, 250.0] {
        let mut line = format!("skidpad {kmh:3.0} km/h:");
        for (name, t) in &cars {
            let (g, s, end) = skidpad(t, kmh);
            line += &format!("  {name} {g:.2} g steer {s:.2} ({end})");
        }
        println!("{line}");
    }
    for grip in [1.15, 1.7] {
        for v in [30.0, 40.0, 60.0] {
            let mut t = CarTuning::default();
            t.tire_grip = grip;
            let (roll, flipped) = rollover(&t, v);
            println!("gt3rs rollover grip {grip:.2} {v:.0} m/s full lock: max roll {roll:5.1} deg {}", if flipped { "FLIPPED" } else { "upright" });
        }
    }
}
