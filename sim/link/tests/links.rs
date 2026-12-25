#![cfg(any(target_os = "linux", target_os = "macos"))]

use racer_link::frame::{hello, BadLength, FrameReader, MAX_PACKET};
use racer_link::{run, usb, Config, End, Status, Stop, USB};
use std::io::{ErrorKind, Read, Write};
use std::net::UdpSocket;
use std::os::unix::net::{UnixListener, UnixStream};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

const SOON: Duration = Duration::from_secs(5);
const QUIET: Duration = Duration::from_millis(100);

fn framed(packet: &[u8]) -> Vec<u8> {
    [&(packet.len() as u16).to_le_bytes(), packet].concat()
}

fn input(seq: u8) -> Vec<u8> {
    let mut packet = vec![0; 88];
    packet[..5].copy_from_slice(&[0x52, 0x50, 1, 1, seq]);
    packet
}

fn read_packets(reader: &mut FrameReader) -> Vec<Vec<u8>> {
    let mut packets = Vec::new();
    while let Some(packet) = reader.next().unwrap() {
        packets.push(packet.to_vec());
    }
    packets
}

#[test]
fn frames_survive_any_split() {
    let sent: Vec<Vec<u8>> = vec![vec![7], input(1), vec![9; MAX_PACKET], input(2), vec![1; 300], vec![3; MAX_PACKET]];
    let stream: Vec<u8> = sent.iter().flat_map(|packet| framed(packet)).collect();
    for size in [1, 2, 3, 89, 91, 2049, 2050, 4096, stream.len()] {
        let mut reader = FrameReader::default();
        let mut got = Vec::new();
        for chunk in stream.chunks(size) {
            let space = reader.space();
            assert!(space.len() >= 4096);
            space[..chunk.len()].copy_from_slice(chunk);
            reader.filled(chunk.len());
            got.extend(read_packets(&mut reader));
        }
        assert_eq!(got, sent, "in pieces of {size}");
    }
}

#[test]
fn bad_lengths_are_errors() {
    for length in [0, MAX_PACKET as u16 + 1, u16::MAX] {
        let mut reader = FrameReader::default();
        reader.space()[..2].copy_from_slice(&length.to_le_bytes());
        reader.filled(2);
        assert_eq!(reader.next(), Err(BadLength));
    }
}

#[test]
fn hello_matches_the_document() {
    let config = Config { game_port: 1, id: *b"hostidAB", key: *b"secretCD" };
    let expected = [&[24, 0, 0x52, 0x50, 1, 16, 1, 4, 0, 0][..], b"hostidAB", b"secretCD"].concat();
    assert_eq!(hello(4, &config)[..], expected[..]);
}

#[test]
fn uuid_holds_the_host_id_and_psm() {
    use racer_link::ble::parse_uuid;
    let id = [1, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF];
    assert_eq!(parse_uuid("5252434c-4b31-0123-4567-89abcdef00c1"), Some((id, 0xC1)));
    assert_eq!(parse_uuid("5252434C-4B31-0123-4567-89ABCDEF1234"), Some((id, 0x1234)));
    for other in [
        "5252434c-4b32-0123-4567-89abcdef00c1",
        "0000110b-0000-1000-8000-00805f9b34fb",
        "5252434c-4b31-0123-4567-89abcdef0000",
        "5252434c-4b31-0123-4567-89abcdef00",
        "5252434c-4b31-0123-4567-89abcdef00c1ff",
        "5252434c-4b31-0123-4567-89abcdefg0c1",
        "",
    ] {
        assert_eq!(parse_uuid(other), None, "{other}");
    }
}

fn game() -> (UdpSocket, Config) {
    let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
    socket.set_read_timeout(Some(SOON)).unwrap();
    let game_port = socket.local_addr().unwrap().port();
    (socket, Config { game_port, id: *b"hostidAB", key: *b"secretCD" })
}

fn no_packet(game: &UdpSocket) {
    game.set_read_timeout(Some(QUIET)).unwrap();
    let e = game.recv(&mut [0; 4096]).expect_err("a packet reached the game");
    assert!(matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut), "{e}");
    game.set_read_timeout(Some(SOON)).unwrap();
}

