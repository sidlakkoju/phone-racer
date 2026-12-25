//! The macOS glue in the game's library, with a stand-in for apple_links.m.
#![cfg(any(target_os = "linux", target_os = "macos"))]

#[path = "../../godot/src/links/mod.rs"]
mod links;

use links::AppleLinks;
use racer_link::{frame::hello, Config, Status, BLE, P2P};
use std::ffi::{c_char, c_void};
use std::net::UdpSocket;
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Mutex;
use std::time::{Duration, Instant};

type Open = extern "C" fn(*mut c_void, u64, u8);
type Bytes = extern "C" fn(*mut c_void, u64, *const u8, usize);
type Close = extern "C" fn(*mut c_void, u64);
type Report = extern "C" fn(*mut c_void, u8, *const c_char);

#[derive(Debug, PartialEq)]
enum Call {
    Send(u64, Vec<u8>),
    Disconnect(u64),
    Stop,
}

struct Fake {
    ctx: usize,
    open: Open,
    bytes: Bytes,
    close: Close,
}

static FAKE: Mutex<Option<Fake>> = Mutex::new(None);
static CALLS: Mutex<Option<Sender<Call>>> = Mutex::new(None);

fn record(call: Call) {
    let _ = CALLS.lock().unwrap().as_ref().unwrap().send(call);
}

#[no_mangle]
extern "C" fn racer_links_start(id: *const u8, ctx: *mut c_void, open: Open, bytes: Bytes, close: Close, status: Report) -> *mut c_void {
    assert_eq!(unsafe { std::slice::from_raw_parts(id, 8) }, b"hostidAB");
    status(ctx, P2P, c"Waiting for the phone".as_ptr());
    // A connection may open before this returns.
    open(ctx, 1, P2P);
    *FAKE.lock().unwrap() = Some(Fake { ctx: ctx as usize, open, bytes, close });
    std::ptr::dangling_mut()
}

#[no_mangle]
extern "C" fn racer_links_send(_handle: *mut c_void, conn: u64, data: *const u8, len: usize) {
    record(Call::Send(conn, unsafe { std::slice::from_raw_parts(data, len) }.to_vec()));
}

#[no_mangle]
extern "C" fn racer_links_disconnect(_handle: *mut c_void, conn: u64) {
    record(Call::Disconnect(conn));
}

#[no_mangle]
extern "C" fn racer_links_stop(_handle: *mut c_void) {
    record(Call::Stop);
}

fn next(calls: &Receiver<Call>) -> Call {
    calls.recv_timeout(Duration::from_secs(5)).unwrap()
}

#[test]
fn connections_are_relayed_and_end_before_the_handle_does() {
    let (sender, calls) = channel();
    *CALLS.lock().unwrap() = Some(sender);
    let game = UdpSocket::bind("127.0.0.1:0").unwrap();
    game.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let config = Config { game_port: game.local_addr().unwrap().port(), id: *b"hostidAB", key: *b"secretCD" };
    let status = Status::default();
    let links = AppleLinks::start(config, &status);
    assert_eq!(status.lines(), [("p2p", "Waiting for the phone".to_owned())]);
    let fake = FAKE.lock().unwrap().take().unwrap();
    let ctx = fake.ctx as *mut c_void;
    let push = |conn, data: &[u8]| (fake.bytes)(ctx, conn, data.as_ptr(), data.len());
    let packet = [5, 0, 0x52, 0x50, 1, 1, 9];

    // Over p2p the phone speaks first.
    push(1, &hello(P2P, &config)[..11]);
    assert!(calls.recv_timeout(Duration::from_millis(50)).is_err());
    push(1, &hello(P2P, &config)[11..]);
    assert_eq!(next(&calls), Call::Send(1, hello(P2P, &config).to_vec()));
    push(1, &packet);
    let mut buffer = [0; 100];
    let (length, from) = game.recv_from(&mut buffer).unwrap();
    assert_eq!(buffer[..length], packet[2..]);
    // Set just after the hello goes out, on the relay's thread.
    let deadline = Instant::now() + Duration::from_secs(5);
    while status.lines() != [("p2p", "connected".to_owned())] {
        assert!(Instant::now() < deadline, "{:?}", status.lines());
        std::thread::yield_now();
    }
    game.send_to(&packet[2..], from).unwrap();
    assert_eq!(next(&calls), Call::Send(1, packet.to_vec()));
    (fake.close)(ctx, 1);
    assert_eq!(next(&calls), Call::Disconnect(1));

    // Over Bluetooth the game does, and a wrong key ends it.
    (fake.open)(ctx, 2, BLE);
    assert_eq!(next(&calls), Call::Send(2, hello(BLE, &config).to_vec()));
    push(2, &hello(BLE, &Config { key: [0; 8], ..config }));
    assert_eq!(next(&calls), Call::Disconnect(2));

    (fake.open)(ctx, 3, BLE);
    assert_eq!(next(&calls), Call::Send(3, hello(BLE, &config).to_vec()));
    drop(links);
    assert_eq!(next(&calls), Call::Disconnect(3));
    assert_eq!(next(&calls), Call::Stop);
}
