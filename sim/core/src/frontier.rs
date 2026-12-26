//! The land around the playable world: what stops the car, and what it sees beyond.
//!
//! The playable world is a handful of flat rectangles (the runway, the lot and the
//! circuit's landscape). `distance` is a smooth signed distance out of their union, below
//! zero where the ground is flat and drivable. Everything outside is a height field made of
//! biomes, each a profile over that distance, so the same land wraps any drawn track.
//! Biomes hold parts of the perimeter by nearness to anchor lines and melt into each other.
//! One water level serves the sea, the lake and the canyon's river.
//!
//! The hills behind come from `Relief`: land pushed up and worn down again by the streams
//! it makes, so ridges connect, spurs run down between valleys and all of it drains to the
//! plain, the lake or the sea.

use crate::elevation::{lattice, value_noise};
use crate::tuning::smoothstep as ss;
use glam::DVec3;
use std::collections::{BTreeSet, HashMap};

/// Height of every water surface. Beaches start falling right at the flat ground's edge, so
/// the water shows from a car.
pub const WATER: f64 = -10.0;
/// Quads along each side of a leaf.
pub const QUADS: usize = 32;
/// Land this far below the water is never seen and is left out of the mesh.
const MURKY: f64 = 8.0;
/// How far the sea reaches beyond the playable world, and the land, whose peaks hide its end.
const REACH: f64 = 7000.0;
const LAND_REACH: f64 = 4300.0;
/// Ground within this distance outside the walls is solid.
const SOLID_BEYOND: f64 = 60.0;
const WALL_CELL: f64 = 16.0;
const WALL_BOTTOM: f64 = -60.0;
const WALL_TOP: f64 = 90.0;
/// No wall stands further out than this.
const WALL_MAX: f64 = 310.0;
/// Smaller leaves join up into tiles of this size, drawn and solid.
const TILE: f64 = 1024.0;
const SOLID_TILE: f64 = 512.0;
const ROOT: f64 = 4096.0;
/// Slopes facing away from every camera up to this height are left out.
const EYE_TOP: f64 = 400.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Area {
    pub x0: f64,
    pub z0: f64,
    pub x1: f64,
    pub z1: f64,
}

impl Area {
    fn distance(&self, x: f64, z: f64) -> f64 {
        let qx = (self.x0 - x).max(x - self.x1);
        let qz = (self.z0 - z).max(z - self.z1);
        qx.max(0.0).hypot(qz.max(0.0)) + qx.max(qz).min(0.0)
    }

    fn around(areas: &[Area]) -> Area {
        areas.iter().fold(areas[0], |b, a| Area { x0: b.x0.min(a.x0), z0: b.z0.min(a.z0), x1: b.x1.max(a.x1), z1: b.z1.max(a.z1) })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(usize)]
pub enum Biome {
    /// A wide beach running down into the open sea, with bays and islands.
    Coast,
    /// Grassy headlands that break off into the sea, with coves between and stacks offshore.
    SeaCliff,
    /// A rock bluff, foothills and an alpine range.
    Mountain,
    /// Dense woodland on a steep bank, with hills behind.
    Forest,
    /// A lake with a far shore.
    Lake,
    /// A river gorge in red rock, with layered mesas behind.
    Canyon,
}
pub const BIOMES: usize = 6;
pub type Weights = [f64; BIOMES];
const COAST: usize = Biome::Coast as usize;
const SEA_CLIFF: usize = Biome::SeaCliff as usize;
const MOUNTAIN: usize = Biome::Mountain as usize;
const FOREST: usize = Biome::Forest as usize;
const LAKE: usize = Biome::Lake as usize;
const CANYON: usize = Biome::Canyon as usize;

struct Anchor {
    biome: Biome,
    a: (f64, f64),
    b: (f64, f64),
}

pub struct Frontier {
    areas: Vec<Area>,
    anchors: Vec<Anchor>,
    /// Round islands: centre, radius and height.
    islands: [(f64, f64, f64, f64); 4],
    seed: u64,
    /// Of the gullies. Wide cells can't show the smallest.
    octaves: usize,
    /// The wall stands this far before a bluff, clear of the cells that begin to rise.
    stand_off: f64,
    relief: Relief,
}

fn turn(x: f64, z: f64) -> (f64, f64) {
    (0.8 * x + 0.6 * z, 0.8 * z - 0.6 * x)
}

fn fbm(x: f64, z: f64, size: f64, octaves: usize, seed: u64) -> f64 {
    let (mut sum, mut amp, mut s, mut total) = (0.0, 1.0, size, 0.0);
    let (mut x, mut z) = (x, z);
    for o in 0..octaves {
        sum += amp * value_noise(x, z, s, seed.wrapping_add(o as u64 * 7919));
        total += amp;
        amp *= 0.5;
        s *= 0.47;
        (x, z) = turn(x, z);
    }
    sum / total
}

/// Sharp crests: 0 in the valleys to 1 on the ridges.
fn ridged(x: f64, z: f64, size: f64, octaves: usize, seed: u64) -> f64 {
    let (mut sum, mut amp, mut s, mut total, mut carry) = (0.0, 1.0, size, 0.0, 1.0);
    let (mut x, mut z) = (x, z);
    for o in 0..octaves {
        let r = 1.0 - value_noise(x, z, s, seed.wrapping_add(o as u64 * 104_729)).abs();
        let r = r * r;
        sum += amp * r * carry;
        total += amp;
        carry = (r * 1.4).min(1.0);
        amp *= 0.5;
        s *= 0.46;
        (x, z) = turn(x, z);
    }
    sum / total
}

/// Hills worn by water, about -1 to 1: detail gathers on the heights and fades on slopes,
/// which leaves smooth valley floors between rough ridges.
fn eroded(x: f64, z: f64, size: f64, octaves: usize, seed: u64) -> f64 {
    let (mut sum, mut amp, mut gx, mut gz) = (0.0, 0.65, 0.0, 0.0);
    let (mut x, mut z) = (x / size, z / size);
    for o in 0..octaves {
        let seed = seed.wrapping_add(o as u64 * 15_485_863);
        let (ix, iz) = (x.floor(), z.floor());
        let (tx, tz) = (x - ix, z - iz);
        let (ix, iz) = (ix as i64, iz as i64);
        let (a, b, c, d) = (lattice(ix, iz, seed), lattice(ix + 1, iz, seed), lattice(ix, iz + 1, seed), lattice(ix + 1, iz + 1, seed));
        let ease = |t: f64| (t * t * t * (t * (t * 6.0 - 15.0) + 10.0), 30.0 * t * t * (t * (t - 2.0) + 1.0));
        let ((u, du), (v, dv)) = (ease(tx), ease(tz));
        let k = a - b - c + d;
        gx += du * (b - a + k * v);
        gz += dv * (c - a + k * u);
        sum += amp * (a + (b - a) * u + (c - a) * v + k * u * v) / (1.0 + 0.45 * (gx * gx + gz * gz));
        amp *= 0.5;
        (x, z) = turn(x * 2.0, z * 2.0);
    }
    sum
}

/// Layers of hard rock, which stand as cliffs, and soft rock between, which slopes back:
/// [top of the soft layer, top of the cliff above it].
fn strata(h: f64) -> f64 {
    const LAYERS: [(f64, f64); 9] = [(3.0, 15.0), (20.0, 27.0), (33.0, 55.0), (61.0, 68.0), (78.0, 104.0), (111.0, 121.0), (133.0, 167.0), (176.0, 186.0), (200.0, 240.0)];
    let mut from = 0.0;
    for (soft, top) in LAYERS {
        if h < top {
            // Most of the rise happens in the last third.
            let t = (h - from) / (top - from);
            let bend = 0.76;
            let low = (soft - from) / (top - from);
            return from + (top - from) * if t < bend { low * t / bend } else { low + (1.0 - low) * (t - bend) / (1.0 - bend) };
        }
        from = top;
    }
    h
}

/// Gullies down a slope (`gx`, `gz`), about `size` metres apart, with smaller ones branching
/// off: -1 in their beds to 1 on the ribs between. Every cell of a grid draws its own waves
/// across the slope and the nearest cells blend.
fn gullies(x: f64, z: f64, gx: f64, gz: f64, size: f64, octaves: usize, seed: u64) -> f64 {
    let (mut gx, mut gz) = (gx, gz);
    let (mut sum, mut amp, mut size, mut total) = (0.0, 1.0, size, 0.0);
    for o in 0..octaves {
        let len = gx.hypot(gz).max(1e-6);
        let (sx, sz) = (-gz / len, gx / len);
        let cell = size * 1.15;
        let (u, v) = (x / cell, z / cell);
        let (ix, iz) = (u.floor() as i64, v.floor() as i64);
        let (mut c, mut s) = (0.0, 0.0);
        let seed = seed.wrapping_add(o as u64 * 7919);
        for j in iz - 1..=iz + 1 {
            for i in ix - 1..=ix + 1 {
                let h = lattice(i, j, seed);
                let (px, pz) = (u - i as f64 - 0.5 - 0.45 * h, v - j as f64 - 0.5 - 0.45 * (h * 57.31).fract());
                let near = 1.0 - (px * px + pz * pz) / 1.9;
                if near > 0.0 {
                    let (sin, cos) = ((px * sx + pz * sz) * cell / size * std::f64::consts::TAU).sin_cos();
                    c += near * near * near * cos;
                    s += near * near * near * sin;
                }
            }
        }
        let m = c.hypot(s).max(0.2);
        (c, s) = (c / m, s / m);
        sum += amp * c;
        total += amp;
        gx -= sx * s * len * 1.1;
        gz -= sz * s * len * 1.1;
        amp *= 0.5;
        size *= 0.47;
    }
    sum / total
}

/// A height grid worn by running water. Each round finds where every cell drains, adds up
/// the land above it and lets that much water cut it down toward the cell below
/// (Braun and Willett's implicit stream power law), then lets slopes too steep for loose
/// rock slide. It settles on a coarse grid first.
#[derive(Default)]
struct Relief {
    x0: f64,
    z0: f64,
    x1: f64,
    z1: f64,
    cell: f64,
    nx: usize,
    nz: usize,
    h: Vec<f32>,
    /// Uplift over erodibility. Zero where the height is fixed.
    lift: Vec<f32>,
    /// Rows laid out and rounds run on this grid.
    row: usize,
    round: usize,
    before: Option<Box<Relief>>,
}

impl Relief {
    const COARSE: f64 = 120.0;
    const FINE: f64 = 40.0;
    /// The steepest slope that stands: 38 degrees.
    const SCREE: f32 = 0.78;

