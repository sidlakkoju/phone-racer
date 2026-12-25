use glam::{DQuat, DVec3};
use racer_core::car::{looking_at, Car};
use racer_core::track::{
    grip_of, Rect2, Surface, Track, Zone, CURB_GRIP, CURB_WIDTH, GRASS_GRIP, GRAVEL_GAP, GRAVEL_GRIP, HALF_WIDTH, PIT_ROAD_WIDTH, ROAD_GRIP, RUNOFF_DEPTH, WET_CURB_GRIP, WET_ROAD_GRIP,
};
use racer_core::tuning::CarTuning;

// One free-rolling front tyre at peak lateral slip. At fixed load the force
// divided by its dry peak measures the grip the solver actually used.
fn lateral_grip(track: &Track, lat: f64, width: f64, yaw: f64) -> f64 {
    contact(track, lat, width, yaw, false, 0.0, 1.0).1
}

// Initial longitudinal and lateral slips in multiples of their peak.
// Normalize both force components by the dry peak at this load.
fn contact(track: &Track, lat: f64, width: f64, yaw: f64, wet: bool, sx: f64, sy: f64) -> (f64, f64) {
    let p = track.points[0] + track.sides[0].normalize() * lat;
    let t = CarTuning { wheel_width_front: width, countersteer_assist: 0.0, rolling_resistance: 0.0, load_sensitivity: 1.0, ..CarTuning::default() };
    let mut car = Car::new(t);
    car.wet = wet;
    car.rotation = DQuat::from_rotation_y(yaw) * looking_at(track.tangents[0], DVec3::Y);
    car.position = p + DVec3::Y * (car.tuning.rest_length + car.wheels[0].radius - 0.06) - car.rotation * car.wheels[0].mount;
    car.wheels[0].compression = 0.06;
    car.linear_velocity = 30.0 * (car.forward() + car.right() * car.tuning.peak_slip_angle_deg.to_radians().tan() * sy);
    car.wheels[0].spin = 30.0 * (1.0 + sx * car.tuning.peak_slip_ratio) / car.wheels[0].radius;
    car.ground_hits = Some([Some((p, DVec3::Y)), None, None, None]);
    car.physics_process(1.0 / 120.0, Some(track));
    let w = &car.wheels[0];
    let centre = track.surface_kind(p, w.track_hint as usize);
    assert_eq!(w.surface_kind, centre);
    assert_eq!(w.surface, grip_of(centre));
    let peak = w.load * car.tuning.tire_grip;
    (w.fx / peak, -w.fy / peak)
}

#[test]
fn rain_reduces_combined_tire_forces_before_tread_blending() {
    let mut track = Track::default();
    track.paddock = None;
    track.kerb.fill(1);
    track.runoff_out.fill(HALF_WIDTH + CURB_WIDTH);
    for (edge, inner, outer) in [(HALF_WIDTH, WET_ROAD_GRIP, WET_CURB_GRIP), (HALF_WIDTH + CURB_WIDTH, WET_CURB_GRIP, GRASS_GRIP)] {
        for fraction in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let grip = contact(&track, edge + (fraction - 0.5) * 0.3, 0.3, 0.0, true, 0.0, 1.0).1;
            assert!((grip - (inner + fraction * (outer - inner))).abs() < 1e-5);
        }
    }
    // Sweep through peak wheelspin, lockup, steering and trail braking.
    for (sx, sy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (-0.8, 0.6)] {
        let peak = |wet| {
            (0..=100)
                .map(|i| {
                    let slip = i as f64 * 0.02;
                    let (x, y) = contact(&track, 0.0, 0.3, 0.0, wet, sx * slip, sy * slip);
                    x.hypot(y)
                })
                .fold(0.0_f64, f64::max)
        };
        let (dry, wet) = (peak(false), peak(true));
        println!("Slip direction {sx},{sy}: normalized peak force dry {dry:.4}, wet {wet:.4}");
        assert!((dry - 1.0).abs() < 0.001 && (wet - 0.82).abs() < 0.001);
    }
}