/// A phone at the other end of a relayed stream.
struct Phone {
    stream: UnixStream,
    stop: Stop,
    status: Status,
    relay: Option<JoinHandle<End>>,
}

impl Phone {
    fn new(config: Config) -> Phone {
        let (stream, far) = UnixStream::pair().unwrap();
        let (stop, status) = (Stop::default(), Status::default());
        let (relay_stop, relay_status) = (stop.clone(), status.clone());
        let relay = std::thread::spawn(move || run(Arc::new(far), USB, &config, &relay_stop, &relay_status));
        let mut phone = Phone { stream, stop, status, relay: Some(relay) };
        phone.stream.set_read_timeout(Some(SOON)).unwrap();
        assert_eq!(read_frame(&mut phone.stream), hello(USB, &config)[2..], "the game speaks first");
        phone
    }

    fn end(&mut self) -> End {
        let relay = self.relay.take().unwrap();
        eventually("the relay ends", || relay.is_finished());
        relay.join().unwrap()
    }
}

fn read_frame(stream: &mut UnixStream) -> Vec<u8> {
    let mut length = [0; 2];
    stream.read_exact(&mut length).unwrap();
    let mut packet = vec![0; u16::from_le_bytes(length) as usize];
    stream.read_exact(&mut packet).unwrap();
    packet
}

fn is_connected(status: &Status) -> bool {
    status.lines().iter().any(|(link, text)| *link == "usb" && text == "connected")
}

fn eventually(what: &str, check: impl Fn() -> bool) {
    let end = Instant::now() + SOON;
    while !check() {
        assert!(Instant::now() < end, "never happened: {what}");
        std::thread::sleep(Duration::from_millis(2));
    }
}

#[test]
fn packets_pass_both_ways_after_the_hello() {
    let (game, config) = game();
    let mut phone = Phone::new(config);
    let mut sent = hello(USB, &config).to_vec();
    sent.extend(framed(&input(1)));
    sent.extend(framed(&input(2)));
    // The hello and both packets in uneven pieces.
    for piece in sent.chunks(37) {
        phone.stream.write_all(piece).unwrap();
        std::thread::sleep(Duration::from_millis(1));
    }
    let mut buffer = [0; 4096];
    for seq in [1, 2] {
        let (length, from) = game.recv_from(&mut buffer).unwrap();
        assert_eq!(buffer[..length], input(seq)[..]);
        assert!(from.ip().is_loopback());
        let reply = [0x52, 0x50, 1, 3, seq];
        game.send_to(&reply, from).unwrap();
        assert_eq!(read_frame(&mut phone.stream), reply);
    }
    eventually("connected status", || is_connected(&phone.status));
    drop(phone.stream.shutdown(std::net::Shutdown::Both));
    assert_eq!(phone.end(), End::Closed);
    assert!(!is_connected(&phone.status));
}

#[test]
fn wrong_id_key_or_link_is_refused() {
    for wrong in 0..3 {
        let (game, config) = game();
        let mut phone = Phone::new(config);
        let mut greeting = hello(USB, &config);
        greeting[[10, 25, 7][wrong]] ^= 1;
        phone.stream.write_all(&[&greeting[..], &framed(&input(1))].concat()).unwrap();
        assert_eq!(phone.end(), End::WrongHost);
        no_packet(&game);
        assert!(!is_connected(&phone.status));
    }
}

#[test]
fn nothing_is_relayed_before_the_hello() {
    let (game, config) = game();
    let mut phone = Phone::new(config);
    phone.stream.write_all(&[framed(&input(1)), hello(USB, &config).to_vec(), framed(&input(2))].concat()).unwrap();
    assert_eq!(phone.end(), End::Garbled);
    no_packet(&game);
    assert_eq!(phone.stream.read(&mut [0; 1]).unwrap(), 0, "the relay closes the link");
}

#[test]
fn a_silent_phone_is_dropped_after_two_seconds() {
    let (_game, config) = game();
    let started = Instant::now();
    let mut phone = Phone::new(config);
    // Half a hello doesn't extend the wait.
    std::thread::sleep(Duration::from_secs(1));
    phone.stream.write_all(&hello(USB, &config)[..10]).unwrap();
    assert_eq!(phone.end(), End::NoHello);
    let took = started.elapsed().as_secs_f64();
    assert!((1.9..2.8).contains(&took), "{took} s");
}