    fn new(b: Area) -> Relief {
        let out = LAND_REACH + 2.0 * Self::COARSE;
        let snap = |v: f64| (v / Self::COARSE).round() * Self::COARSE;
        let (x0, z0, x1, z1) = (snap(b.x0 - out), snap(b.z0 - out), snap(b.x1 + out), snap(b.z1 + out));
        Relief { x0, z0, x1, z1, ..Default::default() }.grid(Self::COARSE)
    }

    fn grid(self, cell: f64) -> Relief {
        let (x0, z0, x1, z1) = (self.x0, self.z0, self.x1, self.z1);
        let (nx, nz) = (((x1 - x0) / cell).round() as usize + 1, ((z1 - z0) / cell).round() as usize + 1);
        let before = (self.nx > 0).then(|| Box::new(self));
        Relief { x0, z0, x1, z1, cell, nx, nz, h: vec![0.0; nx * nz], lift: vec![0.0; nx * nz], row: 0, round: 0, before }
    }

    fn step(&mut self, f: &Frontier) -> bool {
        let rounds = if self.cell == Self::FINE { 9 } else { 26 };
        if self.row < self.nz {
            for j in self.row..(self.row + 8).min(self.nz) {
                self.lay_out(f, j);
            }
            self.row += 8;
        } else if self.round < rounds {
            self.wear();
            self.round += 1;
        } else if self.cell == Self::FINE {
            self.silt();
            return true;
        } else {
            *self = std::mem::take(self).grid(Self::FINE);
        }
        false
    }

    fn lay_out(&mut self, f: &Frontier, j: usize) {
        for i in 1..self.nx - 1 {
            let (x, z) = (self.x0 + i as f64 * self.cell, self.z0 + j as f64 * self.cell);
            if j == 0 || j == self.nz - 1 {
                continue;
            }
            if let Some(lift) = f.uplift(x, z) {
                let k = j * self.nx + i;
                self.lift[k] = lift as f32;
                let start = self.before.as_ref().map_or(40.0, |b| b.smooth(x, z).0);
                self.h[k] = (start + 0.12 * lift * (1.0 + fbm(x, z, 420.0, 3, f.seed ^ 0xEA))) as f32;
            }
        }
    }

    fn wear(&mut self) {
        use std::cmp::Reverse;
        let (nx, n) = (self.nx, self.h.len());
        let around: [(isize, f32); 8] = {
            let (w, s) = (nx as isize, std::f32::consts::SQRT_2);
            [(-1, 1.0), (1, 1.0), (-w, 1.0), (w, 1.0), (-w - 1, s), (-w + 1, s), (w - 1, s), (w + 1, s)]
        };
        let cell = self.cell as f32;
        // Flood in from the outlets, lowest first: every cell is met after the one it
        // drains to, and hollows spill where a lake in them would.
        let mut flood = std::collections::BinaryHeap::new();
        let mut order: Vec<u32> = Vec::with_capacity(n);
        let mut met = vec![false; n];
        let mut to = vec![u32::MAX; n];
        let mut level = self.h.clone();
        let key = |h: f32, k: usize| Reverse((((h.max(0.0) * 256.0) as u64) << 32) | k as u64);
        for k in 0..n {
            if self.lift[k] == 0.0 {
                met[k] = true;
            }
        }
        for k in 0..n {
            if self.lift[k] > 0.0 && around.iter().any(|a| self.lift[(k as isize + a.0) as usize] == 0.0) {
                flood.push(key(level[k], k));
                met[k] = true;
            }
        }
        let mut dry = self.lift.iter().map(|&l| l == 0.0).collect::<Vec<bool>>();
        while let Some(Reverse(top)) = flood.pop() {
            let k = (top & 0xFFFF_FFFF) as usize;
            let mut best = f32::NEG_INFINITY;
            for (by, far) in around {
                let m = (k as isize + by) as usize;
                if dry[m] {
                    // Chance picks between near equals, or streams would run in the
                    // grid's eight directions.
                    let luck = 1.0 + 0.6 * lattice(k as i64, by as i64, self.round as u64 / 3) as f32;
                    let fall = (level[k] - level[m]) / far * luck;
                    if fall > best {
                        best = fall;
                        to[k] = m as u32;
                    }
                } else if !met[m] {
                    met[m] = true;
                    level[m] = level[m].max(level[k]);
                    flood.push(key(level[m], m));
                }
            }
            dry[k] = true;
            order.push(k as u32);
        }
        let mut area = vec![1.0f32; n];
        for &k in order.iter().rev() {
            area[to[k as usize] as usize] += area[k as usize];
        }
        for &k in &order {
            let k = k as usize;
            let m = to[k] as usize;
            let far = if (k.abs_diff(m) == 1) || k.abs_diff(m) == nx { cell } else { cell * std::f32::consts::SQRT_2 };
            let bite = area[k].sqrt() * cell / far;
            let h = (self.h[k] + self.lift[k] + bite * self.h[m]) / (1.0 + bite);
            self.h[k] = h.min(self.h[m] + Self::SCREE * far);
        }
    }

    /// Fills the beds of the streams a little, which are one cell wide and jagged.
    fn silt(&mut self) {
        let old = self.h.clone();
        for k in (0..old.len()).filter(|&k| self.lift[k] > 0.0) {
            let near = (old[k - 1] + old[k + 1] + old[k - self.nx] + old[k + self.nx]) * 0.25;
            self.h[k] += 0.7 * (near - old[k]).max(0.0);
        }
    }

    /// Height and slope between the points, with a smooth curve that keeps ridges sharp.
    fn smooth(&self, x: f64, z: f64) -> (f64, f64, f64) {
        let (u, v) = ((x - self.x0) / self.cell, (z - self.z0) / self.cell);
        if u < 1.0 || v < 1.0 || u >= self.nx as f64 - 2.0 || v >= self.nz as f64 - 2.0 {
            return (0.0, 0.0, 0.0);
        }
        let (i, j) = (u as usize, v as usize);
        let weigh = |t: f64| {
            let (t2, t3) = (t * t, t * t * t);
            [-0.5 * t3 + t2 - 0.5 * t, 1.5 * t3 - 2.5 * t2 + 1.0, -1.5 * t3 + 2.0 * t2 + 0.5 * t, 0.5 * t3 - 0.5 * t2]
        };
        let lean = |t: f64| [-1.5 * t * t + 2.0 * t - 0.5, 4.5 * t * t - 5.0 * t, -4.5 * t * t + 4.0 * t + 0.5, 1.5 * t * t - t];
        let (tu, tv) = (u - i as f64, v - j as f64);
        let (wu, wv, lu, lv) = (weigh(tu), weigh(tv), lean(tu), lean(tv));
        let (mut h, mut gx, mut gz) = (0.0, 0.0, 0.0);
        for b in 0..4 {
            let row = &self.h[(j + b - 1) * self.nx + i - 1..][..4];
            let (mut across, mut along) = (0.0, 0.0);
            for a in 0..4 {
                across += wu[a] * row[a] as f64;
                along += lu[a] * row[a] as f64;
            }
            h += wv[b] * across;
            gx += wv[b] * along;
            gz += lv[b] * across;
        }
        (h.max(0.0), gx / self.cell, gz / self.cell)
    }

