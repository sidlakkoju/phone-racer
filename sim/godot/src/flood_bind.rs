use godot::prelude::*;

/// The eight strongest floodlights per ground cell, in two RGBA8 maps.
/// Running the inner loops in WASM keeps this affordable on first use, even
/// on the single-threaded web build. Daylight startup needs neither map.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeFloodMap {}

const SLOTS: usize = 8;

#[godot_api]
impl NativeFloodMap {
    /// Each mast supplies (grid x, grid z, height, reach, power, cone) and
    /// a unit aim vector. Zero is reserved for an empty slot in flood.gdshaderinc.
    #[func]
    fn build(size: Vector2i, cell: f64, masts: PackedFloat64Array, aims: PackedVector3Array, min_share: f64) -> VarArray {
        let (w, h) = (size.x as usize, size.y as usize);
        let mut out = VarArray::new();
        if cell <= 0.0 || w > 1024 || h > 1024 || aims.len() > 255 || masts.len() != 6 * aims.len() {
            return out;
        }
        // Keep IDs beside the scores to avoid three bytes of padding per
        // slot on long custom tracks.
        let mut cells = vec![([0f32; SLOTS], [0u8; SLOTS]); w * h];
        for (i, m) in masts.as_slice().chunks_exact(6).enumerate() {
            let &[cx, cz, height, reach, power, cone] = m else { unreachable!() };
            let aim = aims.as_slice()[i];
            let r = reach / cell;
            for z in (cz - r).floor() as usize..h.min(((cz + r).ceil() + 1.0) as usize) {
                let dz = (z as f64 + 0.5 - cz) * cell;
                for x in (cx - r).floor() as usize..w.min(((cx + r).ceil() + 1.0) as usize) {
                    let dx = (x as f64 + 0.5 - cx) * cell;
                    let d2 = dx * dx + dz * dz;
                    if d2 > reach * reach {
                        continue;
                    }
                    let dir = Vector3::new(dx as f32, -height as f32, dz as f32).normalized();
                    if (dir.dot(aim) as f64) < cone - 0.15 {
                        continue;
                    }
                    let score = power / (d2 + height * height);
                    let (scores, ids) = &mut cells[z * w + x];
                    let mut worst = 0;
                    for k in 1..SLOTS {
                        if scores[k] < scores[worst] {
                            worst = k;
                        }
                    }
                    if score > scores[worst] as f64 {
                        scores[worst] = score as f32;
                        ids[worst] = (i + 1) as u8;
                    }
                }
            }
        }
        let mut maps = [PackedByteArray::new(), PackedByteArray::new()];
        for map in &mut maps {
            map.resize(w * h * 4);
            map.as_mut_slice().fill(0);
        }
        let [a, b] = &mut maps;
        let dst = [a.as_mut_slice(), b.as_mut_slice()];
        for (i, (scores, ids)) in cells.iter().enumerate() {
            if ids[0] == 0 {
                continue;
            }
            let mut slots: [_; SLOTS] = std::array::from_fn(|k| (scores[k], ids[k]));
            slots.sort_by(|a, b| b.0.total_cmp(&a.0));
            let cutoff = slots[0].0 as f64 * min_share;
            for (j, &(score, id)) in slots.iter().enumerate() {
                if id == 0 || (score as f64) < cutoff {
                    break;
                }
                dst[j / 4][4 * i + j % 4] = id;
            }
        }
        for map in maps {
            out.push(&map.to_variant());
        }
        out
    }
}
