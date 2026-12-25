class_name PhoneReceiver
extends Node

const MAGIC := 0x5052
const VERSION := 1
const TYPE_INPUT := 1
const TYPE_ECHO := 2
const TYPE_BUSY := 9
const TYPE_TUNING := 3
const TYPE_COMMAND := 4
const INPUT_SIZE := 32
const INPUT_ORBIT_SIZE := 40
const INPUT_ZOOM_SIZE := 44
const INPUT_FLIGHT_SIZE := 52
const INPUT_STICK_SIZE := 60
const BOOST := 512
const FLY := 1024
const STICK := 2048
const ABSOLUTE_ROLL := 4096
const SIMULATOR := 8192
const ECHO_SIZE := 24
const SEQ_MOD := 0x100000000
const SEQ_HALF := 0x80000000
const SESSION_RESET_BACKSTEP := 512
const MAX_PENDING_SAMPLES := 4096
# The web build's phone has no address: replies to it go back over WebRTC
# whatever address they name, so it is given this one for the code that checks.
const WEB_PEER_IP := "webrtc"
const WEB_PEER_PORT := 1
const ACTIVITY_INTERVAL_USEC := 5000000

@export var port := 47800
@export var timeout_usec := 500000

var steer_rad := 0.0
var throttle := 0.0
var brake := 0.0
var buttons := 0
var flight_angles := Vector2.ZERO
var flight_stick := Vector2.ZERO
var orbit_yaw := 0.0
var orbit_pitch := 0.0
var orbit_zoom := 1.0
var connected := false
var peer_address := ""
var peer_ip := ""
var peer_port := 0
var received := 0
var lost := 0
var out_of_order := 0
var ignored := 0
var last_packet_age_usec := -1
var local := OS.has_feature("ios") or OS.get_environment("PHONE_RACER_TOUCH") == "1" or WebPage.touch()

var _udp := PacketPeerUDP.new()
var _web: WebPhoneLink
var _thread := Thread.new()
var _mutex := Mutex.new()
var _running := false

var _seq := -1
var _steer := 0.0
var _throttle := 0.0
var _brake := 0.0
var _buttons := 0
var _flight_angles := Vector2.ZERO
var _flight_stick := Vector2.ZERO
var _orbit_yaw := 0.0
var _orbit_pitch := 0.0
var _orbit_zoom := 1.0
var _peer := ""
var _simulator := false
var _peer_ip := ""
var _peer_port := 0
var _last_arrival := 0
var _received := 0
var _lost := 0
var _out_of_order := 0
var _ignored := 0
var _pending_samples := PackedInt64Array()
var _log: FileAccess
var _outbox := []
var _commands := []
var _declares_activity := OS.has_feature("macos") and ClassDB.class_exists("NativeDevice")
var _last_activity := -ACTIVITY_INTERVAL_USEC


func _ready() -> void:
	var log_path := OS.get_environment("PHONE_RACER_LOG")
	if not log_path.is_empty():
		_log = FileAccess.open(log_path, FileAccess.WRITE)
		if _log:
			_log.store_line("arrival_us,seq,phone_us,peer")
	var port_override := OS.get_environment("PHONE_RACER_PORT")
	if port_override.is_valid_int():
		port = port_override.to_int()
	if local:
		return
	# Browsers have no UDP sockets: the web build reaches the phone over WebRTC,
	# polled from _physics_process on the main thread.
	if OS.has_feature("web"):
		_web = WebPhoneLink.new()
		_running = true
		return
	var err := _udp.bind(port, "*")
	if err != OK:
		push_error("PhoneReceiver could not bind UDP port %d (error %d)" % [port, err])
		return
	_running = true
	_thread.start(_receive_loop)


func _exit_tree() -> void:
	_running = false
	if _thread.is_started():
		_thread.wait_to_finish()
	_udp.close()
	if _web != null:
		_web.close()
	if _log:
		_log.close()