    /// Bent a little, so valleys don't follow the grid.
    fn height(&self, f: &Frontier, x: f64, z: f64, d: f64) -> (f64, f64, f64) {
        let s = f.seed;
        // Not at the front, where it would pull a hill down to the grass.
        let bend = ss(70.0, 500.0, d);
        let by = |size: f64, k: u64| value_noise(x, z, size, s ^ k);
        let across = 80.0 * by(640.0, 0xD8) + 34.0 * by(190.0, 0xEB) + 11.0 * by(61.0, 0xEC);
        let along = 80.0 * by(640.0, 0xD9) + 34.0 * by(190.0, 0xED) + 11.0 * by(61.0, 0xEE);
        self.smooth(x + bend * across, z + bend * along)
    }
}

impl Frontier {
    /// `areas` are the flat drivable rectangles: the runway first and the circuit's
    /// landscape last. `cell` is the finest spacing it will be drawn at.
    pub fn new(areas: &[Area], cell: f64, seed: u64) -> Frontier {
        assert!(!areas.is_empty());
        let r = areas[0];
        let t = areas[areas.len() - 1];
        let (tx, tz) = ((t.x0 + t.x1) * 0.5, (t.z0 + t.z1) * 0.5);
        let n = r.z0 - 350.0;
        let line = |biome, a, b| Anchor { biome, a, b };
        let anchors = vec![
            line(Biome::Coast, (r.x0 * 0.5, n), (r.x1 * 0.42, n)),
            line(Biome::SeaCliff, (r.x1 * 0.78, n), (r.x1 + 400.0, r.z0 - 200.0)),
            line(Biome::Mountain, (r.x1 + 500.0, r.z1 + 150.0), (t.x1 + 700.0, r.z1 + 500.0)),
            line(Biome::Mountain, (t.x1 + 700.0, r.z1 + 500.0), (t.x1 + 600.0, tz)),
            line(Biome::Forest, (t.x1 + 350.0, t.z1), (t.x1 + 100.0, t.z1 + 350.0)),
            line(Biome::Lake, (tx - 200.0, t.z1 + 350.0), (tx + 200.0, t.z1 + 350.0)),
            line(Biome::Forest, (t.x0 - 100.0, t.z1 + 350.0), (t.x0 - 350.0, t.z1)),
            line(Biome::Canyon, (t.x0 - 600.0, tz), (t.x0 - 700.0, r.z1 + 500.0)),
            line(Biome::Canyon, (t.x0 - 700.0, r.z1 + 500.0), (r.x0 - 500.0, r.z1 + 150.0)),
            line(Biome::SeaCliff, (r.x0 - 400.0, r.z0 - 200.0), (r.x0 * 0.84, n)),
        ];
        let islands = [
            (r.x1 * 0.21, r.z0 - 2300.0, 640.0, 165.0),
            (r.x0 * 0.45, r.z0 - 3000.0, 560.0, 125.0),
            (r.x0 * 0.08, r.z0 - 1350.0, 170.0, 38.0),
            (tx + 110.0, t.z1 + 400.0, 75.0, 13.0),
        ];
        Frontier { areas: areas.to_vec(), anchors, islands, seed, octaves: if cell < 16.0 { 3 } else { 2 }, stand_off: 5.0 + cell, relief: Relief::new(Area::around(areas)) }
    }

    /// Heights are ready once this has returned true. Each call does a little.
    pub fn erode(&mut self) -> bool {
        let mut relief = std::mem::take(&mut self.relief);
        let done = relief.step(self);
        self.relief = relief;
        done
    }

    /// With the heights ready.
    pub fn eroded(areas: &[Area], cell: f64, seed: u64) -> Frontier {
        let mut f = Frontier::new(areas, cell, seed);
        while !f.erode() {}
        f
    }

    /// How fast the land rises here against how fast water cuts it, or None where water
    /// leaves the hills: the plain, the lake and the sea.
    fn uplift(&self, x: f64, z: f64) -> Option<f64> {
        let d = self.distance(x, z);
        if !(95.0..LAND_REACH).contains(&d) {
            return None;
        }
        let w = self.shares(x, z, d);
        let far_shore = self.far_shore(x, z);
        if w[COAST] + w[SEA_CLIFF] > 0.5 || (w[LAKE] > 0.42 && d < far_shore) || (w[CANYON] > 0.5 && d < 135.0) {
            return None;
        }
        // Harder and softer rock.
        let hard = 1.0 + 0.3 * value_noise(x, z, 1400.0, self.seed ^ 0xE1) + 0.35 * value_noise(x, z, 310.0, self.seed ^ 0xEF);
        let mountain = 85.0 + 330.0 * ss(180.0, 1500.0, d);
        let forest = 26.0 + 50.0 * ss(500.0, 2200.0, d);
        let lake = 28.0 + 60.0 * ss(0.0, 1500.0, d - far_shore);
        Some(hard * (w[MOUNTAIN] * mountain + w[FOREST] * forest + w[LAKE] * lake + w[CANYON] * 46.0 + (w[COAST] + w[SEA_CLIFF]) * 20.0))
    }

    /// Metres outside the playable world, below zero in it. The whole of every area is at
    /// least 10 m inside.
    pub fn distance(&self, x: f64, z: f64) -> f64 {
        const K: f64 = 200.0;
        let mut d = f64::INFINITY;
        for a in &self.areas {
            let e = a.distance(x, z);
            // Smooth minimum, only ever smaller than the true one: corners fill in.
            d = if d.is_finite() {
                let h = (K - (d - e).abs()).max(0.0) / K;
                d.min(e) - h * h * K * 0.25
            } else {
                e
            };
        }
        d - 17.0 + 4.0 * value_noise(x, z, 210.0, self.seed ^ 0xA1) + 3.0 * value_noise(x, z, 75.0, self.seed ^ 0xA2)
    }

    /// Shares of the biomes here, adding up to 1.
    pub fn weights(&self, x: f64, z: f64) -> Weights {
        self.shares(x, z, self.distance(x, z))
    }

    fn shares(&self, x: f64, z: f64, d: f64) -> Weights {
        let wx = x + 130.0 * value_noise(x, z, 520.0, self.seed ^ 0xB1) + 40.0 * value_noise(x, z, 130.0, self.seed ^ 0xB3);
        let wz = z + 130.0 * value_noise(x, z, 520.0, self.seed ^ 0xB2) + 40.0 * value_noise(x, z, 130.0, self.seed ^ 0xB4);
        let mut near = [f64::INFINITY; BIOMES];
        let mut least = f64::INFINITY;
        for l in &self.anchors {
            let (vx, vz) = (l.b.0 - l.a.0, l.b.1 - l.a.1);
            let u = (((wx - l.a.0) * vx + (wz - l.a.1) * vz) / (vx * vx + vz * vz)).clamp(0.0, 1.0);
            let d = (wx - l.a.0 - vx * u).hypot(wz - l.a.1 - vz * u);
            let slot = &mut near[l.biome as usize];
            *slot = slot.min(d);
            least = least.min(d);
        }
        // Close by, one place gives way to the next in a few car lengths. Ranges and seas
        // take their time.
        let width = 45.0 + 0.2 * d.max(0.0);
        let mut w = near.map(|d| (-(d - least) / width).exp());
        let sum: f64 = w.iter().sum();
        w.iter_mut().for_each(|v| *v /= sum);
        w
    }

    pub fn height(&self, x: f64, z: f64) -> f64 {
        let d = self.distance(x, z);
        if d <= 0.0 { 0.0 } else { self.land(x, z, d, &self.shares(x, z, d)) }
    }

    /// Where the invisible wall stands here, as a `distance`: in deep water, or just before the
    /// foot of a bluff, so a fast car is stopped on even ground and the rock can't throw it.
    pub fn wall_at(&self, x: f64, z: f64) -> f64 {
        self.wall(x, z, &self.weights(x, z))
    }

    fn wall(&self, x: f64, z: f64, w: &Weights) -> f64 {
        let bluff = self.bluff(x, z) - self.stand_off;
        // Far enough out in the water that a car sinks, and is fetched, before it gets there.
        let at = [self.shore(x, z) + 90.0, self.brink(x, z) + 140.0, bluff, bluff, self.bank(x, z) + 90.0, self.rim(x, z) + 34.0];
        let out: f64 = w.iter().zip(at).map(|(w, d)| w * d).sum();
        // It keeps to the bluff until that has run out.
        out + (bluff - out) * ss(0.02, 0.12, w[MOUNTAIN] + w[FOREST])
    }

    /// Where the sea begins, as a `distance`: bays and points.
    fn shore(&self, x: f64, z: f64) -> f64 {
        138.0 + 48.0 * value_noise(x, z, 640.0, self.seed ^ 0xD1) + 14.0 * value_noise(x, z, 170.0, self.seed ^ 0xD2) + 2.5 * value_noise(x, z, 34.0, self.seed ^ 0xE2)
    }

