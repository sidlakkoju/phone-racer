//! Cleans a set of synthetic hand-drawn strokes and writes an SVG per stroke.
//! `OUT=dir cargo run --release --example sketch_report`
use racer_core::rng::Rng;
use racer_core::sketch::{audit, clean_sketch, SketchParams};
use racer_core::elevation::{speed_estimate, ElevationParams, G};
use racer_core::track::{Track, DEFAULT_ORIGIN_OFFSET, HALF_WIDTH};
use std::f64::consts::{PI, TAU};
use std::fmt::Write as _;

fn jitter(p: Vec<(f64, f64)>, amount: f64, seed: u64) -> Vec<(f64, f64)> {
    let mut r = Rng::new(seed);
    let mut drift = (0.0, 0.0);
    p.into_iter()
        .map(|(x, y)| {
            drift.0 = drift.0 * 0.85 + r.randfn(0.0, amount);
            drift.1 = drift.1 * 0.85 + r.randfn(0.0, amount);
            (x + drift.0, y + drift.1)
        })
        .collect()
}

fn curve(n: usize, f: impl Fn(f64) -> (f64, f64)) -> Vec<(f64, f64)> {
    (0..n).map(|i| f(i as f64 / n as f64 * TAU)).collect()
}

pub fn strokes() -> Vec<(&'static str, Vec<(f64, f64)>)> {
    vec![
        ("oval", jitter(curve(220, |t| (300.0 * t.cos() + 40.0 * (3.0 * t).sin(), 150.0 * t.sin())), 1.5, 1)),
        ("figure_eight", jitter(curve(260, |t| (320.0 * t.sin(), 170.0 * (2.0 * t).sin())), 1.5, 2)),
        ("shallow_eight", jitter(curve(260, |t| (360.0 * t.sin(), 60.0 * (2.0 * t).sin())), 1.0, 3)),
        ("trefoil", jitter(curve(360, |t| (100.0 * (t.sin() + 2.0 * (2.0 * t).sin()), 100.0 * (t.cos() - 2.0 * (2.0 * t).cos()))), 1.5, 4)),
        ("scribble", {
            // A rounded box with a pen wobble loop on one side and a hairpin whose arms nearly touch.
            let mut p = Vec::new();
            for i in 0..60 { p.push((i as f64 * 8.0, 0.0)); }
            for i in 0..24 { let a = i as f64 / 24.0 * TAU; p.push((480.0 + 12.0 * a.sin(), -12.0 + 12.0 * a.cos())); }
            for i in 0..30 { p.push((480.0 + 120.0 * (i as f64 / 30.0 * PI * 0.5).sin(), 120.0 * (1.0 - (i as f64 / 30.0 * PI * 0.5).cos()))); }
            for i in 0..30 { p.push((600.0, 120.0 + i as f64 * 6.0)); }
            for i in 0..30 { p.push((600.0 - i as f64 * 10.0, 300.0)); }
            for i in 0..20 { p.push((300.0, 300.0 - i as f64 * 8.0)); }
            for i in 0..10 { let a = i as f64 / 10.0 * PI; p.push((300.0 - 6.0 + 6.0 * a.cos(), 140.0 - 6.0 * a.sin())); }
            for i in 0..20 { p.push((288.0, 140.0 + i as f64 * 8.0)); }
            for i in 0..30 { p.push((288.0 - i as f64 * 9.0, 300.0)); }
            for i in 0..30 { p.push((0.0, 300.0 - i as f64 * 10.0)); }
            jitter(p, 0.8, 5)
        }),
        ("open_stroke", jitter(curve(200, |t| (280.0 * (t * 0.92).cos(), 200.0 * (t * 0.92).sin() + 60.0 * (t * 2.76).sin())), 1.2, 6)),
    ]
}

