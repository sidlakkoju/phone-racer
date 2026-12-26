use crate::convert::vec3;
use glam::DVec3;
use godot::prelude::*;
use std::sync::Arc;

use racer_core::frontier::{Area, Frontier, FrontierBuild, Tile, BIOMES, WATER};

/// The land around the playable world (racer_core::frontier). `begin`, then `step` until
/// it returns true, then take the meshes. Distances work from `begin` on, heights after that.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeFrontier {
    pub(crate) land: Option<Arc<Frontier>>,
    build: Option<FrontierBuild>,
    ready: bool,
}

fn area(r: &Rect2) -> Area {
    Area { x0: r.position.x as f64, z0: r.position.y as f64, x1: (r.position.x + r.size.x) as f64, z1: (r.position.y + r.size.y) as f64 }
}

/// Triangles for a ConcavePolygonShape3D, whose front faces are clockwise.
fn faces(tris: &[DVec3]) -> PackedVector3Array {
    tris.chunks_exact(3).flat_map(|t| [t[0], t[2], t[1]]).map(vec3).collect::<Vec<_>>().as_slice().into()
}

/// [vertices, normals, colours, uvs, indices], or empty past the end.
fn arrays(t: Option<&Tile>) -> VarArray {
    let mut out = VarArray::new();
    let Some(t) = t else { return out };
    let verts: PackedVector3Array = t.verts.iter().copied().map(vec3).collect();
    let normals: PackedVector3Array = t.normals.iter().copied().map(vec3).collect();
    let colors: PackedColorArray = t.shares.iter().map(|s| Color::from_rgba(s[0] as f32, s[1] as f32, s[2] as f32, s[3] as f32)).collect();
    let uvs: PackedVector2Array = t.uv.iter().map(|v| Vector2::new(v[0] as f32, v[1] as f32)).collect();
    let idx: PackedInt32Array = t.tris.chunks_exact(3).flat_map(|t| [t[0] as i32, t[2] as i32, t[1] as i32]).collect();
    out.push(&verts.to_variant());
    out.push(&normals.to_variant());
    out.push(&colors.to_variant());
    out.push(&uvs.to_variant());
    out.push(&idx.to_variant());
    out
}

#[godot_api]
impl NativeFrontier {
    #[constant]
    const BIOME_COUNT: i64 = BIOMES as i64;

    #[func]
    fn water_level() -> f64 {
        WATER
    }

    /// `areas` are the flat drivable rectangles (x, z): the runway first and the circuit's
    /// landscape last. `cuts` are drawn by someone else. `cell` is the finest spacing.
    #[func]
    fn begin(&mut self, areas: Array<Rect2>, cuts: Array<Rect2>, cell: f64, seed: i64) {
        let areas: Vec<Area> = areas.iter_shared().map(|r| area(&r)).collect();
        let cuts: Vec<Area> = cuts.iter_shared().map(|r| area(&r)).collect();
        if areas.is_empty() {
            return;
        }
        let land = Frontier::new(&areas, cell, seed as u64);
        self.build = Some(FrontierBuild::new(&land, &cuts, cell.max(2.0)));
        self.land = Some(Arc::new(land));
        self.ready = false;
    }

    /// Works for about `budget_ms` on this thread, or to the end on several when it is 0.
    /// True once everything is built.
    #[func]
    fn step(&mut self, budget_ms: f64) -> bool {
        let (Some(land), Some(build)) = (self.land.as_mut(), self.build.as_mut()) else {
            return true;
        };
        let start = std::time::Instant::now();
        while !self.ready {
            // No car has it before it is ready.
            let Some(land) = Arc::get_mut(land) else { return true };
            self.ready = land.erode();
            if budget_ms > 0.0 && start.elapsed().as_secs_f64() * 1e3 >= budget_ms {
                return false;
            }
        }
        if budget_ms <= 0.0 && !cfg!(target_family = "wasm") {
            build.finish_with_workers(land, std::thread::available_parallelism().map_or(4, |n| n.get()).min(8));
            return true;
        }
        while !build.step(land) {
            if budget_ms > 0.0 && start.elapsed().as_secs_f64() * 1e3 >= budget_ms {
                return false;
            }
        }
        true
    }