    /// Where the lake begins: points, inlets and an uneven edge.
    fn bank(&self, x: f64, z: f64) -> f64 {
        98.0 + 30.0 * value_noise(x, z, 230.0, self.seed ^ 0xD3) + 15.0 * value_noise(x, z, 92.0, self.seed ^ 0xD4) + 5.0 * value_noise(x, z, 37.0, self.seed ^ 0xE3)
    }

    fn far_shore(&self, x: f64, z: f64) -> f64 {
        660.0 + 170.0 * value_noise(x, z, 520.0, self.seed ^ 0xDB) + 60.0 * value_noise(x, z, 170.0, self.seed ^ 0xE4)
    }

    /// The sea cliffs' edge: far out on a headland, close in at the back of a cove.
    fn brink(&self, x: f64, z: f64) -> f64 {
        94.0 + 60.0 * self.headland(x, z) + 7.0 * value_noise(x, z, 55.0, self.seed ^ 0xC4)
    }

    /// 1 on a headland, -1 in a bay. They take turns along the coast, so a driver always
    /// has the cliffs across the next bay ahead.
    fn headland(&self, x: f64, z: f64) -> f64 {
        let along = (x + 0.5 * z) / 74.0 + 1.5 + 1.5 * value_noise(x, z, 330.0, self.seed ^ 0xD5);
        let n = along.sin() - 0.25 + 0.35 * value_noise(x, z, 110.0, self.seed ^ 0xF3);
        (1.35 * n).clamp(-1.0, 1.0)
    }

    /// The foot of the bluff under the mountains and the forest.
    fn bluff(&self, x: f64, z: f64) -> f64 {
        76.0 + 13.0 * value_noise(x, z, 120.0, self.seed ^ 0xD6) + 4.0 * value_noise(x, z, 38.0, self.seed ^ 0xD7)
    }

    /// The near edge of the gorge.
    fn rim(&self, x: f64, z: f64) -> f64 {
        42.0 + 16.0 * value_noise(x, z, 130.0, self.seed ^ 0xCA) + 5.0 * value_noise(x, z, 40.0, self.seed ^ 0xCD)
    }

    fn land(&self, x: f64, z: f64, d: f64, w: &Weights) -> f64 {
        let up = w[MOUNTAIN] + w[FOREST];
        // The last sliver of a range would only be a ramp on its neighbour.
        let kept = ss(0.02, 0.12, up);
        // Likewise the last few hundredths of anything, which would leave ledges in open ground.
        let own: [f64; BIOMES] = std::array::from_fn(|k| (w[k] * if k == MOUNTAIN || k == FOREST { kept } else { 1.0 } - 0.05).max(0.0));
        let sum: f64 = own.iter().sum();
        let mut h = 0.0;
        for (k, &share) in own.iter().enumerate() {
            if share > 0.0 {
                h += share / sum * self.profile(k, x, z, d);
            }
        }
        h += (1.0 - 0.7 * (w[COAST] + w[SEA_CLIFF] + w[LAKE])) * self.roll(x, z, d);
        // Where a mountain gives way to water there would be a ramp between them, all the way
        // out. Break it into a cliff that falls straight in.
        let cut = ss(0.0, 0.06, w[MOUNTAIN] * (1.0 - up)) * (1.0 - ss(0.25, 0.55, w[SEA_CLIFF])) * ss(0.0, 8.0, d - self.bluff(x, z)) * (1.0 - ss(180.0, 420.0, d));
        if cut > 0.0 && (-13.0..11.0).contains(&h) {
            h += cut * (-13.0 + 24.0 * ss(-3.5, 2.5, h) - h);
        }
        h
    }

    fn profile(&self, biome: usize, x: f64, z: f64, d: f64) -> f64 {
        let s = self.seed;
        let rough = value_noise(x, z, 42.0, s ^ 0xC1);
        let island = |k: usize| {
            let (cx, cz, r, top) = self.islands[k];
            let q = (x - cx).hypot(z - cz) / r;
            if q > 1.4 {
                return 0.0;
            }
            let q = q + 0.3 * fbm(x, z, r * 0.45, 3, s ^ 0xC2);
            // Straight out of the sea, then up to a rough top.
            (0.25 * (1.0 - ss(0.82, 0.95, q)) + 0.75 * (1.0 - ss(0.0, 0.88, q)) * (0.7 + 0.45 * ridged(x, z, r * 0.4, 3, s ^ 0xC3))) * (top - WATER)
        };
        match biome {
            COAST => {
                self.beach(x, z, d, self.shore(x, z)) + 0.3 * rough * ss(4.0, 30.0, d) + (0..3).map(island).sum::<f64>()
            }
            SEA_CLIFF => {
                let brink = self.brink(x, z);
                let head = ss(-0.1, 0.9, self.headland(x, z));
                // A headland climbs only far out, past the line of sight along the coast.
                let top = 19.0 * ss(brink * 0.35, brink * 0.97, d) + 2.0 * rough * ss(10.0, 50.0, d) + 4.5 * (ridged(x, z, 34.0, 3, s ^ 0xEA) - 0.4) * ss(brink * 0.6, brink * 0.95, d);
                // Gullies cut the face. Fallen rock lies along its foot, then a shelf cut by waves.
                let past = d - brink + 5.0 * value_noise(x, z, 21.0, s ^ 0xE5);
                let foot = 1.6 * value_noise(x, z, 13.0, s ^ 0xE6);
                let face = 0.84 * ss(0.0, 9.0, past) + 0.16 * ss(9.0, 34.0, past);
                let sea = WATER - 3.2 + foot * ss(6.0, 12.0, past) - 11.0 * ss(26.0, 90.0, past);
                let cliff = top + (sea - top) * face;
                // In a bay the turf gives out on a bank of stones, which runs on into the water.
                let bank = d - brink + 2.0 + 3.0 * value_noise(x, z, 24.0, s ^ 0xE7);
                let turf = -5.4 * ss(0.0, 1.0, d / (brink - 2.0)) + 0.3 * rough * ss(10.0, 50.0, d);
                let stones = (0.19 * bank.max(0.0) + 0.45 * value_noise(x, z, 11.0, s ^ 0xE9) * ss(0.0, 8.0, bank)).min(7.4 + 0.03 * bank.max(0.0));
                let cove = turf - stones - 9.0 * ss(55.0, 130.0, bank);
                cove + (cliff - cove) * head
            }
            MOUNTAIN => self.bank_up(x, z, d, 22.0) + self.hills(x, z, d) * ss(0.0, 35.0, d - self.bluff(x, z)),
            FOREST => self.woods(x, z, d),
            LAKE => {
                let bank = self.bank(x, z);
                let u = d / bank;
                // It levels out toward the water, so the stones along it show from the grass.
                let shore = WATER * (0.6 * ss(0.0, 1.0, u) + 0.4 * u.min(1.0).powf(1.3)) + 0.4 * rough * ss(0.0, 0.3, u) * (1.0 - ss(0.6, 0.95, u));
                let bed = shore - 3.0 * ss(bank, bank + 34.0, d) - 9.0 * ss(bank + 25.0, bank + 130.0, d);
                let over = d - self.far_shore(x, z);
                bed + 23.0 * ss(-95.0, 25.0, over) + self.hills(x, z, d) * ss(-40.0, 60.0, over) + island(3)
            }
            _ => {
                // The river swings between its walls: it undercuts the outside of each bend
                // and leaves a bar on the inside.
                let swing = value_noise(x, z, 210.0, s ^ 0xCA) * 1.25;
                let rim = self.rim(x, z);
                let bar = ss(0.1, 0.8, swing);
                let width = 9.0 + 26.0 * bar;
                let gorge = (WATER - 5.5) * ss(rim, rim + width, d);
                // Past the river the rock climbs in layers cut by side canyons, up to a
                // cap that wears into mesas.
                let over = d - rim - 60.0 - 10.0 * bar - 9.0 * value_noise(x, z, 60.0, s ^ 0xCB);
                let cap = 66.0 + 52.0 * ss(0.0, 0.12, value_noise(x, z, 760.0, s ^ 0xCC)) + 58.0 * ss(0.18, 0.3, fbm(x, z, 1100.0, 2, s ^ 0xDC)) + 110.0 * ss(1600.0, 3800.0, d);
                let (worn, gx, gz) = self.relief.height(self, x, z, d);
                let side = 7.0 * ss(0.15, 0.7, gx.hypot(gz)) * gullies(x, z, gx, gz, 62.0, 2, s ^ 0xF1);
                let rise = 15.0 * ss(0.0, 26.0, over) + (worn + side * ss(5.0, 40.0, worn)) * ss(-5.0, 40.0, over);
                let raw = cap - (cap - rise).max(0.0) + 0.04 * (rise - cap).clamp(0.0, 200.0);
                let raw = raw + 5.0 * value_noise(x, z, 47.0, s ^ 0xDD) * ss(8.0, 50.0, over) * ss(0.0, 14.0, cap - raw);
                gorge + 13.0 * ss(0.0, 9.0, over) + strata(raw.max(0.0)) + self.grain(x, z, 16.0) * 1.2 * ss(0.0, 40.0, over)
            }
        }
    }