#[test]
fn tire_force_follows_the_fraction_of_tread_on_each_surface() {
    let mut track = Track::default();
    track.paddock = None;
    track.runoff_out.fill(HALF_WIDTH);
    for (curb, edge, inner, outer) in [
        (0, HALF_WIDTH, ROAD_GRIP, GRASS_GRIP),
        (1, HALF_WIDTH, ROAD_GRIP, CURB_GRIP),
        (1, HALF_WIDTH + CURB_WIDTH, CURB_GRIP, GRASS_GRIP),
    ] {
        track.kerb.fill(curb);
        for side in [-1.0, 1.0] {
            for (width, yaw) in [(0.24, 0.0_f64), (0.35, std::f64::consts::FRAC_PI_3)] {
                for step in 0..=20 {
                    let fraction = step as f64 / 20.0;
                    let lat = side * (edge + width * yaw.cos() * (fraction - 0.5));
                    let grip = lateral_grip(&track, lat, width, yaw);
                    let expected = inner + (outer - inner) * fraction;
                    assert!((grip - expected).abs() < 1e-5, "lat {lat}, grip {grip}, expected {expected}");
                }
            }
        }
    }
}

#[test]
fn tire_can_span_kerb_runoff_and_grass() {
    let mut track = Track::default();
    track.paddock = None;
    track.kerb.fill(1);
    let edge = HALF_WIDTH + CURB_WIDTH;
    track.runoff_out.fill(edge + 0.1);
    let grip = lateral_grip(&track, edge + 0.05, 0.3, 0.0);
    assert!((grip - (CURB_GRIP + ROAD_GRIP + GRASS_GRIP) / 3.0).abs() < 1e-5);
    let sideways = lateral_grip(&track, edge + 0.05, 0.3, std::f64::consts::FRAC_PI_2);
    assert!((sideways - ROAD_GRIP).abs() < 1e-5);
}

#[test]
fn fast_corners_have_gravel_on_the_outside() {
    let t = Track::default_elevated();
    let gravel: Vec<usize> = (0..t.n()).filter(|&i| t.zone[i] == Zone::Gravel).collect();
    let tarmac = (0..t.n()).filter(|&i| t.zone[i] == Zone::Tarmac).count();
    assert!(gravel.len() > 40, "gravel zones {}", gravel.len());
    assert!(tarmac > 40, "tarmac zones {tarmac}");
    let mut full = 0;
    for &i in &gravel {
        let side = t.zone_side[i] as f64;
        let gi = t.gravel_in[i].abs();
        let go = t.gravel_out[i].abs();
        assert_eq!(t.gravel_in[i].signum(), side);
        let edge = HALF_WIDTH + if t.kerb[i] == 1 { CURB_WIDTH } else { 0.0 };
        assert!(gi >= edge + GRAVEL_GAP - 1e-9, "gravel at {i} starts at {gi:.2}, inside the verge {:.2}", edge + GRAVEL_GAP);
        if go - gi > 2.0 {
            full += 1;
            assert_eq!(t.surface_at(side * (gi + 1.0), i), Surface::Gravel);
            assert_eq!(t.surface_at(side * (go + 1.0), i), Surface::Grass);
        }
        assert_ne!(t.surface_at(-side * (gi + 1.0), i), Surface::Gravel);
        assert_eq!(t.surface_at(side * 2.0, i), Surface::Road);
    }
    assert!(full > gravel.len() / 2, "full-depth gravel at {full} of {} points", gravel.len());
    assert_eq!(grip_of(Surface::Gravel), GRAVEL_GRIP);
}

#[test]
fn gravel_and_runoff_outlines_are_smooth() {
    let t = Track::default_elevated();
    let n = t.n();
    for i in 0..n {
        let j = (i + 1) % n;
        let gw = |k: usize| t.gravel_out[k].abs() - t.gravel_in[k].abs();
        let rw = |k: usize| t.runoff_out[k].abs() - HALF_WIDTH;
        if t.gravel_out[i].signum() != t.gravel_out[j].signum() {
            assert!(gw(i) < 1e-6 && gw(j) < 1e-6, "gravel changes side with width between {i} and {j}");
        }
        if t.runoff_out[i].signum() != t.runoff_out[j].signum() {
            assert!(rw(i) < 1e-6 && rw(j) < 1e-6, "run-off changes side with width between {i} and {j}");
        }
        for (name, v) in [("gravel inner", &t.gravel_in), ("gravel outer", &t.gravel_out), ("run-off outer", &t.runoff_out)] {
            if v[i].signum() != v[j].signum() {
                continue;
            }
            let step = (v[j] - v[i]).abs();
            let trap_end = name == "gravel outer" && (gw(i) < 1e-6 || gw(j) < 1e-6);
            let limit = if trap_end { 10.0 } else { 3.2 };
            assert!(step < limit, "{name} jumps {step:.2} m between points {i} and {j}");
        }
        let width = t.gravel_out[i].abs() - t.gravel_in[i].abs();
        assert!(width >= -1e-9, "negative gravel width at {i}");
        let rw = t.runoff_out[i].abs() - HALF_WIDTH;
        assert!(rw >= -1e-9 && rw <= CURB_WIDTH + RUNOFF_DEPTH + 1e-6, "run-off width {rw:.2} at {i}");
    }
}

