class_name WebPhoneLink
extends RefCounted
## How the web build reaches the iPhone controller. Browsers cannot open UDP
## sockets, so the phone and the page meet in a room on the signalling server
## (web/signal), swap a WebRTC offer, answer and ICE candidates there, and then
## talk directly over a data channel that is unordered and never retransmits:
## UDP underneath, carrying exactly the packets PhoneReceiver handles over UDP.
##
## The room lives in the pairing QR code as
##   phoneracer://pair?room=<code>&signal=<wss URL>
## and is kept between visits, so a phone that paired before reconnects on its own.

const ROOM_PATH := "user://web_room.cfg"
const ROOM_CHARS := "abcdefghjkmnpqrstuvwxyz23456789"
const ROOM_LENGTH := 10
const CHANNEL_ID := 0
const STUN := ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"]
const RETRY_MIN := 1.0
const RETRY_MAX := 15.0
## The server closed this socket because another window of this browser, which has the
## same room, connected after it (web/signal).
const CLOSE_REPLACED := 4000
## An offer the phone hasn't answered by then is made again.
const OFFER_TIMEOUT := 10.0
## The phone sends input at 100 Hz, in menus too, until the app is suspended or
## killed. A link with no packets for this long has lost its phone.
const QUIET := 1.0

static var room := ""
static var signal_url := ""

var _ws: WebSocketPeer
var _ws_open := false
var _retry_at := 0.0
var _retry := RETRY_MIN
## Another window has the room. Taking it straight back would make two visible windows
## replace each other forever, so wait until the player is at this one.
var _replaced := false
var _peer: WebRTCPeerConnection
var _channel: WebRTCDataChannel
var _clock := 0.0
## The phone is in the room, so a connection should be up or on its way.
var _phone_here := false
var _offered_at := 0.0
var _offer_at := -1.0
var _offer_retry := RETRY_MIN
## The phone has answered the current offer.
var _answered := false
## The server said the phone left while an offer was under way.
var _left := false
## When the last packet was read. On _clock, which stands still with the page, so
## a hidden or stalled page doesn't take its own pause for the phone's silence.
var _packet_at := -INF
## A phone joined the room while the link was in use. It is offered a connection
## once the link goes quiet.
var _join_waiting := false


static func pairing_url() -> String:
	_choose_room()
	return "phoneracer://pair?room=%s&signal=%s" % [room, signal_url.uri_encode()]


func _init() -> void:
	_choose_room()


## Advances the signalling and the peer connection, and returns the packets
## that arrived from the phone since the last call.
func poll(delta: float) -> Array[PackedByteArray]:
	_clock += delta
	_poll_signal()
	var packets: Array[PackedByteArray] = []
	if _peer != null:
		_peer.poll()
		if connected():
			_offer_retry = RETRY_MIN
			while _channel.get_available_packet_count() > 0:
				packets.append(_channel.get_packet())
				_packet_at = _clock
		else:
			var state := _peer.get_connection_state()
			var lost := state == WebRTCPeerConnection.STATE_FAILED or state == WebRTCPeerConnection.STATE_CLOSED
			if lost or _clock - _offered_at > OFFER_TIMEOUT:
				# Gone, or never answered: try again while the phone is still around.
				if _left and not _answered:
					_phone_here = false
					_left = false
				_drop_peer()
				_offer_later()
	# Checked after reading the packets that were waiting. A "left" doesn't cancel
	# this: the one for a replaced socket can arrive after the new socket's join.
	if _join_waiting and not _in_use():
		_start_peer()
	if _peer == null and _phone_here and _offer_at >= 0.0 and _clock >= _offer_at:
		_start_peer()
	return packets


func send(packet: PackedByteArray) -> void:
	if _channel != null and _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		_channel.put_packet(packet)


func close() -> void:
	_drop_peer()
	if _ws != null:
		_ws.close()
		_ws = null


func connected() -> bool:
	return _channel != null and _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN


func _in_use() -> bool:
	return connected() and _clock - _packet_at < QUIET


static func _choose_room() -> void:
	if room != "":
		return
	# ?signal= overrides the server tools/build_web.sh wrote into config.js.
	signal_url = WebPage.param("signal")
	if signal_url == "":
		signal_url = WebPage.config("signal")
	var cfg := ConfigFile.new()
	if cfg.load(ROOM_PATH) == OK:
		room = str(cfg.get_value("pairing", "room", ""))
	if room.length() != ROOM_LENGTH:
		var crypto := Crypto.new()
		var bytes := crypto.generate_random_bytes(ROOM_LENGTH)
		room = ""
		for b in bytes:
			room += ROOM_CHARS[b % ROOM_CHARS.length()]
		cfg.set_value("pairing", "room", room)
		cfg.save(ROOM_PATH)
	WebPage.publish("room", room)


