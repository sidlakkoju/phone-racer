use glam::DVec3;
use racer_core::car::{looking_at, Car};
use racer_core::frontier::{Area, Frontier, WATER};
use racer_core::ground::{wade_grip, Footing};
use racer_core::track::Surface;
use racer_core::tuning::CarTuning;
use std::path::Path;
use std::sync::Arc;

const DT: f64 = 1.0 / 120.0;
const DRY: Footing = Footing { sand: 1.0, shingle: 0.0, damp: 0.0, rough: 1.0 };
const DAMP: Footing = Footing { damp: 1.0, ..DRY };
const STONES: Footing = Footing { sand: 0.0, shingle: 1.0, damp: 0.0, rough: 1.0 };
const GRASS: Footing = Footing { rough: 1.0, ..Footing::NONE };
const CARS: [&str; 3] = ["classic", "gt3rs", "roadster"];

fn car(name: &str) -> Car {
    let path = Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../../game/cars/{name}/factory_tuning.tres"));
    let mut c = Car::new(CarTuning::read_tres(&path).unwrap());
    c.position.y = 0.6;
    c
}

/// A car settled on level ground of one kind, `depth` metres under water.
fn on(name: &str, footing: Footing, depth: f64) -> Car {
    let mut c = car(name);
    c.bed = Some((footing, depth));
    for w in c.wheels.iter_mut() {
        w.surface = 0.62;
    }
    c.hold = true;
    run(&mut c, 1.5, |_| {});
    c.hold = false;
    c
}

fn run(c: &mut Car, seconds: f64, mut each: impl FnMut(&mut Car)) {
    for _ in 0..(seconds / DT) as usize {
        c.step(DT, None);
        each(c);
        assert!(c.position.is_finite() && c.rotation.is_finite(), "the car blew up");
    }
}

/// Speed after `seconds` of full throttle, and how fast the rear wheels still spin past the ground.
fn launch(name: &str, footing: Footing, depth: f64, seconds: f64) -> (f64, f64) {
    let mut c = on(name, footing, depth);
    c.input_throttle = 1.0;
    run(&mut c, seconds - 1.0, |_| {});
    let mut spin = 0.0f64;
    run(&mut c, 1.0, |c| spin += (c.wheels[2].spin * c.wheels[2].radius - c.speed) * DT);
    (c.speed, spin)
}

/// Metres to roll from 25 m/s down to 5 with no pedals.
fn coast(name: &str, footing: Footing, depth: f64) -> f64 {
    let mut c = on(name, footing, depth);
    push(&mut c, 25.0);
    let from = c.position;
    for _ in 0..(60.0 / DT) as usize {
        c.step(DT, None);
        if c.speed < 5.0 {
            break;
        }
    }
    c.position.distance(from)
}

fn push(c: &mut Car, speed: f64) {
    c.linear_velocity = c.forward() * speed;
    for w in c.wheels.iter_mut() {
        w.spin = speed / w.radius;
    }
}

/// The sideways pull (g) a car settles at on full lock from 18 m/s.
fn corner(name: &str, footing: Footing, tread: f64) -> f64 {
    let mut c = on(name, footing, -1.0);
    c.wheels.iter_mut().for_each(|w| w.surface = tread);
    push(&mut c, 18.0);
    c.input_steer = 0.6;
    let mut most = 0.0f64;
    let mut smooth = 0.0;
    run(&mut c, 1.5, |c| {
        let pull = c.wheels.iter().map(|w| w.fy).sum::<f64>().abs() / c.tuning.mass / 9.81;
        smooth += (pull - smooth) * 0.06;
        most = most.max(smooth);
    });
    most
}

#[test]
fn dry_sand_gives_less_grip_than_damp_sand_and_both_less_than_tarmac() {
    for name in CARS {
        let tarmac = corner(name, Footing::NONE, 1.0);
        let [grass, damp, stones, dry] = [GRASS, DAMP, STONES, DRY].map(|f| corner(name, f, 0.62));
        println!("{name}: corners at {tarmac:.2} g, grass {grass:.2}, damp sand {damp:.2}, shingle {stones:.2}, dry sand {dry:.2}");
        assert!(dry < 0.7 * damp && dry < 0.5 * tarmac && dry < stones && stones < grass && damp < 0.9 * tarmac, "{name}");
    }
}

