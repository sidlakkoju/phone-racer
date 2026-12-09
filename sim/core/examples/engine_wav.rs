use racer_core::engine_audio::{EngineControl, EngineModel, EngineProfile, EngineVoice};
use std::io::Write;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 4 {
        eprintln!("usage: engine_wav <gt3rs|classic|roadster> <cues.csv> <out.wav> [key=value ...]");
        return;
    }
    let mut profile = if args[1] == "classic" {
        EngineProfile { idle: 900.0, redline: 7200.0, ..Default::default() }
    } else if args[1] == "roadster" {
        EngineProfile { electric: true, fan: 1.0, crackle: 0.0, scream: 0.0, idle: 100.0, redline: 20500.0, ..Default::default() }
    } else {
        EngineProfile { cylinders: 6, flat: true, burble: 0.15, tone: 1.3, rasp: 0.8, intake: 1.1, crackle: 0.25, scream: 1.0, idle: 950.0, redline: 9000.0, ..Default::default() }
    };
    for kv in &args[4..] {
        let (k, v) = kv.split_once('=').unwrap();
        let v: f32 = v.parse().unwrap();
        match k {
            "cylinders" => profile.cylinders = v as usize,
            "flat" => profile.flat = v > 0.5,
            "burble" => profile.burble = v,
            "tone" => profile.tone = v,
            "rasp" => profile.rasp = v,
            "intake" => profile.intake = v,
            "crackle" => profile.crackle = v,
            "scream" => profile.scream = v,
            "idle" => profile.idle = v,
            "redline" => profile.redline = v,
            "electric" => profile.electric = v > 0.5,
            "whine" => profile.whine = v,
            "inverter" => profile.inverter = v,
            "fan" => profile.fan = v,
            "rush" => profile.rush = v,
            _ => panic!("unknown key {k}"),
        }
    }
    let text = std::fs::read_to_string(&args[2]).unwrap();
    let mut lines = text.lines();
    let header: Vec<&str> = lines.next().unwrap().split(',').collect();
    let col = |name: &str| header.iter().position(|h| *h == name).unwrap();
    let (ct, crpm, cload, cthr, clim) = (col("t"), col("audio_rpm"), col("load"), col("throttle"), col("limiter"));
    let rows: Vec<Vec<f32>> = lines.map(|l| l.split(',').map(|v| v.parse().unwrap_or(0.0)).collect()).collect();
    let rate = 48000.0f32;
    let started = std::time::Instant::now();
    let model = EngineModel::new(profile, rate);
    let calibrate_ms = started.elapsed().as_secs_f64() * 1e3;
    let mut voice = EngineVoice::new(model, 1);
    let t0 = rows[0][ct];
    let total = ((rows[rows.len() - 1][ct] - t0) * rate) as usize;
    let mut out = vec![[0.0f32; 2]; total];
    let mut row = 0;
    let mut load = 0.0f32;
    let mut limit = 0.0f32;
    let block = 400;
    let started = std::time::Instant::now();
    for (b, chunk) in out.chunks_mut(block).enumerate() {
        let t = t0 + (b * block) as f32 / rate;
        while row + 1 < rows.len() && rows[row + 1][ct] <= t {
            row += 1;
        }
        let r = &rows[row];
        let dt = block as f32 / rate;
        let raw = r[cload].clamp(0.0, 1.0);
        load += (raw - load) * (1.0 - (-dt / if raw > load { 0.02 } else { 0.06 }).exp());
        if r[clim] > 0.5 {
            limit += (1.0 - limit) * (1.0 - (-dt / 0.012).exp());
        } else {
            limit *= (-dt / 0.09).exp();
        }
        let cabin = header.iter().position(|h| *h == "cabin").map_or(0.0, |c| r[c]);
        let ctl = EngineControl { rpm: r[crpm], load, throttle: r[cthr], limit, gain: 0.85, interior: 0.0, cabin, fans: 1.0 };
        voice.render_stereo(&ctl, chunk);
    }
    let render_ms = started.elapsed().as_secs_f64() * 1e3;
    let mut bytes = Vec::with_capacity(44 + total * 4);
    bytes.extend_from_slice(b"RIFF");
    bytes.extend_from_slice(&((36 + total * 4) as u32).to_le_bytes());
    bytes.extend_from_slice(b"WAVEfmt ");
    bytes.extend_from_slice(&16u32.to_le_bytes());
    bytes.extend_from_slice(&1u16.to_le_bytes());
    bytes.extend_from_slice(&2u16.to_le_bytes());
    bytes.extend_from_slice(&(rate as u32).to_le_bytes());
    bytes.extend_from_slice(&((rate as u32) * 4).to_le_bytes());
    bytes.extend_from_slice(&4u16.to_le_bytes());
    bytes.extend_from_slice(&16u16.to_le_bytes());
    bytes.extend_from_slice(b"data");
    bytes.extend_from_slice(&((total * 4) as u32).to_le_bytes());
    let mut peak = 0.0f32;
    for f in &out {
        for v in f {
            peak = peak.max(v.abs());
            bytes.extend_from_slice(&((v.clamp(-1.0, 1.0) * 32767.0) as i16).to_le_bytes());
        }
    }
    std::fs::File::create(&args[3]).unwrap().write_all(&bytes).unwrap();
    println!("{}: {:.1}s  peak {:.2}  calibrate {:.1} ms  render {:.1} ms ({:.2}% of real time)", args[3], total as f32 / rate, peak, calibrate_ms, render_ms, render_ms / (total as f64 / rate as f64 * 1e3) * 100.0);
}
