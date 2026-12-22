//! Drawn tracks: the cleaner's rules, and grade separation where a track crosses itself.
use racer_core::elevation::{speed_estimate, ElevationParams, CLEARANCE, G};
use racer_core::sketch::{audit, clean_sketch, SketchParams};
use racer_core::track::{Track, DEFAULT_ORIGIN_OFFSET};
use std::f64::consts::TAU;

fn curve(n: usize, f: impl Fn(f64) -> (f64, f64)) -> Vec<(f64, f64)> {
    (0..n).map(|i| f(i as f64 / n as f64 * TAU)).collect()
}

fn wobble(p: Vec<(f64, f64)>) -> Vec<(f64, f64)> {
    p.into_iter().enumerate().map(|(i, (x, y))| (x + 2.0 * (i as f64 * 0.7).sin(), y + 2.0 * (i as f64 * 1.3).cos())).collect()
}

fn strokes() -> Vec<(&'static str, Vec<(f64, f64)>, usize)> {
    vec![
        ("oval", wobble(curve(200, |t| (300.0 * t.cos(), 150.0 * t.sin()))), 0),
        ("figure eight", wobble(curve(240, |t| (320.0 * t.sin(), 170.0 * (2.0 * t).sin()))), 1),
        ("shallow eight", wobble(curve(240, |t| (360.0 * t.sin(), 60.0 * (2.0 * t).sin()))), 1),
        ("trefoil", wobble(curve(360, |t| (100.0 * (t.sin() + 2.0 * (2.0 * t).sin()), 100.0 * (t.cos() - 2.0 * (2.0 * t).cos())))), 3),
    ]
}

#[test]
fn drawn_tracks_follow_the_rules() {
    let params = SketchParams::default();
    for (name, stroke, crossings) in strokes() {
        let clean = clean_sketch(&stroke, &params).unwrap();
        let t = Track::new(&clean.control_points, DEFAULT_ORIGIN_OFFSET);
        let a = audit(&t, &params);
        println!("{name}: {a:?} {:?}", clean.notes);
        assert!((a.length - params.target_length).abs() < 0.03 * params.target_length, "{name}: length {}", a.length);
        assert!(a.min_radius > 0.8 * params.min_radius, "{name}: radius {}", a.min_radius);
        assert!(a.min_separation > 0.95 * params.min_separation, "{name}: separation {}", a.min_separation);
        assert_eq!(a.crossings, crossings, "{name}: crossings");
        assert!(a.min_cross_angle_deg > params.min_cross_angle_deg - 3.0, "{name}: angle {}", a.min_cross_angle_deg);
    }
}

#[test]
fn crossings_are_grade_separated_within_the_elevation_rules() {
    let params = SketchParams::default();
    let ep = ElevationParams { candidates: 12, ..Default::default() };
    for (name, stroke, crossings) in strokes() {
        if crossings == 0 {
            continue;
        }
        let clean = clean_sketch(&stroke, &params).unwrap();
        let t = Track::with_elevation(&clean.control_points, DEFAULT_ORIGIN_OFFSET, &ep);
        assert_eq!(t.crossings.len(), crossings, "{name}");
        let n = t.n();
        let seg: Vec<f64> = (0..n).map(|i| t.points[i].distance(t.points[(i + 1) % n])).collect();
        let v = speed_estimate(&t.curvature, &seg, ep.design_grip);
        for i in 0..n {
            assert!(t.grade[i].abs() <= ep.max_grade + 0.005, "{name}: grade {} at {i}", t.grade[i]);
            let load = t.vcurv[i] * v[i] * v[i] / G;
            assert!(load >= -ep.crest_g - 0.03 && load <= ep.sag_g + 0.05, "{name}: load {load} at {i}");
        }
        for c in &t.crossings {
            let gap = t.heights[c.over] - t.heights[c.under];
            assert!(gap >= CLEARANCE - 0.05, "{name}: clearance {gap}");
            // The wheels find the deck from above and the lower road from underneath it.
            let o = t.points[c.over];
            let top = t.ground_ray(o + glam::DVec3::Y * 2.0, glam::DVec3::NEG_Y, 10.0).unwrap().0.y;
            assert!((top - o.y).abs() < 0.05, "{name}: deck at {top}, road at {}", o.y);
            let u = t.points[c.under];
            let low = t.ground_ray(u + glam::DVec3::Y * 1.0, glam::DVec3::NEG_Y, 3.0).unwrap().0.y;
            assert!((low - u.y).abs() < 0.05, "{name}: under road at {low}, expected {}", u.y);
            // No lip where the embankment meets the deck: across the road, from well before the
            // structure to well after it, the surface the wheels find is the road.
            for k in -(c.span as i64 + 12)..=(c.span as i64 + 12) {
                let i = (c.over as i64 + k).rem_euclid(n as i64) as usize;
                for lat in [-6.0, -3.0, 0.0, 3.0, 6.0] {
                    let want = t.heights[i] + lat * t.bank[i];
                    let s = t.sides[i];
                    let o = glam::DVec3::new(t.points[i].x + s.x * lat, want + 3.0, t.points[i].z + s.z * lat);
                    let got = t.ground_ray(o, glam::DVec3::NEG_Y, 12.0).unwrap().0.y;
                    assert!((got - want).abs() < 0.15, "{name}: surface {:+.2} m off the road at {k} from the crossing, {lat} m across", got - want);
                }
            }
            // A car on either road locates itself on its own road.
            assert_eq!(t.nearest(o + glam::DVec3::Y * 0.5, -1) as usize, c.over, "{name}: over");
            assert_eq!(t.nearest(u + glam::DVec3::Y * 0.5, -1) as usize, c.under, "{name}: under");
        }
    }
}

