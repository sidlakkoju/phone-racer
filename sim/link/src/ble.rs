//! Bluetooth LE. The phone advertises a service UUID that holds the host id it is paired
//! with and the PSM of its L2CAP channel.

const TAG: &[u8; 6] = b"RRCLK1";

/// The host id and PSM in a service UUID, if it is one of ours.
pub fn parse_uuid(uuid: &str) -> Option<([u8; 8], u16)> {
    let mut bytes = [0u8; 16];
    let mut digits = uuid.bytes().filter(|&c| c != b'-');
    for byte in &mut bytes {
        let mut digit = || (digits.next()? as char).to_digit(16);
        *byte = (digit()? * 16 + digit()?) as u8;
    }
    let psm = u16::from_be_bytes([bytes[14], bytes[15]]);
    if digits.next().is_some() || &bytes[..6] != TAG || psm == 0 {
        return None;
    }
    Some((bytes[6..14].try_into().unwrap(), psm))
}

#[cfg(target_os = "linux")]
pub use linux::{scan, watch, Found};

#[cfg(target_os = "linux")]
mod linux {
    use super::parse_uuid;
    use crate::{relay, Config, End, Link, Status, Stop, Stream, BLE};
    use dbus::arg::{prop_cast, PropMap, Variant};
    use dbus::channel::{BusType, Channel};
    use dbus::{Message, Path};
    use std::collections::{HashMap, HashSet};
    use std::io;
    use std::mem::size_of;
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
    use std::sync::Arc;
    use std::time::{Duration, Instant};

    /// Scanning takes radio time from Wi-Fi on combined chips.
    const SCAN: Duration = Duration::from_secs(8);
    const SCAN_EVERY: Duration = Duration::from_secs(30);
    const AFTER_LINK: Duration = Duration::from_secs(1);
    const AFTER_ERROR: Duration = Duration::from_secs(10);
    const CONNECT_TIMEOUT: Duration = Duration::from_secs(8);
    const CALL_TIMEOUT: Duration = Duration::from_secs(5);
    /// How often a wait looks whether to stop.
    const SLICE: Duration = Duration::from_millis(100);

    const BLUEZ: &str = "org.bluez";
    const ADAPTER: &str = "org.bluez.Adapter1";
    const DEVICE: &str = "org.bluez.Device1";
    const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
    const OBJECTS: &str = "org.freedesktop.DBus.ObjectManager";

    type Interfaces = HashMap<String, PropMap>;

    /// Keeps a relay to a phone in Bluetooth range until stopped.
    pub fn watch(config: &Config, stop: &Stop, status: &Status) {
        loop {
            let started = Instant::now();
            status.set(BLE, "Looking for the phone");
            let mut wait = SCAN_EVERY;
            match scan(&config.id, SCAN, stop) {
                Ok(Some(found)) => {
                    status.set(BLE, "Connecting");
                    match connect(&found, stop) {
                        Ok(link) => {
                            let end = relay::run(Arc::new(link), BLE, config, stop, status);
                            status.set(BLE, end.text());
                            if end == End::Closed {
                                wait = started.elapsed() + AFTER_LINK;
                            }
                        }
                        Err(e) => status.set(BLE, &format!("Couldn't connect: {e}")),
                    }
                }
                Ok(None) => status.set(BLE, "The phone isn't in range"),
                Err(reason) => {
                    status.set(BLE, &reason);
                    wait = started.elapsed() + AFTER_ERROR;
                }
            }
            if stop.wait(wait.saturating_sub(started.elapsed())) {
                return;
            }
        }
    }

    #[derive(Debug, Clone, Copy, PartialEq)]
    struct Address {
        /// As in the kernel, last byte first.
        bytes: [u8; 6],
        random: bool,
    }

    /// A phone that advertises our id.
    #[derive(Debug, Clone)]
    pub struct Found {
        adapter: Address,
        phone: Address,
        /// The newest last: BlueZ remembers UUIDs from before the app restarted.
        psms: Vec<u16>,
    }