    /// Down over the back of the beach to the berm the waves have thrown up, down the wash
    /// slope into the water at 8 degrees, and out over a bar to the deep.
    fn beach(&self, x: f64, z: f64, d: f64, shore: f64) -> f64 {
        let berm = shore - 33.0;
        let crest = -5.4;
        if d < berm {
            let u = (d / berm).max(0.0);
            return (crest - 0.7) * u.powf(1.2) + 0.7 * ss(0.8, 1.0, u);
        }
        let past = d - berm;
        let cusps = 0.35 * value_noise(x, z, 19.0, self.seed ^ 0xE7);
        let wash = crest - 0.145 * (past * past / (past + 5.0)) + cusps * ss(0.0, 12.0, past) * (1.0 - ss(28.0, 45.0, past));
        let shelf = WATER - 2.6 - 0.018 * past + 0.7 * (-((past - 95.0) / 18.0).powi(2)).exp() - 9.0 * ss(140.0, 330.0, past);
        wash.max(shelf)
    }

    /// The worn hills, with the detail a finer pass would have left: gullies and ribs on the
    /// slopes, broken rock toward the tops, little on valley floors.
    fn hills(&self, x: f64, z: f64, d: f64) -> f64 {
        let (base, gx, gz) = self.relief.height(self, x, z, d);
        let slope = gx.hypot(gz);
        let cut = (9.0 + 5.0 * value_noise(x, z, 330.0, self.seed ^ 0xF2)) * ss(0.12, 0.75, slope) * (1.0 - ss(1.2, 2.2, slope)) * ss(0.0, 45.0, base) * gullies(x, z, gx, gz, 74.0, self.octaves, self.seed ^ 0xF0);
        base + cut + ss(80.0, 260.0, d) * (1.0 + 0.045 * base.min(500.0)) * eroded(x, z, 120.0, self.octaves + 1, self.seed ^ 0xDA)
    }

    /// Hills under soil, at 15 to 30 degrees, with a rare outcrop.
    fn woods(&self, x: f64, z: f64, d: f64) -> f64 {
        let past = d - self.bluff(x, z);
        if past <= 0.0 {
            return 0.0;
        }
        let s = self.seed;
        let (base, gx, gz) = self.relief.height(self, x, z, d);
        let shape = value_noise(x, z, 150.0, s ^ 0xF4);
        // The first rise, then the worn hills behind it, eased to what soil can hold.
        let top = 27.0 + 13.0 * shape;
        let climb = 0.5 * past * past / (past + 14.0);
        let first = top * (1.0 - (-climb / top).exp());
        let folds = 3.0 * gullies(x, z, gx, gz, 90.0, 1, s ^ 0xF0) * ss(0.1, 0.5, gx.hypot(gz)) + 2.2 * value_noise(x, z, 48.0, s ^ 0xDF) + 0.5 * self.grain(x, z, 17.0);
        let rock = 6.0 * ss(0.5, 0.62, value_noise(x, z, 64.0, s ^ 0xF5));
        first + 0.68 * base * ss(20.0, 170.0, past) + (folds + rock) * ss(4.0, 45.0, past)
    }

    /// Slow swells in the open ground, too long to throw a car at 60 m/s.
    fn roll(&self, x: f64, z: f64, d: f64) -> f64 {
        let s = self.seed;
        ss(0.0, 95.0, d) * (1.0 - ss(130.0, 240.0, d)) * (2.8 * value_noise(x, z, 230.0, s ^ 0xF6) + 1.5 * value_noise(x, z, 112.0, s ^ 0xF7))
    }

    fn grain(&self, x: f64, z: f64, size: f64) -> f64 {
        value_noise(x, z, size, self.seed ^ 0xE8)
    }

    /// Level grass to the foot of a bluff, scree at 35 degrees in fans, and the bluff. A fast
    /// car stays on its wheels at an upright wall only where the ground before it is level.
    fn bank_up(&self, x: f64, z: f64, d: f64, rise: f64) -> f64 {
        let foot = self.bluff(x, z);
        let rise = rise * (1.0 + 0.2 * value_noise(x, z, 90.0, self.seed ^ 0xDF));
        let past = d - foot;
        let fan = 5.0 + 4.0 * value_noise(x, z, 46.0, self.seed ^ 0xE9);
        let scree = (0.7 * past).clamp(0.0, fan);
        let ribs = 3.0 * self.grain(x, z, 23.0) + 1.8 * self.grain(x, z, 9.0);
        let face = ss(0.0, 9.0, past - fan / 0.7 + ribs);
        scree + (rise - fan) * face
    }
}

/// A square of the world with `QUADS` cells a side.
#[derive(Clone, Copy, Debug)]
struct Leaf {
    x: f64,
    z: f64,
    size: f64,
}

/// One drawn piece of the land or water. `shares` are biome shares other than grass:
/// [sand, red rock, alpine, forest]; `uv` is [distance, height of the water above].
#[derive(Default)]
pub struct Tile {
    pub verts: Vec<DVec3>,
    pub normals: Vec<DVec3>,
    pub shares: Vec<[f64; 4]>,
    pub uv: Vec<[f64; 2]>,
    /// Wound normal up.
    pub tris: Vec<u32>,
}

impl Tile {
    fn append(&mut self, t: Tile) {
        let base = self.verts.len() as u32;
        self.verts.extend(t.verts);
        self.normals.extend(t.normals);
        self.shares.extend(t.shares);
        self.uv.extend(t.uv);
        self.tris.extend(t.tris.iter().map(|k| k + base));
    }
}

/// The meshes, built a leaf at a time.
pub struct FrontierBuild {
    pub land: Vec<Tile>,
    pub water: Vec<Tile>,
    /// Flat drivable ground outside the cut-outs, as rectangles at height 0.
    pub flat: Vec<Area>,
    /// The same ground as triangles wound normal up, three points each. They share every
    /// edge with each other and with the land, so no pinhole shows between them.
    pub meadow: Vec<DVec3>,
    /// The solid ground in pieces, likewise.
    pub solid: Vec<Vec<DVec3>>,
    /// The invisible walls, likewise.
    pub walls: Vec<DVec3>,
    cuts: Vec<Area>,
    cell: f64,
    bounds: Area,
    /// Squares still to be split into leaves, last first.
    split: Vec<Leaf>,
    leaves: Vec<Leaf>,
    at: usize,
    row: usize,
    /// The wall field along the last row.
    field: Vec<f64>,
    /// Which tile the last land and solid pieces belong to.
    last: [Option<(i64, i64)>; 2],
    pools: Vec<Pool>,
    poured: usize,
    /// The pools' corners: z by x, and x by z.
    shore: [HashMap<i32, BTreeSet<i32>>; 2],
    /// The water tile of each square of the world.
    basin: HashMap<(i32, i32), usize>,
}

impl FrontierBuild {
    /// `cell` is the finest spacing, used on cliffs beside the playable world: 8 m, or 16
    /// for phones and the web. `cuts` are drawn by someone else and left out of `flat`.
    pub fn new(f: &Frontier, cuts: &[Area], cell: f64) -> FrontierBuild {
        let b = Area::around(&f.areas);
        let mut split = Vec::new();
        for j in ((b.z0 - REACH) / ROOT).floor() as i64..((b.z1 + REACH) / ROOT).ceil() as i64 {
            for i in ((b.x0 - REACH) / ROOT).floor() as i64..((b.x1 + REACH) / ROOT).ceil() as i64 {
                split.push(Leaf { x: i as f64 * ROOT, z: j as f64 * ROOT, size: ROOT });
            }
        }
        split.reverse();
        FrontierBuild { land: vec![], water: vec![], flat: vec![], meadow: vec![], solid: vec![], walls: vec![], cuts: cuts.to_vec(), cell, bounds: b, split, leaves: vec![], at: 0, row: 0, field: vec![], last: [None; 2], pools: vec![], poured: 0, shore: Default::default(), basin: HashMap::new() }
    }

    pub fn progress(&self) -> f64 {
        if !self.split.is_empty() {
            return 0.0;
        }
        self.at as f64 / (self.leaves.len() + 1) as f64
    }

