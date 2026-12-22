//! Turns a rough hand-drawn loop into a drivable circuit.
//!
//! The input is a stroke in any units (screen pixels from the desktop or the
//! phone). The output is a list of control points in metres that `Track::new`
//! accepts, so everything downstream (elevation, kerbs, run-off, paddock,
//! furniture, racing line, AI tuning) works on a drawn track the same way it
//! works on the built-in one.
//!
//! Cleaning, in order:
//! 1. close the loop, scale it to the target length and resample it every 5 m;
//! 2. cut out small accidental loops (a scribble, not a crossing);
//! 3. smooth away hand jitter;
//! 4. straighten the best candidate for the start/finish straight;
//! 5. relax the shape: local smoothing where a corner is tighter than the
//!    minimum radius, repulsion where two parts of the track run too close
//!    without crossing, and a twist that opens shallow crossings to a
//!    buildable angle (a bridge or tunnel needs the roads to cross squarely);
//! 6. put the first control point at the start of the start straight.
//!
//! Real crossings are kept: they become grade separations (a bridge or a
//! tunnel), found again on the sampled track by `find_crossings`.

use crate::rng::Rng;
use crate::track::{Track, CURB_WIDTH, HALF_WIDTH, SAMPLE_SPACING, START_SHIFT, STRAIGHT_CURVATURE};
use glam::DVec2;

#[derive(Clone, Debug)]
pub struct SketchParams {
    /// Length of the finished lap in metres.
    pub target_length: f64,
    /// Tightest centre-line radius allowed (a hairpin).
    pub min_radius: f64,
    /// Closest two parts of the track may come without crossing, centre line to centre line.
    pub min_separation: f64,
    /// Smallest angle between the two roads at a crossing.
    pub min_cross_angle_deg: f64,
    /// A loop shorter than this is treated as a scribble and cut out.
    pub min_loop: f64,
    /// Shortest distance along the track between a crossing and another crossing.
    pub cross_spacing: f64,
    /// Length of the straightened start/finish section.
    pub start_straight: f64,
    pub control_spacing: f64,
    pub iterations: usize,
}

