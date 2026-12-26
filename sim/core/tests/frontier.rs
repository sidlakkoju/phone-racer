use glam::DVec3;
use racer_core::frontier::{Area, Biome, Frontier, FrontierBuild, Tile, BIOMES, WATER};
use std::collections::HashMap;
use std::time::Instant;

const RUNWAY: Area = Area { x0: -3300.0, z0: -728.0, x1: 3300.0, z1: -652.0 };
const TAXIWAY: Area = Area { x0: 43.0, z0: -652.0, x1: 77.0, z1: -642.0 };
const LOT: Area = Area { x0: -192.0, z0: -642.0, x1: 192.0, z1: -258.0 };
const CUTS: [Area; 3] = [RUNWAY, TAXIWAY, LOT];

fn worlds() -> Vec<Vec<Area>> {
    // The stock circuit, a small drawing, the widest and tallest long ones, and one whose
    // edges fall between grid lines.
    [(-510.0, -10.0, 510.0, 770.0), (-450.0, -55.0, 450.0, 700.0), (-1150.0, -55.0, 1150.0, 900.0), (-420.0, -55.0, 420.0, 2150.0), (-803.7, -58.3, 611.9, 1204.6)]
        .iter()
        .map(|&(x0, z0, x1, z1)| vec![RUNWAY, LOT, Area { x0, z0, x1, z1 }])
        .collect()
}

fn build(f: &Frontier, cell: f64) -> FrontierBuild {
    let mut b = FrontierBuild::new(f, &CUTS, cell);
    b.finish_with_workers(f, 8);
    b
}

/// Every world at both spacings, side by side.
fn each_build(check: impl Fn(&str, &Frontier, &FrontierBuild) + Sync) {
    std::thread::scope(|s| {
        for (k, areas) in worlds().into_iter().enumerate() {
            for cell in [4.0, 16.0] {
                let (check, areas) = (&check, areas.clone());
                s.spawn(move || {
                    let f = Frontier::eroded(&areas, cell, 7);
                    check(&format!("world {k} at {cell} m"), &f, &build(&f, cell));
                });
            }
        }
    });
}

fn key(p: DVec3) -> (i64, i64, i64) {
    ((p.x * 1000.0).round() as i64, (p.y * 1000.0).round() as i64, (p.z * 1000.0).round() as i64)
}

fn triangles(tiles: &[Tile]) -> usize {
    tiles.iter().map(|t| t.tris.len() / 3).sum()
}

#[test]
fn every_area_stays_flat_and_inside() {
    for areas in worlds() {
        let f = Frontier::eroded(&areas, 16.0, 7);
        for a in &areas {
            for i in 0..=60 {
                for j in 0..=60 {
                    let (x, z) = (a.x0 + (a.x1 - a.x0) * i as f64 / 60.0, a.z0 + (a.z1 - a.z0) * j as f64 / 60.0);
                    assert!(f.distance(x, z) <= -10.0 + 1e-9, "{x} {z}: {}", f.distance(x, z));
                    assert_eq!(f.height(x, z), 0.0);
                }
            }
        }
    }
}

#[test]
fn every_biome_holds_part_of_the_perimeter() {
    for areas in worlds() {
        let f = Frontier::eroded(&areas, 16.0, 7);
        let mut seen = [0usize; BIOMES];
        for i in -300..300 {
            for j in -200..300 {
                let (x, z) = (i as f64 * 16.0, j as f64 * 16.0);
                if (0.0..60.0).contains(&f.distance(x, z)) {
                    let w = f.weights(x, z);
                    seen[(0..BIOMES).max_by(|&a, &b| w[a].total_cmp(&w[b])).unwrap()] += 1;
                }
            }
        }
        println!("{seen:?}");
        // 16 m squares in a 60 m band: 60 of them is about 250 m of the edge.
        assert!(seen.iter().all(|&n| n >= 60), "{seen:?}");
    }
}

