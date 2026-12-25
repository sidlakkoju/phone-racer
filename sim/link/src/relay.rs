use crate::frame::{check_hello, hello, FrameReader, Greeting, MAX_PACKET};
use crate::{Config, Status, Stop};
use std::io;
use std::net::{Ipv4Addr, UdpSocket};
use std::os::fd::{AsRawFd, RawFd};
use std::os::unix::net::UnixStream;
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

const HELLO_TIMEOUT: Duration = Duration::from_secs(2);
const BATCH: usize = 64 * 1024;

/// The sending half of a connection to a phone.
pub trait Link: Send + Sync + 'static {
    fn send(&self, data: &[u8]) -> io::Result<()>;
    /// Unblocks `send` and `Stream::recv`. May be called more than once.
    fn close(&self);
}

pub trait Stream: Link {
    fn recv(&self, buffer: &mut [u8]) -> io::Result<usize>;
}

impl Link for UnixStream {
    fn send(&self, data: &[u8]) -> io::Result<()> {
        io::Write::write_all(&mut &*self, data)
    }

    fn close(&self) {
        let _ = self.shutdown(std::net::Shutdown::Both);
    }
}

impl Stream for UnixStream {
    fn recv(&self, buffer: &mut [u8]) -> io::Result<usize> {
        io::Read::read(&mut &*self, buffer)
    }
}

/// Why a link ended.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum End {
    /// It worked, then closed.
    Closed,
    /// It closed or stayed silent before a hello.
    NoHello,
    /// The other side belongs to another computer.
    WrongHost,
    /// It sent something that isn't our protocol.
    Garbled,
}

impl End {
    pub fn text(self) -> &'static str {
        match self {
            End::Closed => "Disconnected",
            End::NoHello => "The phone didn't answer",
            End::WrongHost => "This phone is paired with another computer",
            End::Garbled => "The phone sent something unexpected",
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Phase {
    Greeting,
    Up,
    Ended(End),
}

struct Shared {
    game: UdpSocket,
    phase: Mutex<Phase>,
    changed: Condvar,
}

impl Shared {
    fn phase(&self) -> Phase {
        *self.phase.lock().unwrap()
    }

    fn up(&self) {
        let mut phase = self.phase.lock().unwrap();
        if *phase == Phase::Greeting {
            *phase = Phase::Up;
            self.changed.notify_all();
        }
    }

    /// The first reason stays.
    fn end(&self, why: Option<End>) -> End {
        let mut phase = self.phase.lock().unwrap();
        let end = match *phase {
            Phase::Ended(end) => return end,
            Phase::Up => why.unwrap_or(End::Closed),
            Phase::Greeting => why.unwrap_or(End::NoHello),
        };
        *phase = Phase::Ended(end);
        self.changed.notify_all();
        // Wakes the thread waiting for the game's replies.
        unsafe { libc::shutdown(self.game.as_raw_fd(), libc::SHUT_RDWR) };
        end
    }

    fn greeted(&self) -> bool {
        let end = Instant::now() + HELLO_TIMEOUT;
        let mut phase = self.phase.lock().unwrap();
        while *phase == Phase::Greeting {
            let left = end.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return false;
            }
            phase = self.changed.wait_timeout(phase, left).unwrap().0;
        }
        *phase == Phase::Up
    }
}

/// Carries one phone's packets to the game's UDP port, and the replies back. The caller
/// passes in what arrives; a thread sends.
pub struct Relay {
    shared: Arc<Shared>,
    reader: FrameReader,
    link_id: u8,
    config: Config,
    replies: Option<JoinHandle<()>>,
}

impl Relay {
    /// `speak_first` sends our hello at once, instead of after the phone's.
    pub fn open(link: Arc<dyn Link>, link_id: u8, speak_first: bool, config: &Config, status: &Status) -> io::Result<Relay> {
        let game = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0))?;
        game.connect((Ipv4Addr::LOCALHOST, config.game_port))?;
        let shared = Arc::new(Shared { game, phase: Mutex::new(Phase::Greeting), changed: Condvar::new() });
        let (sender, status, greeting) = (shared.clone(), status.clone(), hello(link_id, config));
        let replies = std::thread::Builder::new().name(format!("reply-{}", crate::name(link_id))).spawn(move || {
            let greeted = (!speak_first || link.send(&greeting).is_ok())
                && sender.greeted()
                && (speak_first || link.send(&greeting).is_ok());
            if greeted {
                let _connected = status.connected(link_id);
                let mut batch = Batch::default();
                while let Some(data) = batch.next(&sender) {
                    if link.send(data).is_err() {
                        break;
                    }
                }
            }
            sender.end(None);
            link.close();
        })?;
        Ok(Relay { shared, reader: FrameReader::default(), link_id, config: *config, replies: Some(replies) })
    }

    /// Where to read from the stream, before `filled`.
    pub fn space(&mut self) -> &mut [u8] {
        self.reader.space()
    }

    pub fn filled(&mut self, bytes: usize) -> Result<(), End> {
        self.reader.filled(bytes);
        while let Some(packet) = self.reader.next().map_err(|_| self.shared.end(Some(End::Garbled)))? {
            match self.shared.phase() {
                // Lost if the game's port is closed, like any UDP packet.
                Phase::Up => drop(self.shared.game.send(packet)),
                Phase::Greeting => match check_hello(packet, self.link_id, &self.config) {
                    Greeting::Valid => self.shared.up(),
                    Greeting::Other => return Err(self.shared.end(Some(End::WrongHost))),
                    Greeting::NotHello => return Err(self.shared.end(Some(End::Garbled))),
                },
                Phase::Ended(end) => return Err(end),
            }
        }
        Ok(())
    }

    /// For links that push their data.
    pub fn receive(&mut self, mut data: &[u8]) -> Result<(), End> {
        while !data.is_empty() {
            let space = self.space();
            let (now, later) = data.split_at(data.len().min(space.len()));
            space[..now.len()].copy_from_slice(now);
            self.filled(now.len())?;
            data = later;
        }
        Ok(())
    }

    /// Ends it without waiting for the thread, which closes the link.
    pub fn close(&self) -> End {
        self.shared.end(None)
    }

    pub fn finished(&self) -> bool {
        self.replies.as_ref().is_none_or(|thread| thread.is_finished())
    }
}

