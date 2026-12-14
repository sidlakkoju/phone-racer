use glam::{DVec2, DVec3};
use racer_core::car::Car;
use racer_core::race::ground_pose;
use racer_core::track::{Surface, Track, Zone};
use racer_core::tuning::CarTuning;

const DT: f64 = 1.0 / 120.0;

fn deepest_gravel(t: &Track) -> (usize, f64) {
    let mut best = (0, 0.0);
    for i in 0..t.n() {
        if t.zone[i] != Zone::Gravel {
            continue;
        }
        let w = t.gravel_out[i].abs() - t.gravel_in[i].abs();
        if w > best.1 {
            best = (i, w);
        }
    }
    let i = best.0;
    (i, (t.gravel_in[i] + t.gravel_out[i]) * 0.5)
}

fn place(t: &Track, i: usize, lat: f64, speed: f64) -> Car {
    let mut car = Car::new(CarTuning::default());
    let tan = t.tangents[i];
    let side = tan.cross(DVec3::Y).normalize();
    let p = t.points[i] + side * lat;
    let (pos, rot) = ground_pose(t, i, DVec2::new(p.x, p.z), DVec2::new(tan.x, tan.z).normalize());
    car.reset_to(pos, rot);
    for _ in 0..120 {
        car.step(DT, Some(t));
    }
    car.linear_velocity = car.forward() * speed;
    car
}

fn on_gravel(car: &Car) -> usize {
    car.wheels.iter().filter(|w| w.grounded && w.surface_kind == Surface::Gravel).count()
}

fn main() {
    let t = Track::default_elevated();
    let (i, lat) = deepest_gravel(&t);
    println!("gravel point {i}, lateral {lat:.1} m");

    println!("\nfull throttle from rest in the gravel:");
    let mut car = place(&t, i, lat, 0.0);
    let mut max_gear = 1;
    for k in 0..(8.0 / DT) as usize {
        car.input_throttle = 1.0;
        car.step(DT, Some(&t));
        max_gear = max_gear.max(car.gear);
        if (k + 1) % 60 == 0 {
            println!(
                "  t {:>4.1}s  {:>5.1} km/h  gear {}  rpm {:>5.0}  on gravel {}",
                (k + 1) as f64 * DT,
                car.speed * 3.6,
                car.gear,
                car.engine_rpm,
                on_gravel(&car)
            );
        }
    }
    println!("  highest gear {max_gear}");

    for kmh in [60.0, 120.0] {
        println!("\ncoasting into the gravel at {kmh} km/h:");
        let mut car = place(&t, i, lat, kmh / 3.6);
        let start = car.position;
        car.step(DT, Some(&t));
        let mut k = 1;
        while car.speed > 1.0 && k < (10.0 / DT) as usize && on_gravel(&car) >= 2 {
            car.step(DT, Some(&t));
            k += 1;
        }
        println!(
            "  {:.1} s, {:.1} m, ends at {:.1} km/h, decel {:.2} g",
            k as f64 * DT,
            (car.position - start).length(),
            car.speed * 3.6,
            (kmh / 3.6 - car.speed) / (k as f64 * DT).max(1e-9) / 9.81
        );
    }
}
