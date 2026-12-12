use racer_core::aero::{AeroInputs, AeroMode, Gt3Aero};
use racer_core::car::Car;
use racer_core::race::DRAFT;
use racer_core::tuning::{torque_at, CarTuning};
use std::f64::consts::TAU;
use std::path::Path;

const DT: f64 = 1.0 / 120.0;

fn settled(mode: AeroMode) -> Car {
    let mut car = Car::new(CarTuning::default());
    car.position.y = 0.5;
    car.aero_setting = mode;
    for _ in 0..240 {
        car.step(DT, None);
    }
    car
}

#[test]
fn controller_gates_and_continuous_reversals() {
    let straight = AeroInputs { speed: 50.0, rpm: 7200.0, throttle: 1.0, ..Default::default() };
    let mut aero = Gt3Aero::high();
    for blocked in [
        AeroInputs { speed: 100.0 / 3.6, ..straight },
        AeroInputs { rpm: 5500.0, ..straight },
        AeroInputs { throttle: 0.95, ..straight },
        AeroInputs { lateral_g: 0.9, ..straight },
        AeroInputs { steer: -0.2, ..straight },
        AeroInputs { brake: 0.001, ..straight },
    ] {
        aero.advance(0.5, AeroMode::Auto, blocked);
        assert_eq!(aero.mode, AeroMode::High);
    }
    aero.advance(0.5, AeroMode::Auto, straight);
    assert_eq!(aero.mode, AeroMode::Low);
    let braking = AeroInputs { brake: 1.0, ..straight };
    let mut last = aero.load_scale();
    let t = CarTuning::default();
    let mut drag = aero.drag_area(&t);
    for _ in 0..36 {
        aero.advance(DT, AeroMode::Auto, braking);
        let load = aero.load_scale();
        assert!((0.0..0.04).contains(&(load - last)));
        assert!(aero.drag_area(&t) > drag);
        drag = aero.drag_area(&t);
        last = load;
    }
    assert_eq!(aero.mode, AeroMode::Brake);
    assert!((aero.weights().1 - 1.0).abs() < 1e-10);
    aero.advance(0.1, AeroMode::Auto, straight);
    let midway = aero.weights().1;
    aero.advance(DT, AeroMode::Auto, braking);
    assert!((0.0..0.07).contains(&(aero.weights().1 - midway)));
    aero.advance(0.4, AeroMode::Auto, AeroInputs { speed: -30.0, ..braking });
    assert_eq!(aero.mode, AeroMode::Low);
}

// Maintain road speed while allowing the suspension to find its running height.
fn loaded(mode: AeroMode, kmh: f64, wake: f64) -> Car {
    let mut c = settled(mode);
    c.draft = wake;
    c.input_throttle = 0.01;
    for _ in 0..360 {
        c.linear_velocity.z = -kmh / 3.6;
        c.gear = 6;
        c.step(DT, None);
    }
    c
}

#[test]
fn axle_loads_reach_the_tyres_and_retain_wake_and_ride_effects() {
    let high = loaded(AeroMode::High, 200.0, 0.0);
    let low = loaded(AeroMode::Low, 200.0, 0.0);
    let wake = loaded(AeroMode::High, 200.0, DRAFT);
    let load = |c: &Car| (c.aero_front + c.aero_rear) / 9.81;
    assert!((load(&high) - 409.0).abs() < 2.0);
    assert!((load(&loaded(AeroMode::High, 285.0, 0.0)) - 860.0).abs() < 12.0);
    assert!((load(&loaded(AeroMode::High, 330.0, 0.0)) - 860.0).abs() < 0.1);
    assert!((0.29..0.32).contains(&(high.aero_front / (high.aero_front + high.aero_rear))));
    assert!((0.33..0.38).contains(&(load(&low) / load(&high))));
    assert!(wake.aero_front / high.aero_front < wake.aero_rear / high.aero_rear);
    assert!(wake.aero_rear < high.aero_rear);
    for i in 0..4 {
        assert!(high.wheels[i].load > low.wheels[i].load);
    }
    println!("200 km/h, DRS {:.1} kg, high {:.1} kg", load(&low), load(&high));
}

