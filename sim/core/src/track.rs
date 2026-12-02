use crate::elevation::{build_profile, ElevationParams, Terrain};
use glam::{DVec3, Vec3};
use std::sync::Arc;

pub const SAMPLE_SPACING: f64 = 2.0;
pub const HALF_WIDTH: f64 = 6.5;
pub const CURB_WIDTH: f64 = 1.4;
pub const VERGE_WIDTH: f64 = 45.0;
pub const CURB_CURVATURE: f64 = 1.0 / 90.0;
pub const ROAD_GRIP: f64 = 1.0;
pub const CURB_GRIP: f64 = 0.92;
pub const GRASS_GRIP: f64 = 0.62;
pub const GRAVEL_GRIP: f64 = 0.5;
pub const GRAVEL_DRAG: f64 = 0.45;
pub const GRAVEL_GAP: f64 = 1.5;
pub const GRAVEL_DEPTH: f64 = 18.0;
pub const RUNOFF_DEPTH: f64 = 10.0;
pub const ZONE_CURVATURE: f64 = 1.0 / 400.0;
pub const ZONE_MIN_TURN_DEG: f64 = 15.0;
pub const FAST_CORNER_RADIUS: f64 = 25.0;
pub const ZONE_LEAD: i64 = 8;
pub const ZONE_TRAIL: i64 = 25;
pub const FIELD_REACH: f64 = 48.0;
pub const START_SHIFT: f64 = 150.0;
pub const CURB_EXTEND: i64 = 6;
pub const ROAD_STRIP: f64 = 1.0;
pub const ROAD_LIFT: f64 = 0.012;
pub const TERRAIN_DROP: f64 = 0.02;
pub const UNDER_ROAD_SINK: f64 = 0.3;
pub const FINE_CORRIDOR: f64 = HALF_WIDTH + CURB_WIDTH + 3.0;
pub const STRAIGHT_CURVATURE: f64 = 1.0 / 500.0;
pub const PIT_WALL_GAP: f64 = 2.5;
pub const PIT_WALL_DEPTH: f64 = 2.5;
pub const PIT_LANE_WIDTH: f64 = 13.5;
pub const PIT_TAPER: f64 = 30.0;
pub const PIT_LANE_MIN: f64 = 100.0;
pub const PIT_LANE_MAX_BEFORE: f64 = 110.0;
pub const PIT_LANE_MAX_AFTER: f64 = 50.0;
pub const PADDOCK_DEPTH: f64 = 24.0;
pub const STAND_DEPTH: f64 = 28.0;
pub const PAD_MARGIN: f64 = 10.0;