    /// Builds a little more; true once everything is done.
    pub fn step(&mut self, f: &Frontier) -> bool {
        if let Some(l) = self.split.pop() {
            match self.parts(f, l) {
                Some(parts) => self.split.extend(parts.into_iter().rev()),
                None => self.leaves.push(l),
            }
            return false;
        }
        if self.at < self.leaves.len() {
            let l = self.leaves[self.at];
            let piece = self.leaf(f, l);
            self.take(l, piece);
            self.at += 1;
            return false;
        }
        if self.poured < self.pools.len() {
            self.pour();
            return false;
        }
        self.wall_row(f)
    }

    /// The same build on several threads.
    pub fn finish_with_workers(&mut self, f: &Frontier, workers: usize) {
        let workers = workers.max(1);
        let this = &*self;
        // Last first, like the list they come from.
        let todo: Vec<Leaf> = self.split.iter().rev().copied().collect();
        let split = deal(&todo, workers, |&l| {
            let (mut stack, mut out) = (vec![l], Vec::new());
            while let Some(l) = stack.pop() {
                match this.parts(f, l) {
                    Some(parts) => stack.extend(parts.into_iter().rev()),
                    None => out.push(l),
                }
            }
            out
        });
        self.split.clear();
        self.leaves.extend(split.into_iter().flatten());
        let todo = self.leaves[self.at..].to_vec();
        let this = &*self;
        let pieces = deal(&todo, workers, |&l| this.leaf(f, l));
        for (l, piece) in todo.into_iter().zip(pieces) {
            self.take(l, piece);
        }
        self.at = self.leaves.len();
        while self.poured < self.pools.len() {
            self.pour();
        }
        while !self.wall_row(f) {}
    }

    /// Makes triangles of some more pools, with a point wherever a neighbour has a corner.
    fn pour(&mut self) {
        const TILE: i32 = 2048;
        let to = (self.poured + 200).min(self.pools.len());
        for p in &self.pools[self.poured..to] {
            let key = ((p.x + p.size / 2).div_euclid(TILE), (p.z + p.size / 2).div_euclid(TILE));
            let next = self.water.len();
            let id = *self.basin.entry(key).or_insert(next);
            if id == next {
                self.water.push(Tile::default());
            }
            let t = &mut self.water[id];
            let base = t.verts.len() as u32;
            let mut add = |x: i32, z: i32, u: f64, v: f64| {
                let c = &p.corners;
                let mix = |get: &dyn Fn(usize) -> f64| (get(0) * (1.0 - v) + get(1) * v) * (1.0 - u) + (get(3) * (1.0 - v) + get(2) * v) * u;
                t.verts.push(DVec3::new(x as f64, WATER, z as f64));
                t.normals.push(DVec3::Y);
                t.shares.push(std::array::from_fn(|n| mix(&|k| c[k].0[n])));
                t.uv.push(std::array::from_fn(|n| mix(&|k| c[k].1[n])));
            };
            let far = p.size;
            let part = |k: i32| k as f64 / far as f64;
            let mut round = Vec::new();
            let inner = |set: &BTreeSet<i32>, from: i32| set.range(from + 1..from + far).map(|v| v - from).collect::<Vec<i32>>();
            let (down, across) = (&self.shore[0], &self.shore[1]);
            round.push((0, 0));
            round.extend(inner(&down[&p.x], p.z).into_iter().map(|k| (0, k)));
            round.push((0, far));
            round.extend(inner(&across[&(p.z + far)], p.x).into_iter().map(|k| (k, far)));
            round.push((far, far));
            round.extend(inner(&down[&(p.x + far)], p.z).into_iter().rev().map(|k| (far, k)));
            round.push((far, 0));
            round.extend(inner(&across[&p.z], p.x).into_iter().rev().map(|k| (k, 0)));
            for &(i, j) in &round {
                add(p.x + i, p.z + j, part(i), part(j));
            }
            let n = round.len() as u32;
            if n == 4 {
                t.tris.extend([0, 1, 2, 0, 2, 3].map(|k| base + k));
            } else {
                add(p.x + far / 2, p.z + far / 2, 0.5, 0.5);
                t.tris.extend((0..n).flat_map(|k| [base + n, base + k, base + (k + 1) % n]));
            }
        }
        self.poured = to;
        if to == self.pools.len() {
            self.pools = vec![];
            self.poured = 0;
            self.shore = Default::default();
        }
    }

    /// The four quarters of a square that needs finer cells.
    fn parts(&self, f: &Frontier, l: Leaf) -> Option<[Leaf; 4]> {
        let half = l.size * 0.5;
        let d = f.distance(l.x + half, l.z + half);
        let reach = half * std::f64::consts::SQRT_2 + 20.0;
        let flat = d + reach < 0.0 || d - reach > REACH;
        if flat || half < self.cell * QUADS as f64 {
            return None;
        }
        let step = l.size / QUADS as f64;
        // Even spacing where a car can go, whatever the shape.
        let near = step > 16.0 && d - reach < WALL_MAX;
        let away = (d - reach).max(0.0) + 60.0;
        // No cell smaller than about a degree across.
        let fine = step * 0.5 < away * 0.005 * (self.cell + 4.0) && step * 0.5 >= 8.0;
        let fine = fine || (step * 0.5 < 8.0 && away > 120.0);
        (near || !fine && self.rough(f, l, step, away))
            .then(|| [(0.0, 0.0), (half, 0.0), (0.0, half), (half, half)].map(|(i, j)| Leaf { x: l.x + i, z: l.z + j, size: half }))
    }

    /// Would cells of this size visibly miss the shape of the land from `away` metres?
    fn rough(&self, f: &Frontier, l: Leaf, step: f64, away: f64) -> bool {
        const PROBES: usize = 6;
        let limit = (away * (0.003 + 0.0008 * self.cell)).max(if step <= 8.0 { 0.9 } else { 0.0 });
        let seen = |x: f64, z: f64| {
            let d = f.distance(x, z);
            if d <= 0.0 {
                0.0
            } else if d > LAND_REACH {
                WATER - MURKY
            } else {
                f.land(x, z, d, &f.shares(x, z, d)).max(WATER - MURKY)
            }
        };
        (0..PROBES * PROBES).any(|k| {
            let cell = |v: usize| ((v * 2 + 1) * QUADS / (PROBES * 2)) as f64 * step;
            let (x, z) = (l.x + cell(k % PROBES), l.z + cell(k / PROBES));
            let mid = seen(x + step * 0.5, z + step * 0.5);
            let (a, b) = (seen(x, z) + seen(x + step, z + step), seen(x + step, z) + seen(x, z + step));
            (mid - a * 0.5).abs().min((mid - b * 0.5).abs()) > limit
        })
    }

    fn take(&mut self, l: Leaf, p: Piece) {
        let last = &mut self.last;
        let mut joins = |slot: usize| {
            let size = if slot == 1 { SOLID_TILE } else { TILE };
            let key = (l.size < size).then(|| ((l.x / size).floor() as i64, (l.z / size).floor() as i64));
            std::mem::replace(&mut last[slot], key) == key && key.is_some()
        };
        if !p.land.tris.is_empty() {
            if joins(0) { self.land.last_mut().unwrap().append(p.land) } else { self.land.push(p.land) }
        }
        for pool in &p.pools {
            let (x, z, far) = (pool.x, pool.z, pool.size);
            for (x, z) in [(x, z), (x, z + far), (x + far, z + far), (x + far, z)] {
                self.shore[0].entry(x).or_default().insert(z);
                self.shore[1].entry(z).or_default().insert(x);
            }
        }
        self.pools.extend(p.pools);
        if !p.solid.is_empty() {
            if joins(1) { self.solid.last_mut().unwrap().extend(p.solid) } else { self.solid.push(p.solid) }
        }
        self.flat.extend(p.flat);
        self.meadow.extend(p.meadow);
    }

    /// The spacing of the leaf that owns a point, for matching edges.
    fn step_at(&self, x: f64, z: f64) -> Option<f64> {
        self.leaves.iter().find(|l| x >= l.x && x < l.x + l.size && z >= l.z && z < l.z + l.size).map(|l| l.size / QUADS as f64)
    }

    /// Can no camera over the playable world see the front of this triangle?
    fn hidden(&self, t: [DVec3; 3]) -> bool {
        let n = (t[1] - t[0]).cross(t[2] - t[0]);
        let b = &self.bounds;
        let toward = |n: f64, lo: f64, hi: f64| (n * lo).max(n * hi);
        toward(n.x, b.x0 - WALL_MAX - t[0].x, b.x1 + WALL_MAX - t[0].x) + toward(n.z, b.z0 - WALL_MAX - t[0].z, b.z1 + WALL_MAX - t[0].z) + n.y * (EYE_TOP - t[0].y) < 0.0
    }