#[test]
fn stop_ends_a_relay_that_is_blocked_on_a_slow_phone() {
    let (game, config) = game();
    let mut phone = Phone::new(config);
    phone.stream.write_all(&[&hello(USB, &config)[..], &framed(&input(1))].concat()).unwrap();
    let (_, from) = game.recv_from(&mut [0; 4096]).unwrap();
    // The phone never reads these, so the relay fills the socket and blocks.
    let reply = [&[0x52, 0x50, 1, 3][..], &[0; 1200]].concat();
    for _ in 0..2000 {
        game.send_to(&reply, from).unwrap();
        std::thread::yield_now();
    }
    std::thread::sleep(Duration::from_millis(50));
    let started = Instant::now();
    phone.stop.stop();
    assert_eq!(phone.end(), End::Closed);
    assert!(started.elapsed() < Duration::from_millis(300), "{:?}", started.elapsed());
}

/// Speaks usbmuxd's side of the protocol. A connection to a phone becomes a stream in
/// `phones` if `app_open`, and is refused otherwise.
struct Muxd {
    path: std::path::PathBuf,
    events: Sender<String>,
    phones: Receiver<UnixStream>,
    refusals: Receiver<()>,
    app_open: Arc<std::sync::atomic::AtomicBool>,
}

impl Muxd {
    fn new() -> Muxd {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let name = format!("racer_link-{}-{}.sock", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed));
        let path = std::env::temp_dir().join(name);
        let (events, queue) = channel::<String>();
        let (phone_tx, phones) = channel();
        let (refused_tx, refusals) = channel();
        let app_open = Arc::new(std::sync::atomic::AtomicBool::new(true));
        let listener = UnixListener::bind(&path).unwrap();
        let open = app_open.clone();
        std::thread::spawn(move || {
            let mut queue = Some(queue);
            for stream in listener.incoming() {
                let mut stream = stream.unwrap();
                let Some(request) = read_message(&mut stream) else { continue };
                if request.contains("<string>Listen</string>") {
                    write_message(&mut stream, &result(0));
                    let queue = queue.take().expect("one listener");
                    std::thread::spawn(move || {
                        for event in queue {
                            write_message(&mut stream, &event);
                        }
                    });
                    continue;
                }
                assert!(request.contains("<string>Connect</string>"), "{request}");
                assert!(request.contains("<key>DeviceID</key><integer>4</integer>"), "{request}");
                let port = 47802u16.swap_bytes();
                assert!(request.contains(&format!("<key>PortNumber</key><integer>{port}</integer>")), "{request}");
                if open.load(Ordering::Relaxed) {
                    write_message(&mut stream, &result(0));
                    stream.set_read_timeout(Some(SOON)).unwrap();
                    let _ = phone_tx.send(stream);
                } else {
                    write_message(&mut stream, &result(3));
                    let _ = refused_tx.send(());
                }
            }
        });
        Muxd { path, events, phones, refusals, app_open }
    }

    fn attach(&self, kind: &str) {
        self.events
            .send(format!(
                "<plist version=\"1.0\">\n<dict>\n\t<key>DeviceID</key>\n\t<integer>4</integer>\n\t\
                 <key>MessageType</key>\n\t<string>Attached</string>\n\t<key>Properties</key>\n\t<dict>\n\t\t\
                 <key>ConnectionType</key>\n\t\t<string>{kind}</string>\n\t\t<key>DeviceID</key>\n\t\t\
                 <integer>4</integer>\n\t</dict>\n</dict>\n</plist>\n"
            ))
            .unwrap();
    }

    fn detach(&self) {
        let event = "<plist><dict><key>MessageType</key><string>Detached</string><key>DeviceID</key><integer>4</integer></dict></plist>";
        self.events.send(event.to_owned()).unwrap();
    }
}

