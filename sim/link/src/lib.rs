//! The game's side of the controller links that don't reach it as UDP: a cable, Apple
//! peer-to-peer Wi-Fi and Bluetooth. Each one is relayed to the game's own UDP port.
//! The wire format is in docs/CONTROLLER_LINKS.md.
#![cfg(any(target_os = "linux", target_os = "macos"))]

use std::thread::JoinHandle;

pub mod ble;
pub mod frame;
mod relay;
mod status;
mod stop;
pub mod usb;

pub use relay::{run, End, Link, Relay, Stream};
pub use status::Status;
pub use stop::{Hook, Stop};

pub const USB: u8 = 1;
pub const P2P: u8 = 3;
pub const BLE: u8 = 4;

pub fn name(link: u8) -> &'static str {
    match link {
        USB => "usb",
        P2P => "p2p",
        BLE => "ble",
        _ => "unknown",
    }
}

#[derive(Clone, Copy)]
pub struct Config {
    pub game_port: u16,
    pub id: [u8; 8],
    pub key: [u8; 8],
}

/// The links this crate opens itself. `Relay` serves the ones opened elsewhere.
pub struct Links {
    stop: Stop,
    threads: Vec<JoinHandle<()>>,
}

impl Links {
    pub fn start(config: Config, status: &Status) -> Links {
        let stop = Stop::default();
        let mut links = Links { stop, threads: Vec::new() };
        links.spawn(USB, status, move |stop, status| usb::watch(&usb::socket_path(), &config, stop, status));
        #[cfg(target_os = "linux")]
        links.spawn(BLE, status, move |stop, status| ble::watch(&config, stop, status));
        links
    }

    fn spawn(&mut self, link: u8, status: &Status, watch: impl FnOnce(&Stop, &Status) + Send + 'static) {
        status.set(link, "Starting");
        let (stop, status) = (self.stop.clone(), status.clone());
        let thread = std::thread::Builder::new().name(format!("link-{}", name(link)));
        self.threads.extend(thread.spawn(move || watch(&stop, &status)));
    }
}

impl Drop for Links {
    fn drop(&mut self) {
        self.stop.stop();
        for thread in self.threads.drain(..) {
            let _ = thread.join();
        }
    }
}