    fn leaf(&self, f: &Frontier, l: Leaf) -> Piece {
        const N: usize = QUADS + 3;
        let step = l.size / QUADS as f64;
        let mut out = Piece::default();
        let mut d = vec![0.0; N * N];
        let mut w = vec![[0.0; BIOMES]; N * N];
        let mut h = vec![0.0; N * N];
        // One extra row all round, so normals agree across leaves.
        for j in 0..N {
            for i in 0..N {
                let (x, z) = (l.x + (i as f64 - 1.0) * step, l.z + (j as f64 - 1.0) * step);
                let k = j * N + i;
                d[k] = f.distance(x, z);
                if d[k] > 0.0 {
                    w[k] = f.shares(x, z, d[k]);
                    h[k] = f.land(x, z, d[k], &w[k]);
                }
            }
        }
        let mut normals: Vec<DVec3> = (0..N * N).map(|k| {
            let (i, j) = (k % N, k / N);
            if i == 0 || j == 0 || i == N - 1 || j == N - 1 {
                return DVec3::Y;
            }
            DVec3::new(h[k - 1] - h[k + 1], 2.0 * step, h[k - N] - h[k + N]).normalize()
        }).collect();
        let at = |i: usize, j: usize| (j + 1) * N + i + 1;
        let point = |k: usize| DVec3::new(l.x + ((k % N) as f64 - 1.0) * step, h[k], l.z + ((k / N) as f64 - 1.0) * step);
        // Beside a coarser leaf, use only the points it has, so no crack opens.
        let mut own: Vec<usize> = (0..N * N).collect();
        for (fixed, along_x) in [(0, true), (QUADS, true), (0, false), (QUADS, false)] {
            let nudge = if fixed == 0 { -0.01 } else { l.size + 0.01 };
            let mid = l.size * 0.5;
            let probe = if along_x { (l.x + mid, l.z + nudge) } else { (l.x + nudge, l.z + mid) };
            let Some(coarse) = self.step_at(probe.0, probe.1) else { continue };
            let ratio = (coarse / step).round() as usize;
            if ratio < 2 {
                continue;
            }
            debug_assert!(ratio <= QUADS);
            for v in 0..=QUADS {
                let pick = |v| if along_x { at(v, fixed) } else { at(fixed, v) };
                let to = pick(v / ratio * ratio);
                if to != pick(v) {
                    own[pick(v)] = to;
                } else {
                    let p = point(to);
                    let tall = |x: f64, z: f64| f.height(p.x + x, p.z + z);
                    normals[to] = DVec3::new(tall(-coarse, 0.0) - tall(coarse, 0.0), 2.0 * coarse, tall(0.0, -coarse) - tall(0.0, coarse)).normalize();
                }
            }
        }
        let corners = |i: usize, j: usize, size: usize| [at(i, j), at(i + size, j), at(i, j + size), at(i + size, j + size)].map(|k| own[k]);
        let every = |i: usize, j: usize, size: usize, is: &dyn Fn(usize) -> bool| (j..=j + size).all(|b| (i..=i + size).all(|a| is(own[at(a, b)])));

        let flat = |k: usize| d[k] <= 0.0;
        let clear = |i: usize, j: usize, size: usize| {
            let r = Area { x0: l.x + i as f64 * step, z0: l.z + j as f64 * step, x1: l.x + (i + size) as f64 * step, z1: l.z + (j + size) as f64 * step };
            size == 1 || !self.cuts.iter().any(|c| c.x0 < r.x1 && c.x1 > r.x0 && c.z0 < r.z1 && c.z1 > r.z0)
        };
        for (i, j, size) in blocks(|i, j, size| every(i, j, size, &flat) && clear(i, j, size)) {
            let tris = fan(i, j, size, &at, &own);
            out.solid.extend(tris.iter().map(|&k| point(k)));
            let whole = Area { x0: l.x + i as f64 * step, z0: l.z + j as f64 * step, x1: l.x + (i + size) as f64 * step, z1: l.z + (j + size) as f64 * step };
            if size == 1 && self.cuts.iter().any(|c| c.x0 < whole.x1 && c.x1 > whole.x0 && c.z0 < whole.z1 && c.z1 > whole.z0) {
                self.trim(whole, &mut out);
            } else {
                out.flat.push(whole);
                out.meadow.extend(tris.iter().map(|&k| point(k)));
            }
        }

        // The water is flat, so it needs cells only where its depth changes. Past the land's
        // end only the sea goes on.
        let sea = |k: usize| d[k] > LAND_REACH && w[k][COAST] + w[k][SEA_CLIFF] > 0.02;
        let deep = |k: usize| h[k] <= WATER - MURKY || sea(k);
        let depth = |k: usize| if sea(k) { (WATER - h[k]).max(2.0 * MURKY) } else { WATER - h[k] };
        let murk = |k: usize| depth(k).min(1.6 * MURKY);
        let even = |i: usize, j: usize, size: usize| {
            let q = [at(i, j), at(i + size, j), at(i, j + size), at(i + size, j + size)].map(murk);
            // Far off, a rougher guess at the depth will do.
            let loose = (1.0 + (d[at(i, j)] - 150.0).max(0.0) / 250.0) * if self.cell < 16.0 { 1.0 } else { 1.6 };
            size == 1 || (0..=size).all(|b| (0..=size).all(|a| {
                let (u, v, m) = (a as f64 / size as f64, b as f64 / size as f64, murk(at(i + a, j + b)));
                let guess = (q[0] * (1.0 - u) + q[1] * u) * (1.0 - v) + (q[2] * (1.0 - u) + q[3] * u) * v;
                m > 0.6 && (guess - m).abs() < (0.1 + 0.09 * m) * loose
            }))
        };
        for (i, j, size) in blocks(even) {
            let q = [at(i, j), at(i, j + size), at(i + size, j + size), at(i + size, j)];
            if q.iter().any(|&k| h[k] < WATER) {
                let p = point(q[0]);
                out.pools.push(Pool { x: p.x.round() as i32, z: p.z.round() as i32, size: (size as f64 * step).round() as i32, corners: q.map(|k| (shares(&w[k]), [d[k], depth(k)])) });
            }
        }
        let mut open = vec![false; QUADS * QUADS];
        for (i, j, size) in blocks(|i, j, size| every(i, j, size, &deep)) {
            for b in j..j + size {
                open[b * QUADS + i..b * QUADS + i + size].fill(true);
            }
        }

        let mut land_of = vec![u32::MAX; N * N];
        for j in 0..QUADS {
            for i in 0..QUADS {
                let q = corners(i, j, 1);
                if q.iter().all(|&k| flat(k)) {
                    continue;
                }
                // Split along the shorter diagonal, so cliff edges and ridges stay clean. In a
                // corner between two coarser leaves only one way leaves no fold.
                let corner = i == QUADS - 1 && j == QUADS - 1;
                let tris = if corner || (h[q[0]] - h[q[3]]).abs() <= (h[q[1]] - h[q[2]]).abs() {
                    [[q[0], q[2], q[3]], [q[0], q[3], q[1]]]
                } else {
                    [[q[0], q[2], q[1]], [q[1], q[2], q[3]]]
                };
                for t in tris.into_iter().filter(|t| t[0] != t[1] && t[1] != t[2] && t[0] != t[2]) {
                    if t.iter().any(|&k| d[k] < WALL_MAX + SOLID_BEYOND && d[k] < f.wall(point(k).x, point(k).z, &w[k]) + SOLID_BEYOND) {
                        out.solid.extend(t.map(point));
                    }
                    let seen = !open[j * QUADS + i] && t.iter().any(|&k| h[k] > WATER - MURKY && d[k] < LAND_REACH);
                    if seen && !(d[t[0]] > WALL_MAX && self.hidden(t.map(point))) {
                        for k in t {
                            let id = push(&mut land_of, &mut out.land, k, point(k), normals[k], &w[k], d[k], WATER - h[k]);
                            out.land.tris.push(id);
                        }
                    }
                }
            }
        }
        out
    }

    /// A flat cell with the cuts taken out of it.
    fn trim(&self, cell: Area, out: &mut Piece) {
        let mut left = vec![cell];
        for c in &self.cuts {
            left = left.into_iter().flat_map(|a| {
                let inside = |x: f64, z: f64| x > a.x0 && x < a.x1 && z > a.z0 && z < a.z1;
                let rest = subtract(a, c);
                if let Some(&(x, z)) = [(c.x0, c.z0), (c.x0, c.z1), (c.x1, c.z1), (c.x1, c.z0)].iter().find(|c| inside(c.0, c.1)) {
                    // Fan out from the cut's corner: no new points on the cell's edges.
                    let covers = |p: (f64, f64)| p.0 > c.x0 && p.0 < c.x1 && p.1 > c.z0 && p.1 < c.z1;
                    let ring: Vec<_> = [
                        (true, a.x0, a.z0), (c.x0 < a.x0, a.x0, z), (true, a.x0, a.z1), (c.z1 > a.z1, x, a.z1),
                        (true, a.x1, a.z1), (c.x1 > a.x1, a.x1, z), (true, a.x1, a.z0), (c.z0 < a.z0, x, a.z0),
                    ].into_iter().filter(|p| p.0).map(|p| (p.1, p.2)).collect();
                    for k in 0..ring.len() {
                        let (p, q) = (ring[k], ring[(k + 1) % ring.len()]);
                        if !covers(((p.0 + q.0 + x) / 3.0, (p.1 + q.1 + z) / 3.0)) {
                            out.meadow.extend([(x, z), p, q].map(|(x, z)| DVec3::new(x, 0.0, z)));
                        }
                    }
                    out.flat.extend(rest);
                    return vec![];
                }
                rest
            }).collect();
        }
        for a in left {
            let p = [(a.x0, a.z0), (a.x0, a.z1), (a.x1, a.z1), (a.x1, a.z0)].map(|(x, z)| DVec3::new(x, 0.0, z));
            out.meadow.extend([p[0], p[1], p[2], p[0], p[2], p[3]]);
            out.flat.push(a);
        }
    }

