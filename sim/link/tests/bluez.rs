//! Scans through a stand-in for BlueZ on a private bus. One test, as the bus address is
//! an environment variable of the whole process.
#![cfg(target_os = "linux")]

use dbus::arg::{PropMap, Variant};
use dbus::channel::{BusType, Channel};
use dbus::{Message, Path};
use racer_link::{ble, Stop};
use std::collections::HashMap;
use std::io::{BufRead, BufReader};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc;
use std::time::{Duration, Instant};

const ID: [u8; 8] = [1, 2, 3, 4, 5, 6, 7, 8];
const OURS: &str = "5252434c-4b31-0102-0304-0506070800c0";
const RESTARTED: &str = "5252434c-4b31-0102-0304-0506070800c1";
const ANOTHER_HOST: &str = "5252434c-4b31-ffff-0304-0506070800c0";
const ADAPTER: &str = "/org/bluez/hci0";
const PHONE: &str = "/org/bluez/hci0/dev_5A_01_02_03_04_05";
const SCAN: Duration = Duration::from_millis(700);

struct Kill(Child);

impl Drop for Kill {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

#[derive(Clone, Default)]
struct Scene {
    powered: bool,
    /// UUIDs of a phone BlueZ remembers, and whether it hears it now.
    known: Option<(Vec<&'static str>, bool)>,
    /// Sent once discovery starts.
    signals: Vec<Signal>,
}

#[derive(Clone)]
enum Signal {
    Added(Vec<&'static str>),
    Heard,
}

fn phone(uuids: &[&str], heard: bool) -> PropMap {
    let mut props = PropMap::new();
    props.insert("Address".into(), Variant(Box::new("5A:01:02:03:04:05".to_owned())));
    props.insert("AddressType".into(), Variant(Box::new("random".to_owned())));
    props.insert("UUIDs".into(), Variant(Box::new(uuids.iter().map(|s| s.to_string()).collect::<Vec<_>>())));
    if heard {
        props.insert("RSSI".into(), Variant(Box::new(-50i16)));
    }
    props
}

fn serve(scenes: mpsc::Receiver<Scene>, calls: mpsc::Sender<String>, ready: mpsc::Sender<()>) {
    let bus = Channel::get_private(BusType::System).unwrap();
    let name = Message::new_method_call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName");
    bus.send_with_reply_and_block(name.unwrap().append2("org.bluez", 0u32), Duration::from_secs(2)).unwrap();
    ready.send(()).unwrap();
    let mut scene = Scene::default();
    while bus.read_write(Some(Duration::from_millis(20))).is_ok() {
        while let Ok(next) = scenes.try_recv() {
            scene = next;
            ready.send(()).unwrap();
        }
        while let Some(call) = bus.pop_message() {
            let Some(member) = call.member().map(|m| m.to_string()) else { continue };
            let reply = match member.as_str() {
                "GetManagedObjects" => {
                    let mut adapter = PropMap::new();
                    adapter.insert("Address".into(), Variant(Box::new("BC:D2:2C:07:71:1D".to_owned())));
                    adapter.insert("AddressType".into(), Variant(Box::new("public".to_owned())));
                    adapter.insert("Powered".into(), Variant(Box::new(scene.powered)));
                    adapter.insert("PowerState".into(), Variant(Box::new("off-blocked".to_owned())));
                    let mut objects = HashMap::new();
                    objects.insert(Path::from(ADAPTER), HashMap::from([("org.bluez.Adapter1", adapter)]));
                    if let Some((uuids, heard)) = &scene.known {
                        objects.insert(Path::from(PHONE), HashMap::from([("org.bluez.Device1", phone(uuids, *heard))]));
                    }
                    call.method_return().append1(objects)
                }
                "GetAll" => call.method_return().append1(phone(&scene.known.as_ref().unwrap().0, true)),
                _ => call.method_return(),
            };
            if call.interface().as_deref() == Some("org.bluez.Adapter1") {
                calls.send(member.clone()).unwrap();
            }
            bus.send(reply).unwrap();
            if member == "StartDiscovery" {
                for signal in &scene.signals {
                    bus.send(match signal {
                        Signal::Added(uuids) => Message::new_signal("/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded")
                            .unwrap()
                            .append2(Path::from(PHONE), HashMap::from([("org.bluez.Device1", phone(uuids, true))])),
                        Signal::Heard => {
                            let changed = PropMap::from([("RSSI".to_owned(), Variant(Box::new(-60i16) as _))]);
                            Message::new_signal(PHONE, "org.freedesktop.DBus.Properties", "PropertiesChanged")
                                .unwrap()
                                .append3("org.bluez.Device1", changed, Vec::<String>::new())
                        }
                    })
                    .unwrap();
                }
            }
        }
    }
}

#[test]
fn scanning_finds_only_our_phone_and_always_stops_discovery() {
    let daemon = Command::new("dbus-daemon").args(["--session", "--nofork", "--print-address"]).stdout(Stdio::piped()).spawn();
    let Ok(mut daemon) = daemon.map(Kill) else {
        eprintln!("skipped: no dbus-daemon");
        return;
    };
    let mut address = String::new();
    BufReader::new(daemon.0.stdout.take().unwrap()).read_line(&mut address).unwrap();
    std::env::set_var("DBUS_SYSTEM_BUS_ADDRESS", address.trim());

    assert_eq!(ble::scan(&ID, SCAN, &Stop::default()).unwrap_err(), "BlueZ isn't running");

    let (scenes, scene_rx) = mpsc::channel();
    let (call_tx, calls) = mpsc::channel();
    let (ready_tx, ready) = mpsc::channel();
    std::thread::spawn(move || serve(scene_rx, call_tx, ready_tx));
    ready.recv().unwrap();
    let next_call = || calls.recv_timeout(Duration::from_secs(2)).expect("a call to the adapter");
    let discovered = || assert_eq!([next_call(), next_call(), next_call()], ["SetDiscoveryFilter", "StartDiscovery", "StopDiscovery"]);
    let try_scene = |scene: Scene| {
        scenes.send(scene).unwrap();
        ready.recv().unwrap();
        ble::scan(&ID, SCAN, &Stop::default())
    };
    let found = |scene: Scene| {
        let found = try_scene(scene).unwrap();
        discovered();
        found.map(|found| format!("{found:?}"))
    };
    let on = Scene { powered: true, ..Default::default() };

    assert_eq!(try_scene(Scene::default()).unwrap_err(), "Bluetooth is blocked by airplane mode or rfkill");
    assert!(calls.try_recv().is_err(), "no discovery while off");

    assert_eq!(found(on.clone()), None);
    assert_eq!(found(Scene { signals: vec![Signal::Added(vec![ANOTHER_HOST])], ..on.clone() }), None);

    let new = found(Scene { signals: vec![Signal::Added(vec![ANOTHER_HOST]), Signal::Added(vec![OURS])], ..on.clone() }).unwrap();
    assert!(new.contains("phone: Address { bytes: [5, 4, 3, 2, 1, 90], random: true }"), "{new}");
    assert!(new.contains("bytes: [29, 113, 7, 44, 210, 188], random: false"), "{new}");
    assert!(new.contains("psms: [192]"), "{new}");

    // Remembered phones only count when they are heard now.
    let known = |heard, signals| Scene { known: Some((vec![OURS, RESTARTED], heard)), signals, ..on.clone() };
    assert_eq!(found(known(false, vec![])), None);
    assert!(found(known(false, vec![Signal::Heard])).unwrap().contains("psms: [192, 193]"));
    assert!(found(known(true, vec![])).is_some());

    scenes.send(on).unwrap();
    ready.recv().unwrap();
    let stop = Stop::default();
    let stopper = stop.clone();
    let scan = std::thread::spawn(move || ble::scan(&ID, Duration::from_secs(30), &stopper).unwrap());
    std::thread::sleep(Duration::from_millis(300));
    let started = Instant::now();
    stop.stop();
    assert!(scan.join().unwrap().is_none());
    assert!(started.elapsed() < Duration::from_millis(300), "{:?}", started.elapsed());
    discovered();
}