#[test]
fn sand_spins_the_wheels_and_bogs_the_car_down() {
    for name in CARS {
        let (grass, grass_spin) = launch(name, GRASS, -1.0, 4.0);
        let (damp, _) = launch(name, DAMP, -1.0, 4.0);
        let (dry, dry_spin) = launch(name, DRY, -1.0, 4.0);
        println!("{name}: after 4 s on grass {grass:.1} m/s (spin {grass_spin:.1}), damp sand {damp:.1}, dry sand {dry:.1} (spin {dry_spin:.1})");
        assert!(dry < 0.7 * damp && dry > 3.0, "{name}: {dry} of {damp}");
        assert!(dry_spin > 1.3 * grass_spin && dry_spin > 4.0, "{name}: {dry_spin} against {grass_spin}");
        let (far, firm, soft) = (coast(name, GRASS, -1.0), coast(name, DAMP, -1.0), coast(name, DRY, -1.0));
        println!("{name}: rolls {far:.0} m on grass, {firm:.0} m on damp sand, {soft:.0} m on dry sand");
        assert!(soft < 150.0 && soft < 0.7 * firm && firm < far, "{name}");
    }
}

/// Keep the wheels spinning and they dig. Ease off, or keep moving, and they climb out.
#[test]
fn a_spinning_wheel_digs_in_and_a_moving_one_climbs_out() {
    for name in CARS {
        let mut held = on(name, DRY, -1.0);
        let ride = held.position.y;
        held.input_throttle = 1.0;
        let mut deepest = 0.0f64;
        run(&mut held, 1.2, |c| deepest = deepest.max(c.wheels[2].sunk));
        let mut gentle = on(name, DRY, -1.0);
        gentle.input_throttle = 0.25;
        let mut shallow = 0.0f64;
        run(&mut gentle, 1.2, |c| shallow = shallow.max(c.wheels[2].sunk));
        println!("{name}: rides {ride:.3}, sinks {deepest:.3} m flat out, {shallow:.3} m gently");
        assert!(deepest > shallow + 0.008 && deepest < 0.19, "{name}");
        held.input_throttle = 0.6;
        run(&mut held, 8.0, |_| {});
        println!("{name}: then {:.1} m/s, {:.3} m deep", held.speed, held.wheels[2].sunk);
        assert!(held.speed > 6.0 && held.wheels[2].sunk < deepest, "{name} is stuck at {:.2} m/s", held.speed);
        // Packed sand hardly gives.
        let mut firm = on(name, DAMP, -1.0);
        firm.input_throttle = 1.0;
        run(&mut firm, 1.2, |c| assert!(c.wheels[2].sunk < 0.012));
    }
}

/// Power steps the tail out on sand far sooner than on grass.
#[test]
fn power_in_a_corner_slides_the_tail_on_sand() {
    for name in ["classic", "gt3rs", "roadster"] {
        let slide = |f: Footing| {
            let mut c = on(name, f, -1.0);
            push(&mut c, 14.0);
            c.input_steer = 0.25;
            c.input_throttle = 0.4;
            let mut out = 0.0f64;
            run(&mut c, 1.6, |c| out = out.max(c.wheels[2].slip_angle.abs().max(c.wheels[3].slip_angle.abs())));
            out.to_degrees()
        };
        let (grass, dry) = (slide(GRASS), slide(DRY));
        println!("{name}: rear slip angle {grass:.1} on grass, {dry:.1} on dry sand");
        assert!(dry > 1.4 * grass && dry > 9.0, "{name}");
    }
}