    #[func]
    fn progress(&self) -> f64 {
        self.build.as_ref().map_or(1.0, |b| b.progress())
    }

    /// Mesh arrays: [vertices, normals, colours, uvs, indices]. Colours are the shares of
    /// sand (coast and lake), red rock, alpine and forest; the rest is grass. UV is the
    /// distance outside the playable world and the depth under water level, in metres.
    #[func]
    fn land_tile(&self, i: i64) -> VarArray {
        arrays(self.build.as_ref().and_then(|b| b.land.get(i as usize)))
    }

    /// Likewise, flat at the water level.
    #[func]
    fn water_tile(&self, i: i64) -> VarArray {
        arrays(self.build.as_ref().and_then(|b| b.water.get(i as usize)))
    }

    #[func]
    fn land_count(&self) -> i64 {
        self.build.as_ref().map_or(0, |b| b.land.len() as i64)
    }

    #[func]
    fn water_count(&self) -> i64 {
        self.build.as_ref().map_or(0, |b| b.water.len() as i64)
    }

    /// The flat ground outside the cuts, as rectangles at height 0.
    #[func]
    fn flat_rects(&self) -> Array<Rect2> {
        self.build.iter().flat_map(|b| &b.flat).map(|a| Rect2::new(Vector2::new(a.x0 as f32, a.z0 as f32), Vector2::new((a.x1 - a.x0) as f32, (a.z1 - a.z0) as f32))).collect()
    }

    /// The same ground as triangles that meet the land's without a gap.
    #[func]
    fn meadow_faces(&self) -> PackedVector3Array {
        self.build.as_ref().map(|b| faces(&b.meadow)).unwrap_or_default()
    }

    /// The solid ground out past the edge, flat parts and cuts included.
    #[func]
    fn ground_faces(&self) -> PackedVector3Array {
        self.build.as_ref().map(|b| faces(&b.solid.concat())).unwrap_or_default()
    }

    /// The same in pieces, small enough to hand to the physics server one a frame.
    #[func]
    fn ground_count(&self) -> i64 {
        self.build.as_ref().map_or(0, |b| b.solid.len() as i64)
    }

    #[func]
    fn ground_piece(&self, i: i64) -> PackedVector3Array {
        self.build.as_ref().and_then(|b| b.solid.get(i as usize)).map(|s| faces(s)).unwrap_or_default()
    }

    /// Frees the meshes once they are taken; the queries below keep working.
    #[func]
    fn drop_meshes(&mut self) {
        self.build = None;
    }

    /// Metres outside the playable world, below zero in it.
    #[func]
    fn distance(&self, x: f64, z: f64) -> f64 {
        self.land.as_ref().map_or(-1.0, |l| l.distance(x, z))
    }

    /// Where the land closes near here, as a `distance`: in deep water or at a rock face.
    #[func]
    fn edge_at(&self, x: f64, z: f64) -> f64 {
        self.land.as_ref().map_or(f64::INFINITY, |l| l.edge_at(x, z))
    }

    #[func]
    fn height(&self, x: f64, z: f64) -> f64 {
        self.land.as_ref().map_or(0.0, |l| l.height(x, z))
    }

    #[func]
    fn heights(&self, points: PackedVector2Array) -> PackedFloat32Array {
        let Some(l) = self.land.as_ref() else { return PackedFloat32Array::new() };
        points.as_slice().iter().map(|p| l.height(p.x as f64, p.y as f64) as f32).collect()
    }

    /// [sand, shingle, damp] under a point: 0 to 1 each, as a car's tyres feel them.
    #[func]
    fn footing(&self, p: Vector3) -> Vector3 {
        self.land.as_ref().map_or(Vector3::ZERO, |l| {
            let f = l.footing(p.x as f64, p.z as f64, p.y as f64 - WATER);
            Vector3::new(f.sand as f32, f.shingle as f32, f.damp as f32)
        })
    }

    /// Shares of [coast, sea cliff, mountain, forest, lake, canyon] here.
    #[func]
    fn biomes(&self, x: f64, z: f64) -> PackedFloat32Array {
        self.land.as_ref().map(|l| l.weights(x, z).iter().map(|&v| v as f32).collect()).unwrap_or_default()
    }
}