/// Follow the wall from panel to panel: one closed loop, round every area.
#[test]
fn walls_are_one_closed_loop() {
    for areas in worlds() {
        let f = Frontier::eroded(&areas, 16.0, 7);
        let b = build(&f, 16.0);
        let at = |p: DVec3| ((p.x * 100.0).round() as i64, (p.z * 100.0).round() as i64);
        let mut next: HashMap<_, Vec<_>> = HashMap::new();
        for q in b.walls.chunks(6) {
            next.entry(at(q[0])).or_default().push(at(q[1]));
            next.entry(at(q[1])).or_default().push(at(q[0]));
        }
        assert!(next.len() > 1000);
        assert!(next.values().all(|n| n.len() % 2 == 0), "a panel has an open end");
        let mut todo = vec![*next.keys().next().unwrap()];
        let mut met = std::collections::HashSet::new();
        while let Some(p) = todo.pop() {
            if met.insert(p) {
                todo.extend(&next[&p]);
            }
        }
        assert_eq!(met.len(), next.len(), "the wall has more than one loop");
        for a in &areas {
            for (x, z) in [(a.x0, a.z0), (a.x1, a.z0), (a.x0, a.z1), (a.x1, a.z1)] {
                // An odd number of panels lies to the east of a point inside.
                let crossed = b.walls.chunks(6).filter(|q| {
                    let (p, r) = (q[0], q[1]);
                    (p.z > z) != (r.z > z) && p.x + (r.x - p.x) * (z - p.z) / (r.z - p.z) > x
                }).count();
                assert_eq!(crossed % 2, 1, "{x} {z} is outside the wall");
            }
        }
    }
}

/// Roll a car over the solid ground from the flat: up anything under 45 degrees, down
/// anything, until the water is over its wheels. Nature should stop it before the wall.
#[test]
fn nature_stops_a_car_before_the_wall() {
    each_build(|name, f, b| {
        let tris: Vec<&[DVec3]> = b.solid.iter().flat_map(|s| s.chunks_exact(3)).collect();
        let mut sides: HashMap<_, Vec<usize>> = HashMap::new();
        for (k, t) in tris.iter().enumerate() {
            for e in 0..3 {
                let (p, q) = (key(t[e]), key(t[(e + 1) % 3]));
                sides.entry((p.min(q), p.max(q))).or_default().push(k);
            }
        }
        let mid = |k: usize| (tris[k][0] + tris[k][1] + tris[k][2]) / 3.0;
        let steep = |k: usize| (tris[k][1] - tris[k][0]).cross(tris[k][2] - tris[k][0]).normalize().y < std::f64::consts::FRAC_1_SQRT_2;
        let mut met = vec![false; tris.len()];
        let mut todo: Vec<usize> = (0..tris.len()).filter(|&k| tris[k].iter().all(|p| p.y == 0.0)).collect();
        let (mut out, mut shut) = (HashMap::new(), HashMap::new());
        for &k in &todo {
            met[k] = true;
        }
        while let Some(k) = todo.pop() {
            let p = mid(k);
            if f.distance(p.x, p.z) > f.wall_at(p.x, p.z) + 25.0 {
                out.insert(((p.x / 32.0) as i64, (p.z / 32.0) as i64), p);
                continue;
            }
            for e in 0..3 {
                let (a, c) = (key(tris[k][e]), key(tris[k][(e + 1) % 3]));
                for &n in &sides[&(a.min(c), a.max(c))] {
                    let q = mid(n);
                    if !met[n] && q.y > WATER - 1.0 && (!steep(n) || q.y < p.y) {
                        met[n] = true;
                        todo.push(n);
                    }
                }
            }
        }
        for q in b.walls.chunks(6) {
            shut.insert(((q[0].x / 32.0) as i64, (q[0].z / 32.0) as i64), ());
        }
        let mut by = [0; BIOMES];
        for p in out.values() {
            let w = f.weights(p.x, p.z);
            by[(0..BIOMES).max_by(|&a, &b| w[a].total_cmp(&w[b])).unwrap()] += 1;
        }
        println!("{name}: without the wall a car gets out in {} of {} stretches {by:?}", out.len(), shut.len());
        // Mostly along gaps between two places. Coarse cells climb more gently.
        // Trees fill the forest's slopes.
        let gaps = out.len() - by[Biome::Forest as usize];
        assert!(gaps * if name.contains("16 m") { 4 } else { 10 } < shut.len(), "{name}: too much of the edge can be driven over");
    });
}

