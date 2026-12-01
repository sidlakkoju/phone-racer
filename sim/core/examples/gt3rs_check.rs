use glam::DVec3;
use racer_core::car::{looking_at, Car};
use racer_core::tuning::CarTuning;

const DT: f64 = 1.0 / 120.0;

fn start(t: &CarTuning, v0: f64) -> Car {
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

fn sprint(t: &CarTuning) {
    let mut car = start(t, 0.0);
    let (mut t60, mut t100, mut t200, mut t_q, mut v_q) = (f64::NAN, f64::NAN, f64::NAN, f64::NAN, 0.0);
    let mut dist = 0.0;
    let mut top: f64 = 0.0;
    let mut gears = String::new();
    let mut last_gear = car.gear;
    for k in 0..(120 * 90) {
        car.input_throttle = 1.0;
        car.step(DT, None);
        let time = (k + 1) as f64 * DT;
        dist += car.speed * DT;
        let v = car.speed * 3.6;
        if car.gear != last_gear {
            gears += &format!(" {}@{:.0}", car.gear, v);
            last_gear = car.gear;
        }
        if v >= 96.56 && t60.is_nan() {
            t60 = time;
        }
        if v >= 100.0 && t100.is_nan() {
            t100 = time;
        }
        if v >= 200.0 && t200.is_nan() {
            t200 = time;
        }
        if dist >= 402.336 && t_q.is_nan() {
            t_q = time;
            v_q = v;
        }
        top = top.max(v);
    }
    println!("0-60 mph {t60:.2} s  0-100 {t100:.2} s  0-200 {t200:.2} s  1/4 mile {t_q:.2} s @ {:.0} mph  top {top:.0} km/h", v_q / 1.609);
    println!("shifts{gears}");
}

fn braking(t: &CarTuning) {
    let mut car = start(t, 70.0 * 0.44704);
    let mut dist = 0.0;
    while car.speed > 0.05 {
        car.input_brake = 1.0;
        car.step(DT, None);
        dist += car.speed.max(0.0) * DT;
    }
    println!("70-0 mph {:.1} m ({:.0} ft)", dist, dist * 3.281);
}

fn skidpad(t: &CarTuning, kmh: f64) -> f64 {
    let v = kmh / 3.6;
    let mut car = start(t, v);
    let mut best: f64 = 0.0;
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
            best = best.max(car.angular_velocity.y.abs() * car.speed);
        }
    }
    best / 9.81
}

fn turning_circle(t: &CarTuning) -> f64 {
    let mut car = start(t, 4.0);
    let mut yaw = 0.0;
    for _ in 0..(120 * 4) {
        car.input_throttle = ((4.0 - car.speed) * 0.5 + 0.1).clamp(0.0, 1.0);
        car.input_steer = 1.0;
        car.step(DT, None);
        yaw = car.angular_velocity.y.abs();
    }
    2.0 * car.speed / yaw.max(1e-6)
}

fn main() {
    let mut t = match std::env::args().nth(1) {
        Some(p) => CarTuning::read_tres(std::path::Path::new(&p)).expect("tres"),
        None => CarTuning::default(),
    };
    if let Ok(g) = std::env::var("GRIP") {
        t.tire_grip = g.parse().unwrap();
    }
    if let Ok(v) = std::env::var("TC") {
        t.tc_slip_limit = v.parse().unwrap();
    }
    if let Ok(v) = std::env::var("LAUNCH") {
        t.launch_rpm = v.parse().unwrap();
    }
    if let Ok(m) = std::env::var("MASS") {
        t.mass = m.parse().unwrap();
    }
    println!("targets: 0-60 mph 2.7-2.9 s  0-100 3.2 s  0-200 10.6 s  1/4 10.9 s @ 127 mph  top 296  70-0 133 ft  skidpad 1.16 g  turning circle ~10.4 m");
    sprint(&t);
    braking(&t);
    println!("skidpad 80 km/h {:.2} g  60 km/h {:.2} g  150 km/h {:.2} g  turning circle {:.1} m", skidpad(&t, 80.0), skidpad(&t, 60.0), skidpad(&t, 150.0), turning_circle(&t));
}
