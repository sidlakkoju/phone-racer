use crate::limits::clampf;
use crate::line::RacingLine;
use std::collections::HashMap;
use std::path::Path;

pub const PATH: &str = "res://ai/track_tune.tres";
const HEADER: &str = "[gd_resource type=\"Resource\" script_class=\"TrackTune\" format=3]";
const SCRIPT_PATH: &str = "res://scripts/ai/track_tune.gd";
const SCRIPT_ID: &str = "1_3ccw0";
const DEFAULT_LEVEL_FACTORS: [f64; 5] = [0.80, 0.86, 0.91, 0.955, 1.0];

#[derive(Clone, Debug, PartialEq)]
pub enum TresValue {
    Str(String),
    Float(f64),
    Floats(Vec<f64>),
    Other(String),
}

#[derive(Clone, Debug)]
pub struct TrackTune {
    pub signature: String,
    pub line_offsets: Vec<f64>,
    pub corner_speed: Vec<f64>,
    pub corner_brake: Vec<f64>,
    pub mu: f64,
    pub brake: f64,
    pub omega: f64,
    pub kr: f64,
    pub slip_ok: f64,
    pub front_alpha: f64,
    pub edge_grip: f64,
    pub best_lap: f64,
    pub edge_margin: f64,
    pub curb_reach: f64,
    pub level_factors: Vec<f64>,
    pub reference_laps: Vec<f64>,
    pub tire_grip: f64,
}

impl Default for TrackTune {
    fn default() -> Self {
        TrackTune {
            signature: String::new(),
            line_offsets: Vec::new(),
            corner_speed: Vec::new(),
            corner_brake: Vec::new(),
            mu: 0.99,
            brake: 1.0,
            omega: 2.6,
            kr: 0.12,
            slip_ok: 1.0,
            front_alpha: 1.05,
            edge_grip: 0.95,
            best_lap: 0.0,
            edge_margin: 1.2,
            curb_reach: 0.2,
            level_factors: DEFAULT_LEVEL_FACTORS.iter().map(|&x| x as f32 as f64).collect(),
            reference_laps: Vec::new(),
            tire_grip: 1.15,
        }
    }
}

impl TrackTune {
    pub fn new() -> TrackTune {
        TrackTune::default()
    }

    pub fn level_factor(&self, lvl: f64) -> f64 {
        let x = clampf(lvl, 1.0, self.level_factors.len() as f64) - 1.0;
        let lo = x.floor() as usize;
        let hi = (lo + 1).min(self.level_factors.len() - 1);
        let a = self.level_factors[lo];
        a + (self.level_factors[hi] - a) * (x - lo as f64)
    }

    pub fn reference_lap(&self, lvl: f64) -> f64 {
        if self.reference_laps.len() < self.level_factors.len() {
            return 0.0;
        }
        let x = clampf(lvl, 1.0, self.reference_laps.len() as f64) - 1.0;
        let lo = x.floor() as usize;
        let hi = (lo + 1).min(self.reference_laps.len() - 1);
        let a = self.reference_laps[lo];
        a + (self.reference_laps[hi] - a) * (x - lo as f64)
    }

    pub fn load_for(line: &RacingLine, path: &Path) -> Option<TrackTune> {
        let t = TrackTune::read_tres(path).ok()?;
        if t.signature != line.signature() || t.line_offsets.len() != line.n {
            return None;
        }
        Some(t)
    }

    pub fn read_tres(path: &Path) -> std::io::Result<TrackTune> {
        let text = std::fs::read_to_string(path)?;
        let props = parse_tres(&text);
        let mut t = TrackTune::default();
        for (key, value) in props {
            match (key.as_str(), value) {
                ("signature", TresValue::Str(s)) => t.signature = s,
                ("line_offsets", TresValue::Floats(v)) => t.line_offsets = v,
                ("corner_speed", TresValue::Floats(v)) => t.corner_speed = v,
                ("corner_brake", TresValue::Floats(v)) => t.corner_brake = v,
                ("level_factors", TresValue::Floats(v)) => t.level_factors = v,
                ("reference_laps", TresValue::Floats(v)) => t.reference_laps = v,
                ("mu", TresValue::Float(x)) => t.mu = x,
                ("brake", TresValue::Float(x)) => t.brake = x,
                ("omega", TresValue::Float(x)) => t.omega = x,
                ("kr", TresValue::Float(x)) => t.kr = x,
                ("slip_ok", TresValue::Float(x)) => t.slip_ok = x,
                ("front_alpha", TresValue::Float(x)) => t.front_alpha = x,
                ("edge_grip", TresValue::Float(x)) => t.edge_grip = x,
                ("best_lap", TresValue::Float(x)) => t.best_lap = x,
                ("edge_margin", TresValue::Float(x)) => t.edge_margin = x,
                ("curb_reach", TresValue::Float(x)) => t.curb_reach = x,
                ("tire_grip", TresValue::Float(x)) => t.tire_grip = x,
                _ => {}
            }
        }
        Ok(t)
    }

