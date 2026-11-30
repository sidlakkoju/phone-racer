mod common;
use glam::DVec3;
use racer_core::limits::CarLimits;
use racer_core::line::{control_points_hash, RacingLine};
use racer_core::skill::AiSkill;
use racer_core::track::{Track, DEFAULT_CONTROL_POINTS};
use racer_core::track_tune::TrackTune;
use racer_core::tuning::CarTuning;
use std::collections::BTreeMap;
use std::sync::Arc;

#[derive(Debug, Clone)]
enum J {
    Null,
    Bool(bool),
    Num(f64),
    Str(String),
    Arr(Vec<J>),
    Obj(BTreeMap<String, J>),
}

struct P<'a> {
    b: &'a [u8],
    i: usize,
}

impl<'a> P<'a> {
    fn ws(&mut self) {
        while self.i < self.b.len() && (self.b[self.i] as char).is_whitespace() {
            self.i += 1;
        }
    }

    fn val(&mut self) -> J {
        self.ws();
        match self.b[self.i] {
            b'{' => {
                self.i += 1;
                let mut m = BTreeMap::new();
                loop {
                    self.ws();
                    if self.b[self.i] == b'}' {
                        self.i += 1;
                        break;
                    }
                    let J::Str(k) = self.val() else { panic!("key") };
                    self.ws();
                    self.i += 1;
                    let v = self.val();
                    m.insert(k, v);
                    self.ws();
                    if self.b[self.i] == b',' {
                        self.i += 1;
                    }
                }
                J::Obj(m)
            }
            b'[' => {
                self.i += 1;
                let mut a = Vec::new();
                loop {
                    self.ws();
                    if self.b[self.i] == b']' {
                        self.i += 1;
                        break;
                    }
                    a.push(self.val());
                    self.ws();
                    if self.b[self.i] == b',' {
                        self.i += 1;
                    }
                }
                J::Arr(a)
            }
            b'"' => {
                self.i += 1;
                let mut s = String::new();
                while self.b[self.i] != b'"' {
                    if self.b[self.i] == b'\\' {
                        self.i += 1;
                    }
                    s.push(self.b[self.i] as char);
                    self.i += 1;
                }
                self.i += 1;
                J::Str(s)
            }
            b't' => {
                self.i += 4;
                J::Bool(true)
            }
            b'f' => {
                self.i += 5;
                J::Bool(false)
            }
            b'n' => {
                self.i += 4;
                J::Null
            }
            _ => {
                let st = self.i;
                while self.i < self.b.len() && matches!(self.b[self.i], b'-' | b'+' | b'.' | b'e' | b'E' | b'0'..=b'9') {
                    self.i += 1;
                }
                J::Num(std::str::from_utf8(&self.b[st..self.i]).unwrap().parse().unwrap())
            }
        }
    }
}

impl J {
    fn get(&self, k: &str) -> &J {
        match self {
            J::Obj(m) => m.get(k).unwrap_or_else(|| panic!("missing {k}")),
            _ => panic!("not object"),
        }
    }
    fn f(&self) -> f64 {
        match self {
            J::Num(x) => *x,
            J::Bool(b) => *b as i32 as f64,
            _ => panic!("not number"),
        }
    }
    fn s(&self) -> String {
        match self {
            J::Str(s) => s.clone(),
            _ => panic!("not string"),
        }
    }
    fn arr(&self) -> &Vec<J> {
        match self {
            J::Arr(a) => a,
            _ => panic!("not array"),
        }
    }
    fn fv(&self) -> Vec<f64> {
        self.arr().iter().map(|x| x.f()).collect()
    }
}

fn load(name: &str) -> Option<J> {
    let text = common::data(name);
    Some(P { b: text.as_bytes(), i: 0 }.val())
}

fn rel_err(a: f64, b: f64) -> f64 {
    (a - b).abs() / b.abs().max(1.0)
}

