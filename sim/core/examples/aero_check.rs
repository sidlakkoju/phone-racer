use glam::DVec3;
use racer_core::car::{looking_at, Car, WHEEL_RADIUS};
use racer_core::tuning::{CarTuning, WING_LD_FRONT, WING_LD_REAR};

const DT: f64 = 1.0 / 120.0;

fn legacy() -> CarTuning {
    let mut t = CarTuning::default();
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
        w.spin = v0 / WHEEL_RADIUS;
    }
    let ratio_speed = |g: usize| t.redline_rpm * 0.8 / 60.0 * std::f64::consts::TAU * WHEEL_RADIUS / (t.gear_ratios[g] * t.final_drive);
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

fn skidpad(t: &CarTuning, kmh: f64) -> (f64, f64) {
    let v = kmh / 3.6;
    let mut car = launch(t, v);
    let mut best: f64 = 0.0;
    let mut steer_at = 0.0;
    for k in 0..(120 * 25) {
        let err = v - car.speed;
        car.input_throttle = (err * 0.6 + 0.3).clamp(0.0, 1.0);
        car.input_brake = (-err * 0.3).clamp(0.0, 1.0);
        car.input_steer = (k as f64 / (120.0 * 25.0)).min(1.0);
        car.step(DT, None);
        if car.body_slip.abs() > 8f64.to_radians() || car.up().y < 0.7 {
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
    (best / 9.81, steer_at)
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
    let new = CarTuning::default();
    let old = legacy();
    println!("total drag area: old {:.3}  new {:.3} m2   downforce area old {:.3}  new {:.3} m2", old.total_drag_area(), new.total_drag_area(), old.downforce_area(), new.downforce_area());
    for kmh in [100.0, 200.0, 250.0, 285.0] {
        let car = hold(&new, kmh);
        let (mf, mr) = car.ride_multipliers();
        let c = &car.wheels;
        println!(
            "steady {:3.0} km/h: downforce {:4.0} kg ({:3.0}% front)  front {:4.0} rear {:4.0} kg  ride mult {:.3}/{:.3}  compression F {:.3} R {:.3} m",
            car.speed * 3.6,
            (car.aero_front + car.aero_rear) / 9.81,
            100.0 * car.aero_front / (car.aero_front + car.aero_rear),
            car.aero_front / 9.81,
            car.aero_rear / 9.81,
            mf,
            mr,
            (c[0].compression + c[1].compression) * 0.5,
            (c[2].compression + c[3].compression) * 0.5
        );
    }
    for (name, t) in [("old", &old), ("new", &new)] {
        let (t200, top, dist) = straight(t);
        println!("{name}: 0-200 {t200:.1} s  top speed {top:.0} km/h  braking 250->100 {dist:.0} m");
    }
    let mut brake = launch(&new, 250.0 / 3.6);
    for k in 0..90 {
        brake.input_brake = 1.0;
        brake.step(DT, None);
        if k % 15 == 14 {
            let (mf, mr) = brake.ride_multipliers();
            println!(
                "  braking t={:.2}s {:3.0} km/h: front {:3.0} kg rear {:3.0} kg  ({:2.0}% front) ride mult {:.3}/{:.3}",
                (k + 1) as f64 * DT,
                brake.speed * 3.6,
                brake.aero_front / 9.81,
                brake.aero_rear / 9.81,
                100.0 * brake.aero_front / (brake.aero_front + brake.aero_rear),
                mf,
                mr
            );
        }
    }
    for kmh in [60.0, 100.0, 140.0, 180.0, 220.0, 250.0] {
        let (go, so) = skidpad(&old, kmh);
        let (gn, sn) = skidpad(&new, kmh);
        println!("skidpad {kmh:3.0} km/h: old {go:.2} g (steer {so:.2})  new {gn:.2} g (steer {sn:.2})  {:+.0}%", 100.0 * (gn / go - 1.0));
    }
    for grip in [1.15, 1.7] {
        for v in [30.0, 40.0, 60.0] {
            let mut t = new.clone();
            t.tire_grip = grip;
            let (roll, flipped) = rollover(&t, v);
            println!("rollover grip {grip:.2} {v:.0} m/s full lock: max roll {roll:5.1} deg {}", if flipped { "FLIPPED" } else { "upright" });
        }
    }
}