/// Every edge of the drawn flat ground and land has a neighbour, except at the pavement,
/// where the land goes under water and past where anyone can look.
#[test]
fn the_ground_has_no_cracks() {
    each_build(|name, f, b| {
        let mut edges: HashMap<_, (i32, DVec3, DVec3)> = HashMap::new();
        let mut add = |t: [DVec3; 3]| {
            assert!((t[1] - t[0]).cross(t[2] - t[0]).y > 0.0, "{name}: {t:?} faces down");
            for e in 0..3 {
                let (p, q) = (t[e], t[(e + 1) % 3]);
                let (a, c) = (key(p), key(q));
                edges.entry((a.min(c), a.max(c))).or_insert((0, p, q)).0 += if a < c { 1 } else { -1 };
            }
        };
        b.meadow.chunks_exact(3).for_each(|t| add([t[0], t[1], t[2]]));
        for t in &b.land {
            t.tris.chunks_exact(3).for_each(|k| add([0, 1, 2].map(|e| t.verts[k[e] as usize])));
        }
        // Cells are cut to fit round the pavement.
        let paved = |p: DVec3| CUTS.iter().any(|c| p.x > c.x0 - 16.0 && p.x < c.x1 + 16.0 && p.z > c.z0 - 16.0 && p.z < c.z1 + 16.0);
        let open: Vec<_> = edges.values().filter(|(n, p, q)| {
            *n != 0 && !(paved(*p) && paved(*q)) && p.y.max(q.y) > WATER - 1.0 && f.distance(p.x, p.z) < 260.0
        }).collect();
        assert!(open.is_empty(), "{name}: {} open edges, such as {:?}", open.len(), &open[..open.len().min(4)]);
        let area = |t: &[DVec3]| (t[1] - t[0]).cross(t[2] - t[0]).y * 0.5;
        let (drawn, listed): (f64, f64) = (b.meadow.chunks_exact(3).map(area).sum(), b.flat.iter().map(|a| (a.x1 - a.x0) * (a.z1 - a.z0)).sum());
        // Edges beside coarser cells lean a little.
        assert!((drawn - listed).abs() < 200.0, "{name}: {drawn} m2 of meadow, {listed} in rectangles");
    });
}

/// What a car drives on is what it sees.
#[test]
fn the_solid_ground_is_the_drawn_ground() {
    each_build(|name, f, b| {
        let set = |t: &[DVec3]| {
            let mut k = [key(t[0]), key(t[1]), key(t[2])];
            k.sort();
            k
        };
        let solid: std::collections::HashSet<_> = b.solid.iter().flat_map(|s| s.chunks_exact(3)).map(set).collect();
        for t in &b.land {
            for k in t.tris.chunks_exact(3) {
                let p = [0, 1, 2].map(|e| t.verts[k[e] as usize]);
                if p.iter().any(|p| f.distance(p.x, p.z) < f.wall_at(p.x, p.z)) {
                    assert!(solid.contains(&set(&p)), "{name}: {p:?} is drawn but not solid");
                }
            }
        }
    });
}