func _poll_signal() -> void:
	if signal_url == "":
		return
	if _ws == null:
		# A click counts even where the page never reports focus.
		if _replaced and Input.get_mouse_button_mask() != 0:
			_replaced = false
		if _clock < _retry_at:
			return
		if _replaced and not WebPage.focused():
			_retry_at = _clock + RETRY_MIN
			return
		_ws = WebSocketPeer.new()
		_ws_open = false
		var url := "%s/room/%s?role=game" % [signal_url.trim_suffix("/"), room]
		if _ws.connect_to_url(url) != OK:
			_ws = null
			_back_off()
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _ws_open:
			_ws_open = true
			_retry = RETRY_MIN
		while _ws.get_available_packet_count() > 0:
			var text := _ws.get_packet().get_string_from_utf8()
			var msg: Variant = JSON.parse_string(text)
			if msg is Dictionary:
				_on_signal(msg)
	elif state == WebSocketPeer.STATE_CLOSED:
		_replaced = _ws.get_close_code() == CLOSE_REPLACED
		_ws = null
		_back_off()


func _back_off() -> void:
	_retry_at = _clock + _retry
	_retry = minf(_retry * 2.0, RETRY_MAX)


func _on_signal(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"peer":
			if str(msg.get("role", "")) == "phone":
				_phone_here = true
				_left = false
				# A phone that has just (re)joined needs a fresh connection, unless
				# packets still arrive: then only its socket to the server reconnected,
				# or it is a second phone. When it is this page that reconnected to the
				# server, the phone may still be talking to it directly, and that
				# connection is kept.
				if msg.get("joined", false) and _in_use():
					_join_waiting = true
				elif msg.get("joined", false) or not connected():
					_offer_retry = RETRY_MIN
					_start_peer()
		"answer":
			if _peer != null:
				_peer.set_remote_description("answer", str(msg.get("sdp", "")))
			_phone_here = true
			_answered = true
			_left = false
		"candidate":
			if _peer != null:
				_peer.add_ice_candidate(str(msg.get("mid", "0")), int(msg.get("index", 0)), str(msg.get("candidate", "")))
		"left":
			if str(msg.get("role", "")) == "phone":
				if not connected() and _clock - _offered_at <= OFFER_TIMEOUT:
					# This can be about a connection the phone has already replaced, so
					# let the offer decide: the phone is gone if it isn't answered.
					_left = true
				else:
					_phone_here = false
					if not connected():
						_drop_peer()


func _offer_later() -> void:
	_offer_at = _clock + _offer_retry
	_offer_retry = minf(_offer_retry * 2.0, RETRY_MAX)


func _start_peer() -> void:
	_drop_peer()
	_join_waiting = false
	_offer_at = -1.0
	_offered_at = _clock
	_answered = false
	_peer = WebRTCPeerConnection.new()
	var servers := []
	for url: String in STUN:
		servers.append({"urls": [url]})
	if _peer.initialize({"iceServers": servers}) != OK:
		push_error("WebPhoneLink: WebRTC is not available")
		_peer = null
		return
	_peer.session_description_created.connect(_on_description)
	_peer.ice_candidate_created.connect(_on_candidate)
	# Negotiated with a fixed id, so the phone opens the same channel without
	# waiting to be told about it; unordered and never resent, like UDP.
	_channel = _peer.create_data_channel("racer", {"negotiated": true, "id": CHANNEL_ID, "ordered": false, "maxRetransmits": 0})
	_peer.create_offer()


func _drop_peer() -> void:
	if _channel != null:
		_channel.close()
		_channel = null
	if _peer != null:
		_peer.close()
		_peer = null


func _on_description(type: String, sdp: String) -> void:
	if _peer == null:
		return
	_peer.set_local_description(type, sdp)
	_send_signal({"type": type, "sdp": sdp})


func _on_candidate(mid: String, index: int, candidate: String) -> void:
	_send_signal({"type": "candidate", "mid": mid, "index": index, "candidate": candidate})


func _send_signal(msg: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))