pub const DEFAULT_CONTROL_POINTS: [(f64, f64); 23] = [
    (-200.0, 0.0), (150.0, 0.0), (230.0, -15.0), (260.0, -70.0),
    (255.0, -130.0), (215.0, -165.0), (150.0, -170.0), (120.0, -200.0),
    (135.0, -235.0), (110.0, -270.0), (40.0, -280.0), (-20.0, -255.0),
    (-60.0, -200.0), (-120.0, -190.0), (-170.0, -230.0), (-215.0, -240.0),
    (-245.0, -210.0), (-235.0, -170.0), (-200.0, -150.0), (-180.0, -110.0),
    (-230.0, -60.0), (-258.0, -24.0), (-250.0, -2.0),
];
pub const DEFAULT_ORIGIN_OFFSET: (f64, f64, f64) = (0.0, 0.0, 520.0);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Surface {
    Road,
    Curb,
    Grass,
    Gravel,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Zone {
    #[default]
    None,
    Gravel,
    Tarmac,
}

pub struct SurfaceField {
    pub x0: f64,
    pub z0: f64,
    pub cell: f64,
    pub nx: usize,
    pub nz: usize,
    pub data: Vec<f32>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Paddock {
    pub side: f64,
    pub entry: f64,
    pub lane_from: f64,
    pub lane_to: f64,
    pub exit: f64,
    pub wall: f64,
    pub lane_inner: f64,
    pub lane_outer: f64,
    pub pad_outer: f64,
    pub stand_outer: f64,
}

impl Paddock {
    pub fn paved_outer(&self, s: f64) -> f64 {
        if s < self.entry || s > self.exit {
            return 0.0;
        }
        let rise = ((s - self.entry) / (self.lane_from - self.entry)).min((self.exit - s) / (self.exit - self.lane_to)).clamp(0.0, 1.0);
        HALF_WIDTH + (self.lane_outer - HALF_WIDTH) * rise
    }

    pub fn pads(&self) -> [Pad; 2] {
        [
            Pad { side: self.side, from: self.entry - PAD_MARGIN, to: self.exit + PAD_MARGIN, outer: self.pad_outer },
            Pad { side: -self.side, from: self.lane_from, to: self.lane_to, outer: self.stand_outer },
        ]
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pad {
    pub side: f64,
    pub from: f64,
    pub to: f64,
    pub outer: f64,
}

fn find_paddock(curvature: &[f64], zone: &[Zone], station: &[f64], length: f64) -> Option<Paddock> {
    let n = curvature.len();
    let straight = |i: usize| curvature[i].abs() < STRAIGHT_CURVATURE && zone[i] == Zone::None;
    if !straight(0) {
        return None;
    }
    let mut a = 0usize;
    while a < n && straight(wrapi(-(a as i64) - 1, n)) {
        a += 1;
    }
    let mut b = 0usize;
    while b < n && straight((b + 1) % n) {
        b += 1;
    }
    if a + b >= n {
        return None;
    }
    let before = length - station[n - a];
    let after = station[b];
    let lane_from = -(before - 5.0 - PIT_TAPER).min(PIT_LANE_MAX_BEFORE);
    let lane_to = (after - 40.0 - PIT_TAPER).min(PIT_LANE_MAX_AFTER);
    if lane_to - lane_from < PIT_LANE_MIN {
        return None;
    }
    let turning: f64 = curvature.iter().sum();
    let side = if turning >= 0.0 { -1.0 } else { 1.0 };
    let wall = HALF_WIDTH + PIT_WALL_GAP;
    let lane_inner = wall + PIT_WALL_DEPTH;
    let lane_outer = lane_inner + PIT_LANE_WIDTH;
    Some(Paddock {
        side,
        entry: lane_from - PIT_TAPER,
        lane_from,
        lane_to,
        exit: lane_to + PIT_TAPER,
        wall,
        lane_inner,
        lane_outer,
        pad_outer: lane_outer + PADDOCK_DEPTH,
        stand_outer: wall + STAND_DEPTH,
    })
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Rect2 {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Rect2 {
    fn expand(self, px: f64, py: f64) -> Rect2 {
        let x0 = self.x.min(px);
        let y0 = self.y.min(py);
        let x1 = (self.x + self.w).max(px);
        let y1 = (self.y + self.h).max(py);
        Rect2 { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
    }

    fn grow(self, by: f64) -> Rect2 {
        Rect2 { x: self.x - by, y: self.y - by, w: self.w + 2.0 * by, h: self.h + 2.0 * by }
    }

    pub fn has_point(&self, px: f64, py: f64) -> bool {
        px >= self.x && py >= self.y && px < self.x + self.w && py < self.y + self.h
    }
}

#[derive(Clone, Debug)]
pub struct Track {
    pub points: Vec<DVec3>,
    pub tangents: Vec<DVec3>,
    pub sides: Vec<DVec3>,
    pub curvature: Vec<f64>,
    pub curbed: Vec<u8>,
    pub zone: Vec<Zone>,
    pub zone_side: Vec<i8>,
    pub length: f64,
    pub bounds: Rect2,
    pub heights: Vec<f64>,
    pub grade: Vec<f64>,
    pub vcurv: Vec<f64>,
    pub bank: Vec<f64>,
    pub elevation_seed: u64,
    pub terrain: Option<Arc<Terrain>>,
    pub station: Vec<f64>,
    pub paddock: Option<Paddock>,
}

pub fn grip_of(kind: Surface) -> f64 {
    match kind {
        Surface::Road => ROAD_GRIP,
        Surface::Curb => CURB_GRIP,
        Surface::Grass => GRASS_GRIP,
        Surface::Gravel => GRAVEL_GRIP,
    }
}

fn runoff_zones(curvature: &[f64]) -> (Vec<Zone>, Vec<i8>) {
    let n = curvature.len();
    let mut zone = vec![Zone::None; n];
    let mut side = vec![0i8; n];
    let mut i = 0;
    while i < n {
        if curvature[i].abs() <= ZONE_CURVATURE {
            i += 1;
            continue;
        }
        let sign = curvature[i].signum();
        let mut j = i;
        let mut turn = 0.0;
        let mut min_r = f64::MAX;
        while j < n && curvature[j].abs() > ZONE_CURVATURE && curvature[j].signum() == sign {
            turn += curvature[j] * SAMPLE_SPACING;
            min_r = min_r.min(1.0 / curvature[j].abs());
            j += 1;
        }
        if turn.abs().to_degrees() > ZONE_MIN_TURN_DEG {
            let kind = if min_r >= FAST_CORNER_RADIUS { Zone::Gravel } else { Zone::Tarmac };
            for k in (i as i64 - ZONE_LEAD)..(j as i64 + ZONE_TRAIL) {
                let w = wrapi(k, n);
                if zone[w] == Zone::None || kind == Zone::Gravel {
                    zone[w] = kind;
                    side[w] = sign as i8;
                }
            }
        }
        i = j.max(i + 1);
    }
    (zone, side)
}

fn wrapi(v: i64, n: usize) -> usize {
    v.rem_euclid(n as i64) as usize
}

fn catmull_rom(p0: Vec3, p1: Vec3, p2: Vec3, p3: Vec3, t: f64) -> Vec3 {
    let t2 = t * t;
    let t3 = t2 * t;
    0.5 * ((2.0 * p1) + (-p0 + p2) * t as f32 + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 as f32 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3 as f32)
}

fn gd_normalized(v: Vec3) -> Vec3 {
    let lsq = v.length_squared();
    if lsq == 0.0 {
        return Vec3::ZERO;
    }
    let l = lsq.sqrt();
    Vec3::new(v.x / l, v.y / l, v.z / l)
}

fn signed_angle_to(a: Vec3, b: Vec3, axis: Vec3) -> f32 {
    let c = a.cross(b);
    let unsigned = c.length().atan2(a.dot(b));
    if c.dot(axis) < 0.0 {
        -unsigned
    } else {
        unsigned
    }
}

impl Default for Track {
    fn default() -> Self {
        Track::new(&DEFAULT_CONTROL_POINTS, DEFAULT_ORIGIN_OFFSET)
    }
}

impl Track {
    pub fn new(control_points: &[(f64, f64)], origin_offset: (f64, f64, f64)) -> Track {
        let off = Vec3::new(origin_offset.0 as f32, origin_offset.1 as f32, origin_offset.2 as f32);
        let cps: Vec<Vec3> = control_points.iter().map(|c| Vec3::new(c.0 as f32, 0.0, c.1 as f32) + off).collect();
        let n = cps.len();
        let mut dense: Vec<Vec3> = Vec::new();
        for i in 0..n {
            let p0 = cps[wrapi(i as i64 - 1, n)];
            let p1 = cps[i];
            let p2 = cps[wrapi(i as i64 + 1, n)];
            let p3 = cps[wrapi(i as i64 + 2, n)];
            let steps = 8.max((p1.distance(p2) as f64 / 0.5) as i64);
            for s in 0..steps {
                dense.push(catmull_rom(p0, p1, p2, p3, s as f64 / steps as f64));
            }
        }
        let mut points: Vec<Vec3> = vec![dense[0]];
        let mut acc = 0.0f64;
        for i in 1..dense.len() {
            acc += dense[i].distance(dense[i - 1]) as f64;
            if acc >= SAMPLE_SPACING {
                points.push(dense[i]);
                acc = 0.0;
            }
        }
        let mut shift = 0usize;
        let mut run = 0.0f64;
        while run < START_SHIFT && shift < points.len() - 1 {
            run += points[shift].distance(points[shift + 1]) as f64;
            shift += 1;
        }
        points.rotate_left(shift);
        let count = points.len();
        let mut tangents32 = vec![Vec3::ZERO; count];
        let mut length = 0.0f64;
        for i in 0..count {
            let prev = points[wrapi(i as i64 - 1, count)];
            let next = points[wrapi(i as i64 + 1, count)];
            tangents32[i] = gd_normalized(next - prev);
            length += points[i].distance(next) as f64;
        }
        let mut bounds = Rect2 { x: points[0].x as f64, y: points[0].z as f64, w: 0.0, h: 0.0 };
        for p in &points {
            bounds = bounds.expand(p.x as f64, p.z as f64);
        }
        bounds = bounds.grow(VERGE_WIDTH);
        let mut curvature = vec![0.0f64; count];
        for i in 0..count {
            let a = tangents32[wrapi(i as i64 - 2, count)];
            let b = tangents32[wrapi(i as i64 + 2, count)];
            curvature[i] = (signed_angle_to(a, b, Vec3::Y) / (SAMPLE_SPACING as f32 * 4.0)) as f64;
        }
        let mut curbed = vec![0u8; count];
        for i in 0..count {
            for k in -CURB_EXTEND..=CURB_EXTEND {
                if curvature[wrapi(i as i64 + k, count)].abs() > CURB_CURVATURE {
                    curbed[i] = 1;
                    break;
                }
            }
        }
        let sides = tangents32.iter().map(|t| gd_normalized(t.cross(Vec3::Y)).as_dvec3()).collect();
        let (zone, zone_side) = runoff_zones(&curvature);
        let mut station = vec![0.0f64; count + 1];
        for i in 0..count {
            station[i + 1] = station[i] + points[i].distance(points[(i + 1) % count]) as f64;
        }
        let paddock = find_paddock(&curvature, &zone, &station, length);
        Track {
            points: points.iter().map(|p| p.as_dvec3()).collect(),
            tangents: tangents32.iter().map(|t| t.as_dvec3()).collect(),
            sides,
            curvature,
            curbed,
            zone,
            zone_side,
            length,
            bounds,
            heights: vec![0.0; count],
            grade: vec![0.0; count],
            vcurv: vec![0.0; count],
            bank: vec![0.0; count],
            elevation_seed: 0,
            terrain: None,
            station,
            paddock,
        }
    }

    pub fn with_elevation(control_points: &[(f64, f64)], origin_offset: (f64, f64, f64), params: &ElevationParams) -> Track {
        let mut t = Track::new(control_points, origin_offset);
        t.apply_elevation(params);
        t
    }

    pub fn default_elevated() -> Track {
        Track::with_elevation(&DEFAULT_CONTROL_POINTS, DEFAULT_ORIGIN_OFFSET, &ElevationParams::default())
    }

    pub fn apply_elevation(&mut self, params: &ElevationParams) {
        let b = self.bounds;
        let bounds = (b.x, b.y, b.w, b.h);
        let mut prof = build_profile(&self.points, &self.tangents, &self.sides, &self.curvature, bounds, params);
        let pads: Vec<(f64, usize, usize, f64)> = self.paddock.map(|p| p.pads().iter().map(|pad| self.pad_span(pad)).collect()).unwrap_or_default();
        let terrain = Terrain::build(&self.points, &self.sides, &mut prof, bounds, HALF_WIDTH + CURB_WIDTH + 1.5, &pads, params);
        for (i, p) in self.points.iter_mut().enumerate() {
            p.y = prof.heights[i];
        }
        self.heights = prof.heights;
        self.grade = prof.grade;
        self.vcurv = prof.vcurv;
        self.bank = prof.bank;
        self.elevation_seed = prof.seed;
        self.terrain = Some(Arc::new(terrain));
    }

    fn pad_span(&self, pad: &Pad) -> (f64, usize, usize, f64) {
        let n = self.points.len();
        let from = self.index_at(pad.from);
        let to = self.index_at(pad.to);
        (pad.side, from, (to + n - from) % n + 1, pad.outer)
    }

    pub fn index_at(&self, s: f64) -> usize {
        let n = self.points.len();
        let s = s.rem_euclid(self.length);
        let i = self.station.partition_point(|&v| v <= s);
        i.saturating_sub(1).min(n - 1)
    }

    pub fn s_rel(&self, index: usize) -> f64 {
        let s = self.station[index.min(self.points.len() - 1)];
        if s > self.length * 0.5 {
            s - self.length
        } else {
            s
        }
    }

    pub fn ground_ray(&self, origin: DVec3, dir: DVec3, max_dist: f64) -> Option<(DVec3, DVec3)> {
        if let Some(t) = &self.terrain {
            if let Some(hit) = t.ray(origin, dir, max_dist) {
                return Some(hit);
            }
        }
        if dir.y < -1e-6 && origin.y >= 0.0 {
            let d = origin.y / -dir.y;
            if d <= max_dist {
                let mut c = origin + dir * d;
                c.y = 0.0;
                return Some((c, DVec3::Y));
            }
        }
        None
    }

    fn visual_terrain_heights(&self, stride: usize) -> Option<Vec<f32>> {
        let t = self.terrain.as_ref()?;
        let reach = stride.max(1) as f64 * t.cell * std::f64::consts::SQRT_2;
        let cover = HALF_WIDTH - reach - 0.25;
        let mut h = t.h.clone();
        if cover <= 0.0 {
            return Some(h);
        }
        let mut sunk = vec![false; h.len()];
        self.mark_near(t, cover, 1, 0.0, |i, j| sunk[j * t.nx + i] = true);
        for (v, s) in h.iter_mut().zip(sunk) {
            if s {
                *v -= UNDER_ROAD_SINK as f32;
            }
        }
        Some(h)
    }

    fn mark_near(&self, t: &Terrain, radius: f64, step: usize, offset: f64, mut mark: impl FnMut(usize, usize)) {
        let n = self.points.len();
        let size = step as f64 * t.cell;
        let (ci, cj) = ((t.nx - 1) / step, (t.nz - 1) / step);
        for k in 0..n {
            let a = self.points[k];
            let b = self.points[(k + 1) % n];
            let ab = glam::DVec2::new(b.x - a.x, b.z - a.z);
            let len2 = ab.length_squared().max(1e-12);
            let lo = |v: f64, o: f64| ((v - radius - o) / size - offset).ceil().max(0.0) as usize;
            let hi = |v: f64, o: f64, m: usize| (((v + radius - o) / size - offset).floor().max(0.0) as usize).min(m);
            for j in lo(a.z.min(b.z), t.z0)..=hi(a.z.max(b.z), t.z0, cj) {
                for i in lo(a.x.min(b.x), t.x0)..=hi(a.x.max(b.x), t.x0, ci) {
                    let p = glam::DVec2::new(t.x0 + (i as f64 + offset) * size - a.x, t.z0 + (j as f64 + offset) * size - a.z);
                    let u = (p.dot(ab) / len2).clamp(0.0, 1.0);
                    if (p - ab * u).length_squared() < radius * radius {
                        mark(i, j);
                    }
                }
            }
        }
    }

    pub fn terrain_view(&self, stride: usize) -> Option<TerrainView> {
        let t = self.terrain.as_ref()?;
        let st = stride.max(1);
        let mut hv = self.visual_terrain_heights(st)?;
        let (cc, cr) = ((t.nx - 1) / st, (t.nz - 1) / st);
        let mut fine = vec![false; cc * cr];
        self.mark_near(t, FINE_CORRIDOR, st, 0.5, |i, j| {
            if i < cc && j < cr {
                fine[j * cc + i] = true;
            }
        });
        let is_fine = |c: i64, r: i64| c >= 0 && r >= 0 && (c as usize) < cc && (r as usize) < cr && fine[r as usize * cc + c as usize];
        for r in 0..cr {
            for c in 0..cc {
                if !fine[r * cc + c] {
                    continue;
                }
                let (i0, j0) = (c * st, r * st);
                for (dc, dr, horizontal, fixed) in [(0i64, -1i64, true, 0usize), (0, 1, true, st), (-1, 0, false, 0), (1, 0, false, st)] {
                    if is_fine(c as i64 + dc, r as i64 + dr) {
                        continue;
                    }
                    let at = |k: usize| if horizontal { (j0 + fixed) * t.nx + i0 + k } else { (j0 + k) * t.nx + i0 + fixed };
                    let (h0, h1) = (hv[at(0)], hv[at(st)]);
                    for k in 1..st {
                        hv[at(k)] = h0 + (h1 - h0) * k as f32 / st as f32;
                    }
                }
            }
        }
        let mut index = vec![u32::MAX; t.nx * t.nz];
        let mut verts = Vec::new();
        let mut normals = Vec::new();
        let h = |i: usize, j: usize| t.h[j.min(t.nz - 1) * t.nx + i.min(t.nx - 1)] as f64;
        let mut vertex = |i: usize, j: usize, verts: &mut Vec<DVec3>, normals: &mut Vec<DVec3>| -> u32 {
            let g = j * t.nx + i;
            if index[g] == u32::MAX {
                index[g] = verts.len() as u32;
                verts.push(DVec3::new(t.x0 + i as f64 * t.cell, hv[g] as f64, t.z0 + j as f64 * t.cell));
                let dx = (h(i + 1, j) - h(i.saturating_sub(1), j)) / (2.0 * t.cell);
                let dz = (h(i, j + 1) - h(i, j.saturating_sub(1))) / (2.0 * t.cell);
                normals.push(DVec3::new(-dx, 1.0, -dz).normalize());
            }
            index[g]
        };
        let mut tris = Vec::new();
        for r in 0..cr {
            for c in 0..cc {
                let (i0, j0) = (c * st, r * st);
                let step = if fine[r * cc + c] { 1 } else { st };
                for j in (j0..j0 + st).step_by(step) {
                    for i in (i0..i0 + st).step_by(step) {
                        let a = vertex(i, j, &mut verts, &mut normals);
                        let b = vertex(i + step, j, &mut verts, &mut normals);
                        let d = vertex(i, j + step, &mut verts, &mut normals);
                        let e = vertex(i + step, j + step, &mut verts, &mut normals);
                        tris.extend_from_slice(&[a, b, e, a, e, d]);
                    }
                }
            }
        }
        Some(TerrainView { x0: t.x0, z0: t.z0, cell: t.cell, nx: t.nx, stride: st, cols: cc, rows: cr, fine, heights: hv, verts, normals, tris })
    }

    pub fn surface_height(&self, x: f64, z: f64) -> f64 {
        self.terrain.as_ref().and_then(|t| t.height_at(x, z)).unwrap_or(0.0)
    }

    pub fn n(&self) -> usize {
        self.points.len()
    }

    fn flat_dist2(a: DVec3, b: DVec3) -> f64 {
        (a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)
    }

    pub fn nearest(&self, p: DVec3, hint: i64) -> i64 {
        let n = self.points.len();
        let mut best = if hint >= 0 && (hint as usize) < n { hint as usize } else { 0 };
        let mut best_d = Self::flat_dist2(self.points[best], p);
        if hint < 0 || best_d > 900.0 {
            let mut i = 0;
            while i < n {
                let d = Self::flat_dist2(self.points[i], p);
                if d < best_d {
                    best_d = d;
                    best = i;
                }
                i += 4;
            }
        }
        let mut improved = true;
        while improved {
            improved = false;
            for step in [-1i64, 1] {
                let j = wrapi(best as i64 + step, n);
                let d = Self::flat_dist2(self.points[j], p);
                if d < best_d {
                    best_d = d;
                    best = j;
                    improved = true;
                }
            }
        }
        best as i64
    }

    pub fn lateral_offset(&self, p: DVec3, index: usize) -> f64 {
        (p - self.points[index]).dot(self.sides[index])
    }

    pub fn surface_kind(&self, p: DVec3, index: usize) -> Surface {
        let lat = self.lateral_offset(p, index);
        self.surface_at(lat, index, self.bounds.has_point(p.x, p.z))
    }

    pub fn surface_at(&self, lat: f64, index: usize, inside: bool) -> Surface {
        let off = lat.abs();
        if off <= HALF_WIDTH {
            return Surface::Road;
        }
        let curb = self.curbed[index] == 1;
        if off <= HALF_WIDTH + CURB_WIDTH && curb {
            return Surface::Curb;
        }
        if !inside {
            return Surface::Road;
        }
        if let Some(p) = &self.paddock {
            if lat * p.side > 0.0 && off <= p.paved_outer(self.s_rel(index)) {
                return Surface::Road;
            }
        }
        if self.zone_side[index] != 0 && lat.signum() as i8 == self.zone_side[index] {
            let edge = HALF_WIDTH + if curb { CURB_WIDTH } else { 0.0 };
            match self.zone[index] {
                Zone::Gravel if off >= edge + GRAVEL_GAP && off <= edge + GRAVEL_GAP + GRAVEL_DEPTH => return Surface::Gravel,
                Zone::Tarmac if off <= edge + RUNOFF_DEPTH => return Surface::Road,
                _ => {}
            }
        }
        Surface::Grass
    }

    pub fn surface_grip(&self, p: DVec3, index: usize) -> f64 {
        grip_of(self.surface_kind(p, index))
    }

    pub fn runoff_mask(&self, lat: f64, index: usize) -> (f32, f32) {
        let off = lat.abs();
        if off <= HALF_WIDTH || self.zone_side[index] == 0 || lat.signum() as i8 != self.zone_side[index] {
            return (0.0, 0.0);
        }
        let curb = self.curbed[index] == 1;
        let edge = HALF_WIDTH + if curb { CURB_WIDTH } else { 0.0 };
        match self.zone[index] {
            Zone::Gravel if off >= edge + GRAVEL_GAP && off <= edge + GRAVEL_GAP + GRAVEL_DEPTH => (1.0, 0.0),
            Zone::Tarmac if off > edge && off <= edge + RUNOFF_DEPTH => (0.0, 1.0),
            _ => (0.0, 0.0),
        }
    }

    pub fn surface_field(&self, cell: f64) -> SurfaceField {
        let b = self.bounds;
        let nx = (b.w / cell).ceil() as usize + 1;
        let nz = (b.h / cell).ceil() as usize + 1;
        let mut best = vec![(f64::MAX, usize::MAX); nx * nz];
        let reach = (FIELD_REACH / cell).ceil() as i64;
        for (k, p) in self.points.iter().enumerate() {
            let ci = ((p.x - b.x) / cell).round() as i64;
            let cj = ((p.z - b.y) / cell).round() as i64;
            for j in (cj - reach).max(0)..=(cj + reach).min(nz as i64 - 1) {
                for i in (ci - reach).max(0)..=(ci + reach).min(nx as i64 - 1) {
                    let x = b.x + i as f64 * cell;
                    let z = b.y + j as f64 * cell;
                    let d2 = (x - p.x) * (x - p.x) + (z - p.z) * (z - p.z);
                    let slot = &mut best[j as usize * nx + i as usize];
                    if d2 < slot.0 {
                        *slot = (d2, k);
                    }
                }
            }
        }
        let mut data = vec![0f32; nx * nz * 4];
        for j in 0..nz {
            for i in 0..nx {
                let o = (j * nx + i) * 4;
                let (_, k) = best[j * nx + i];
                if k == usize::MAX {
                    data[o] = 1000.0;
                    data[o + 1] = 0.0;
                    continue;
                }
                let p = DVec3::new(b.x + i as f64 * cell, self.points[k].y, b.y + j as f64 * cell);
                let lat = self.lateral_offset(p, k);
                let along = (p - self.points[k]).dot(self.tangents[k]);
                let (g, r) = self.runoff_mask(lat, k);
                data[o] = lat as f32;
                data[o + 1] = (k as f64 + along / SAMPLE_SPACING) as f32;
                data[o + 2] = g;
                data[o + 3] = r;
            }
        }
        SurfaceField { x0: b.x, z0: b.y, cell, nx, nz, data }
    }

    pub fn progress(&self, index: usize) -> f64 {
        index as f64 / self.points.len() as f64
    }

    pub fn start_position(&self) -> (DVec3, DVec3) {
        let i = self.points.len() - 15;
        (self.points[i] + DVec3::new(0.0, 0.7, 0.0), self.tangents[i])
    }
}

pub struct TerrainView {
    pub x0: f64,
    pub z0: f64,
    pub cell: f64,
    pub nx: usize,
    pub stride: usize,
    pub cols: usize,
    pub rows: usize,
    pub fine: Vec<bool>,
    pub heights: Vec<f32>,
    pub verts: Vec<DVec3>,
    pub normals: Vec<DVec3>,
    pub tris: Vec<u32>,
}

impl TerrainView {
    pub fn height_at(&self, x: f64, z: f64) -> Option<f64> {
        let size = self.stride as f64 * self.cell;
        let (fx, fz) = ((x - self.x0) / size, (z - self.z0) / size);
        if fx < 0.0 || fz < 0.0 {
            return None;
        }
        let (c, r) = (fx as usize, fz as usize);
        if c >= self.cols || r >= self.rows {
            return None;
        }
        let step = if self.fine[r * self.cols + c] { 1 } else { self.stride };
        let span = step as f64 * self.cell;
        let gi = c * self.stride + (((x - self.x0) - (c * self.stride) as f64 * self.cell) / span).floor().min((self.stride / step - 1) as f64) as usize * step;
        let gj = r * self.stride + (((z - self.z0) - (r * self.stride) as f64 * self.cell) / span).floor().min((self.stride / step - 1) as f64) as usize * step;
        let u = ((x - self.x0) - gi as f64 * self.cell) / span;
        let v = ((z - self.z0) - gj as f64 * self.cell) / span;
        let g = |i: usize, j: usize| self.heights[j * self.nx + i] as f64;
        let (ha, hb, hd, he) = (g(gi, gj), g(gi + step, gj), g(gi, gj + step), g(gi + step, gj + step));
        Some(if u >= v { ha + u * (hb - ha) + v * (he - hb) } else { ha + v * (hd - ha) + u * (he - hd) })
    }

    pub fn is_sunk(&self, terrain: &Terrain, i: usize, j: usize) -> bool {
        self.heights[j * self.nx + i] < terrain.h[j * self.nx + i] - (UNDER_ROAD_SINK * 0.5) as f32
    }
}