#[test]
fn workers_build_the_same_world() {
    let areas = &worlds()[0];
    for cell in [4.0, 16.0] {
        let t = Instant::now();
        let f = Frontier::eroded(areas, cell, 7);
        println!("erosion {:?}", t.elapsed());
        let mut a = FrontierBuild::new(&f, &CUTS, cell);
        let (t, mut longest, mut steps) = (Instant::now(), 0.0f64, 0);
        loop {
            let one = Instant::now();
            let done = a.step(&f);
            longest = longest.max(one.elapsed().as_secs_f64() * 1e3);
            steps += 1;
            if done {
                break;
            }
        }
        let single = t.elapsed();
        let t = Instant::now();
        let b = build(&f, cell);
        println!("{cell} m: one thread {single:?} in {steps} steps, the longest {longest:.2} ms; eight threads {:?}", t.elapsed());
        println!("  land {} tiles {} tris, water {} tiles {} tris, meadow {} tris, solid {} pieces {} tris, wall {} tris",
            a.land.len(), triangles(&a.land), a.water.len(), triangles(&a.water), a.meadow.len() / 3, a.solid.len(), a.solid.iter().map(|s| s.len() / 3).sum::<usize>(), a.walls.len() / 3);
        assert_eq!(a.solid, b.solid);
        assert_eq!(a.flat, b.flat);
        assert_eq!(a.meadow, b.meadow);
        assert_eq!(a.walls, b.walls);
        for (a, b) in [(&a.land, &b.land), (&a.water, &b.water)] {
            assert_eq!(a.len(), b.len());
            assert!(a.iter().zip(b).all(|(a, b)| a.verts == b.verts && a.normals == b.normals && a.uv == b.uv && a.tris == b.tris));
        }
        assert!(a.water.iter().all(|t| t.verts.iter().all(|v| v.y == WATER)));
    }
}

/// Open sides of the water's triangles run only along dry cells: no point of a neighbour
/// lies inside one, and no side is used twice the same way.
#[test]
fn the_water_has_no_seams() {
    each_build(|name, _, b| {
        let mut sides = HashMap::new();
        let mut area = 0.0;
        for t in &b.water {
            for k in t.tris.chunks_exact(3) {
                let p = [0, 1, 2].map(|e| t.verts[k[e] as usize]);
                let up = (p[1] - p[0]).cross(p[2] - p[0]).y;
                assert!(up > 0.0, "{name}: {p:?} faces down");
                area += up * 0.5;
                for e in 0..3 {
                    assert!(sides.insert((key(p[e]), key(p[(e + 1) % 3])), ()).is_none(), "{name}: water twice at {:?}", p[e]);
                }
            }
        }
        let ends: std::collections::HashSet<_> = sides.keys().map(|s| s.0).collect();
        let open = sides.keys().filter(|s| !sides.contains_key(&(s.1, s.0))).copied().collect::<Vec<_>>();
        for (p, q) in &open {
            let long = (p.0 - q.0).abs().max((p.2 - q.2).abs());
            let step = 2000;
            for k in 1..long / step {
                let at = (p.0 + (q.0 - p.0).signum() * k * step, p.1, p.2 + (q.2 - p.2).signum() * k * step);
                assert!(!ends.contains(&at), "{name}: a seam at {at:?}");
            }
        }
        println!("{name}: water {} tris in {} tiles, {:.0} km2, {} open sides", triangles(&b.water), b.water.len(), area / 1e6, open.len());
    });
}

/// The open ground before the hills swells, but a car at 60 m/s keeps its weight on it.
#[test]
fn the_swells_do_not_throw_a_car() {
    for areas in worlds() {
        let f = Frontier::eroded(&areas, 4.0, 7);
        let (mut most, mut low, mut high) = (0.0f64, 0.0f64, 0.0f64);
        for i in -500..500 {
            for j in -160..300 {
                let (x, z) = (i as f64 * 8.0, j as f64 * 8.0);
                let d = f.distance(x, z);
                if !(0.0..50.0).contains(&d) {
                    continue;
                }
                let w = f.weights(x, z);
                if w[Biome::Mountain as usize] + w[Biome::Forest as usize] < 0.97 {
                    continue;
                }
                let h = f.height(x, z);
                (low, high) = (low.min(h), high.max(h));
                for (a, b) in [(6.0, 0.0), (0.0, 6.0), (4.24, 4.24), (4.24, -4.24)] {
                    let bend = (f.height(x + a, z + b) + f.height(x - a, z - b) - 2.0 * h) / 36.0;
                    most = most.max(-bend * 3600.0);
                }
            }
        }
        println!("swells from {low:.1} to {high:.1} m, lift at most {:.2} g", most / 9.81);
        assert!(high - low > 1.5 && most < 7.0, "{most}");
    }
}