#[test]
fn kerbs_turf_and_runoff_meet_cleanly() {
    let t = Track::default_elevated();
    let n = t.n();
    for i in 0..n {
        let curb = t.kerb[i] == 1;
        for side in [-1.0, 1.0] {
            let kind = t.surface_at(side * (HALF_WIDTH + 0.5 * CURB_WIDTH), i);
            if curb {
                assert_eq!(kind, Surface::Curb, "point {i}");
            } else {
                assert_ne!(kind, Surface::Curb, "point {i}");
                if t.runoff_out[i].signum() == side && t.runoff_out[i].abs() > HALF_WIDTH + 1.0 {
                    assert_eq!(kind, Surface::Road, "run-off must start at the track edge where there is no kerb, point {i}");
                }
            }
        }
    }
    for i in 0..n {
        let j = (i + 1) % n;
        if t.kerb[i] == t.kerb[j] {
            continue;
        }
        let a = t.points[i];
        let b = t.points[j];
        let mid = (a + b) * 0.5;
        for side in [-1.0, 1.0] {
            let sd = (t.sides[i] + t.sides[j]).normalize();
            let before = mid - (b - a).normalize() * 0.3 + sd * side * (HALF_WIDTH + 0.7);
            let after = mid + (b - a).normalize() * 0.3 + sd * side * (HALF_WIDTH + 0.7);
            let kb = t.surface_kind(before, t.nearest(before, i as i64) as usize);
            let ka = t.surface_kind(after, t.nearest(after, i as i64) as usize);
            assert_eq!(kb == Surface::Curb, t.kerb[i] == 1, "kerb boundary between {i} and {j}: 0.3 m before is {kb:?}");
            assert_eq!(ka == Surface::Curb, t.kerb[j] == 1, "kerb boundary between {i} and {j}: 0.3 m after is {ka:?}");
        }
    }
}

#[test]
fn surface_field_matches_the_physics() {
    let t = Track::default_elevated();
    let f = t.surface_field(0.5);
    let c = t.surface_coords(0.5);
    let mut checked = 0;
    for j in (0..f.nz).step_by(7) {
        for i in (0..f.nx).step_by(7) {
            let o = (j * f.nx + i) * 4;
            if f.data[o].abs() > 40.0 {
                continue;
            }
            let p = DVec3::new(f.x0 + i as f64 * f.cell, 0.0, f.z0 + j as f64 * f.cell);
            let k = t.nearest(p, -1) as usize;
            let q = DVec3::new(p.x, t.points[k].y, p.z);
            let kind = t.surface_kind(q, k);
            if (f.data[o] - (q - t.points[k]).dot(t.sides[k]) as f32).abs() > 1e-3 {
                continue;
            }
            let co = (j * c.nx + i) * 2;
            assert!((c.data[co] - f.data[o]).abs() < 1e-4);
            let fi = c.data[co + 1] as f64;
            assert_eq!(t.surface_at_fi(c.data[co] as f64, fi), kind, "coords texel {i},{j}");
            assert_eq!(f.data[o + 2] > 0.5, kind == Surface::Gravel, "texel {i},{j}");
            checked += 1;
        }
    }
    assert!(checked > 1000, "checked {checked}");
}

#[test]
fn track_position_is_continuous_across_points() {
    let t = Track::default_elevated();
    let n = t.n();
    let mut worst: f64 = 0.0;
    for i in 0..n {
        let j = (i + 1) % n;
        if i + 1 == n {
            continue;
        }
        let a = t.points[i];
        let b = t.points[j];
        let sd = (t.sides[i] + t.sides[j]).normalize();
        for lat in [-30.0, -15.0, 0.0, 15.0, 30.0] {
            let mid = (a + b) * 0.5 + sd * lat;
            let (_, fa) = t.locate(mid, i);
            let (_, fb) = t.locate(mid, j);
            let kmax = (-3i64..=3).map(|d| t.curvature[(i as i64 + d).rem_euclid(n as i64) as usize].abs()).fold(0.0, f64::max);
            if kmax * lat.abs() > 0.4 {
                continue;
            }
            worst = worst.max((fa - fb).abs());
        }
    }
    assert!(worst < 0.01, "track position jumps by {worst:.3} points between neighbours");
}

