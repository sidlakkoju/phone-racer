use godot::prelude::*;
use racer_core::track::Track;

use crate::layered_height;

/// Build a single side of a run. The two sides have independent vertices, so
/// normals are final here, before the run is split into visibility tiles.
pub fn strip(
    track: &Track,
    centres: &[Vector3],
    sides: &[Vector3],
    rows: &[f64],
    columns: &[f64],
    signed_length: f64,
    lift: f64,
    skirt: f64,
    base: i32,
) -> VarArray {
    let mut out = VarArray::new();
    let n = centres.len();
    let cols = columns.len() / 3;
    if n < 2 || cols < 2 || sides.len() != n || rows.len() != n * 3 || columns.len() != cols * 3 {
        return out;
    }
    let count = n * cols;
    let mut verts = PackedVector3Array::new();
    let mut normals = PackedVector3Array::new();
    let mut uv = PackedVector2Array::new();
    let mut uv2 = PackedVector2Array::new();
    let mut indices = PackedInt32Array::new();
    verts.resize(count);
    normals.resize(count);
    uv.resize(count);
    uv2.resize(count);
    indices.resize((n - 1) * (cols - 1) * 6);
    let v = verts.as_mut_slice();
    let tex = uv.as_mut_slice();
    let tex2 = uv2.as_mut_slice();
    let right = signed_length > 0.0;
    let sign = signed_length.signum();
    let layered = track.terrain.is_some() && !track.crossings.is_empty();
    for (i, row) in rows.chunks_exact(3).enumerate() {
        let (distance, fi, taper) = (row[0], row[1], row[2]);
        for (j, col) in columns.chunks_exact(3).enumerate() {
            let (a, offset, height) = (col[0], col[1], col[2]);
            let k = i * cols + j;
            let p = centres[i] + sides[i] * ((offset * sign) as f32);
            let ground = if layered { layered_height(track, p) } else { track.surface_height(p.x as f64, p.z as f64) };
            let h = if j == cols - 1 { -skirt } else { height * taper - (lift - 0.002) * (1.0 - taper) };
            v[k] = Vector3::new(p.x, (ground + lift + h) as f32, p.z);
            tex[k] = Vector2::new(distance as f32, a as f32);
            tex2[k] = Vector2::new(fi as f32, signed_length as f32);
        }
    }

    // Keep face order and single-precision area weighting identical to Godot.
    let ns = normals.as_mut_slice();
    for (q, dst) in indices.as_mut_slice().chunks_exact_mut(6).enumerate() {
        let a = q + q / (cols - 1);
        let (b, d, e) = (a + 1, a + cols, a + cols + 1);
        let quad = if right { [a, d, b, b, d, e] } else { [a, b, d, b, e, d] };
        dst.copy_from_slice(&quad.map(|k| base + k as i32));
        for tri in quad.chunks_exact(3) {
            let p = v[tri[0]];
            let f = (v[tri[1]] - p).cross(v[tri[2]] - p);
            for &k in tri {
                ns[k] += f;
            }
        }
    }
    for normal in ns {
        let len = normal.length();
        *normal = if len > 0.0 { *normal / len } else { Vector3::UP };
        if normal.y < -0.2 {
            *normal = -*normal;
        }
    }
    out.push(&verts.to_variant());
    out.push(&normals.to_variant());
    out.push(&uv.to_variant());
    out.push(&uv2.to_variant());
    out.push(&indices.to_variant());
    out
}
