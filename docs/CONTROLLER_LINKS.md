# Controller links

How the iPhone controller reaches the game with the least delay, and what it does when a link stops working.

## Links

One controller session can use several links at once. Every link carries the same packets.

| Id | Link | Host | Kept ready while another link is active |
| --- | --- | --- | --- |
| 1 | `usb`: a cable, through `usbmuxd` | Linux, macOS | yes |
| 2 | `lan`: UDP straight to the game | all | yes, one per address in the QR code |
| 3 | `p2p`: Apple peer-to-peer Wi-Fi (AWDL) | macOS | no, it makes the phone's radio leave the Wi-Fi channel |
| 4 | `ble`: Bluetooth LE L2CAP channel | Linux, macOS | yes |

Linux has no AWDL, and iOS has no Wi-Fi Direct, so there is no `p2p` link to a Linux computer.

The order above only settles near ties. The phone measures each ready link and uses the fastest (`LinkSelector.swift`):

- **Pairing:** it tries every ready link and address at once. The first to answer is used.
- **Upgrade:** another link takes over after being at least 20% and 0.5 ms quicker for a second, counting jitter and loss.
- **LAN interruption:** if a responsive LAN suddenly stops answering during play, the phone can send one extra snapshot after about 30 ms. A backup gets it only if its last probe got a full, non-busy echo and it hasn't just carried an input. The copy stays on standby, so replies keep following the selected link. Each backup gets at most one extra copy per second. Regular probes and link rankings keep their usual schedule.
- **Failure:** after about 60 ms without an echo, every input also goes out on all ready links. After about 150 ms the best one that answers takes over. On a slow link all three waits are longer.
- **Return:** a link that failed has to answer steadily for two seconds first.
- **Direct Wi-Fi** starts only after a second without any other link.

An older game, which sends the short echo, gets the previous behaviour: one UDP address at a time.

## Packets

All integers are little-endian. Every packet starts with `u16 0x5052, u8 version = 1, u8 type`. The earlier layout of the input packet (type 1) up to byte 60 is unchanged. New phones always send at least 88 bytes, with unused fields zero:

| Offset | Type | Field |
| --- | --- | --- |
| 60 | u64 | session: random, not zero, new at each app launch |
| 68 | u8 | link id from the table above |
| 69 | u8 | flags: 1 = standby (don't send replies here), 2 = clock offset is known |
| 70 | u16 | reserved, 0 |
| 72 | u64 | event time: when the touch or motion sample happened, µs on the phone's clock |
| 80 | i64 | game clock minus phone clock, µs |

Older games ignore the bytes they don't know. A game treats packets with the same session as one controller on whatever link they arrive, drops sequence numbers it already has, and sends state, haptics and replies to the address of the latest packet without the standby flag.

The echo (type 2) grows from 24 to 32 bytes when the input packet has a session: `u32 seq @4, u64 phone time @8, u32 hold µs @16, u32 0 @20, u64 arrival on the game's clock, µs @24`. Older phones ignore the end.

Clock offset: for each echo, `arrival - (sent + received - hold) / 2`. The phone keeps the offset from the echo with the lowest round trip of the last few seconds. Its error is at most half that round trip.

**Input latency** is `arrival - (event time + offset)`: from the touch or motion sample to the game's receiver. The app's Diagnostics count touches only. The game's log has both.

**Disconnecting:** when the player disconnects the phone in the game, every input from that session is answered with type 10 (bye) on the link it came from. It has the echo's layout. The phone then closes its links and keeps the pairing. It ignores a bye for a packet it sent before the latest pairing. Reconnect, a new scan or an app launch makes a new session, which the game accepts. A phone that doesn't know type 10 stays shut out until its app is launched again, or, without a session, after two seconds of silence. When the phone disconnects, it just closes its links, and the game notices after half a second.

## Several phones

Up to four phones can drive at once, each its own car. The packets are the same, and the app doesn't know which player it is. `PhoneReceiver` owns the socket and is player 1's seat. `seat(1)` to `seat(3)` are the others, and each keeps its own sequence numbers, link, latency and controls. The receive thread puts each packet straight into its phone's seat and answers it at once. Only seats that something asked for exist, and `max_phones` limits them further. When no seat is free, the phone gets type 9 (busy).

A phone is known by its session, or by its address and port if it has none. A new session is either another phone or the same one with its app launched again, so a seat is chosen in this order:

1. The phone's own seat, also after it dropped out. After 10 s away it can go to a phone that needs one.
2. The seat of a phone that went quiet in the last 10 s and had the same network address. USB and Bluetooth come from loopback addresses, which say nothing, so there any such seat will do. So will player 1's if nobody else was playing.
3. The lowest seat that was never used, or was left more than 10 s ago.
4. The seat that has been quiet the longest.

While a seat's phone may be the new one's previous run, because it has the same address or one of them is on a cable, the new phone is told it is busy until that seat is heard again (another phone, usually within 10 ms) or times out (the same phone, half a second).

A real phone takes a seat from a Simulator, and a Simulator gets none while a phone plays.

Only player 1's phone can use the menus, tuning and tracks. The others' commands are ignored. Their state messages have an empty `nav`, so the app shows the driving controls, and no `menu`, so it turns off its Main menu button. Any phone can pause and resume. Rewind is off while more than one person plays. If player 1's phone is away for 10 s in the menu, the next phone becomes player 1.

The web build has one phone, which is player 1. To try several without phones, run `tools/fake_phone.py --phones 3`.

## Streams (usb, p2p over TCP, ble)

Each message is `u16 length` then the packet. Lengths of 0 or above 2048 close the link. Both ends first send a hello, type 16:

| Offset | Type | Field |
| --- | --- | --- |
| 4 | u8 | hello version = 1 |
| 5 | u8 | link id |
| 6 | u16 | 0 |
| 8 | 8 bytes | host id |
| 16 | 8 bytes | host key |

A side that receives another host id or key closes the link. No packet is accepted before a valid hello. The game's hello goes first on `usb` and `ble`; the phone answers. On `p2p`, the phone connects and its hello goes first.

- **usb**: the phone listens on TCP port 47802. The game asks `usbmuxd` (`/var/run/usbmuxd`) for attached devices and connects to that port on each.
- **ble**: the phone advertises one 128-bit service UUID and opens an L2CAP channel without pairing. UUID bytes: `52 52 43 4C 4B 31` (`RRCLK1`), the 8 byte host id, then the PSM as u16 big-endian. The game scans for its own id, then connects to the PSM.
- **p2p**: the game advertises Bonjour service `_roadster-link._tcp`, with the host id in lowercase hex as its name.

The game's side of these links is a bridge in the native library. It relays each stream to the game's own UDP port on the loopback address, so the game handles one kind of packet.

## Pairing

`phoneracer://pair?hosts=<a,b,c>&port=<n>&id=<16 hex>&key=<16 hex>`

`id` and `key` are random, made once per computer and saved. They cover every link: the USB port and the Bonjour service type are fixed, and the Bluetooth UUID comes from the id. Older apps read `hosts` and `port` and ignore the rest. A code without `id` and `key` uses `lan` only.

The key stops a phone or computer from joining the wrong game by accident. It isn't strong protection: on `ble` and `p2p` one side sends it to whoever advertises the host id, which is public, and `lan` has never had any check. Raise the hello version to add a challenge.