fn main() {
    let out = std::env::var("OUT").unwrap_or("/tmp/sketch".into());
    std::fs::create_dir_all(&out).unwrap();
    let params = SketchParams { target_length: std::env::var("LENGTH").ok().and_then(|v| v.parse().ok()).unwrap_or(2400.0), ..Default::default() };
    for (name, stroke) in strokes() {
        let json: Vec<String> = stroke.iter().map(|(x, y)| format!("[{x:.1},{y:.1}]")).collect();
        std::fs::write(format!("{out}/{name}.json"), format!("[{}]", json.join(","))).unwrap();
        let t0 = std::time::Instant::now();
        let clean = clean_sketch(&stroke, &params).unwrap();
        let cleaned = t0.elapsed().as_secs_f64();
        let track = Track::new(&clean.control_points, DEFAULT_ORIGIN_OFFSET);
        let a = audit(&track, &params);
        println!(
            "{name:14} {:.2}s  length {:6.0}  min radius {:5.1}  min sep {:5.1}  crossings {} (min {:4.1} deg)  straight {:4.0}  notes {:?}",
            cleaned, a.length, a.min_radius, a.min_separation, a.crossings, a.min_cross_angle_deg, a.start_straight, clean.notes
        );
        let t1 = std::time::Instant::now();
        let ep = ElevationParams::default();
        let et = Track::with_elevation(&clean.control_points, DEFAULT_ORIGIN_OFFSET, &ep);
        let built = t1.elapsed().as_secs_f64();
        let n = et.n();
        let seg: Vec<f64> = (0..n).map(|i| et.points[i].distance(et.points[(i + 1) % n])).collect();
        let v = speed_estimate(&et.curvature, &seg, ep.design_grip);
        let lo = et.heights.iter().cloned().fold(f64::INFINITY, f64::min);
        let hi = et.heights.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
        let grade = et.grade.iter().fold(0.0f64, |m, g| m.max(g.abs()));
        let crest = (0..n).map(|i| et.vcurv[i] * v[i] * v[i] / G).fold(0.0f64, f64::min);
        let sag = (0..n).map(|i| et.vcurv[i] * v[i] * v[i] / G).fold(0.0f64, f64::max);
        let gaps: Vec<String> = et.crossings.iter().map(|c| format!("{:?} {:.1} m @{:.0}/{:.0}", c.kind, et.heights[c.over] - et.heights[c.under], et.station[c.over], et.station[c.under])).collect();
        // Physics check: a ray straight down at each crossing must hit the deck from above and the road below from under it.
        let probes: Vec<String> = et.crossings.iter().map(|c| {
            let p = et.points[c.over];
            let top = et.ground_ray(p + glam::DVec3::new(0.0, 5.0, 0.0), glam::DVec3::NEG_Y, 20.0).map(|h| h.0.y).unwrap_or(f64::NAN);
            let q = et.points[c.under];
            let low = et.ground_ray(q + glam::DVec3::new(0.0, 1.0, 0.0), glam::DVec3::NEG_Y, 3.0).map(|h| h.0.y).unwrap_or(f64::NAN);
            format!("deck {:+.2} road {:+.2}", top - et.heights[c.over], low - et.heights[c.under])
        }).collect();
        {
            let n = et.n();
            let st = |i: usize| et.curvature[i].abs() < racer_core::track::STRAIGHT_CURVATURE;
            let mut a = 0; while a < n && st((n - 1 - a) % n) { a += 1; }
            let mut b = 0; while b < n && st((b + 1) % n) { b += 1; }
            println!("   start straight: at0 {} before {} m after {} m  zone0 {:?}", st(0), a * 2, b * 2, et.zone[0]);
        }
        match et.paddock {
            Some(p) => println!("   venue {}  side {:+}  lane {:.0}..{:.0}  paddock {}  stands {}", ["S", "M", "L"][p.size as usize], p.side, p.lane_from, p.lane_to, p.pad_outer > p.lane_outer + 30.0, p.stand_outer > 0.0),
            None => println!("   venue none"),
        }
        println!("   elevation {built:.2}s  range {:.1} m  grade {:.1}%  crest {:.2} g  sag {:.2} g  crossings {:?}  probes {:?}", hi - lo, grade * 100.0, crest, sag, gaps, probes);
        std::fs::write(format!("{out}/{name}.svg"), svg(&stroke, &et)).unwrap();
        std::fs::write(format!("{out}/{name}_profile.svg"), profile_svg(&et)).unwrap();
    }
}