/// Top speed falls steadily with depth: hardly at first, to a crawl at the doors, and then
/// the wheels lose the bottom.
#[test]
fn water_slows_a_car_by_its_depth() {
    for name in CARS {
        let depths = [-1.0, 0.05, 0.1, 0.2, 0.35, 0.5, 0.8, 1.6];
        let top = depths.map(|d| {
            let mut c = on(name, GRASS, d);
            c.input_throttle = 1.0;
            run(&mut c, 14.0, |_| {});
            c.speed
        });
        let roll = depths.map(|d| coast(name, GRASS, d));
        println!("{name}: 14 s of throttle at {depths:?} m gives {top:.1?} m/s, 25 m/s rolls {roll:.0?} m");
        assert!(top.windows(2).all(|v| v[1] < v[0] + 0.3) && roll.windows(2).all(|v| v[1] < v[0] + 8.0), "{name}: deeper must be slower");
        assert!(top[1] > 0.5 * top[0], "{name}: 5 cm should only slow it a bit");
        assert!((6.0..20.0).contains(&top[3]) && top[5] < 6.0 && top[7] < 2.5, "{name}");
    }
    assert!(wade_grip(0.0, 40.0) == 1.0 && wade_grip(0.1, 5.0) > wade_grip(0.5, 5.0) && wade_grip(0.1, 30.0) < wade_grip(0.1, 5.0));
}

/// A car in deep water comes up, bobs level, then fills and goes under.
#[test]
fn a_car_floats_and_then_sinks() {
    for name in CARS {
        let mut c = car(name);
        c.bed = Some((GRASS, 6.0));
        c.position = DVec3::new(0.0, 7.0, 0.0);
        let (mut low, mut high, mut tilt) = (f64::MAX, f64::MIN, 1.0f64);
        run(&mut c, 0.5, |_| {});
        let mut from = c.linear_velocity.y;
        let mut turns = 0;
        run(&mut c, 3.0, |c| {
            low = low.min(c.position.y);
            high = high.max(c.position.y);
            tilt = tilt.min(c.up().y);
            if from * c.linear_velocity.y < 0.0 {
                turns += 1;
            }
            from = c.linear_velocity.y;
        });
        println!("{name}: floats from {low:.2} to {high:.2} m in 6 m of water, upright to {tilt:.2}, turned {turns} times");
        assert!(low > 5.0 && high < 6.8 && tilt > 0.85 && turns >= 2, "{name}");
        run(&mut c, 14.0, |_| {});
        println!("{name}: full {:.2}, at {:.2} m", c.filled, c.position.y);
        assert!(c.filled > 0.9 && c.position.y < 5.0, "{name} never sinks");
    }
}

/// Hitting deep water at 60 m/s stops the car in a hurry, but not as a wall would.
#[test]
fn deep_water_stops_a_fast_car() {
    for name in CARS {
        let mut c = car(name);
        c.bed = Some((GRASS, 0.0));
        c.ground_hits = Some([None; 4]);
        c.position = DVec3::new(0.0, 0.9, 0.0);
        push(&mut c, 60.0);
        let mut hardest = 0.0f64;
        let mut before = c.linear_velocity;
        let mut tilt = 1.0f64;
        run(&mut c, 4.0, |c| {
            hardest = hardest.max((c.linear_velocity - before).length() / DT / 9.81);
            before = c.linear_velocity;
            tilt = tilt.min(c.up().y);
        });
        let far = c.position.length();
        println!("{name}: stops in {far:.0} m, {hardest:.1} g at worst, {:.1} m/s left, upright to {tilt:.2}", c.linear_velocity.length());
        assert!((25.0..140.0).contains(&far) && hardest < 7.0 && c.linear_velocity.length() < 5.0, "{name}");
    }
}

