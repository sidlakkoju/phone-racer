use racer_core::elevation::{speed_estimate, ElevationParams, G};
use racer_core::track::Track;
use std::io::Write;
use std::time::Instant;

fn main() {
    let t0 = Instant::now();
    let track = Track::default_elevated();
    let built = t0.elapsed().as_secs_f64();
    let n = track.n();
    let seg: Vec<f64> = (0..n).map(|i| track.points[i].distance(track.points[(i + 1) % n])).collect();
    let v = speed_estimate(&track.curvature, &seg, ElevationParams::default().design_grip);
    let lo = track.heights.iter().cloned().fold(f64::INFINITY, f64::min);
    let hi = track.heights.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
    let max_grade = track.grade.iter().fold(0.0f64, |m, g| m.max(g.abs()));
    let crest = (0..n).map(|i| track.vcurv[i] * v[i] * v[i] / G).fold(0.0f64, f64::min);
    let sag = (0..n).map(|i| track.vcurv[i] * v[i] * v[i] / G).fold(0.0f64, f64::max);
    let bank = track.bank.iter().fold(0.0f64, |m, b| m.max(b.abs())).atan().to_degrees();
    let terr = track.terrain.as_ref().unwrap();
    let solid = terr.solid.iter().filter(|s| **s == 1).count();
    println!("seed {}  built in {:.2}s  n {}  length {:.1}", track.elevation_seed, built, n, track.length);
    println!("height {:.1}..{:.1} (range {:.1} m)  max grade {:.1}%  crest {:.2} g  sag {:.2} g  max bank {:.1} deg", lo, hi, hi - lo, max_grade * 100.0, crest, sag, bank);
    println!("terrain {}x{} vertices, {} solid cells ({} triangles)", terr.nx, terr.nz, solid, solid * 2);
    let mut f = std::fs::File::create(std::env::var("OUT").unwrap_or("/tmp/elev.csv".into())).unwrap();
    writeln!(f, "s,h,grade,load,bank_deg,v").unwrap();
    let mut s = 0.0;
    for i in 0..n {
        writeln!(f, "{:.1},{:.3},{:.4},{:.3},{:.2},{:.1}", s, track.heights[i], track.grade[i], track.vcurv[i] * v[i] * v[i] / G, track.bank[i].atan().to_degrees(), v[i]).unwrap();
        s += seg[i];
    }
}
