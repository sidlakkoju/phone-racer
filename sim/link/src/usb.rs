//! The cable: usbmuxd passes a connection to a TCP port on the phone. It speaks property
//! lists with a 16 byte header, over a Unix socket.

use crate::{relay, Config, End, Status, Stop, USB};
use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::Duration;

const PHONE_PORT: u16 = 47802;
const PLIST: u32 = 8;
const MAX_MESSAGE: usize = 1 << 20;
const REFUSED: i64 = 3;
const REPLY_TIMEOUT: Duration = Duration::from_secs(2);
const RETRY: Duration = Duration::from_secs(1);
const SOONEST: Duration = Duration::from_millis(250);
const LATEST: Duration = Duration::from_secs(2);

pub fn socket_path() -> PathBuf {
    let address = std::env::var("USBMUXD_SOCKET_ADDRESS").unwrap_or_default();
    PathBuf::from(address.strip_prefix("UNIX:").unwrap_or("/var/run/usbmuxd"))
}

/// Keeps a relay to every phone on a cable until stopped.
pub fn watch(path: &Path, config: &Config, stop: &Stop, status: &Status) {
    let mut wait = SOONEST;
    loop {
        match listen(path, stop) {
            Ok(events) => {
                wait = SOONEST;
                status.set(USB, "No iPhone on a cable");
                follow(events, path, config, stop, status);
            }
            Err(e) => status.set(USB, &match e.kind() {
                io::ErrorKind::NotFound | io::ErrorKind::ConnectionRefused => "usbmuxd isn't running".to_owned(),
                io::ErrorKind::PermissionDenied => "No permission to use usbmuxd".to_owned(),
                _ => format!("usbmuxd: {e}"),
            }),
        }
        if stop.wait(wait) {
            return;
        }
        // On Linux the daemon starts when a phone is plugged in.
        wait = (wait * 2).min(LATEST);
    }
}

struct Device {
    stop: Stop,
    thread: Option<JoinHandle<()>>,
}

impl Drop for Device {
    fn drop(&mut self) {
        self.stop.stop();
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn follow(events: UnixStream, path: &Path, config: &Config, stop: &Stop, status: &Status) {
    let events = Arc::new(events);
    let _hook = close_on(stop, &events);
    let mut devices: HashMap<i64, Device> = HashMap::new();
    while let Ok(message) = receive(&events) {
        let Some(id) = number(&message, "DeviceID") else { continue };
        match value(&message, "MessageType") {
            // macOS also lists phones that sync over Wi-Fi.
            Some("Attached") if value(&message, "ConnectionType").is_none_or(|kind| kind == "USB") => {
                let device = Stop::default();
                let (path, config, stop, status) = (path.to_owned(), *config, device.clone(), status.clone());
                let thread = std::thread::Builder::new().name(format!("usb-{id}"));
                let thread = thread.spawn(move || serve(id, &path, &config, &stop, &status)).ok();
                devices.insert(id, Device { stop: device, thread });
            }
            Some("Detached") => {
                devices.remove(&id);
                if devices.is_empty() {
                    status.set(USB, "No iPhone on a cable");
                }
            }
            _ => {}
        }
    }
}

fn serve(device: i64, path: &Path, config: &Config, stop: &Stop, status: &Status) {
    loop {
        let text = match connect(device, path, stop) {
            Ok(Ok(phone)) => match relay::run(Arc::new(phone), USB, config, stop, status) {
                End::Closed => "Open the controller app on the iPhone",
                end => end.text(),
            },
            Ok(Err(REFUSED)) => "Open the controller app on the iPhone",
            Ok(Err(_)) => "The iPhone isn't ready. Unlock it and trust this computer",
            Err(_) => "usbmuxd didn't answer",
        };
        if stop.stopped() {
            return;
        }
        status.set(USB, text);
        if stop.wait(RETRY) {
            return;
        }
    }
}

fn listen(path: &Path, stop: &Stop) -> io::Result<UnixStream> {
    let (events, result) = request(path, "Listen", "", stop)?;
    if result == 0 { Ok(events) } else { Err(io::Error::other(format!("error {result}"))) }
}

/// The stream to the phone, or usbmuxd's error number.
fn connect(device: i64, path: &Path, stop: &Stop) -> io::Result<Result<UnixStream, i64>> {
    // The protocol wants the port's bytes in network order.
    let port = PHONE_PORT.to_be();
    let fields = format!(
        "<key>DeviceID</key><integer>{device}</integer><key>PortNumber</key><integer>{port}</integer>"
    );
    let (phone, result) = request(path, "Connect", &fields, stop)?;
    if result != 0 {
        return Ok(Err(result));
    }
    // Keeps little in the socket's queue, where old replies can't be dropped.
    let _ = relay::set_option(phone.as_raw_fd(), libc::SOL_SOCKET, libc::SO_SNDBUF, 16 * 1024i32);
    Ok(Ok(phone))
}

fn request(path: &Path, kind: &str, fields: &str, stop: &Stop) -> io::Result<(UnixStream, i64)> {
    let stream = Arc::new(UnixStream::connect(path)?);
    let hook = close_on(stop, &stream);
    stream.set_read_timeout(Some(REPLY_TIMEOUT))?;
    let body = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\
         <!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n\
         <plist version=\"1.0\"><dict><key>MessageType</key><string>{kind}</string>\
         <key>ClientVersionString</key><string>racer_link</string><key>ProgName</key><string>racer_link</string>\
         <key>kLibUSBMuxVersion</key><integer>3</integer>{fields}</dict></plist>\n"
    );
    let mut message = Vec::with_capacity(16 + body.len());
    for field in [16 + body.len() as u32, 1, PLIST, 1] {
        message.extend(field.to_le_bytes());
    }
    message.extend(body.as_bytes());
    (&*stream).write_all(&message)?;
    let reply = receive(&stream)?;
    let result = number(&reply, "Number").ok_or(io::ErrorKind::InvalidData)?;
    // macOS refuses this once usbmuxd has hung up, as it does after an error.
    let _ = stream.set_read_timeout(None);
    drop(hook);
    // Shared only with the hook, which is gone unless a stop is running it now.
    let stream = Arc::try_unwrap(stream).map_err(|_| io::ErrorKind::Interrupted)?;
    Ok((stream, result))
}

fn close_on(stop: &Stop, stream: &Arc<UnixStream>) -> crate::Hook {
    let stream = stream.clone();
    stop.on_stop(move || drop(stream.shutdown(std::net::Shutdown::Both)))
}

/// Reads exactly one message, as what follows may already be from the phone.
fn receive(mut stream: &UnixStream) -> io::Result<String> {
    let mut header = [0; 16];
    stream.read_exact(&mut header)?;
    let length = u32::from_le_bytes([header[0], header[1], header[2], header[3]]) as usize;
    if !(16..=MAX_MESSAGE).contains(&length) {
        return Err(io::ErrorKind::InvalidData.into());
    }
    let mut body = vec![0; length - 16];
    stream.read_exact(&mut body)?;
    String::from_utf8(body).map_err(|_| io::ErrorKind::InvalidData.into())
}

/// The text of the first value under `key`, at any depth. No key we read appears twice
/// with different values, and markup inside strings is escaped.
fn value<'a>(plist: &'a str, key: &str) -> Option<&'a str> {
    let (_, rest) = plist.split_once(&format!("<key>{key}</key>"))?;
    let (_, rest) = rest.split_once('<')?.1.split_once('>')?;
    Some(rest.split_once('<')?.0)
}

fn number(plist: &str, key: &str) -> Option<i64> {
    value(plist, key)?.trim().parse().ok()
}