func _physics_process(delta: float) -> void:
	if local:
		connected = true
		return
	if _web != null:
		_poll_web(delta)
	var now := Time.get_ticks_usec()
	_mutex.lock()
	steer_rad = _steer
	throttle = _throttle
	brake = _brake
	buttons = _buttons
	flight_angles = _flight_angles
	flight_stick = _flight_stick
	orbit_yaw = _orbit_yaw
	orbit_pitch = _orbit_pitch
	orbit_zoom = _orbit_zoom
	peer_address = _peer
	peer_ip = _peer_ip
	peer_port = _peer_port
	received = _received
	lost = _lost
	out_of_order = _out_of_order
	ignored = _ignored
	last_packet_age_usec = now - _last_arrival if _last_arrival > 0 else -1
	_mutex.unlock()
	connected = last_packet_age_usec >= 0 and last_packet_age_usec < timeout_usec
	if connected and _declares_activity and now - _last_activity >= ACTIVITY_INTERVAL_USEC:
		_last_activity = now
		NativeDevice.declare_user_activity()
	if not connected:
		throttle = 0.0
		brake = 0.0


func drain_samples() -> PackedInt64Array:
	_mutex.lock()
	var samples := _pending_samples
	_pending_samples = PackedInt64Array()
	_mutex.unlock()
	return samples


func feed(steer: float, throttle_in: float, brake_in: float, held: int, yaw := 0.0, pitch := 0.0, zoom := 1.0) -> void:
	steer_rad = steer
	throttle = clampf(throttle_in, 0.0, 1.0)
	brake = clampf(brake_in, 0.0, 1.0)
	buttons = held
	orbit_yaw = yaw
	orbit_pitch = pitch
	orbit_zoom = zoom if zoom > 0.0 else 1.0


func push_command(body: Dictionary) -> void:
	_mutex.lock()
	_commands.append({"ip": "", "port": 0, "body": JSON.stringify(body)})
	_mutex.unlock()


func send_message(ip: String, to_port: int, type: int, payload: PackedByteArray) -> void:
	if not _running:
		return
	var packet := PackedByteArray()
	packet.resize(4)
	packet.encode_u16(0, MAGIC)
	packet[2] = VERSION
	packet[3] = type
	packet.append_array(payload)
	if _web != null:
		_web.send(packet)
		return
	_mutex.lock()
	_outbox.append([ip, to_port, packet])
	_mutex.unlock()


func take_commands() -> Array:
	_mutex.lock()
	var commands := _commands
	_commands = []
	_mutex.unlock()
	return commands


func _receive_loop() -> void:
	var echo := PackedByteArray()
	echo.resize(ECHO_SIZE)
	echo.encode_u16(0, MAGIC)
	echo[2] = VERSION
	echo[3] = TYPE_ECHO
	var dest_ip := ""
	var dest_port := 0
	while _running:
		_mutex.lock()
		var outgoing := _outbox
		_outbox = []
		_mutex.unlock()
		for item: Array in outgoing:
			_udp.set_dest_address(item[0], item[1])
			_udp.put_packet(item[2])
			dest_ip = ""
		if _udp.get_available_packet_count() == 0:
			OS.delay_usec(250)
			continue
		while _udp.get_available_packet_count() > 0:
			var packet := _udp.get_packet()
			var arrival := Time.get_ticks_usec()
			var ip := _udp.get_packet_ip()
			var from_port := _udp.get_packet_port()
			if not _is_input_packet(packet):
				_take_command(packet, ip, from_port)
				continue
			if ip != dest_ip or from_port != dest_port:
				dest_ip = ip
				dest_port = from_port
				_udp.set_dest_address(dest_ip, dest_port)
			var owns_input := _take_input(packet, ip, from_port, arrival)
			echo[3] = TYPE_ECHO if owns_input else TYPE_BUSY
			_udp.put_packet(_echo(echo, packet, arrival))


func _poll_web(delta: float) -> void:
	var echo := PackedByteArray()
	echo.resize(ECHO_SIZE)
	echo.encode_u16(0, MAGIC)
	echo[2] = VERSION
	echo[3] = TYPE_ECHO
	for packet in _web.poll(delta):
		var arrival := Time.get_ticks_usec()
		if not _is_input_packet(packet):
			_take_command(packet, WEB_PEER_IP, WEB_PEER_PORT)
			continue
		_web.send(_echo(echo, packet, arrival))
		_take_input(packet, WEB_PEER_IP, WEB_PEER_PORT, arrival)


func _echo(echo: PackedByteArray, packet: PackedByteArray, arrival: int) -> PackedByteArray:
	echo.encode_u32(4, packet.decode_u32(4))
	echo.encode_u64(8, packet.decode_u64(8))
	echo.encode_u32(16, Time.get_ticks_usec() - arrival)
	return echo