#[test]
fn pit_lane_is_paved_and_the_paddock_is_flat() {
    let t = Track::default_elevated();
    let p = t.paddock.expect("the default track has room for a pit lane");
    assert!(p.lane_to - p.lane_from >= 100.0, "pit lane {} m", p.lane_to - p.lane_from);
    let mid = t.index_at((p.lane_from + p.lane_to) * 0.5);
    let lane = (p.lane_inner + p.lane_outer) * 0.5;
    assert_eq!(t.surface_at(p.side * lane, mid), Surface::Road);
    assert_eq!(t.surface_at(p.side * (p.lane_outer + 2.0), mid), Surface::Road, "garage floor");
    assert_eq!(t.surface_at(p.side * (p.pad_outer - 1.0), mid), Surface::Road, "paddock");
    assert_eq!(t.surface_at(p.side * (p.pad_outer + 2.0), mid), Surface::Grass);
    assert_eq!(t.surface_at(-p.side * lane, mid), Surface::Grass);
    assert_eq!(t.surface_at(p.side * (p.wall + 1.0), mid), Surface::Road, "apron behind the pit wall");
    assert_eq!(t.surface_at(p.side * (HALF_WIDTH + 1.5), mid), Surface::Road, "apron in front of the pit wall");
    for (along, lat, want) in [(0.0, p.lane_outer + 4.5, Surface::Road), (0.49, p.pad_outer - 1.0, Surface::Road), (-0.49, p.lane_outer + 1.0, Surface::Road), (0.0, p.pad_outer + 3.0, Surface::Grass)] {
        let (c, side) = t.frame_at(p.centre() + along * p.building_length);
        let q = c + side * (p.side * lat);
        let k = t.nearest(q, -1) as usize;
        assert_eq!(t.surface_kind(DVec3::new(q.x, t.points[k].y, q.z), k), want, "paddock at {along} lat {lat}");
    }
    for end in [-1.0, 1.0] {
        let s = p.centre() + end * (p.building_length * 0.5 + 8.0);
        for depth in [-0.5, 1.0, 10.0, 20.5] {
            let (origin, side) = t.frame_at(s);
            let lat = p.lane_outer + depth;
            let point = origin + side * (p.side * lat);
            assert!(p.is_paved(s, lat));
            assert_eq!(t.surface_kind(point, t.index_at(s)), Surface::Road, "service turn {end} at {depth} m");
        }
        assert!(!p.is_paved(s + 8.0 * end, p.lane_outer + 10.0));
    }
    let before = t.index_at(p.entry - 20.0);
    assert_eq!(t.surface_at(p.side * lane, before), Surface::Grass);
    for s in [p.lane_from, (p.lane_from + p.lane_to) * 0.5, p.lane_to] {
        let i = t.index_at(s);
        let road = t.points[i].y;
        for lat in [p.lane_inner, p.lane_outer, 0.5 * (p.lane_outer + p.pad_outer), p.pad_outer - 2.0] {
            let q = t.points[i] + t.sides[i] * p.side * lat;
            let h = t.surface_height(q.x, q.z);
            assert!((h - road).abs() < 0.05, "pit side s {s:.0} lat {lat:.1}: {h:.3} vs road {road:.3}");
        }
        let q = t.points[i] - t.sides[i] * p.side * (p.stand_outer - 2.0);
        let h = t.surface_height(q.x, q.z);
        assert!((h - road).abs() < 0.05, "stand side s {s:.0}: {h:.3} vs road {road:.3}");
    }
}