    /// One more row of the fence along the line where `distance` reaches `wall_at`; true
    /// after the last.
    fn wall_row(&mut self, f: &Frontier) -> bool {
        let b = &self.bounds;
        let edge = WALL_MAX + 100.0;
        let (nx, nz) = (((b.x1 - b.x0 + 2.0 * edge) / WALL_CELL).ceil() as usize + 1, ((b.z1 - b.z0 + 2.0 * edge) / WALL_CELL).ceil() as usize + 1);
        let at = |i: usize, j: usize| (b.x0 - edge + i as f64 * WALL_CELL, b.z0 - edge + j as f64 * WALL_CELL);
        if self.row >= nz {
            return true;
        }
        let j = self.row;
        let past = |(x, z): (f64, f64)| {
            let d = f.distance(x, z);
            // Far from any wall the sign is all that counts.
            if !(0.0..=WALL_MAX).contains(&d) { d.signum() * 100.0 } else { d - f.wall(x, z, &f.shares(x, z, d)) }
        };
        let next: Vec<f64> = (0..nx).map(|i| past(at(i, j))).collect();
        let last = std::mem::replace(&mut self.field, next);
        self.row += 1;
        if last.is_empty() {
            return false;
        }
        for i in 0..nx - 1 {
            let quad = [(at(i, j - 1), last[i]), (at(i, j), self.field[i]), (at(i + 1, j), self.field[i + 1]), (at(i + 1, j - 1), last[i + 1])];
            for tri in [[0, 1, 2], [0, 2, 3]] {
                let v = tri.map(|k| quad[k]);
                let mut cut = Vec::with_capacity(2);
                for e in 0..3 {
                    let ((p, a), (q, c)) = (v[e], v[(e + 1) % 3]);
                    if (a < 0.0) != (c < 0.0) {
                        // Halve the way from the inside out, the same from both sides of an edge.
                        let (mut near, mut far) = if a < 0.0 { (p, q) } else { (q, p) };
                        for _ in 0..7 {
                            let mid = ((near.0 + far.0) * 0.5, (near.1 + far.1) * 0.5);
                            *(if past(mid) < 0.0 { &mut near } else { &mut far }) = mid;
                        }
                        cut.push(near);
                    }
                }
                if let [a, c] = cut[..] {
                    let p = |q: (f64, f64), y| DVec3::new(q.0, y, q.1);
                    self.walls.extend([p(a, WALL_BOTTOM), p(c, WALL_BOTTOM), p(c, WALL_TOP), p(a, WALL_BOTTOM), p(c, WALL_TOP), p(a, WALL_TOP)]);
                }
            }
        }
        if self.row >= nz {
            self.keep_the_ring();
        }
        self.row >= nz
    }

    /// Drops the loops the fence line makes round a stray bump, and keeps the one round
    /// the world.
    fn keep_the_ring(&mut self) {
        let key = |p: DVec3| ((p.x * 100.0).round() as i64, (p.z * 100.0).round() as i64);
        let mut next: HashMap<_, Vec<usize>> = HashMap::new();
        for (k, q) in self.walls.chunks(6).enumerate() {
            next.entry(key(q[0])).or_default().push(k);
            next.entry(key(q[1])).or_default().push(k);
        }
        let mut met = vec![false; self.walls.len() / 6];
        let mut ring = Vec::new();
        for first in 0..met.len() {
            let mut found = Vec::new();
            let mut todo = vec![first];
            while let Some(k) = todo.pop() {
                if !std::mem::replace(&mut met[k], true) {
                    found.push(k);
                    todo.extend([0, 1].iter().flat_map(|e| &next[&key(self.walls[k * 6 + e])]));
                }
            }
            if found.len() > ring.len() {
                ring = found;
            }
        }
        ring.sort_unstable();
        self.walls = ring.iter().flat_map(|k| self.walls[k * 6..k * 6 + 6].iter().copied()).collect();
    }
}

/// A square of water, with [shares, uv] at its corners in the order its triangles wind.
struct Pool {
    x: i32,
    z: i32,
    size: i32,
    corners: [([f64; 4], [f64; 2]); 4],
}

#[derive(Default)]
struct Piece {
    land: Tile,
    pools: Vec<Pool>,
    flat: Vec<Area>,
    meadow: Vec<DVec3>,
    solid: Vec<DVec3>,
}

/// Maps over a list on several threads. The busy squares come in runs, so they are dealt
/// out like cards.
fn deal<T: Sync, R: Send>(todo: &[T], workers: usize, work: impl Fn(&T) -> R + Sync) -> Vec<R> {
    let work = &work;
    let mut lanes: Vec<_> = std::thread::scope(|scope| {
        let jobs: Vec<_> = (0..workers).map(|k| scope.spawn(move || todo.iter().skip(k).step_by(workers).map(work).collect::<Vec<R>>())).collect();
        jobs.into_iter().map(|j| j.join().unwrap().into_iter()).collect()
    });
    (0..todo.len()).map(|k| lanes[k % workers].next().unwrap()).collect()
}

/// The largest squares of cells (column, row, size) that are all alike.
fn blocks(alike: impl Fn(usize, usize, usize) -> bool) -> Vec<(usize, usize, usize)> {
    let mut out = Vec::new();
    let mut todo = vec![(0, 0, QUADS)];
    while let Some((i, j, size)) = todo.pop() {
        if alike(i, j, size) {
            out.push((i, j, size));
        } else if size > 1 {
            let half = size / 2;
            todo.extend([(i, j, half), (i + half, j, half), (i, j + half, half), (i + half, j + half, half)]);
        }
    }
    out
}

/// A flat square as triangles round its middle, with every point its neighbours have.
fn fan(i: usize, j: usize, size: usize, at: &impl Fn(usize, usize) -> usize, own: &[usize]) -> Vec<usize> {
    let whole = |t: &[usize]| t[0] != t[1] && t[1] != t[2] && t[0] != t[2];
    if size == 1 {
        let q = [at(i, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)].map(|k| own[k]);
        return [q[0], q[2], q[3], q[0], q[3], q[1]].chunks(3).filter(|t| whole(t)).flatten().copied().collect();
    }
    let ring: Vec<usize> = (0..size).map(|k| at(i, j + k))
        .chain((0..size).map(|k| at(i + k, j + size)))
        .chain((0..size).map(|k| at(i + size, j + size - k)))
        .chain((0..size).map(|k| at(i + size - k, j)))
        .map(|k| own[k]).collect();
    let mid = at(i + size / 2, j + size / 2);
    (0..ring.len()).map(|k| [mid, ring[k], ring[(k + 1) % ring.len()]]).filter(|t| whole(t)).flatten().collect()
}

/// The biome shares a vertex carries.
fn shares(w: &Weights) -> [f64; 4] {
    [w[COAST] + w[LAKE], w[CANYON], w[MOUNTAIN], w[FOREST]]
}

#[allow(clippy::too_many_arguments)]
fn push(ids: &mut [u32], t: &mut Tile, k: usize, p: DVec3, n: DVec3, w: &Weights, d: f64, depth: f64) -> u32 {
    if ids[k] == u32::MAX {
        ids[k] = t.verts.len() as u32;
        t.verts.push(p);
        t.normals.push(n);
        t.shares.push(shares(w));
        t.uv.push([d, depth]);
    }
    ids[k]
}

fn subtract(a: Area, c: &Area) -> Vec<Area> {
    if c.x0 >= a.x1 || c.x1 <= a.x0 || c.z0 >= a.z1 || c.z1 <= a.z0 {
        return vec![a];
    }
    let (z0, z1) = (a.z0.max(c.z0), a.z1.min(c.z1));
    [
        Area { z1: c.z0, ..a },
        Area { z0: c.z1, ..a },
        Area { x1: c.x0, z0, z1, ..a },
        Area { x0: c.x1, z0, z1, ..a },
    ].into_iter().filter(|r| r.x1 > r.x0 && r.z1 > r.z0).collect()
}
