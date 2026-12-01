use racer_core::track::{Track, CURB_WIDTH, HALF_WIDTH};

fn visual_height(t: &racer_core::elevation::Terrain, stride: usize, x: f64, z: f64) -> f64 {
    let cell = t.cell * stride as f64;
    let fx = (x - t.x0) / cell;
    let fz = (z - t.z0) / cell;
    let c = fx.floor() as usize;
    let r = fz.floor() as usize;
    let u = fx - c as f64;
    let v = fz - r as f64;
    let h = |cc: usize, rr: usize| t.h[(rr * stride).min(t.nz - 1) * t.nx + (cc * stride).min(t.nx - 1)] as f64;
    let (a, b, d, e) = (h(c, r), h(c + 1, r), h(c, r + 1), h(c + 1, r + 1));
    if u >= v {
        a + (b - a) * u + (e - b) * v
    } else {
        a + (e - d) * u + (d - a) * v
    }
}

fn main() {
    let t = Track::default_elevated();
    let terrain = t.terrain.as_ref().unwrap();
    let stride: usize = std::env::var("STRIDE").ok().and_then(|v| v.parse().ok()).unwrap_or(2);
    let n = t.n();
    let mut worst = (0.0f64, 0usize, 0.0f64);
    let mut bad = 0;
    let mut total = 0;
    for i in 0..n {
        let edge = if t.curbed[i] == 1 { HALF_WIDTH + CURB_WIDTH } else { HALF_WIDTH };
        let mut d = -edge;
        while d <= edge {
            let p = t.points[i] + t.sides[i] * d;
            let lift = if d.abs() > HALF_WIDTH { 0.016 } else { 0.012 };
            let road = if std::env::var("SURFACE").is_ok() { terrain.height_at(p.x, p.z).unwrap() + lift } else { t.heights[i] + d * t.bank[i] + lift };
            let vis = visual_height(terrain, stride, p.x, p.z) - 0.02;
            let excess = vis - road;
            total += 1;
            if excess > 0.0 {
                bad += 1;
            }
            if excess > worst.0 {
                worst = (excess, i, d);
            }
            d += 0.25;
        }
    }
    println!("stride {stride}: {bad}/{total} road points have terrain above the surface; worst {:.3} m at sample {} (s={:.0}) lateral {:.2}", worst.0, worst.1, worst.1 as f64 * t.length / n as f64, worst.2);
}