fn max_rel(name: &str, got: &[f64], want: &[f64]) -> f64 {
    assert_eq!(got.len(), want.len(), "{name} length");
    let mut worst = 0.0f64;
    let mut at = 0;
    for i in 0..got.len() {
        let e = rel_err(got[i], want[i]);
        if e > worst {
            worst = e;
            at = i;
        }
    }
    println!("{name:<22} max rel err {worst:.3e} at {at}");
    worst
}

fn check(name: &str, got: &[f64], want: &[f64], tol: f64) {
    let e = max_rel(name, got, want);
    assert!(e <= tol, "{name}: {e} > {tol}");
}

fn godot_track() -> Track {
    let j = load("line_track.json").expect("line_track.json");
    let mut t = Track::default();
    let (px, py, pz) = (j.get("px").fv(), j.get("py").fv(), j.get("pz").fv());
    let (tx, ty, tz) = (j.get("tx").fv(), j.get("ty").fv(), j.get("tz").fv());
    t.points = (0..px.len()).map(|i| DVec3::new(px[i], py[i], pz[i])).collect();
    t.tangents = (0..tx.len()).map(|i| DVec3::new(tx[i], ty[i], tz[i])).collect();
    t.curvature = j.get("curvature").fv();
    t.curbed = j.get("curbed").fv().iter().map(|&c| c as u8).collect();
    t.length = j.get("length").f();
    t
}

fn setup() -> (Arc<Track>, Arc<CarLimits>) {
    (Arc::new(Track::default()), Arc::new(CarLimits::new(&CarTuning::default())))
}

fn setup_exact() -> (Arc<Track>, Arc<CarLimits>) {
    (Arc::new(godot_track()), Arc::new(CarLimits::new(&CarTuning::default())))
}