// A speed-controlled steering sweep isolates tyre response from drag.
fn corner(mode: AeroMode) -> (f64, f64) {
    let mut c = loaded(mode, 200.0, 0.0);
    for tick in 0..=720 {
        let forward = c.forward();
        c.linear_velocity += forward * (200.0 / 3.6 - c.linear_velocity.dot(forward));
        c.input_steer = tick as f64 / 1200.0;
        c.step(DT, None);
    }
    let lateral_g = c.wheels.iter().map(|w| w.fy).sum::<f64>().abs() / c.tuning.mass / 9.81;
    (lateral_g, c.body_slip.abs().to_degrees())
}

#[test]
fn more_cornering_force_and_less_sideslip_at_speed() {
    let (grip, slip) = corner(AeroMode::Auto);
    let (flat_grip, flat_slip) = corner(AeroMode::Low);
    println!("200 km/h, auto {grip:.2} g and {slip:.1} deg, low {flat_grip:.2} g and {flat_slip:.1} deg");
    assert!(grip > flat_grip + 0.08 && slip < flat_slip);
}

fn stop(mode: AeroMode, kmh: f64) -> f64 {
    let mut c = settled(AeroMode::Low);
    c.linear_velocity = c.forward() * (kmh / 3.6);
    for wheel in &mut c.wheels {
        wheel.spin = kmh / 3.6 / wheel.radius;
    }
    c.gear = if kmh >= 180.0 { 5 } else { 3 };
    c.aero_setting = mode;
    c.input_brake = 1.0;
    for _ in 0..1000 {
        c.step(DT, None);
        if c.speed < 0.1 {
            return -c.position.z;
        }
    }
    panic!("failed to stop");
}

#[test]
fn air_brake_shortens_a_stop_from_drs() {
    let auto = stop(AeroMode::Auto, 200.0);
    let high = stop(AeroMode::High, 200.0);
    let flat = stop(AeroMode::Low, 200.0);
    println!("200–0 km/h, auto {auto:.2} m, high {high:.2} m, low {flat:.2} m");
    assert!(auto < high && high < flat && flat - auto > 3.0);
    assert!((36.0..44.0).contains(&stop(AeroMode::Auto, 112.654)));
}

#[test]
fn engine_and_straight_line_performance() {
    let mut c = settled(AeroMode::Auto);
    assert_eq!(torque_at(&c.tuning, 6300.0), 465.0);
    let power = torque_at(&c.tuning, 8500.0) * 8500.0 * TAU / 60000.0;
    assert!((power - 386.0).abs() < 0.5);
    c.input_throttle = 1.0;
    let mut high = settled(AeroMode::High);
    high.input_throttle = 1.0;
    let mut t200 = None;
    for tick in 1..=120 * 100 {
        c.step(DT, None);
        high.step(DT, None);
        if c.speed * 3.6 >= 200.0 {
            t200.get_or_insert(tick as f64 * DT);
        }
    }
    println!("0–200 {:.2} s, auto {:.1} km/h in gear {}, high {:.1} km/h", t200.unwrap(), c.speed * 3.6, c.gear, high.speed * 3.6);
    assert!((t200.unwrap() - 10.6).abs() < 0.4);
    assert_eq!(c.gear, 7);
    assert!((c.speed * 3.6 - 296.0).abs() < 4.0);
    assert!((high.speed * 3.6 - 285.0).abs() < 4.0);
}

#[test]
fn only_the_gt3rs_enables_the_map() {
    let cars = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../game/cars");
    for id in ["gt3rs", "roadster", "classic"] {
        let t = CarTuning::read_tres(&cars.join(id).join("factory_tuning.tres")).unwrap();
        assert_eq!(t.gt3rs_aero, id == "gt3rs");
    }
    let mut c = settled(AeroMode::High);
    c.set_tuning(CarTuning::classic());
    assert_eq!(c.aero_setting, AeroMode::Auto);
    c.tuning.aero_ride_sensitivity = 0.0;
    c.linear_velocity = c.forward() * (200.0 / 3.6);
    c.input_brake = 1.0;
    c.step(DT, None);
    assert!((c.aero_front / 9.81 - 185.0).abs() < 0.01);
    assert!((c.aero_rear / 9.81 - 225.0).abs() < 0.01);
}
