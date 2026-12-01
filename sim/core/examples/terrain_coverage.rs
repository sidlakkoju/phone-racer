use racer_core::track::Track;
fn main() {
    let t = Track::default_elevated();
    let tr = t.terrain.as_ref().unwrap();
    let tris = tr.collision_triangles();
    let mut misses = 0;
    let mut worst_gap: f64 = 0.0;
    let mut count = 0;
    let span_x = (tr.nx - 1) as f64 * tr.cell;
    let span_z = (tr.nz - 1) as f64 * tr.cell;
    let mut x = 0.37;
    while x < span_x {
        let mut z = 0.53;
        while z < span_z {
            let (wx, wz) = (tr.x0 + x, tr.z0 + z);
            count += 1;
            match tr.height_at(wx, wz) {
                None => misses += 1,
                Some(h) => {
                    let fi = x / tr.cell;
                    let fj = z / tr.cell;
                    let (i, j) = (fi as usize, fj as usize);
                    let v = tr.h[j * tr.nx + i] as f64;
                    worst_gap = worst_gap.max((h - v).abs());
                }
            }
            z += 1.7;
        }
        x += 1.3;
    }
    println!("{} collision triangles; {} of {} downward rays across the whole terrain missed; worst deviation from the fine grid {:.3} m", tris.len(), misses, count, worst_gap);
}