fn compare_line(tag: &str, line: &RacingLine, j: &J, tol: f64) {
    let geo = if tag.contains("exact") { 0.0 } else { 1e-4 };
    println!("--- {tag}");
    assert_eq!(line.signature(), j.get("signature").s(), "{tag} signature");
    assert_eq!(line.n, j.get("n").f() as usize);
    assert_eq!(line.stations, j.get("stations").f() as usize);
    println!("{tag} length rust {:.9} godot {:.9}", line.length, j.get("length").f());
    check(&format!("{tag} wmax_at"), &line.wmax_at, &j.get("wmax_at").fv(), 0.0);
    check(&format!("{tag} s_at"), &line.s_at, &j.get("s_at").fv(), geo);
    check(&format!("{tag} seg"), &line.seg, &j.get("seg").fv(), geo);
    let px: Vec<f64> = line.pts.iter().map(|p| p.x).collect();
    let sx: Vec<f64> = line.side2.iter().map(|p| p.x).collect();
    let sy: Vec<f64> = line.side2.iter().map(|p| p.y).collect();
    let tx: Vec<f64> = line.tan2.iter().map(|p| p.x).collect();
    check(&format!("{tag} pts.x"), &px, &j.get("pts_x").fv(), geo);
    check(&format!("{tag} side2.x"), &sx, &j.get("side_x").fv(), geo);
    check(&format!("{tag} side2.y"), &sy, &j.get("side_y").fv(), geo);
    check(&format!("{tag} tan2.x"), &tx, &j.get("tan_x").fv(), geo);
    check(&format!("{tag} line_d"), &line.line_d, &j.get("line_d").fv(), tol);
    check(&format!("{tag} line_kappa"), &line.line_kappa, &j.get("line_kappa").fv(), tol);
    check(&format!("{tag} line_v"), &line.line_v, &j.get("line_v").fv(), tol);
    check(&format!("{tag} line_t"), &line.line_t, &j.get("line_t").fv(), tol);
    let lap = j.get("lap_time").f();
    println!("{tag} lap_time rust {:.6} godot {:.6} rel {:.3e}", line.lap_time, lap, rel_err(line.lap_time, lap));
    assert!(rel_err(line.lap_time, lap) <= tol);
    let apexes: Vec<usize> = j.get("apexes").fv().iter().map(|&x| x as usize).collect();
    assert_eq!(line.apexes, apexes, "{tag} apexes differ (track geometry not bit-identical to race_track.gd?)");
    let zone: Vec<usize> = j.get("zone_of").fv().iter().map(|&x| x as usize).collect();
    assert_eq!(line.zone_of, zone, "{tag} zone_of");
    println!("{tag} apexes {:?}", line.apexes);
    for (k, name) in ["lane_v", "lane_t", "lane_d", "station_loss"].iter().enumerate() {
        let want = j.get(name).arr();
        let got = match k {
            0 => &line.lane_v,
            1 => &line.lane_t,
            2 => &line.lane_d,
            _ => &line.station_loss,
        };
        assert_eq!(got.len(), want.len());
        let mut worst = 0.0f64;
        for (g, w) in got.iter().zip(want) {
            let ww = w.fv();
            assert_eq!(g.len(), ww.len());
            for i in 0..g.len() {
                let e = if *name == "station_loss" { (g[i] - ww[i]).abs() } else { rel_err(g[i], ww[i]) };
                worst = worst.max(e);
            }
        }
        println!("{tag} {name:<14} max err {worst:.3e}");
        assert!(worst <= tol * 10.0, "{tag} {name}");
    }
    let want_ok = j.get("lane_ok").arr();
    for (g, w) in line.lane_ok.iter().zip(want_ok) {
        let ww: Vec<u8> = w.fv().iter().map(|&x| x as u8).collect();
        assert_eq!(g, &ww, "{tag} lane_ok");
    }
    let mut worst = 0.0f64;
    let mut idx_mismatch = 0;
    for p in j.get("probes").arr() {
        let s = p.get("s").f();
        assert_eq!(line.index_at(s), p.get("index_at").f() as usize);
        let pos = DVec3::new(p.get("px").f(), 0.5, p.get("pz").f());
        let idx = line.locate(pos, -1);
        if idx != p.get("locate").f() as usize {
            idx_mismatch += 1;
        }
        let vals = [
            (line.sample(&line.line_v, s), p.get("sample_v").f()),
            (line.sample(&line.line_d, s), p.get("sample_d").f()),
            (line.time_at(s), p.get("time_at").f()),
            (line.ds(s, line.length * 0.9 - s), p.get("ds").f()),
            (line.s_of(pos, idx), p.get("s_of").f()),
            (line.d_of(pos, idx), p.get("d_of").f()),
        ];
        for (g, w) in vals {
            worst = worst.max(rel_err(g, w));
        }
    }
    for (k, p) in j.get("probes").arr().iter().enumerate() {
        let g = line.s_after(p.get("s").f(), 1.7 + 0.3 * k as f64);
        worst = worst.max(rel_err(g, p.get("s_after").f()));
    }
    println!("{tag} probes max rel err {worst:.3e}, locate mismatches {idx_mismatch}");
    assert_eq!(idx_mismatch, 0);
    assert!(worst <= tol);
}

#[test]
fn track_matches_godot() {
    let Some(j) = load("line_track.json") else {
        println!("skipped: run game/tests/line_dump.gd first");
        return;
    };
    let track = Track::default();
    assert_eq!(track.n(), j.get("n").f() as usize, "track n");
    println!("track n {} length rust {:.6} godot {:.6}", track.n(), track.length, j.get("length").f());
    assert_eq!(control_points_hash(&DEFAULT_CONTROL_POINTS) as f64, j.get("hash").f(), "control point hash");
    let px: Vec<f64> = track.points.iter().map(|p| p.x).collect();
    let pz: Vec<f64> = track.points.iter().map(|p| p.z).collect();
    let tx: Vec<f64> = track.tangents.iter().map(|p| p.x).collect();
    let tz: Vec<f64> = track.tangents.iter().map(|p| p.z).collect();
    check("track px", &px, &j.get("px").fv(), 0.0);
    check("track pz", &pz, &j.get("pz").fv(), 0.0);
    check("track tx", &tx, &j.get("tx").fv(), 0.0);
    check("track tz", &tz, &j.get("tz").fv(), 0.0);
    check("track curvature", &track.curvature, &j.get("curvature").fv(), 0.0);
    let curbed: Vec<f64> = track.curbed.iter().map(|&c| c as f64).collect();
    check("track curbed", &curbed, &j.get("curbed").fv(), 0.0);
    assert_eq!(track.length, j.get("length").f());
}