fn svg(stroke: &[(f64, f64)], t: &Track) -> String {
    let pts: Vec<(f64, f64)> = t.points.iter().map(|p| (p.x, p.z)).collect();
    let (mut x0, mut z0, mut x1, mut z1) = (f64::MAX, f64::MAX, f64::MIN, f64::MIN);
    for &(x, z) in &pts { x0 = x0.min(x); z0 = z0.min(z); x1 = x1.max(x); z1 = z1.max(z); }
    let pad = 60.0;
    let (w, h) = (x1 - x0 + 2.0 * pad, z1 - z0 + 2.0 * pad);
    // Fit the raw stroke into the same box for comparison.
    let (mut sx0, mut sy0, mut sx1, mut sy1) = (f64::MAX, f64::MAX, f64::MIN, f64::MIN);
    for &(x, y) in stroke { sx0 = sx0.min(x); sy0 = sy0.min(y); sx1 = sx1.max(x); sy1 = sy1.max(y); }
    let k = ((x1 - x0) / (sx1 - sx0)).min((z1 - z0) / (sy1 - sy0));
    let mut s = String::new();
    write!(s, r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="{} {} {w} {h}" width="{}" height="{}"><rect x="{}" y="{}" width="{w}" height="{h}" fill="#20301c"/>"##, x0 - pad, z0 - pad, (w * 0.6) as i64, (h * 0.6) as i64, x0 - pad, z0 - pad).unwrap();
    let path = |p: &[(f64, f64)]| p.iter().enumerate().map(|(i, (x, z))| format!("{}{:.1},{:.1}", if i == 0 { "M" } else { "L" }, x, z)).collect::<String>() + "Z";
    write!(s, r##"<path d="{}" fill="none" stroke="#3a3a3a" stroke-width="{}" stroke-linejoin="round"/>"##, path(&pts), HALF_WIDTH * 2.0 + 2.8).unwrap();
    write!(s, r##"<path d="{}" fill="none" stroke="#777" stroke-width="{}" stroke-linejoin="round"/>"##, path(&pts), HALF_WIDTH * 2.0).unwrap();
    let raw: Vec<(f64, f64)> = stroke.iter().map(|(x, y)| (x0 + (x - sx0) * k, z0 + (y - sy0) * k)).collect();
    write!(s, r##"<path d="{}" fill="none" stroke="#f5c542" stroke-width="2" stroke-dasharray="6 4" opacity="0.8"/>"##, path(&raw)).unwrap();
    for c in &t.crossings {
        let p = t.points[c.over];
        let col = if matches!(c.kind, racer_core::sketch::Structure::Bridge) { "#4aa3ff" } else { "#ff7a45" };
        let k0 = (c.over + t.n() - c.span) % t.n();
        let k1 = (c.over + c.span) % t.n();
        write!(s, r##"<line x1="{:.1}" y1="{:.1}" x2="{:.1}" y2="{:.1}" stroke="{col}" stroke-width="{}"/>"##, t.points[k0].x, t.points[k0].z, t.points[k1].x, t.points[k1].z, HALF_WIDTH * 2.0 + 4.0).unwrap();
        let _ = p;
    }
    let st = t.points[0];
    let side = t.sides[0];
    write!(s, r##"<line x1="{:.1}" y1="{:.1}" x2="{:.1}" y2="{:.1}" stroke="white" stroke-width="3"/>"##, st.x - side.x * 8.0, st.z - side.z * 8.0, st.x + side.x * 8.0, st.z + side.z * 8.0).unwrap();
    s.push_str("</svg>");
    s
}

fn profile_svg(t: &Track) -> String {
    let n = t.n();
    let lo = t.heights.iter().cloned().fold(f64::INFINITY, f64::min);
    let hi = t.heights.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
    let (w, h) = (1000.0, 260.0);
    let sx = w / t.length;
    let sy = 200.0 / (hi - lo).max(10.0);
    let y = |v: f64| 230.0 - (v - lo) * sy;
    let mut s = format!(r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}"><rect width="{w}" height="{h}" fill="#111"/>"##);
    let d: String = (0..n).map(|i| format!("{}{:.1},{:.1}", if i == 0 { "M" } else { "L" }, t.station[i] * sx, y(t.heights[i]))).collect();
    write!(s, r##"<path d="{d}" fill="none" stroke="#ddd" stroke-width="1.5"/>"##).unwrap();
    for c in &t.crossings {
        let col = if matches!(c.kind, racer_core::sketch::Structure::Bridge) { "#4aa3ff" } else { "#ff7a45" };
        for (i, r) in [(c.over, 5.0), (c.under, 3.0)] {
            write!(s, r##"<circle cx="{:.1}" cy="{:.1}" r="{r}" fill="{col}"/>"##, t.station[i] * sx, y(t.heights[i])).unwrap();
        }
        write!(s, r##"<line x1="{:.1}" y1="{:.1}" x2="{:.1}" y2="{:.1}" stroke="{col}" stroke-dasharray="3 3"/>"##, t.station[c.over] * sx, y(t.heights[c.over]), t.station[c.under] * sx, y(t.heights[c.over])).unwrap();
    }
    write!(s, r##"<text x="8" y="16" fill="#aaa" font-size="12" font-family="sans-serif">height {:.1}–{:.1} m over {:.0} m; large dot = over road, small = under road</text></svg>"##, lo, hi, t.length).unwrap();
    s
}
