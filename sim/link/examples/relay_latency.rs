//! Measures the delay a relay adds, from the phone's end of a stream to the game's socket,
//! next to a UDP packet sent straight there:
//! `cargo run --release -p racer_link --example relay_latency -- [seconds]`

#[cfg(any(target_os = "linux", target_os = "macos"))]
fn main() {
    use racer_link::{frame::hello, run, Config, Status, Stop, USB};
    use std::io::{Read, Write};
    use std::net::UdpSocket;
    use std::os::unix::net::UnixStream;
    use std::time::{Duration, Instant};

    const RATE: u64 = 240;
    let seconds: u64 = std::env::args().nth(1).map_or(10, |s| s.parse().expect("seconds"));
    let game = UdpSocket::bind("127.0.0.1:0").unwrap();
    let config = Config { game_port: game.local_addr().unwrap().port(), id: [1; 8], key: [2; 8] };
    let (mut phone, far) = UnixStream::pair().unwrap();
    let stop = Stop::default();
    let relay_stop = stop.clone();
    let relay = std::thread::spawn(move || run(far.into(), USB, &config, &relay_stop, &Status::default()));
    let greeting = hello(USB, &config);
    phone.read_exact(&mut [0; 26]).unwrap();
    phone.write_all(&greeting).unwrap();
    let direct = UdpSocket::bind("127.0.0.1:0").unwrap();
    direct.connect(game.local_addr().unwrap()).unwrap();

    let epoch = Instant::now();
    let count = seconds * RATE;
    let receiver = std::thread::spawn(move || {
        let mut delays = [Vec::new(), Vec::new()];
        let mut packet = [0; 2048];
        for _ in 0..count {
            game.recv(&mut packet).unwrap();
            let now = epoch.elapsed().as_nanos() as u64;
            delays[packet[4] as usize].push(now - u64::from_le_bytes(packet[8..16].try_into().unwrap()));
        }
        delays
    });
    for n in 0..count {
        std::thread::sleep(Duration::from_nanos(n * 1_000_000_000 / RATE).saturating_sub(epoch.elapsed()));
        let mut frame = [0; 90];
        frame[..7].copy_from_slice(&[88, 0, 0x52, 0x50, 1, 1, (n % 2) as u8]);
        frame[10..18].copy_from_slice(&(epoch.elapsed().as_nanos() as u64).to_le_bytes());
        if n % 2 == 0 {
            direct.send(&frame[2..]).unwrap();
        } else {
            phone.write_all(&frame).unwrap();
        }
    }
    let mut delays = receiver.join().unwrap();
    for (name, delays) in ["direct UDP", "relayed"].iter().zip(&mut delays) {
        delays.sort_unstable();
        let at = |part: f64| delays[(part * (delays.len() - 1) as f64) as usize] as f64 / 1000.0;
        println!("{name:>10}: p50 {:.1} µs, p99 {:.1} µs, max {:.1} µs ({} packets)", at(0.5), at(0.99), at(1.0), delays.len());
    }
    stop.stop();
    relay.join().unwrap();
}

#[cfg(not(any(target_os = "linux", target_os = "macos")))]
fn main() {}
