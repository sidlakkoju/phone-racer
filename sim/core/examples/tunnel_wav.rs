//! Runs a WAV through `TunnelReverb` as if the car drove through a covered stretch at a
//! steady speed: `tunnel_wav in.wav out.wav speed_kmh entry_s key=value...`.
//! Keys: length, half, ceiling, roof, walls, reflect, bright, low_cut, early, rt60, late,
//! face, depth, src (source distance), lh, sh (listener and source heights), lat.

use racer_core::tunnel_audio::{Cover, TunnelReverb};

fn read_wav(path: &str) -> (u32, Vec<[f32; 2]>) {
    let b = std::fs::read(path).unwrap();
    let mut i = 12;
    let (mut rate, mut ch, mut data) = (48000u32, 2u16, Vec::new());
    while i + 8 <= b.len() {
        let id = &b[i..i + 4];
        let n = u32::from_le_bytes(b[i + 4..i + 8].try_into().unwrap()) as usize;
        if id == b"fmt " {
            ch = u16::from_le_bytes([b[i + 10], b[i + 11]]);
            rate = u32::from_le_bytes(b[i + 12..i + 16].try_into().unwrap());
        } else if id == b"data" {
            let end = (i + 8 + n).min(b.len());
            let s: Vec<f32> = b[i + 8..end].chunks_exact(2).map(|p| i16::from_le_bytes([p[0], p[1]]) as f32 / 32768.0).collect();
            data = if ch == 2 { s.chunks_exact(2).map(|p| [p[0], p[1]]).collect() } else { s.iter().map(|&v| [v, v]).collect() };
        }
        i += 8 + n + (n & 1);
    }
    (rate, data)
}

fn write_wav(path: &str, rate: u32, data: &[[f32; 2]]) {
    let mut out = Vec::with_capacity(44 + data.len() * 4);
    let n = (data.len() * 4) as u32;
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + n).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&2u16.to_le_bytes());
    out.extend_from_slice(&rate.to_le_bytes());
    out.extend_from_slice(&(rate * 4).to_le_bytes());
    out.extend_from_slice(&4u16.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&n.to_le_bytes());
    for f in data {
        for c in f {
            out.extend_from_slice(&((c.clamp(-1.0, 1.0) * 32767.0) as i16).to_le_bytes());
        }
    }
    std::fs::write(path, out).unwrap();
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 5 {
        eprintln!("usage: tunnel_wav in.wav out.wav speed_kmh entry_s [key=value ...]");
        std::process::exit(1);
    }
    let (rate, mut data) = read_wav(&args[1]);
    let speed: f32 = args[3].parse::<f32>().unwrap() / 3.6;
    let entry: f32 = args[4].parse().unwrap();
    let mut kv = std::collections::HashMap::new();
    for a in &args[5..] {
        if let Some((k, v)) = a.split_once('=') {
            kv.insert(k.to_string(), v.parse::<f32>().unwrap());
        }
    }
    let g = |k: &str, d: f32| *kv.get(k).unwrap_or(&d);
    let cover = Cover {
        length: g("length", 32.0),
        half_width: g("half", 9.9),
        ceiling: g("ceiling", 4.8),
        roof: g("roof", 1.0),
        walls: g("walls", 1.0),
        reflect: g("reflect", 0.9),
        bright: g("bright", 7000.0),
        low_cut: g("low_cut", 300.0),
        early: g("early", 1.0),
        rt60: g("rt60", 2.0),
        late: g("late", 0.5),
        face: g("face", 0.5),
        depth: g("depth", 1.0),
    };
    let mut fx = TunnelReverb::new(rate as f32);
    let block = 512;
    let mut t = 0.0;
    let mut log = String::new();
    let started = std::time::Instant::now();
    let mut busy = 0usize;
    for chunk in data.chunks_mut(block) {
        let along = (t - entry) * speed;
        let s = cover.space(along, g("lat", 0.0), g("src", 5.5), g("lh", 1.9), g("sh", 0.5));
        fx.set_space(s);
        if !fx.idle() {
            busy += chunk.len();
        }
        fx.process(chunk);
        log.push_str(&format!("{t:.3},{along:.1},{:.3}\n", s.amount));
        t += chunk.len() as f32 / rate as f32;
    }
    let took = started.elapsed().as_secs_f64();
    if busy > 0 {
        eprintln!("processing {:.1} s of active audio took {:.1} ms: {:.1} us per 512-frame block ({:.2}% of one core)", busy as f64 / rate as f64, took * 1000.0, took * 1e6 / (busy as f64 / 512.0), took / (busy as f64 / rate as f64) * 100.0);
    }
    write_wav(&args[2], rate, &data);
    std::fs::write(format!("{}.csv", args[2]), log).unwrap();
}