impl Drop for Relay {
    fn drop(&mut self) {
        self.close();
        if let Some(thread) = self.replies.take() {
            let _ = thread.join();
        }
    }
}

/// Relays a stream until either side closes it.
pub fn run<S: Stream>(link: Arc<S>, link_id: u8, config: &Config, stop: &Stop, status: &Status) -> End {
    let Ok(mut relay) = Relay::open(link.clone(), link_id, true, config, status) else { return End::NoHello };
    let closing = link.clone();
    let _hook = stop.on_stop(move || closing.close());
    let end = loop {
        match link.recv(relay.space()) {
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Ok(0) | Err(_) => break relay.close(),
            Ok(bytes) => {
                if let Err(end) = relay.filled(bytes) {
                    break end;
                }
            }
        }
    };
    link.close();
    end
}

/// The game's waiting replies, framed. When a slow link let several pile up, only the
/// newest of those that replace each other is left.
struct Batch {
    bytes: Box<[u8]>,
    end: usize,
    /// Type, start and length of each frame.
    frames: Vec<(u8, usize, usize)>,
}

impl Default for Batch {
    fn default() -> Self {
        Batch { bytes: vec![0; BATCH].into(), end: 0, frames: Vec::with_capacity(64) }
    }
}

/// Echo, haptics, state and menu each carry everything the one before did.
fn replaces_older(kind: u8) -> bool {
    matches!(kind, 2 | 5 | 6 | 7)
}

impl Batch {
    /// Waits for the next reply. `None` when the relay has ended.
    fn next(&mut self, shared: &Shared) -> Option<&[u8]> {
        self.end = 0;
        self.frames.clear();
        // One byte more than allowed, to notice a longer packet.
        while self.end + 2 + MAX_PACKET < self.bytes.len() {
            let start = self.end;
            let space = &mut self.bytes[start + 2..start + 3 + MAX_PACKET];
            let length = match receive(shared.game.as_raw_fd(), space, self.frames.is_empty()) {
                Ok(0) if matches!(shared.phase(), Phase::Ended(_)) => return None,
                Ok(length) if length == 0 || length > MAX_PACKET => continue,
                Ok(length) => length,
                Err(e) => match e.kind() {
                    io::ErrorKind::WouldBlock => break,
                    // The game's port is closed for now.
                    io::ErrorKind::ConnectionRefused | io::ErrorKind::Interrupted => continue,
                    _ => return None,
                },
            };
            self.bytes[start..start + 2].copy_from_slice(&(length as u16).to_le_bytes());
            self.end += 2 + length;
            let kind = if length > 3 { self.bytes[start + 5] } else { 0 };
            if replaces_older(kind) {
                self.remove(kind);
            }
            self.frames.push((kind, self.end - 2 - length, 2 + length));
        }
        Some(&self.bytes[..self.end])
    }

    fn remove(&mut self, kind: u8) {
        let Some(old) = self.frames.iter().position(|frame| frame.0 == kind) else { return };
        let (_, start, length) = self.frames.remove(old);
        self.bytes.copy_within(start + length..self.end, start);
        self.end -= length;
        for frame in &mut self.frames[old..] {
            frame.1 -= length;
        }
    }
}

fn receive(socket: RawFd, buffer: &mut [u8], wait: bool) -> io::Result<usize> {
    let flags = if wait { 0 } else { libc::MSG_DONTWAIT };
    let n = unsafe { libc::recv(socket, buffer.as_mut_ptr().cast(), buffer.len(), flags) };
    usize::try_from(n).map_err(|_| io::Error::last_os_error())
}

pub(crate) fn set_option<T>(socket: RawFd, level: i32, name: i32, value: T) -> io::Result<()> {
    let size = std::mem::size_of::<T>() as libc::socklen_t;
    match unsafe { libc::setsockopt(socket, level, name, (&raw const value).cast(), size) } {
        0 => Ok(()),
        _ => Err(io::Error::last_os_error()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_backlog_keeps_the_newest_of_what_is_replaced_and_all_of_the_rest() {
        let game = UdpSocket::bind("127.0.0.1:0").unwrap();
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        game.connect(socket.local_addr().unwrap()).unwrap();
        socket.connect(game.local_addr().unwrap()).unwrap();
        let shared = Shared { game: socket, phase: Mutex::new(Phase::Up), changed: Condvar::new() };
        let packet = |kind: u8, value: u8| [0x52, 0x50, 1, kind, value];
        for value in 0..50 {
            game.send(&packet(5, value)).unwrap();
            if value % 25 == 0 {
                game.send(&packet(3, value)).unwrap();
            }
            game.send(&packet(2, value)).unwrap();
        }
        game.send(&[0; MAX_PACKET + 1]).unwrap();

        let mut batch = Batch::default();
        let mut reader = FrameReader::default();
        let data = batch.next(&shared).unwrap();
        reader.space()[..data.len()].copy_from_slice(data);
        reader.filled(data.len());
        let mut got = Vec::new();
        while let Some(p) = reader.next().unwrap() {
            got.push((p[3], p[4]));
        }
        assert_eq!(got, [(3, 0), (3, 25), (5, 49), (2, 49)]);
    }
}