func _take_command(packet: PackedByteArray, ip: String, from_port: int) -> void:
	if not _is_command_packet(packet):
		return
	_mutex.lock()
	# Only the active controller may change menus or tuning during a drive.
	if _seq < 0 or Time.get_ticks_usec() - _last_arrival > timeout_usec or (ip == _peer_ip and from_port == _peer_port):
		_commands.append({"ip": ip, "port": from_port, "body": packet.slice(4).get_string_from_utf8()})
	_mutex.unlock()


func _take_input(packet: PackedByteArray, ip: String, from_port: int, arrival: int) -> bool:
	var seq := packet.decode_u32(4)
	var phone_time := packet.decode_u64(8)
	var peer := "%s:%d" % [ip, from_port]
	if _log:
		_log.store_line("%d,%d,%d,%s" % [arrival, seq, phone_time, peer])
	_mutex.lock()
	if _ingest(packet, seq, phone_time, arrival, peer):
		_peer_ip = ip
		_peer_port = from_port
	var owns_input := _peer == peer
	_mutex.unlock()
	return owns_input


func _is_command_packet(packet: PackedByteArray) -> bool:
	return packet.size() > 4 \
		and packet.decode_u16(0) == MAGIC \
		and packet[2] == VERSION \
		and packet[3] == TYPE_COMMAND


func _is_input_packet(packet: PackedByteArray) -> bool:
	return packet.size() >= INPUT_SIZE \
		and packet.decode_u16(0) == MAGIC \
		and packet[2] == VERSION \
		and packet[3] == TYPE_INPUT


func _ingest(packet: PackedByteArray, seq: int, phone_time: int, arrival: int, peer: String) -> bool:
	var peer_alive := _seq >= 0 and arrival - _last_arrival <= timeout_usec
	var simulator := (packet.decode_u32(28) & SIMULATOR) != 0
	if _simulator and not simulator:
		peer_alive = false
	if peer_alive and peer != _peer:
		_ignored += 1
		return false
	var new_session := not peer_alive
	if not new_session:
		var ahead := posmod(seq - _seq, SEQ_MOD)
		if ahead == 0:
			return false
		if ahead >= SEQ_HALF:
			if SEQ_MOD - ahead > SESSION_RESET_BACKSTEP:
				new_session = true
			else:
				_out_of_order += 1
				return false
		else:
			_lost += ahead - 1
	if new_session:
		_lost = 0
		_out_of_order = 0
		_ignored = 0
		_received = 0
	_seq = seq
	_peer = peer
	_simulator = simulator
	_last_arrival = arrival
	_received += 1
	_steer = packet.decode_float(16)
	_throttle = clampf(packet.decode_float(20), 0.0, 1.0)
	_brake = clampf(packet.decode_float(24), 0.0, 1.0)
	_buttons = packet.decode_u32(28) & ~SIMULATOR
	_flight_angles = Vector2.ZERO
	if packet.size() >= INPUT_FLIGHT_SIZE:
		var angles := Vector2(packet.decode_float(44), packet.decode_float(48))
		if angles.is_finite():
			_flight_angles = angles
	_flight_stick = Vector2.ZERO
	if _buttons & STICK and packet.size() >= INPUT_STICK_SIZE:
		var stick := Vector2(packet.decode_float(52), packet.decode_float(56))
		if stick.is_finite():
			_flight_stick = stick.clamp(Vector2(-1, -1), Vector2.ONE).limit_length()
	var has_orbit := packet.size() >= INPUT_ORBIT_SIZE
	_orbit_yaw = packet.decode_float(32) if has_orbit else 0.0
	_orbit_pitch = packet.decode_float(36) if has_orbit else 0.0
	if not (is_finite(_orbit_yaw) and is_finite(_orbit_pitch)):
		_orbit_yaw = 0.0
		_orbit_pitch = 0.0
	_orbit_zoom = packet.decode_float(40) if packet.size() >= INPUT_ZOOM_SIZE else 1.0
	if not (is_finite(_orbit_zoom) and _orbit_zoom > 0.0):
		_orbit_zoom = 1.0
	if _pending_samples.size() < MAX_PENDING_SAMPLES * 2:
		_pending_samples.append(arrival)
		_pending_samples.append(phone_time)
	return true