#[test]
fn limits_match_godot() {
    let Some(j) = load("line_limits.json") else {
        println!("skipped");
        return;
    };
    let (_, l) = setup();
    assert_eq!(l.top_speed, j.get("top_speed").f());
    for k in ["mu_lat", "mu_brake", "downforce_k", "drag_k", "rolling", "brake_full"] {
        let g = match k {
            "mu_lat" => l.mu_lat,
            "mu_brake" => l.mu_brake,
            "downforce_k" => l.downforce_k,
            "drag_k" => l.drag_k,
            "rolling" => l.rolling,
            _ => l.brake_full,
        };
        assert!(rel_err(g, j.get(k).f()) < 1e-12, "{k}");
    }
    let vs: Vec<f64> = (0..250).map(|i| i as f64 * 0.37).collect();
    let acc: Vec<f64> = vs.iter().map(|&v| l.accel(v)).collect();
    let brk: Vec<f64> = vs.iter().map(|&v| l.braking(v)).collect();
    let lat: Vec<f64> = vs.iter().map(|&v| l.lateral(v)).collect();
    let cs: Vec<f64> = (0..250).map(|i| l.corner_speed(0.0004 * i as f64 - 0.05, 0.9 + 0.001 * i as f64)).collect();
    check("limits accel", &acc, &j.get("accel").fv(), 1e-6);
    check("limits braking", &brk, &j.get("braking").fv(), 1e-12);
    check("limits lateral", &lat, &j.get("lateral").fv(), 1e-12);
    check("limits corner_speed", &cs, &j.get("corner_speed").fv(), 1e-12);
}

#[test]
fn base_line_matches_godot() {
    let Some(j) = load("line_base.json") else {
        println!("skipped");
        return;
    };
    let (track, limits) = setup();
    let mut line = RacingLine::new(track, limits);
    let cache = common::file("reference_racing_line.tres");
    assert!(line.load_cache(&cache), "cache signature mismatch: {}", line.signature());
    line.build(Some(&cache));
    assert_eq!(line.lambda_used, j.get("lambda_used").f());
    compare_line("base", &line, &j, 1e-3);
    let centre = vec![0.0; line.n];
    let c = line.lap_time_for(&centre);
    println!("centre lap rust {c:.6} godot {:.6}", j.get("centre_lap").f());
    assert!(rel_err(c, j.get("centre_lap").f()) < 1e-5);
    let knots: Vec<f64> = (0..28).map(|k| ((k as f64 * 0.9).sin() * 2.5) as f32 as f64).collect();
    check("expand", &line.expand(&knots, line.n / 28), &j.get("expand").fv(), 1e-6);
    assert!(rel_err(line.knot_cost(&knots, line.n / 28, 0.002), j.get("knot_cost").f()) < 1e-5);
    let mut sm = vec![0.0; line.n];
    for h in [48usize, 32, 20, 12, 7, 4, 2] {
        line.smooth(&mut sm, h, if h > 4 { 400 } else { 200 });
    }
    check("smoothed", &sm, &j.get("smoothed").fv(), 1e-3);
    let out = common::scratch("racer_line_cache_roundtrip.tres");
    line.save_cache(&out).unwrap();
    let a = std::fs::read_to_string(&out).unwrap();
    let b = std::fs::read_to_string(&cache).unwrap();
    assert_eq!(a.trim_end(), b.trim_end(), "racing_line.tres round trip");
}