    /// Discovers for up to `time`, or until a phone advertises `id`. The error is a reason
    /// to show the player.
    pub fn scan(id: &[u8; 8], time: Duration, stop: &Stop) -> Result<Option<Found>, String> {
        let bus = Bus::open(stop)?;
        let objects = bus.objects()?;
        let mut adapters: Vec<_> = objects.iter().filter_map(|(path, all)| Some((path, all.get(ADAPTER)?))).collect();
        adapters.sort_by_key(|(path, _)| path.to_string());
        let on = |props: &PropMap| prop_cast::<bool>(props, "Powered").copied().unwrap_or(false);
        let Some((path, adapter)) = adapters.iter().find(|(_, props)| on(props)) else {
            let blocked = |props: &PropMap| prop_cast::<String>(props, "PowerState").is_some_and(|s| s == "off-blocked");
            return Err(match adapters.first() {
                None => "No Bluetooth adapter",
                Some((_, props)) if blocked(props) => "Bluetooth is blocked by airplane mode or rfkill",
                Some(_) => "Bluetooth is off",
            }
            .to_owned());
        };
        let adapter_path = path.to_string();
        let adapter = address(adapter).ok_or("The Bluetooth adapter has no address")?;
        let matching = |props: &PropMap| -> Option<Found> {
            let uuids = prop_cast::<Vec<String>>(props, "UUIDs")?;
            let ours = uuids.iter().filter_map(|uuid| parse_uuid(uuid)).filter(|(host, _)| host == id);
            let psms: Vec<u16> = ours.map(|(_, psm)| psm).collect();
            (!psms.is_empty()).then_some(Found { adapter, phone: address(props)?, psms })
        };

        let rule = |member: &str| format!("type='signal',sender='{BLUEZ}',member='{member}'");
        for member in ["InterfacesAdded", "PropertiesChanged"] {
            let call = Message::new_method_call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "AddMatch")?;
            bus.call(call.append1(rule(member)))?;
        }
        let mut filter = PropMap::new();
        filter.insert("Transport".to_owned(), Variant(Box::new("le".to_owned())));
        bus.call(Message::new_method_call(BLUEZ, adapter_path.as_str(), ADAPTER, "SetDiscoveryFilter")?.append1(filter))?;
        let _discovery = Discovery::start(&bus, &adapter_path)?;

