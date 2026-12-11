use godot::prelude::*;
use std::collections::{HashMap, VecDeque};

/// One MeshTiles.split. Group by triangle centre, then compact the vertices of
/// each tile independently. Both tile order and vertex order are first-use order.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeMeshTiles {
    keys: HashMap<(i32, i32), usize>,
    tiles: VecDeque<Vec<u32>>,
    cursor: usize,
    remap: Vec<i32>,
    used: Vec<usize>,
}

#[godot_api]
impl NativeMeshTiles {
    /// One bounded batch so the web build can yield between calls. Packed input
    /// arrays are shared with the caller, even across frames.
    #[func]
    fn partition(&mut self, vertices: PackedVector3Array, indices: PackedInt32Array, tile: f64) -> bool {
        let verts = vertices.as_slice();
        let idx = indices.as_slice();
        self.remap.resize(verts.len(), -1);
        let end = (self.cursor + 4096 * 3).min(idx.len());
        let mut last = None;
        for (t, tri) in idx[self.cursor..end].chunks_exact(3).enumerate() {
            // Match GDScript: add the Vector3s at engine precision, divide as doubles.
            let c = verts[tri[0] as usize] + verts[tri[1] as usize] + verts[tri[2] as usize];
            let key = ((c.x as f64 / (3.0 * tile)).floor() as i32, (c.z as f64 / (3.0 * tile)).floor() as i32);
            // Adjacent triangles usually belong to the same tile.
            let k = match last {
                Some((prev, k)) if prev == key => k,
                _ => *self.keys.entry(key).or_insert_with(|| {
                    self.tiles.push_back(Vec::new());
                    self.tiles.len() - 1
                }),
            };
            last = Some((key, k));
            // Store one offset per triangle instead of copying the index buffer.
            self.tiles[k].push((self.cursor + 3 * t) as u32);
        }
        self.cursor = end;
        end == idx.len()
    }

    #[func]
    fn tile_count(&self) -> i64 {
        self.tiles.len() as i64
    }

    /// The packed indices refer to the run of vertices gathered below.
    #[func]
    fn next_indices(&mut self, indices: PackedInt32Array) -> PackedInt32Array {
        for v in self.used.drain(..) {
            self.remap[v] = -1;
        }
        let idx = indices.as_slice();
        let offsets = self.tiles.pop_front().unwrap();
        let mut out = PackedInt32Array::new();
        out.resize(offsets.len() * 3);
        for (tri, offset) in out.as_mut_slice().chunks_exact_mut(3).zip(offsets) {
            for (j, slot) in tri.iter_mut().enumerate() {
                let v = idx[offset as usize + j] as usize;
                if self.remap[v] < 0 {
                    self.remap[v] = self.used.len() as i32;
                    self.used.push(v);
                }
                *slot = self.remap[v];
            }
        }
        out
    }

    #[func]
    fn gather3(&self, src: PackedVector3Array) -> PackedVector3Array {
        let src = src.as_slice();
        self.used.iter().map(|&v| src[v]).collect()
    }

    #[func]
    fn gather2(&self, src: PackedVector2Array) -> PackedVector2Array {
        let src = src.as_slice();
        self.used.iter().map(|&v| src[v]).collect()
    }

    #[func]
    fn source_vertices(&self) -> PackedInt32Array {
        self.used.iter().map(|&v| v as i32).collect()
    }
}