#[test]
fn base_line_exact_track() {
    let Some(j) = load("line_base.json") else {
        println!("skipped");
        return;
    };
    let (track, limits) = setup_exact();
    let mut line = RacingLine::new(track, limits);
    let cache = common::file("reference_racing_line.tres");
    assert!(line.load_cache(&cache), "cache signature mismatch: {}", line.signature());
    line.build(Some(&cache));
    assert_eq!(line.lambda_used, j.get("lambda_used").f());
    compare_line("base exact", &line, &j, 0.0);
    let centre = vec![0.0; line.n];
    let c = line.lap_time_for(&centre);
    println!("centre lap rust {c:.6} godot {:.6}", j.get("centre_lap").f());
    assert!(rel_err(c, j.get("centre_lap").f()) < 1e-5);
    let knots: Vec<f64> = (0..28).map(|k| ((k as f64 * 0.9).sin() * 2.5) as f32 as f64).collect();
    check("expand", &line.expand(&knots, line.n / 28), &j.get("expand").fv(), 1e-6);
    assert!(rel_err(line.knot_cost(&knots, line.n / 28, 0.002), j.get("knot_cost").f()) < 1e-5);
    let mut sm = vec![0.0; line.n];
    for h in [48usize, 32, 20, 12, 7, 4, 2] {
        line.smooth(&mut sm, h, if h > 4 { 400 } else { 200 });
    }
    check("smoothed", &sm, &j.get("smoothed").fv(), 1e-3);
    let out = common::scratch("racer_line_cache_roundtrip.tres");
    line.save_cache(&out).unwrap();
    let a = std::fs::read_to_string(&out).unwrap();
    let b = std::fs::read_to_string(&cache).unwrap();
    assert_eq!(a.trim_end(), b.trim_end(), "racing_line.tres round trip");
}

#[test]
fn solve_matches_godot() {
    let Some(j) = load("line_solve.json") else {
        println!("skipped");
        return;
    };
    let ms = j.get("ms").f();
    let (track, limits) = setup();
    let line = RacingLine::new(track, limits);
    let t0 = std::time::Instant::now();
    let d = line.solve(0.002);
    let lap = line.lap_time_for(&d);
    println!("solve rust {:.3} s lap {lap:.6}; godot {:.1} s lap {:.6}", t0.elapsed().as_secs_f64(), ms / 1000.0, j.get("lap").f());
    if ms > 40000.0 {
        println!("godot refine hit its 40 s budget; offsets not compared");
        return;
    }
    check("solve line_d", &d, &j.get("line_d").fv(), 1e-3);
    assert!(rel_err(lap, j.get("lap").f()) < 1e-4);
}

#[test]
fn solve_exact_track() {
    let Some(j) = load("line_solve.json") else {
        println!("skipped");
        return;
    };
    let ms = j.get("ms").f();
    let (track, limits) = setup_exact();
    let line = RacingLine::new(track, limits);
    let t0 = std::time::Instant::now();
    let d = line.solve(0.002);
    let lap = line.lap_time_for(&d);
    println!("solve rust {:.3} s lap {lap:.6}; godot {:.1} s lap {:.6}", t0.elapsed().as_secs_f64(), ms / 1000.0, j.get("lap").f());
    if ms > 40000.0 {
        println!("godot refine hit its 40 s budget; offsets not compared");
        return;
    }
    check("solve line_d", &d, &j.get("line_d").fv(), 1e-3);
    assert!(rel_err(lap, j.get("lap").f()) < 1e-4);
}

#[test]
fn tuned_line_matches_godot() {
    let Some(j) = load("line_tuned.json") else {
        println!("skipped");
        return;
    };
    let (track, limits) = setup();
    let path = common::file("reference_track_tune.tres");
    let tune = TrackTune::read_tres(&path).unwrap();
    let mut line = RacingLine::new(track, limits);
    line.build(Some(&common::file("reference_racing_line.tres")));
    line.set_margins(tune.edge_margin, tune.curb_reach);
    line.line_d = tune.line_offsets.clone();
    line.refresh();
    compare_line("tuned", &line, &j, 1e-3);
    assert_eq!(TrackTune::load_for(&line, &path).is_some(), j.get("load_for_ok").f() == 1.0);
    let text = std::fs::read_to_string(&path).unwrap();
    assert_eq!(tune.to_tres().trim_end(), text.trim_end(), "track_tune.tres round trip");
}