/// The circuit, lot and runway drive exactly as they did without the country round them.
#[test]
fn the_playable_world_is_untouched() {
    let areas = [Area { x0: -3300.0, z0: -728.0, x1: 3300.0, z1: -652.0 }, Area { x0: -192.0, z0: -642.0, x1: 192.0, z1: -258.0 }, Area { x0: -510.0, z0: -10.0, x1: 510.0, z1: 770.0 }];
    let land = Arc::new(Frontier::eroded(&areas, 16.0, 7));
    for name in CARS {
        let drive = |land: Option<Arc<Frontier>>| {
            let mut c = car(name);
            c.land = land;
            c.position = DVec3::new(-100.0, 0.6, 300.0);
            c.input_throttle = 1.0;
            c.input_steer = 0.2;
            run(&mut c, 5.0, |_| {});
            (c.position, c.rotation, c.engine_rpm)
        };
        assert_eq!(drive(None), drive(Some(land.clone())), "{name}");
    }
    // On the beach: dry above, packed at the edge of the water, and called sand.
    let mut found = [0; 3];
    for i in -200..200 {
        for j in 0..60 {
            let (x, z) = (i as f64 * 8.0, -760.0 - j as f64 * 8.0);
            let above = land.height(x, z) - WATER;
            let f = land.footing(x, z, above);
            assert!((0.0..=1.0).contains(&(f.sand + f.shingle)) && (0.0..=1.0).contains(&f.damp));
            if f.sand > 0.8 && above > 2.0 {
                found[0] += 1;
                assert!(f.damp == 0.0 && f.grip(0.62) < 0.5);
            }
            if f.sand > 0.8 && (0.0..0.5).contains(&above) {
                found[1] += 1;
                assert!(f.damp > 0.95 && f.grip(0.62) > 0.55);
            }
        }
    }
    assert!(found[0] > 100 && found[1] > 20, "{found:?}");
    let mut c = car("gt3rs");
    c.bed = Some((DRY, -1.0));
    c.land = Some(land);
    c.input_throttle = 0.4;
    assert_ne!(c.wheels[0].surface_kind, Surface::Sand);
}

/// Down the beach and into the sea on the real land.
#[test]
fn driving_into_the_sea() {
    let areas = [Area { x0: -3300.0, z0: -728.0, x1: 3300.0, z1: -652.0 }, Area { x0: -192.0, z0: -642.0, x1: 192.0, z1: -258.0 }, Area { x0: -510.0, z0: -10.0, x1: 510.0, z1: 770.0 }];
    let land = Arc::new(Frontier::eroded(&areas, 4.0, 7));
    for name in CARS {
        let mut c = car(name);
        c.land = Some(land.clone());
        c.rotation = looking_at(DVec3::new(0.05, 0.0, -1.0), DVec3::Y);
        c.position = DVec3::new(300.0, 0.6, -760.0);
        c.position.y = land.height(300.0, -760.0) + 0.6;
        push(&mut c, 28.0);
        c.input_throttle = 1.0;
        let (mut wet_at, mut most, mut worst) = (0.0, 0.0f64, 1.0f64);
        for k in 0..(20.0 / DT) as usize {
            let up = c.up();
            let hits = std::array::from_fn(|i| {
                let from = c.to_global(c.wheels[i].mount);
                let reach = c.tuning.rest_length + c.wheels[i].radius;
                let mut far = from.y - land.height(from.x, from.z);
                for _ in 0..4 {
                    let p = from - up * far;
                    far += p.y - land.height(p.x, p.z);
                }
                let p = from - up * far;
                let slope = DVec3::new(land.height(p.x - 0.5, p.z) - land.height(p.x + 0.5, p.z), 1.0, land.height(p.x, p.z - 0.5) - land.height(p.x, p.z + 0.5)).normalize();
                (far < reach && far > -0.5).then_some((p, slope))
            });
            c.ground_hits = Some(hits);
            c.step(DT, None);
            worst = worst.min(c.up().y);
            if wet_at == 0.0 && c.wheels[0].depth > 0.02 {
                wet_at = k as f64 * DT;
                println!("{name}: meets the sea after {wet_at:.1} s at {:.1} m/s", c.speed);
            }
            if wet_at > 0.0 {
                most = most.max(c.position.z.abs());
            }
        }
        println!("{name}: ends {:.0} m out, afloat {:.2}, {:.1} m/s, at {:.1} m, upright to {worst:.2}", -c.position.z - 760.0, c.afloat, c.linear_velocity.length(), c.position.y);
        assert!(wet_at > 0.0 && worst > 0.6 && c.linear_velocity.length() < 3.0, "{name}");
    }
}
