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