#[test]
fn tuned_line_exact_track() {
    let Some(j) = load("line_tuned.json") else {
        println!("skipped");
        return;
    };
    let (track, limits) = setup_exact();
    let path = common::file("reference_track_tune.tres");
    let tune = TrackTune::read_tres(&path).unwrap();
    let mut line = RacingLine::new(track, limits);
    line.build(Some(&common::file("reference_racing_line.tres")));
    line.set_margins(tune.edge_margin, tune.curb_reach);
    line.line_d = tune.line_offsets.clone();
    line.refresh();
    compare_line("tuned exact", &line, &j, 0.0);
    assert_eq!(TrackTune::load_for(&line, &path).is_some(), j.get("load_for_ok").f() == 1.0);
    let text = std::fs::read_to_string(&path).unwrap();
    assert_eq!(tune.to_tres().trim_end(), text.trim_end(), "track_tune.tres round trip");
}

#[test]
fn tres_float_format_matches_godot() {
    let text = common::data("tune_format.tres");
    let p = std::env::temp_dir().join(format!("tune_format_{}.tres", std::process::id()));
    std::fs::write(&p, &text).unwrap();
    let t = TrackTune::read_tres(&p).unwrap();
    assert_eq!(t.mu, 0.1 + 0.2);
    let ours = t.to_tres();
    let body = |s: &str| s.lines().filter(|l| !l.starts_with('[') && !l.starts_with("script = ")).map(|l| l.to_string()).collect::<Vec<_>>();
    assert_eq!(body(&ours), body(&text));
}

#[test]
fn skill_matches_godot() {
    let Some(j) = load("line_skill.json") else {
        println!("skipped");
        return;
    };
    let tune = TrackTune::read_tres(&common::file("reference_track_tune.tres")).unwrap();
    let mut worst = 0.0f64;
    for e in j.get("skills").arr() {
        let use_tune = e.get("tune").f() == 1.0;
        let s = AiSkill::make(e.get("lvl").f(), e.get("spread").f(), if use_tune { Some(&tune) } else { None });
        assert_eq!(s.level as f64, e.get("level").f());
        let pairs = [
            (s.level_value, "level_value"),
            (s.mu, "mu"),
            (s.brake, "brake"),
            (s.accel, "accel"),
            (s.noise, "noise"),
            (s.mistakes, "mistakes"),
            (s.steer_rate, "steer_rate"),
            (s.omega, "omega"),
            (s.aggression, "aggression"),
            (s.defend, "defend"),
            (s.replan, "replan"),
            (s.slip_ok, "slip_ok"),
            (s.kr, "kr"),
            (s.front_alpha, "front_alpha"),
            (s.edge_grip, "edge_grip"),
        ];
        for (g, k) in pairs {
            worst = worst.max(rel_err(g, e.get(k).f()));
        }
    }
    println!("skill max rel err {worst:.3e}");
    assert!(worst < 1e-12);
    let lvls = [0.5, 1.0, 1.004, 1.3, 2.5, 3.0, 3.75, 4.49, 4.5, 5.0, 6.0];
    for (k, &lvl) in lvls.iter().enumerate() {
        assert_eq!(AiSkill::level_name(lvl), j.get("names").arr()[k].s());
        let r = j.get("refs").arr()[k].fv();
        assert!(rel_err(AiSkill::reference_lap(lvl), r[0]) < 1e-12);
        assert!(rel_err(tune.reference_lap(lvl), r[1]) < 1e-12);
        assert!(rel_err(tune.level_factor(lvl), j.get("factors").arr()[k].f()) < 1e-12);
    }
    let laps = [75.0, 68.9, 67.0, 65.9, 64.2, 62.0, 61.7, 60.5, 59.9, 58.0];
    for (k, &lap) in laps.iter().enumerate() {
        let w = j.get("suggest").arr()[k].fv();
        assert_eq!(AiSkill::suggest(lap, &[]), w[0], "suggest {lap}");
        assert_eq!(AiSkill::suggest(lap, &tune.reference_laps), w[1], "suggest tuned {lap}");
    }
}