impl Drop for Muxd {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

fn result(number: u32) -> String {
    format!("<plist version=\"1.0\"><dict><key>MessageType</key><string>Result</string><key>Number</key><integer>{number}</integer></dict></plist>")
}

fn read_message(stream: &mut UnixStream) -> Option<String> {
    let mut header = [0; 16];
    stream.read_exact(&mut header).ok()?;
    let field = |at: usize| u32::from_le_bytes(header[at..at + 4].try_into().unwrap());
    assert_eq!((field(4), field(8)), (1, 8), "version and plist type");
    let mut body = vec![0; field(0) as usize - 16];
    stream.read_exact(&mut body).ok()?;
    String::from_utf8(body).ok()
}

fn write_message(stream: &mut UnixStream, body: &str) {
    let header: Vec<u8> = [16 + body.len() as u32, 1, 8, 0].iter().flat_map(|n| n.to_le_bytes()).collect();
    let _ = stream.write_all(&[&header, body.as_bytes()].concat());
}

struct Watch {
    stop: Stop,
    status: Status,
    thread: Option<JoinHandle<()>>,
}

impl Watch {
    fn new(path: &std::path::Path, config: Config) -> Watch {
        let (stop, status, path) = (Stop::default(), Status::default(), path.to_owned());
        let (watch_stop, watch_status) = (stop.clone(), status.clone());
        let thread = std::thread::spawn(move || usb::watch(&path, &config, &watch_stop, &watch_status));
        Watch { stop, status, thread: Some(thread) }
    }

    fn text(&self) -> String {
        self.status.lines().first().map(|line| line.1.clone()).unwrap_or_default()
    }

    fn stop(&mut self) {
        let started = Instant::now();
        self.stop.stop();
        self.thread.take().unwrap().join().unwrap();
        assert!(started.elapsed() < Duration::from_millis(400), "{:?}", started.elapsed());
    }
}

#[test]
fn a_phone_on_a_cable_plays_through_detach_and_reattach() {
    let (game, config) = game();
    let muxd = Muxd::new();
    let mut watch = Watch::new(&muxd.path, config);
    eventually("the daemon is found", || watch.text() == "No iPhone on a cable");
    for seq in [1, 2] {
        muxd.attach("USB");
        let mut phone = muxd.phones.recv_timeout(SOON).unwrap();
        assert_eq!(read_frame(&mut phone), hello(USB, &config)[2..]);
        phone.write_all(&[&hello(USB, &config)[..], &framed(&input(seq))].concat()).unwrap();
        let mut buffer = [0; 4096];
        let (length, from) = game.recv_from(&mut buffer).unwrap();
        assert_eq!(buffer[..length], input(seq)[..]);
        game.send_to(&[0x52, 0x50, 1, 2, seq], from).unwrap();
        assert_eq!(read_frame(&mut phone), [0x52, 0x50, 1, 2, seq]);
        eventually("connected status", || watch.text() == "connected");
        // The daemon may leave the stream open: the event alone must end the link.
        muxd.detach();
        assert_eq!(phone.read(&mut [0; 1]).unwrap(), 0);
        eventually("detached status", || watch.text() == "No iPhone on a cable");
    }
    muxd.attach("USB");
    let _phone = muxd.phones.recv_timeout(SOON).unwrap();
    watch.stop();
}

#[test]
fn the_cable_waits_for_the_app_and_skips_phones_on_wifi() {
    let (_game, config) = game();
    let muxd = Muxd::new();
    muxd.app_open.store(false, Ordering::Relaxed);
    let mut watch = Watch::new(&muxd.path, config);
    muxd.attach("Network");
    muxd.refusals.recv_timeout(Duration::from_millis(300)).expect_err("connected over Wi-Fi");
    muxd.attach("USB");
    muxd.refusals.recv_timeout(SOON).unwrap();
    eventually("status", || watch.text() == "Open the controller app on the iPhone");
    muxd.app_open.store(true, Ordering::Relaxed);
    let started = Instant::now();
    muxd.phones.recv_timeout(SOON).unwrap();
    assert!(started.elapsed() < Duration::from_millis(1500), "{:?}", started.elapsed());
    watch.stop();
}

#[test]
fn a_missing_daemon_is_reported_and_found_later() {
    let (_game, config) = game();
    let muxd = Muxd::new();
    let hidden = muxd.path.with_extension("hidden");
    std::fs::rename(&muxd.path, &hidden).unwrap();
    let mut watch = Watch::new(&muxd.path, config);
    eventually("status", || watch.text() == "usbmuxd isn't running");
    std::fs::rename(&hidden, &muxd.path).unwrap();
    eventually("the daemon is found", || watch.text() == "No iPhone on a cable");
    watch.stop();
}
