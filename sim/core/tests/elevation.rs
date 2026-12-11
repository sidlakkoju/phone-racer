use racer_core::elevation::{speed_estimate, ElevationParams, G};
use racer_core::track::Track;

#[test]
fn elevated_track_obeys_the_design_rules() {
    let p = ElevationParams::default();
    let track = Track::default_elevated();
    let n = track.n();
    let seg: Vec<f64> = (0..n).map(|i| track.points[i].distance(track.points[(i + 1) % n])).collect();
    let v = speed_estimate(&track.curvature, &seg, ElevationParams::default().design_grip);
    let lo = track.heights.iter().cloned().fold(f64::INFINITY, f64::min);
    let hi = track.heights.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
    assert!(hi - lo >= p.range_min - 1.0 && hi - lo <= p.range_max + 1.0, "range {}", hi - lo);
    for i in 0..n {
        assert!(track.grade[i].abs() <= p.max_grade + 1e-6, "grade {} at {}", track.grade[i], i);
        let load = track.vcurv[i] * v[i] * v[i] / G;
        assert!(load >= -p.crest_g - 1e-6 && load <= p.sag_g + 1e-6, "vertical load {} at {}", load, i);
        assert!(track.bank[i].abs() <= p.max_bank_deg.to_radians().tan() + 1e-9);
    }
    let start = track.heights[0];
    for k in 0..25 {
        assert!((track.heights[k] - start).abs() < 1e-6);
        assert!((track.heights[n - 1 - k] - start).abs() < 1e-6);
    }
    let sag = (0..n).map(|i| track.vcurv[i] * v[i] * v[i] / G).fold(0.0f64, f64::max);
    assert!(sag > 0.4, "no signature compression ({sag})");
}

#[test]
fn terrain_matches_the_road_surface() {
    let track = Track::default_elevated();
    let terrain = track.terrain.as_ref().unwrap();
    let n = track.n();
    let mut worst: f64 = 0.0;
    for i in (0..n).step_by(3) {
        let tight = (-12i64..=12).any(|k| track.curvature[(i as i64 + k).rem_euclid(n as i64) as usize].abs() > 1.0 / 60.0);
        if tight {
            continue;
        }
        for d in [-6.0, -3.0, 0.0, 3.0, 6.0] {
            let p = track.points[i] + track.sides[i] * d;
            let want = track.heights[i] + d * track.bank[i];
            let got = terrain.height_at(p.x, p.z).unwrap();
            worst = worst.max((got - want).abs());
        }
    }
    assert!(worst < 0.05, "road surface error {worst}");
    for x in [-1000.0, 1000.0] {
        assert_eq!(track.surface_height(x, x), 0.0);
    }
}

#[test]
fn terrain_has_no_steps_near_the_road() {
    let track = Track::default_elevated();
    let t = track.terrain.as_ref().unwrap();
    let mut worst: f64 = 0.0;
    for p in &track.points {
        let ci = ((p.x - t.x0) / t.cell) as i64;
        let cj = ((p.z - t.z0) / t.cell) as i64;
        for j in (cj - 14).max(0)..(cj + 14).min(t.nz as i64 - 1) {
            for i in (ci - 14).max(0)..(ci + 14).min(t.nx as i64 - 1) {
                let (iu, ju) = (i as usize, j as usize);
                let h = t.h[ju * t.nx + iu] as f64;
                let dx = (t.h[ju * t.nx + iu + 1] as f64 - h).abs();
                let dz = (t.h[(ju + 1) * t.nx + iu] as f64 - h).abs();
                worst = worst.max(dx.max(dz) / t.cell);
            }
        }
    }
    assert!(worst < 0.35, "terrain slope step {worst} near the road");
}

#[test]
fn flat_track_is_unchanged() {
    let flat = Track::default();
    assert!(flat.terrain.is_none());
    assert!(flat.heights.iter().all(|h| *h == 0.0));
}

const SHOWN_STRIDE: usize = 2;