#[test]
fn the_visible_bank_stays_behind_the_underpass_walls() {
    let stroke = curve(300, |t| (360.0 * t.sin(), 60.0 * (2.0 * t).sin()));
    let clean = clean_sketch(&stroke, &SketchParams::default()).unwrap();
    let t = Track::with_elevation(&clean.control_points, DEFAULT_ORIGIN_OFFSET, &ElevationParams { candidates: 1, ..Default::default() });
    let c = &t.crossings[0];
    let view = t.terrain_view(2).unwrap();
    // Sample the inner face of the lining, including between its joints where a
    // diagonal through one high vertex can poke several metres into the tunnel.
    let reach = c.span as i64;
    for k in -reach..reach {
        let i = (c.under as i64 + k).rem_euclid(t.n() as i64) as usize;
        let j = (i + 1) % t.n();
        for lat in [-9.9, 9.9] {
            let wall = |i: usize| t.points[i] + t.sides[i] * lat;
            for step in 0..10 {
                let p = wall(i).lerp(wall(j), step as f64 / 10.0);
                let rise = view.height_at(p.x, p.z).unwrap() - p.y;
                assert!(rise < 0.35, "bank protrudes {rise:.2} m at {k}, {lat} m across");
            }
        }
    }
}

#[test]
fn gravel_beside_a_crossing_cannot_cut_into_the_other_road() {
    let stroke = curve(240, |t| (320.0 * t.sin(), 170.0 * (2.0 * t).sin()));
    let clean = clean_sketch(&stroke, &SketchParams::default()).unwrap();
    let mut t = Track::new(&clean.control_points, DEFAULT_ORIGIN_OFFSET);
    // Put a gravel trap along just one arm of the eight. Its footprint crosses
    // the other arm well away from the centre of the crossing.
    t.gravel_in.fill(9.0);
    t.gravel_out.fill(9.0);
    let c = &t.crossings[0];
    for k in -16..=16 {
        let i = (c.b as i64 + k).rem_euclid(t.n() as i64) as usize;
        t.gravel_out[i] = 26.0;
    }
    let lower = c.a;
    t.apply_elevation(&ElevationParams { seed: 2, candidates: 1, margin: 40.0, ..Default::default() });
    assert_eq!(t.crossings[0].under, lower);
    for k in -16..=16 {
        let i = (lower as i64 + k).rem_euclid(t.n() as i64) as usize;
        for lat in [-6.0, -3.0, 0.0, 3.0, 6.0] {
            let p = t.points[i] + lat * t.sides[i];
            let want = p.y + lat * t.bank[i];
            let got = t.ground_ray(p + glam::DVec3::Y, glam::DVec3::NEG_Y, 2.0).unwrap().0.y;
            assert!((got - want).abs() < 0.05, "surface {:+.3} m off at {k}, {lat} m across", got - want);
        }
    }
}
