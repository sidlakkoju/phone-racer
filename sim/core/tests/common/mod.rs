#![allow(dead_code)]
use std::io::Read;
use std::path::PathBuf;

pub fn data(name: &str) -> String {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/data").join(format!("{name}.gz"));
    let bytes = std::fs::read(&path).unwrap_or_else(|_| panic!("missing reference data {}", path.display()));
    let mut text = String::new();
    flate2::read::GzDecoder::new(&bytes[..]).read_to_string(&mut text).unwrap();
    text
}

pub fn scratch(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("racer_tests_{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let n = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    dir.join(format!("{n}_{name}"))
}

pub fn file(name: &str) -> PathBuf {
    let p = scratch(name);
    std::fs::write(&p, data(name)).unwrap();
    p
}

static COUNTER: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

#[allow(dead_code)]
pub fn legacy_tuning() -> racer_core::tuning::CarTuning {
    use racer_core::tuning::{CarTuning, WING_LD_FRONT, WING_LD_REAR};
    let mut t = CarTuning::classic();
    t.aero_ride_sensitivity = 0.0;
    let per_kg = t.front_area() / t.downforce_front;
    let wf = t.front_weight();
    t.downforce_front = 0.35 * wf / per_kg;
    t.downforce_rear = 0.35 * (1.0 - wf) / per_kg;
    t.drag_area = 0.72 - (t.front_area() / WING_LD_FRONT + t.rear_area() / WING_LD_REAR);
    t
}
