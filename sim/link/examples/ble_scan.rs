//! Scans for a phone that advertises a host id, without connecting to it:
//! `cargo run -p racer_link --example ble_scan -- [16 hex digits] [seconds]`

#[cfg(target_os = "linux")]
fn main() {
    use std::time::{Duration, Instant};
    let mut args = std::env::args().skip(1);
    let id = u64::from_str_radix(&args.next().unwrap_or_else(|| "0".to_owned()), 16).expect("16 hex digits");
    let seconds = args.next().map_or(8, |s| s.parse().expect("seconds"));
    let started = Instant::now();
    let result = racer_link::ble::scan(&id.to_be_bytes(), Duration::from_secs(seconds), &racer_link::Stop::default());
    println!("{:.2} s: {result:?}", started.elapsed().as_secs_f64());
}

#[cfg(not(target_os = "linux"))]
fn main() {}