    pub fn to_tres(&self) -> String {
        let d = TrackTune::default();
        let mut out = String::new();
        out.push_str(HEADER);
        out.push_str("\n\n");
        out.push_str(&format!("[ext_resource type=\"Script\" path=\"{}\" id=\"{}\"]\n\n", SCRIPT_PATH, SCRIPT_ID));
        out.push_str("[resource]\n");
        out.push_str(&format!("script = ExtResource(\"{}\")\n", SCRIPT_ID));
        if self.signature != d.signature {
            out.push_str(&format!("signature = \"{}\"\n", escape_str(&self.signature)));
        }
        let arrays: [(&str, &Vec<f64>, &Vec<f64>); 3] = [
            ("line_offsets", &self.line_offsets, &d.line_offsets),
            ("corner_speed", &self.corner_speed, &d.corner_speed),
            ("corner_brake", &self.corner_brake, &d.corner_brake),
        ];
        for (k, v, dv) in arrays {
            push_floats(&mut out, k, v, dv);
        }
        let scalars: [(&str, f64, f64); 11] = [
            ("tire_grip", self.tire_grip, d.tire_grip),
            ("mu", self.mu, d.mu),
            ("brake", self.brake, d.brake),
            ("omega", self.omega, d.omega),
            ("kr", self.kr, d.kr),
            ("slip_ok", self.slip_ok, d.slip_ok),
            ("front_alpha", self.front_alpha, d.front_alpha),
            ("edge_grip", self.edge_grip, d.edge_grip),
            ("best_lap", self.best_lap, d.best_lap),
            ("edge_margin", self.edge_margin, d.edge_margin),
            ("curb_reach", self.curb_reach, d.curb_reach),
        ];
        for (k, v, dv) in scalars {
            if v != dv {
                out.push_str(&format!("{} = {}\n", k, fmt_float_prop(v)));
            }
        }
        push_floats(&mut out, "level_factors", &self.level_factors, &d.level_factors);
        push_floats(&mut out, "reference_laps", &self.reference_laps, &d.reference_laps);
        out
    }

    pub fn write_tres(&self, path: &Path) -> std::io::Result<()> {
        if let Some(dir) = path.parent() {
            if !dir.as_os_str().is_empty() {
                std::fs::create_dir_all(dir)?;
            }
        }
        std::fs::write(path, self.to_tres())
    }
}

fn push_floats(out: &mut String, key: &str, v: &[f64], default: &[f64]) {
    let same = v.len() == default.len() && v.iter().zip(default).all(|(a, b)| (*a as f32) == (*b as f32));
    if same {
        return;
    }
    let items: Vec<String> = v.iter().map(|&x| fmt_f32(x as f32)).collect();
    out.push_str(&format!("{} = PackedFloat32Array({})\n", key, items.join(", ")));
}

fn escape_str(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}

fn sci(mantissa_exp: String) -> String {
    match mantissa_exp.split_once('e') {
        Some((m, e)) => {
            let (sign, digits) = if let Some(d) = e.strip_prefix('-') { ("-", d) } else { ("+", e) };
            format!("{}e{}{:0>2}", m, sign, digits)
        }
        None => mantissa_exp,
    }
}

fn exp_form(abs: f64) -> bool {
    abs < 1e-4 || abs >= 1e16
}

pub fn fmt_f32(x: f32) -> String {
    if x == 0.0 {
        return "0".to_string();
    }
    if exp_form((x as f64).abs()) {
        return sci(format!("{:e}", x));
    }
    format!("{}", x)
}

pub fn fmt_f64(x: f64) -> String {
    if x == 0.0 {
        return "0".to_string();
    }
    if (x as f32) as f64 == x {
        return fmt_f32(x as f32);
    }
    if exp_form(x.abs()) {
        return sci(format!("{:e}", x));
    }
    format!("{}", x)
}

pub fn fmt_float_prop(x: f64) -> String {
    let mut s = fmt_f64(x);
    if !s.contains('.') && !s.contains('e') && !s.contains("inf") && !s.contains("nan") {
        s.push_str(".0");
    }
    s
}

fn unescape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut it = s.chars();
    while let Some(c) = it.next() {
        if c == '\\' {
            match it.next() {
                Some('n') => out.push('\n'),
                Some('t') => out.push('\t'),
                Some(o) => out.push(o),
                None => {}
            }
        } else {
            out.push(c);
        }
    }
    out
}

fn parse_value(raw: &str) -> TresValue {
    let v = raw.trim();
    if v.len() >= 2 && v.starts_with('"') && v.ends_with('"') {
        return TresValue::Str(unescape(&v[1..v.len() - 1]));
    }
    if let Some(inner) = v.strip_prefix("PackedFloat32Array(").and_then(|r| r.strip_suffix(')')) {
        let vals = inner
            .split(',')
            .map(|x| x.trim())
            .filter(|x| !x.is_empty())
            .map(|x| x.parse::<f64>().unwrap_or(0.0) as f32 as f64)
            .collect();
        return TresValue::Floats(vals);
    }
    if let Ok(x) = v.parse::<f64>() {
        return TresValue::Float(x);
    }
    TresValue::Other(v.to_string())
}

pub fn parse_tres(text: &str) -> HashMap<String, TresValue> {
    let mut props = HashMap::new();
    let mut in_resource = false;
    for line in text.lines() {
        let l = line.trim();
        if l.starts_with('[') {
            in_resource = l.starts_with("[resource");
            continue;
        }
        if !in_resource || l.is_empty() {
            continue;
        }
        if let Some(eq) = l.find(" = ") {
            let key = l[..eq].trim().to_string();
            props.insert(key, parse_value(&l[eq + 3..]));
        }
    }
    props
}