fn polyline_distance(track: &Track, x: f64, z: f64) -> f64 {
    let n = track.n();
    let mut best = f64::INFINITY;
    for k in 0..n {
        let a = track.points[k];
        let b = track.points[(k + 1) % n];
        let ab = glam::DVec2::new(b.x - a.x, b.z - a.z);
        let p = glam::DVec2::new(x - a.x, z - a.z);
        let u = (p.dot(ab) / ab.length_squared().max(1e-12)).clamp(0.0, 1.0);
        best = best.min((p - ab * u).length());
    }
    best
}

fn check_road_hides_terrain(track: &Track) -> (f64, usize) {
    use racer_core::track::{HALF_WIDTH, ROAD_LIFT, ROAD_STRIP};
    let t = track.terrain.as_ref().unwrap();
    let view = track.terrain_view(SHOWN_STRIDE).unwrap();
    let n = track.n();
    let strips = ((2.0 * HALF_WIDTH) / ROAD_STRIP - 0.001).ceil() as usize;
    let flat = |i: usize, m: usize| track.points[i] + track.sides[i] * (-HALF_WIDTH + 2.0 * HALF_WIDTH * m as f64 / strips as f64);
    let mut worst = (f64::NEG_INFINITY, 0);
    for i in 0..n {
        let j = (i + 1) % n;
        let steps_along = ((track.points[i].distance(track.points[j]) / ROAD_STRIP) - 0.001).ceil().max(1.0) as usize;
        let row = |k: usize, m: usize| {
            let p = flat(i, m).lerp(flat(j, m), k as f64 / steps_along as f64);
            glam::DVec3::new(p.x, track.surface_height(p.x, p.z) + ROAD_LIFT, p.z)
        };
        for (k, m) in (0..steps_along).flat_map(|k| (0..strips).map(move |m| (k, m))) {
            let (a, b, c, d) = (row(k, m), row(k, m + 1), row(k + 1, m), row(k + 1, m + 1));
            for tri in [[a, b, c], [b, d, c]] {
                let steps = 6;
                for p in 0..=steps {
                    for q in 0..=(steps - p) {
                        let (w1, w2) = (p as f64 / steps as f64, q as f64 / steps as f64);
                        let pt = tri[0] * (1.0 - w1 - w2) + tri[1] * w1 + tri[2] * w2;
                        let excess = view.height_at(pt.x, pt.z).unwrap() - racer_core::track::TERRAIN_DROP - pt.y;
                        if excess > worst.0 {
                            worst = (excess, i);
                        }
                    }
                }
            }
        }
    }
    let st = SHOWN_STRIDE;
    for j in 0..t.nz {
        for i in 0..t.nx {
            if !view.is_sunk(t, i, j) {
                continue;
            }
            for (di, dj) in [(-1i64, -1i64), (0, -1), (1, -1), (-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)] {
                let x = t.x0 + (i as i64 + di * st as i64) as f64 * t.cell;
                let z = t.z0 + (j as i64 + dj * st as i64) as f64 * t.cell;
                let dist = polyline_distance(track, x, z);
                assert!(dist < HALF_WIDTH - 0.05, "sunk grass at ({x:.1}, {z:.1}) would show beside the road ({dist:.2} m from the centre line)");
            }
        }
    }
    worst
}

#[test]
fn road_always_hides_the_terrain() {
    let seeds: Vec<u64> = match std::env::var("ROAD_SEEDS") {
        Ok(v) => v.split(',').map(|s| s.trim().parse().unwrap()).collect(),
        Err(_) => vec![7, 1, 2, 3, 4, 5],
    };
    for seed in seeds {
        let params = ElevationParams { seed, ..ElevationParams::default() };
        let track = Track::with_elevation(&racer_core::track::DEFAULT_CONTROL_POINTS, racer_core::track::DEFAULT_ORIGIN_OFFSET, &params);
        let (excess, at) = check_road_hides_terrain(&track);
        println!("seed {seed}: drawn grass stays {:.3} m below the drawn road at worst (sample {at})", -excess);
        assert!(excess < -0.005, "seed {seed}: grass shows {excess:.3} m above the road at sample {at}");
    }
}