impl Default for SketchParams {
    fn default() -> Self {
        SketchParams {
            target_length: 2400.0,
            min_radius: 18.0,
            min_separation: 2.0 * (HALF_WIDTH + 1.4 + 3.0) + 12.0,
            min_cross_angle_deg: 40.0,
            min_loop: 260.0,
            cross_spacing: 220.0,
            start_straight: 300.0,
            control_spacing: 16.0,
            iterations: 800,
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct CleanSketch {
    /// Control points for `Track::new`, in metres, first one at the start of the start straight.
    pub control_points: Vec<(f64, f64)>,
    /// The cleaned centre line every 5 m (for drawing the result back to the player).
    pub outline: Vec<(f64, f64)>,
    pub notes: Vec<String>,
}

#[derive(Debug, PartialEq)]
pub enum SketchError {
    TooFewPoints,
    TooSmall,
}

const STEP: f64 = 5.0;

fn wrap(i: i64, n: usize) -> usize {
    i.rem_euclid(n as i64) as usize
}

fn perimeter(p: &[DVec2]) -> f64 {
    (0..p.len()).map(|i| p[i].distance(p[(i + 1) % p.len()])).sum()
}

/// Resamples a closed polyline to `count` evenly spaced points.
fn resample_n(p: &[DVec2], count: usize) -> Vec<DVec2> {
    let n = p.len();
    let total = perimeter(p);
    let step = total / count as f64;
    let mut out = Vec::with_capacity(count);
    let mut seg = 0usize;
    let mut seg_start = 0.0;
    let mut seg_len = p[0].distance(p[1 % n]);
    for k in 0..count {
        let s = k as f64 * step;
        while s > seg_start + seg_len && seg < n - 1 {
            seg_start += seg_len;
            seg += 1;
            seg_len = p[seg].distance(p[(seg + 1) % n]);
        }
        let t = if seg_len > 1e-9 { ((s - seg_start) / seg_len).clamp(0.0, 1.0) } else { 0.0 };
        out.push(p[seg].lerp(p[(seg + 1) % n], t));
    }
    out
}

fn resample(p: &[DVec2], spacing: f64) -> Vec<DVec2> {
    let count = ((perimeter(p) / spacing).round() as usize).max(8);
    resample_n(p, count)
}

fn gaussian(p: &[DVec2], sigma: f64) -> Vec<DVec2> {
    let n = p.len();
    let reach = (sigma * 3.0).ceil() as i64;
    let w: Vec<f64> = (-reach..=reach).map(|k| (-((k * k) as f64) / (2.0 * sigma * sigma)).exp()).collect();
    let total: f64 = w.iter().sum();
    (0..n)
        .map(|i| {
            let mut acc = DVec2::ZERO;
            for (j, k) in (-reach..=reach).enumerate() {
                acc += p[wrap(i as i64 + k, n)] * w[j];
            }
            acc / total
        })
        .collect()
}

/// Signed curvature at every point, from the turn of the tangent over ±`h` samples.
fn curvature(p: &[DVec2], h: usize) -> Vec<f64> {
    let n = p.len();
    (0..n)
        .map(|i| {
            let a = p[wrap(i as i64 - h as i64, n)];
            let b = p[i];
            let c = p[(i + h) % n];
            let ab = b - a;
            let bc = c - b;
            let turn = ab.perp_dot(bc).atan2(ab.dot(bc));
            turn / (0.5 * (ab.length() + bc.length())).max(1e-9)
        })
        .collect()
}

fn seg_intersect(a: DVec2, b: DVec2, c: DVec2, d: DVec2) -> Option<(f64, f64)> {
    let r = b - a;
    let s = d - c;
    let den = r.perp_dot(s);
    if den.abs() < 1e-12 {
        return None;
    }
    let t = (c - a).perp_dot(s) / den;
    let u = (c - a).perp_dot(r) / den;
    if (0.0..1.0).contains(&t) && (0.0..1.0).contains(&u) {
        Some((t, u))
    } else {
        None
    }
}

/// Self-intersections of a closed polyline: (segment i, t, segment j, u) with i < j.
fn intersections(p: &[DVec2]) -> Vec<(usize, f64, usize, f64)> {
    let n = p.len();
    let cell = 20.0;
    let mut grid: std::collections::HashMap<(i64, i64), Vec<usize>> = std::collections::HashMap::new();
    for i in 0..n {
        let (a, b) = (p[i], p[(i + 1) % n]);
        let (lo, hi) = (a.min(b), a.max(b));
        for gx in (lo.x / cell).floor() as i64..=(hi.x / cell).floor() as i64 {
            for gz in (lo.y / cell).floor() as i64..=(hi.y / cell).floor() as i64 {
                grid.entry((gx, gz)).or_default().push(i);
            }
        }
    }
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    for segs in grid.values() {
        for (x, &i) in segs.iter().enumerate() {
            for &j in &segs[x + 1..] {
                let (i, j) = (i.min(j), i.max(j));
                if j - i <= 1 || (i == 0 && j == n - 1) || !seen.insert((i, j)) {
                    continue;
                }
                if let Some((t, u)) = seg_intersect(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]) {
                    out.push((i, t, j, u));
                }
            }
        }
    }
    out.sort_by(|a, b| a.0.cmp(&b.0).then(a.2.cmp(&b.2)));
    out
}

/// Removes loops shorter than `min_loop` metres (pen wobbles, a scribbled corner).
fn cut_small_loops(mut p: Vec<DVec2>, min_loop: f64, notes: &mut Vec<String>) -> Vec<DVec2> {
    for _ in 0..64 {
        let n = p.len();
        let hits = intersections(&p);
        let small = hits.iter().find_map(|&(i, _, j, _)| {
            let inner = (j - i) as f64 * STEP;
            let outer = (n - (j - i)) as f64 * STEP;
            if inner < min_loop {
                Some((i, j, false))
            } else if outer < min_loop {
                Some((i, j, true))
            } else {
                None
            }
        });
        let Some((i, j, outer)) = small else {
            return p;
        };
        notes.push(format!("cut a {:.0} m loop", if outer { (n - (j - i)) as f64 * STEP } else { (j - i) as f64 * STEP }));
        p = if outer { p[i + 1..=j].to_vec() } else { p[..=i].iter().chain(p[j + 1..].iter()).copied().collect() };
        p = resample(&p, STEP);
    }
    p
}

/// Finds the stretch that makes the best start/finish straight and lays it straight.
/// Returns the index of its first point.
fn straighten_start(p: &mut [DVec2], length: f64, avoid: &[usize]) -> (usize, usize) {
    let n = p.len();
    let blend = (40.0 / STEP) as usize;
    // Try the full length first, then shorter straights, until one fits the drawing.
    let mut choice = None;
    for frac in [1.0, 0.85, 0.7, 0.55] {
        let w = (length * frac / STEP).round() as usize;
        let mut best = (f64::INFINITY, 0usize);
        for s in 0..n {
            let near_cross = avoid.iter().any(|&c| {
                let d = (c + n - s) % n;
                d < w + 2 * blend || n - d < 2 * blend
            });
            if near_cross {
                continue;
            }
            let a = p[s];
            let b = p[(s + w) % n];
            let dir = (b - a).normalize_or_zero();
            let mut dev: f64 = 0.0;
            for j in 0..=w {
                let q = p[(s + j) % n] - a;
                dev = dev.max(q.perp_dot(dir).abs());
            }
            let shrink = (1.0 - a.distance(b) / (w as f64 * STEP)).max(0.0) * 100.0;
            let cost = dev + shrink;
            if cost < best.0 {
                best = (cost, s);
            }
        }
        if best.0 < 0.06 * length * frac + 4.0 {
            choice = Some((best.1, w));
            break;
        }
        // A circuit needs somewhere to start and a pit lane: as a last resort, straighten the
        // shortest stretch even if that bends the drawing a little more.
        if frac == 0.55 && best.0 < 0.25 * length * frac {
            choice = Some((best.1, w));
        }
    }
    let Some((s, w)) = choice else {
        // Nothing in the drawing is close to straight: keep it as drawn and start on
        // the gentlest stretch.
        let k = curvature(p, 3);
        let w = (0.55 * length / STEP) as usize;
        let s = (0..n).min_by(|&a, &b| {
            let ca: f64 = (0..w).map(|j| k[(a + j) % n].abs()).sum();
            let cb: f64 = (0..w).map(|j| k[(b + j) % n].abs()).sum();
            ca.total_cmp(&cb)
        });
        return (s.unwrap_or(0), 0);
    };
    let a = p[s];
    let b = p[(s + w) % n];
    let orig: Vec<DVec2> = p.to_vec();
    for j in 0..=w {
        p[(s + j) % n] = a.lerp(b, j as f64 / w as f64);
    }
    for j in 1..=blend {
        let t = j as f64 / (blend + 1) as f64;
        let ease = t * t * (3.0 - 2.0 * t);
        let before = wrap(s as i64 - j as i64, n);
        let along = a + (a - b).normalize() * (j as f64 * STEP);
        p[before] = along.lerp(orig[before], ease);
        let after = (s + w + j) % n;
        let along = b + (b - a).normalize() * (j as f64 * STEP);
        p[after] = along.lerp(orig[after], ease);
    }
    (s, w)
}

fn crossing_points(p: &[DVec2]) -> Vec<(usize, usize, DVec2, f64)> {
    intersections(p)
        .into_iter()
        .map(|(i, t, j, _)| {
            let n = p.len();
            let x = p[i].lerp(p[(i + 1) % n], t);
            let da = (p[(i + 1) % n] - p[i]).normalize();
            let db = (p[(j + 1) % n] - p[j]).normalize();
            let angle = da.dot(db).abs().clamp(0.0, 1.0).acos();
            (i, j, x, angle)
        })
        .collect()
}

/// One relaxation step. Returns how far the worst violation is from the rules (0 when clean).
fn relax(p: &mut Vec<DVec2>, params: &SketchParams, locked: &[bool]) -> f64 {
    let n = p.len();
    let mut worst: f64 = 0.0;
    let mut push = vec![DVec2::ZERO; n];
    // Tight corners: smooth locally.
    let k = curvature(p, 2);
    let mut tight = vec![false; n];
    for i in 0..n {
        let excess = k[i].abs() * params.min_radius - 1.0;
        if excess > 0.0 {
            worst = worst.max(excess);
            for d in -3i64..=3 {
                tight[wrap(i as i64 + d, n)] = true;
            }
        }
    }
    // Crossings: everything near a crossing is allowed to be close; shallow ones get twisted open.
    let crosses = crossing_points(p);
    let near_cross = |q: DVec2| crosses.iter().any(|c| c.2.distance(q) < params.min_separation * 1.6);
    let min_angle = params.min_cross_angle_deg.to_radians();
    for &(i, j, x, angle) in &crosses {
        if angle >= min_angle {
            continue;
        }
        worst = worst.max((min_angle - angle) / min_angle);
        // Rotate each branch about the crossing, in opposite directions.
        let da = (p[(i + 1) % n] - p[i]).normalize();
        let db = (p[(j + 1) % n] - p[j]).normalize();
        // The angle is between the lines, not the directions of travel.
        let db = if da.dot(db) < 0.0 { -db } else { db };
        let sign = da.perp_dot(db).signum();
        let reach = (90.0 / STEP) as i64;
        for (centre, dir) in [(i, -sign), (j, sign)] {
            for d in -reach..=reach {
                let idx = wrap(centre as i64 + d, n);
                let w = 0.5 * (1.0 + (std::f64::consts::PI * d as f64 / reach as f64).cos());
                let ang = dir * 0.02 * w;
                let r = p[idx] - x;
                let rot = DVec2::new(r.x * ang.cos() - r.y * ang.sin(), r.x * ang.sin() + r.y * ang.cos());
                push[idx] += (x + rot) - p[idx];
            }
        }
    }
    // Parts of the track that run too close without crossing: push apart.
    let sep = params.min_separation;
    let window = ((sep * 2.5) / STEP) as usize;
    let cell = sep;
    let mut grid: std::collections::HashMap<(i64, i64), Vec<usize>> = std::collections::HashMap::new();
    for (i, q) in p.iter().enumerate() {
        grid.entry(((q.x / cell).floor() as i64, (q.y / cell).floor() as i64)).or_default().push(i);
    }
    for i in 0..n {
        let q = p[i];
        let (gx, gz) = ((q.x / cell).floor() as i64, (q.y / cell).floor() as i64);
        for dx in -1..=1 {
            for dz in -1..=1 {
                let Some(list) = grid.get(&(gx + dx, gz + dz)) else { continue };
                for &j in list {
                    let gap = (j + n - i) % n;
                    if gap.min(n - gap) <= window {
                        continue;
                    }
                    let d = q.distance(p[j]);
                    if d >= sep || near_cross(q) {
                        continue;
                    }
                    worst = worst.max((sep - d) / sep);
                    let away = if d > 1e-6 { (q - p[j]) / d } else { DVec2::X };
                    push[i] += away * (sep - d) * 0.25;
                }
            }
        }
    }
    // Spread the pushes along the track so nothing kinks, then apply.
    let push = gaussian(&push, 3.0);
    for i in 0..n {
        if !locked[i] {
            p[i] += push[i];
        }
    }
    for _ in 0..3 {
        let src = p.clone();
        for i in 0..n {
            if tight[i] && !locked[i] {
                p[i] = 0.25 * src[wrap(i as i64 - 1, n)] + 0.5 * src[i] + 0.25 * src[(i + 1) % n];
            }
        }
    }
    worst
}

fn rescale(p: &mut [DVec2], target: f64) {
    let c = p.iter().copied().sum::<DVec2>() / p.len() as f64;
    let k = target / perimeter(p);
    for q in p.iter_mut() {
        *q = c + (*q - c) * k;
    }
}

pub fn clean_sketch(stroke: &[(f64, f64)], params: &SketchParams) -> Result<CleanSketch, SketchError> {
    let mut notes = Vec::new();
    let mut raw: Vec<DVec2> = Vec::new();
    for &(x, y) in stroke {
        let q = DVec2::new(x, y);
        if raw.last().map_or(true, |l: &DVec2| l.distance(q) > 1e-6) {
            raw.push(q);
        }
    }
    if raw.len() < 8 {
        return Err(SketchError::TooFewPoints);
    }
    let total = perimeter(&raw);
    if total < 1e-6 {
        return Err(SketchError::TooSmall);
    }
    let gap = raw[0].distance(*raw.last().unwrap());
    if gap > 0.15 * total {
        notes.push(format!("closed a gap of {:.0}% of the stroke", gap / total * 100.0));
    }
    let k = params.target_length / total;
    let mut p: Vec<DVec2> = raw.iter().map(|q| *q * k).collect();
    p = resample(&p, STEP);
    p = cut_small_loops(p, params.min_loop, &mut notes);
    p = gaussian(&p, 3.5);
    rescale(&mut p, params.target_length);
    p = resample(&p, STEP);

    let crosses: Vec<usize> = crossing_points(&p).iter().flat_map(|c| [c.0, c.1]).collect();
    let (start, w) = straighten_start(&mut p, params.start_straight, &crosses);
    p.rotate_left(start);
    let blend = (40.0 / STEP) as usize;
    let lock = |len: usize| -> Vec<bool> { (0..len).map(|i| i > blend && i + blend < w).collect() };
    let mut locked = lock(p.len());

    let mut residual = 0.0;
    for it in 0..params.iterations {
        residual = relax(&mut p, params, &locked);
        if it % 10 == 9 {
            // Keep the length and the spacing honest; the straight stays at the start.
            let n0 = p.len();
            rescale(&mut p, params.target_length);
            let count = (perimeter(&p) / STEP).round() as usize;
            if count != n0 {
                p = resample_n(&p, count);
                locked = lock(p.len());
            }
        }
        if residual < 0.02 && it > 20 {
            break;
        }
    }
    if residual >= 0.02 {
        notes.push(format!("relaxation stopped with {:.0}% of a rule still broken", residual * 100.0));
    }
    // Track::new starts the lap START_SHIFT metres after the first control point. Put the
    // line late on the straight: the pit lane needs about 145 m before it (its entry also
    // has to clear the run-off of the corner before) and about 120 m after it.
    let straight = w as f64 * STEP;
    let line = straight - (0.45 * straight).min(120.0);
    let lead = ((line - START_SHIFT) / STEP).round() as i64;
    let mut lap = p.clone();
    let k = lead.rem_euclid(lap.len() as i64) as usize;
    lap.rotate_left(k);
    let mut cps = resample(&lap, params.control_spacing);
    // Centre the drawing on x = 0 and start it at z = 0, so the game can place it away
    // from the proving ground the same way whatever the drawing's units were.
    let (lo, hi) = cps.iter().fold((DVec2::splat(f64::MAX), DVec2::splat(f64::MIN)), |(lo, hi), q| (lo.min(*q), hi.max(*q)));
    let shift = DVec2::new(-0.5 * (lo.x + hi.x), -lo.y);
    for q in cps.iter_mut().chain(p.iter_mut()) {
        *q += shift;
    }
    Ok(CleanSketch {
        control_points: cps.iter().map(|q| (q.x, q.y)).collect(),
        outline: p.iter().map(|q| (q.x, q.y)).collect(),
        notes,
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Structure {
    Bridge,
    Tunnel,
    /// Part of a group of crossings too close to build independent abutments.
    Flyover,
}

/// Where the track passes over itself. `over` and `under` are track point indices.
#[derive(Clone, Copy, Debug)]
pub struct Crossing {
    pub a: usize,
    pub b: usize,
    /// Common stations for the two branches when ranking a stack by height.
    pub(crate) branches: [usize; 2],
    pub angle: f64,
    pub over: usize,
    pub under: usize,
    pub kind: Structure,
    /// Half-length, in track points, of the over road's span that is carried by the structure.
    pub span: usize,
}

/// Half-span before the elevation search allows for skew and curves in a stack.
pub(crate) fn crossing_span(angle: f64) -> usize {
    let corridor_half = HALF_WIDTH + CURB_WIDTH + 6.0;
    ((corridor_half / angle.sin().max(0.3) + 6.0) / SAMPLE_SPACING).ceil() as usize
}

/// Finds where the sampled track crosses itself. The elevation search decides
/// the over/under order from the landscape.
pub fn find_crossings(t: &Track, seed: u64) -> Vec<Crossing> {
    let p: Vec<DVec2> = t.points.iter().map(|q| DVec2::new(q.x, q.z)).collect();
    let mut rng = Rng::new(seed.wrapping_mul(7919).wrapping_add(3));
    let mut crossings: Vec<_> = intersections(&p)
        .into_iter()
        .map(|(i, ti, j, uj)| {
            let n = p.len();
            let a = if ti < 0.5 { i } else { (i + 1) % n };
            let b = if uj < 0.5 { j } else { (j + 1) % n };
            let da = (p[(i + 1) % n] - p[i]).normalize();
            let db = (p[(j + 1) % n] - p[j]).normalize();
            let angle = da.dot(db).abs().clamp(0.0, 1.0).acos();
            let kind = if rng.randf() < 0.5 { Structure::Bridge } else { Structure::Tunnel };
            let span = crossing_span(angle);
            Crossing { a, b, branches: [a, b], angle, over: a, under: b, kind, span }
        })
        .collect();
    // A portal, return wall or bank of earth for one crossing would close the
    // next one. Test both branches before choosing which one will be on top.
    if crossings.len() < 2 {
        return crossings;
    }
    let mut branch: Vec<_> = (0..p.len()).collect();
    for i in 0..crossings.len() {
        for j in 0..i {
            let (c, d) = (crossings[i], crossings[j]);
            for a in [c.a, c.b] {
                for b in [d.a, d.b] {
                    let gap = a.abs_diff(b);
                    if gap.min(p.len() - gap) > c.span + d.span + 4 {
                        continue;
                    }
                    crossings[i].kind = Structure::Flyover;
                    crossings[j].kind = Structure::Flyover;
                    // Join transitively, including across the start line.
                    let (lo, hi) = (branch[a].min(branch[b]), branch[a].max(branch[b]));
                    if lo != hi {
                        for id in &mut branch {
                            if *id == hi {
                                *id = lo;
                            }
                        }
                    }
                }
            }
        }
    }
    for c in &mut crossings {
        c.branches = [branch[c.a], branch[c.b]];
    }
    crossings
}

/// Checks a built track against the rules the cleaner aims for. Used by tests and the report.
#[derive(Clone, Debug, Default)]
pub struct Audit {
    pub length: f64,
    pub min_radius: f64,
    pub min_separation: f64,
    pub crossings: usize,
    pub min_cross_angle_deg: f64,
    pub start_straight: f64,
}

pub fn audit(t: &Track, params: &SketchParams) -> Audit {
    let n = t.n();
    let p: Vec<DVec2> = t.points.iter().map(|q| DVec2::new(q.x, q.z)).collect();
    let k = curvature(&p, 3);
    let min_radius = k.iter().map(|c| 1.0 / c.abs().max(1e-9)).fold(f64::INFINITY, f64::min);
    let crosses = crossing_points(&p);
    let window = ((params.min_separation * 2.5) / SAMPLE_SPACING) as usize;
    let mut min_sep = f64::INFINITY;
    for i in 0..n {
        if crosses.iter().any(|c| c.2.distance(p[i]) < params.min_separation * 1.6) {
            continue;
        }
        for j in i + 1..n {
            let gap = j - i;
            if gap.min(n - gap) <= window || crosses.iter().any(|c| c.2.distance(p[j]) < params.min_separation * 1.6) {
                continue;
            }
            min_sep = min_sep.min(p[i].distance(p[j]));
        }
    }
    let mut straight = 0.0f64;
    let mut run = 0.0;
    for i in 0..2 * n {
        if t.curvature[i % n].abs() < STRAIGHT_CURVATURE {
            run += SAMPLE_SPACING;
            straight = straight.max(run);
        } else {
            run = 0.0;
        }
    }
    Audit {
        length: t.length,
        min_radius,
        min_separation: min_sep,
        crossings: crosses.len(),
        min_cross_angle_deg: crosses.iter().map(|c| c.3.to_degrees()).fold(90.0, f64::min),
        start_straight: straight.min(t.length),
    }
}