#[test]
fn pit_entry_and_exit_are_separate_roads() {
    let t = Track::default_elevated();
    let p = t.paddock.unwrap();
    assert!(p.lane_from - p.entry > 60.0, "pit entry road {:.0} m", p.lane_from - p.entry);
    assert!(p.exit - p.lane_to > 80.0, "pit exit road {:.0} m", p.exit - p.lane_to);
    let at = |s: f64, lat_p: f64| {
        let (c, side) = t.frame_at(s);
        let q = c + side * (lat_p * p.side);
        let k = t.nearest(q, -1) as usize;
        t.surface_kind(DVec3::new(q.x, t.points[k].y, q.z), k)
    };
    for (from, to) in [(p.entry_nose + 4.0, p.lane_from - 0.01), (p.lane_to + 0.5, p.exit_nose - 4.0)] {
        let mut s = from;
        while s <= to {
            let b = p.band(s).unwrap();
            assert!(b.paved_inner >= p.nose_lat() - 1e-6, "s {s:.1}: island missing, road starts at {:.2}", b.paved_inner);
            assert_eq!(at(s, HALF_WIDTH + 1.0), Surface::Grass, "s {s:.1}: island must be grass");
            assert_eq!(at(s, p.wall + 0.3), Surface::Grass, "s {s:.1}: barrier line must be on grass");
            assert_eq!(at(s, b.road_inner + 0.5), Surface::Road, "s {s:.1}");
            assert_eq!(at(s, b.road_outer - 0.5), Surface::Road, "s {s:.1}");
            // The two paved turns join the lane just beyond either end of the garages.
            // Station sampling and the straight apron use slightly different frames.
            let end = (s - p.centre()).abs() - p.building_length * 0.5;
            if end < 12.5 {
                assert_eq!(at(s, b.road_outer + 1.0), Surface::Road, "service road at {s:.1}");
            } else if end > 13.5 {
                assert_eq!(at(s, b.road_outer + 1.0), Surface::Grass, "s {s:.1}");
            }
            s += 1.0;
        }
    }
    let mut s = p.entry;
    let mut worst: f64 = 0.0;
    let mut last = p.band(s).unwrap();
    while s <= p.exit {
        let b = p.band(s).unwrap();
        assert!((b.road_outer - last.road_outer).abs() < 1.2 && (b.road_inner - last.road_inner).abs() < 0.8, "pit road edge jumps at s {s:.1}");
        assert!(b.road_outer - b.road_inner <= p.lane_outer - p.lane_inner + 1e-6);
        if s > p.entry_nose && s < p.exit_nose {
            assert!(b.road_outer - b.road_inner >= PIT_ROAD_WIDTH - 0.15, "pit road narrower than {PIT_ROAD_WIDTH} m at s {s:.1}");
            assert_eq!(at(s, b.road_outer - 0.5), Surface::Road, "s {s:.1}");
        }
        let (c, side) = t.frame_at(s);
        if b.road_outer - b.road_inner > 2.0 {
            let qi = c + side * (p.side * (b.road_inner + 0.5));
            let qo = c + side * (p.side * (b.road_outer - 0.5));
            let cross = (t.surface_height(qo.x, qo.z) - t.surface_height(qi.x, qi.z)) / (b.road_outer - b.road_inner - 1.0);
            worst = worst.max(cross.abs());
        }
        last = b;
        s += 0.5;
    }
    assert!(worst < 0.06, "pit road crossfall up to {:.1}%", worst * 100.0);
    for s in [p.entry - 15.0, p.exit + 15.0] {
        assert_eq!(at(s, HALF_WIDTH + 3.0), Surface::Grass, "s {s:.0} must not be paved");
    }
}

/// The web build fills the surface coordinates a few rows a frame
/// (`NativeTrack.surface_coords_step`); they must be the ones `surface_field` works out.
#[test]
fn stepped_surface_coords_match_the_field() {
    let t = Track::default_elevated();
    let f = t.surface_field(2.0);
    let mut build = t.surface_coords_build(2.0);
    while !build.step(&t) {}
    let c = build.finish();
    assert_eq!((c.nx, c.nz, c.x0.to_bits(), c.z0.to_bits()), (f.nx, f.nz, f.x0.to_bits(), f.z0.to_bits()));
    for k in 0..c.nx * c.nz {
        assert_eq!(c.data[2 * k].to_bits(), f.data[4 * k].to_bits(), "lateral at {k}");
        if f.data[4 * k] != 1000.0 {
            assert_eq!(c.data[2 * k + 1].to_bits(), f.data[4 * k + 1].to_bits(), "index at {k}");
        }
    }
}

#[test]
fn grass_beyond_the_circuit_grips_like_grass_except_on_the_playground() {
    let mut t = Track::default_elevated();
    t.paved = vec![Rect2 { x: -180.0, y: -630.0, w: 360.0, h: 360.0 }];
    let b = t.bounds;
    let kind = |x: f64, z: f64| {
        let p = DVec3::new(x, 0.0, z);
        t.surface_kind(p, t.nearest(p, -1) as usize)
    };
    for d in [1.0, 40.0, 200.0] {
        assert_eq!(kind(b.x - d, b.y + b.h * 0.5), Surface::Grass);
        assert_eq!(kind(b.x + b.w + d, b.y + b.h * 0.5), Surface::Grass);
        assert_eq!(kind(b.x + b.w * 0.5, b.y + b.h + d), Surface::Grass);
    }
    assert_eq!(kind(0.0, -450.0), Surface::Road);
    assert_eq!(kind(181.0, -450.0), Surface::Grass);
}