        // BlueZ also lists phones it saw before. One with a signal strength is here now,
        // and the others count once a signal arrives from them.
        let mut known: HashSet<Path<'static>> = HashSet::new();
        for (path, all) in bus.objects()? {
            let Some(props) = all.get(DEVICE).filter(|_| path.starts_with(&adapter_path)) else { continue };
            if let Some(found) = matching(props) {
                if props.contains_key("RSSI") {
                    return Ok(Some(found));
                }
                known.insert(path);
            }
        }
        let end = Instant::now() + time;
        while Instant::now() < end && !stop.stopped() {
            let Some(message) = bus.next(end)? else { continue };
            match message.member().as_deref() {
                Some("InterfacesAdded") => {
                    let (Some(path), Some(all)) = message.get2::<Path, Interfaces>() else { continue };
                    if !path.starts_with(&adapter_path) {
                        continue;
                    }
                    if let Some(found) = all.get(DEVICE).and_then(matching) {
                        return Ok(Some(found));
                    }
                }
                Some("PropertiesChanged") => {
                    let (Some(interface), Some(changed)) = message.get2::<String, PropMap>() else { continue };
                    let Some(path) = message.path().filter(|path| path.starts_with(&adapter_path)) else { continue };
                    let here = changed.contains_key("UUIDs") || changed.contains_key("RSSI") && known.contains(&path);
                    if interface != DEVICE || !here {
                        continue;
                    }
                    let all = bus.call(Message::new_method_call(BLUEZ, &*path, PROPERTIES, "GetAll")?.append1(DEVICE))?;
                    if let Some(found) = all.get1::<PropMap>().as_ref().and_then(matching) {
                        return Ok(Some(found));
                    }
                }
                _ => {}
            }
        }
        Ok(None)
    }

    fn address(props: &PropMap) -> Option<Address> {
        let mut bytes = [0; 6];
        let mut parts = prop_cast::<String>(props, "Address")?.split(':');
        for byte in bytes.iter_mut().rev() {
            *byte = u8::from_str_radix(parts.next()?, 16).ok()?;
        }
        let random = prop_cast::<String>(props, "AddressType").is_some_and(|kind| kind == "random");
        Some(Address { bytes, random })
    }

    /// Stops discovering when dropped. BlueZ also stops it if this process dies.
    struct Discovery<'a> {
        bus: &'a Bus<'a>,
        adapter: &'a str,
    }

    impl<'a> Discovery<'a> {
        fn start(bus: &'a Bus<'a>, adapter: &'a str) -> Result<Self, String> {
            // Made first, so that a stop while BlueZ answers also ends the discovery.
            let discovery = Discovery { bus, adapter };
            bus.call(Message::new_method_call(BLUEZ, adapter, ADAPTER, "StartDiscovery")?)?;
            Ok(discovery)
        }
    }

    impl Drop for Discovery<'_> {
        fn drop(&mut self) {
            if let Ok(message) = Message::new_method_call(BLUEZ, self.adapter, ADAPTER, "StopDiscovery") {
                let _ = self.bus.channel.send(message);
                self.bus.channel.flush();
            }
        }
    }

    struct Bus<'a> {
        channel: Channel,
        signals: std::cell::RefCell<std::collections::VecDeque<Message>>,
        stop: &'a Stop,
    }

    impl<'a> Bus<'a> {
        fn open(stop: &'a Stop) -> Result<Self, String> {
            let channel = Channel::get_private(BusType::System).map_err(|_| "No D-Bus system bus".to_owned())?;
            Ok(Bus { channel, signals: Default::default(), stop })
        }

        fn objects(&self) -> Result<HashMap<Path<'static>, Interfaces>, String> {
            let reply = self.call(Message::new_method_call(BLUEZ, "/", OBJECTS, "GetManagedObjects")?)?;
            reply.get1().ok_or_else(|| "BlueZ gave an unknown answer".to_owned())
        }

        /// Waits for the answer in slices, so a stop never has to wait for BlueZ.
        fn call(&self, mut message: Message) -> Result<Message, String> {
            // Don't start a Bluetooth service that isn't running.
            message.set_auto_start(false);
            let serial = self.channel.send(message).map_err(|_| "D-Bus closed the connection".to_owned())?;
            let end = Instant::now() + CALL_TIMEOUT;
            while Instant::now() < end && !self.stop.stopped() {
                while let Some(mut message) = self.channel.pop_message() {
                    if message.get_reply_serial() == Some(serial) {
                        message.as_result().map_err(|e| reason(&e))?;
                        return Ok(message);
                    }
                    self.signals.borrow_mut().push_back(message);
                }
                self.read()?;
            }
            Err("BlueZ didn't answer".to_owned())
        }

        /// The next signal, or `None` after a slice of waiting.
        fn next(&self, end: Instant) -> Result<Option<Message>, String> {
            let queued = || self.signals.borrow_mut().pop_front().or_else(|| self.channel.pop_message());
            if let Some(message) = queued() {
                return Ok(Some(message));
            }
            if Instant::now() < end {
                self.read()?;
            }
            Ok(queued())
        }

        fn read(&self) -> Result<(), String> {
            self.channel.read_write(Some(SLICE)).map_err(|_| "D-Bus closed the connection".to_owned())
        }
    }

    fn reason(error: &dbus::Error) -> String {
        match error.name().unwrap_or_default() {
            "org.freedesktop.DBus.Error.ServiceUnknown" | "org.freedesktop.DBus.Error.NameHasNoOwner" => {
                "BlueZ isn't running".to_owned()
            }
            "org.freedesktop.DBus.Error.AccessDenied" | "org.bluez.Error.NotAuthorized" => {
                "No permission to use Bluetooth".to_owned()
            }
            "org.bluez.Error.NotReady" => "Bluetooth is off".to_owned(),
            name => format!("BlueZ: {}", error.message().filter(|text| !text.is_empty()).unwrap_or(name)),
        }
    }

    const BTPROTO_L2CAP: i32 = 0;
    const SOL_BLUETOOTH: i32 = 274;
    const BT_SECURITY: i32 = 4;
    const BT_SECURITY_LOW: u8 = 1;
    const BT_SNDMTU: i32 = 12;
    const BT_RCVMTU: i32 = 13;
    const BDADDR_LE_PUBLIC: u8 = 1;
    const BDADDR_LE_RANDOM: u8 = 2;
    const RECEIVE_MTU: u16 = 2048;

    #[repr(C)]
    struct SockaddrL2 {
        family: libc::sa_family_t,
        psm: u16,
        address: [u8; 6],
        cid: u16,
        address_type: u8,
    }

    impl SockaddrL2 {
        fn new(address: Address, psm: u16) -> Self {
            SockaddrL2 {
                family: libc::AF_BLUETOOTH as libc::sa_family_t,
                psm: psm.to_le(),
                address: address.bytes,
                cid: 0,
                address_type: if address.random { BDADDR_LE_RANDOM } else { BDADDR_LE_PUBLIC },
            }
        }
    }

    const ADDRESS_SIZE: libc::socklen_t = size_of::<SockaddrL2>() as libc::socklen_t;

    /// A connection-oriented LE channel. A message holds up to `mtu` bytes.
    struct L2capChannel {
        socket: OwnedFd,
        mtu: usize,
    }

    fn connect(found: &Found, stop: &Stop) -> io::Result<L2capChannel> {
        let mut last = io::ErrorKind::AddrNotAvailable.into();
        for &psm in found.psms.iter().rev() {
            match open(found, psm, stop) {
                Ok(channel) => return Ok(channel),
                Err(e) => last = e,
            }
            if stop.stopped() {
                break;
            }
        }
        Err(last)
    }

    /// Opens the channel without BlueZ, whose own connection would read the phone's
    /// services and make it ask to pair.
    fn open(found: &Found, psm: u16, stop: &Stop) -> io::Result<L2capChannel> {
        let kind = libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK;
        let socket = check(unsafe { libc::socket(libc::AF_BLUETOOTH, kind, BTPROTO_L2CAP) })?;
        let socket = unsafe { OwnedFd::from_raw_fd(socket) };
        let fd = socket.as_raw_fd();
        let from = SockaddrL2::new(found.adapter, 0);
        check(unsafe { libc::bind(fd, (&raw const from).cast(), ADDRESS_SIZE) })?;
        relay::set_option(fd, SOL_BLUETOOTH, BT_SECURITY, [BT_SECURITY_LOW, 0])?;
        relay::set_option(fd, SOL_BLUETOOTH, BT_RCVMTU, RECEIVE_MTU)?;
        // A few packets. Older ones wait in the relay, where newer ones replace them.
        relay::set_option(fd, libc::SOL_SOCKET, libc::SO_SNDBUF, 4096i32)?;
        let to = SockaddrL2::new(found.phone, psm);
        if let Err(e) = check(unsafe { libc::connect(fd, (&raw const to).cast(), ADDRESS_SIZE) }) {
            if e.raw_os_error() != Some(libc::EINPROGRESS) {
                return Err(e);
            }
            wait_connected(fd, stop)?;
        }
        check(unsafe { libc::fcntl(fd, libc::F_SETFL, 0) })?;
        let mtu: u16 = get_option(fd, SOL_BLUETOOTH, BT_SNDMTU)?;
        Ok(L2capChannel { socket, mtu: mtu.max(23).into() })
    }

    fn wait_connected(fd: RawFd, stop: &Stop) -> io::Result<()> {
        let end = Instant::now() + CONNECT_TIMEOUT;
        while Instant::now() < end && !stop.stopped() {
            let mut poll = libc::pollfd { fd, events: libc::POLLOUT, revents: 0 };
            if unsafe { libc::poll(&mut poll, 1, SLICE.as_millis() as i32) } > 0 {
                return match get_option::<i32>(fd, libc::SOL_SOCKET, libc::SO_ERROR)? {
                    0 if poll.revents & libc::POLLOUT != 0 => Ok(()),
                    0 => Err(io::ErrorKind::ConnectionReset.into()),
                    error => Err(io::Error::from_raw_os_error(error)),
                };
            }
        }
        Err(io::ErrorKind::TimedOut.into())
    }

    fn get_option<T: Default>(fd: RawFd, level: i32, name: i32) -> io::Result<T> {
        let mut value = T::default();
        let mut size = size_of::<T>() as libc::socklen_t;
        check(unsafe { libc::getsockopt(fd, level, name, (&raw mut value).cast(), &mut size) })?;
        Ok(value)
    }

    fn check(result: i32) -> io::Result<i32> {
        if result < 0 { Err(io::Error::last_os_error()) } else { Ok(result) }
    }

    impl Link for L2capChannel {
        fn send(&self, data: &[u8]) -> io::Result<()> {
            for part in data.chunks(self.mtu) {
                while unsafe { libc::send(self.socket.as_raw_fd(), part.as_ptr().cast(), part.len(), libc::MSG_NOSIGNAL) } < 0 {
                    let e = io::Error::last_os_error();
                    if e.kind() != io::ErrorKind::Interrupted {
                        return Err(e);
                    }
                }
            }
            Ok(())
        }

        fn close(&self) {
            unsafe { libc::shutdown(self.socket.as_raw_fd(), libc::SHUT_RDWR) };
        }
    }

    impl Stream for L2capChannel {
        fn recv(&self, buffer: &mut [u8]) -> io::Result<usize> {
            let n = unsafe { libc::recv(self.socket.as_raw_fd(), buffer.as_mut_ptr().cast(), buffer.len(), 0) };
            usize::try_from(n).map_err(|_| io::Error::last_os_error())
        }
    }
}
