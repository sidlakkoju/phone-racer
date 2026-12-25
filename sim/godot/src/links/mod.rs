//! Peer-to-peer Wi-Fi and Bluetooth on macOS. apple_links.m opens the connections and
//! passes their bytes to a relay here.

use racer_link::{Config, Link, Relay, Status, BLE};
use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr};
use std::io;
use std::sync::{Arc, Mutex, OnceLock};

type Open = extern "C" fn(*mut c_void, u64, u8);
type Bytes = extern "C" fn(*mut c_void, u64, *const u8, usize);
type Close = extern "C" fn(*mut c_void, u64);
type Report = extern "C" fn(*mut c_void, u8, *const c_char);

extern "C" {
    fn racer_links_start(id: *const u8, ctx: *mut c_void, open: Open, bytes: Bytes, close: Close, status: Report) -> *mut c_void;
    fn racer_links_send(handle: *mut c_void, conn: u64, data: *const u8, len: usize);
    fn racer_links_disconnect(handle: *mut c_void, conn: u64);
    fn racer_links_stop(handle: *mut c_void);
}

struct Handle(*mut c_void);

unsafe impl Send for Handle {}
unsafe impl Sync for Handle {}

/// Callbacks can come before `racer_links_start` returns, so the handle is set later.
type HandleCell = Arc<OnceLock<Handle>>;

struct Connection {
    handle: HandleCell,
    conn: u64,
}

impl Link for Connection {
    fn send(&self, data: &[u8]) -> io::Result<()> {
        unsafe { racer_links_send(self.handle.wait().0, self.conn, data.as_ptr(), data.len()) };
        Ok(())
    }

    fn close(&self) {
        unsafe { racer_links_disconnect(self.handle.wait().0, self.conn) };
    }
}

struct Context {
    config: Config,
    status: Status,
    handle: HandleCell,
    relays: Mutex<Relays>,
}

#[derive(Default)]
struct Relays {
    stopping: bool,
    open: HashMap<u64, Relay>,
    /// Joined later: a callback must not wait for a thread that may call `disconnect`.
    closed: Vec<Relay>,
}

impl Relays {
    fn close(&mut self, conn: u64) {
        self.closed.retain(|relay| !relay.finished());
        if let Some(relay) = self.open.remove(&conn) {
            relay.close();
            self.closed.push(relay);
        }
    }
}

pub struct AppleLinks(Box<Context>);

impl AppleLinks {
    pub fn start(config: Config, status: &Status) -> AppleLinks {
        let context = Box::new(Context { config, status: status.clone(), handle: HandleCell::default(), relays: Mutex::default() });
        let ctx = (&raw const *context).cast_mut().cast();
        let handle = unsafe { racer_links_start(context.config.id.as_ptr(), ctx, on_open, on_bytes, on_close, on_status) };
        let _ = context.handle.set(Handle(handle));
        AppleLinks(context)
    }
}

impl Drop for AppleLinks {
    fn drop(&mut self) {
        // The relays' threads use the handle, so they end before it does.
        let relays = {
            let mut relays = self.0.relays.lock().unwrap();
            std::mem::replace(&mut *relays, Relays { stopping: true, ..Default::default() })
        };
        drop(relays);
        let handle = self.0.handle.wait().0;
        if !handle.is_null() {
            unsafe { racer_links_stop(handle) };
        }
    }
}

extern "C" fn on_open(ctx: *mut c_void, conn: u64, link_id: u8) {
    let context = unsafe { &*ctx.cast::<Context>() };
    let mut relays = context.relays.lock().unwrap();
    if relays.stopping {
        return;
    }
    let link = Arc::new(Connection { handle: context.handle.clone(), conn });
    match Relay::open(link, link_id, link_id == BLE, &context.config, &context.status) {
        Ok(relay) => drop(relays.open.insert(conn, relay)),
        Err(_) => unsafe { racer_links_disconnect(context.handle.wait().0, conn) },
    }
}

extern "C" fn on_bytes(ctx: *mut c_void, conn: u64, data: *const u8, len: usize) {
    if len == 0 {
        return;
    }
    let context = unsafe { &*ctx.cast::<Context>() };
    let data = unsafe { std::slice::from_raw_parts(data, len) };
    let mut relays = context.relays.lock().unwrap();
    // After an error the relay's thread disconnects.
    if relays.open.get_mut(&conn).is_some_and(|relay| relay.receive(data).is_err()) {
        relays.close(conn);
    }
}

extern "C" fn on_close(ctx: *mut c_void, conn: u64) {
    let context = unsafe { &*ctx.cast::<Context>() };
    context.relays.lock().unwrap().close(conn);
}

extern "C" fn on_status(ctx: *mut c_void, link_id: u8, text: *const c_char) {
    let context = unsafe { &*ctx.cast::<Context>() };
    context.status.set(link_id, &unsafe { CStr::from_ptr(text) }.to_string_lossy());
}
