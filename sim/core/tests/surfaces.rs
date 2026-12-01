use glam::DVec3;
use racer_core::track::{grip_of, Surface, Track, Zone, CURB_WIDTH, GRAVEL_DEPTH, GRAVEL_GAP, GRAVEL_GRIP, HALF_WIDTH};

#[test]
fn fast_corners_have_gravel_on_the_outside() {
    let t = Track::default_elevated();
    let gravel: Vec<usize> = (0..t.n()).filter(|&i| t.zone[i] == Zone::Gravel).collect();
    let tarmac = (0..t.n()).filter(|&i| t.zone[i] == Zone::Tarmac).count();
    assert!(gravel.len() > 40, "gravel zones {}", gravel.len());
    assert!(tarmac > 40, "tarmac zones {tarmac}");
    for &i in &gravel {
        let side = t.zone_side[i] as f64;
        let edge = HALF_WIDTH + if t.curbed[i] == 1 { CURB_WIDTH } else { 0.0 };
        assert_eq!(t.surface_at(side * (edge + GRAVEL_GAP + 1.0), i, true), Surface::Gravel);
        assert_eq!(t.surface_at(side * (edge + GRAVEL_GAP + GRAVEL_DEPTH + 1.0), i, true), Surface::Grass);
        assert_ne!(t.surface_at(-side * (edge + GRAVEL_GAP + 1.0), i, true), Surface::Gravel);
        assert_eq!(t.surface_at(side * 2.0, i, true), Surface::Road);
    }
    assert_eq!(grip_of(Surface::Gravel), GRAVEL_GRIP);
}

#[test]
fn surface_field_matches_the_physics() {
    let t = Track::default_elevated();
    let f = t.surface_field(0.5);
    let mut checked = 0;
    for j in (0..f.nz).step_by(7) {
        for i in (0..f.nx).step_by(7) {
            let o = (j * f.nx + i) * 4;
            if f.data[o].abs() > 40.0 {
                continue;
            }
            let p = DVec3::new(f.x0 + i as f64 * f.cell, 0.0, f.z0 + j as f64 * f.cell);
            let k = t.nearest(p, -1) as usize;
            let kind = t.surface_kind(DVec3::new(p.x, t.points[k].y, p.z), k);
            if (f.data[o] - t.lateral_offset(DVec3::new(p.x, t.points[k].y, p.z), k) as f32).abs() > 1e-3 {
                continue;
            }
            assert_eq!(f.data[o + 2] > 0.5, kind == Surface::Gravel, "texel {i},{j}");
            checked += 1;
        }
    }
    assert!(checked > 1000, "checked {checked}");
}