/// The web build elevates a track a few steps a frame (`NativeTrack.elevate_step`), and
/// may start another before it finishes; each must give exactly the track one call gives.
#[test]
fn stepped_elevation_matches_one_call() {
    use racer_core::sketch::{clean_sketch, SketchParams};
    use racer_core::track::{DEFAULT_CONTROL_POINTS, DEFAULT_ORIGIN_OFFSET};
    let params = ElevationParams { candidates: 12, ..ElevationParams::default() };
    let eight: Vec<(f64, f64)> = (0..240)
        .map(|k| {
            let t = std::f64::consts::TAU * k as f64 / 240.0;
            (t.sin() * 400.0, t.sin() * t.cos() * 300.0)
        })
        .collect();
    let eight = clean_sketch(&eight, &SketchParams::default()).unwrap().control_points;
    let shapes = [("circuit", DEFAULT_CONTROL_POINTS.to_vec()), ("figure-eight", eight)];
    // Both builds step in turn, so neither can lean on state the other leaves behind.
    let mut tracks: Vec<Track> = shapes.iter().map(|(_, cps)| Track::new(cps, DEFAULT_ORIGIN_OFFSET)).collect();
    let mut builds: Vec<_> = tracks.iter().map(|t| Some(t.elevation_build(&params))).collect();
    let mut steps = [0usize; 2];
    let mut last = [0.0f64; 2];
    while builds.iter().any(|b| b.is_some()) {
        for k in 0..2 {
            let Some(build) = builds[k].as_mut() else { continue };
            steps[k] += 1;
            if build.step(&mut tracks[k]) {
                builds[k] = None;
                continue;
            }
            let p = build.progress();
            assert!(p >= last[k] && p <= 1.0, "{}: progress {p} after {}", shapes[k].0, last[k]);
            last[k] = p;
        }
    }
    for (k, (name, cps)) in shapes.iter().enumerate() {
        let whole = Track::with_elevation(cps, DEFAULT_ORIGIN_OFFSET, &params);
        let stepped = &tracks[k];
        assert!(steps[k] >= params.candidates + 40, "{name}: {} steps", steps[k]);
        let bits = |v: &[f64]| v.iter().map(|x| x.to_bits()).collect::<Vec<u64>>();
        assert_eq!(bits(&whole.heights), bits(&stepped.heights), "{name}: heights");
        assert_eq!(bits(&whole.grade), bits(&stepped.grade), "{name}: grade");
        assert_eq!(bits(&whole.vcurv), bits(&stepped.vcurv), "{name}: vertical curvature");
        assert_eq!(bits(&whole.bank), bits(&stepped.bank), "{name}: bank");
        assert_eq!(whole.elevation_seed, stepped.elevation_seed, "{name}: seed");
        let (a, b) = (whole.terrain.as_ref().unwrap(), stepped.terrain.as_ref().unwrap());
        assert_eq!((a.nx, a.nz, a.x0.to_bits(), a.z0.to_bits()), (b.nx, b.nz, b.x0.to_bits(), b.z0.to_bits()), "{name}: terrain grid");
        assert!(a.h.iter().zip(&b.h).all(|(x, y)| x.to_bits() == y.to_bits()), "{name}: terrain heights");
        assert_eq!(a.solid, b.solid, "{name}: terrain solid");
        let mut triangles = 0;
        b.visit_collision_triangles(|_| triangles += 1);
        assert_eq!(a.collision_triangle_count(), triangles, "{name}: packed collision buffer size");
        assert_eq!(whole.crossings.len(), stepped.crossings.len(), "{name}: crossings");
        for (x, y) in whole.crossings.iter().zip(&stepped.crossings) {
            assert_eq!((x.over, x.under, x.span), (y.over, y.under, y.span), "{name}: crossing");
        }
        assert_eq!(whole.deck.len(), stepped.deck.len(), "{name}: deck");
        println!("{name}: {} steps, {} crossings", steps[k], stepped.crossings.len());
    }
}
