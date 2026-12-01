use racer_core::track::Track;

fn main() {
    let t = Track::default_elevated();
    let n = t.n();
    let mut found = Vec::new();
    for i in 0..n {
        for j in (i + 1)..n {
            let ds = (j - i).min(n - (j - i));
            if ds < 25 {
                continue;
            }
            let a = t.points[i];
            let b = t.points[j];
            let d = ((a.x - b.x).powi(2) + (a.z - b.z).powi(2)).sqrt();
            if d < 40.0 {
                found.push((d, i, j, (t.heights[i] - t.heights[j]).abs()));
            }
        }
    }
    found.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap());
    let mut shown: Vec<(usize, usize)> = Vec::new();
    for (d, i, j, dh) in found {
        if shown.iter().any(|(a, b)| (*a as i64 - i as i64).abs() < 15 && (*b as i64 - j as i64).abs() < 15) {
            continue;
        }
        shown.push((i, j));
        println!("samples {i:3} (s={:6.0}) and {j:3} (s={:6.0}): {d:5.1} m apart, height gap {dh:5.2} m", i as f64 * t.length / n as f64, j as f64 * t.length / n as f64);
    }
}
