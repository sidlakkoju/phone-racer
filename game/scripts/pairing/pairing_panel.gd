class_name PairingPanel
extends Control

## Where the game listens for phones (PhoneReceiver.port).
var port := 47800
@export var qr_pixels := 300.0

const TEXT_SIZE := 13
const LINE_H := 20.0
const MAX_TEXT_WIDTH := 448.0
const PAD := 26.0

## Set while adding players, to show who is connected.
var players: LocalPlayers:
	set(value):
		if players != value:
			players = value
			refresh()

var _phones := 0
var _qr: QrCode
var _font: Font
var _hint_lines: PackedStringArray = []
var _host_lines: PackedStringArray = []
var _width := 0.0
var _glass: Graphite.Glass


func _init() -> void:
	_glass = Graphite.Glass.new(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _glass != null:
		_glass.release()
	# This computer may have joined another network since the last time.
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready() and is_visible_in_tree():
		refresh()


func _ready() -> void:
	_font = Graphite.mono(500)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh()


func refresh() -> void:
	_qr = QrCode.encode(PairingInfo.pairing_url(port))
	var hosts := PairingInfo.local_hosts()
	var hint := "Scan with Roadster Racing Controller or Camera"
	var host_text := "%s  port %d" % [", ".join(hosts) if not hosts.is_empty() else "no network address", port]
	if OS.has_feature("web"):
		hint = "Scan with Roadster Racing Controller on your iPhone. The phone connects straight to this browser, so use the same Wi-Fi."
		host_text = "Room %s" % WebPhoneLink.room
	_width = maxf(qr_pixels, MAX_TEXT_WIDTH)
	_hint_lines = Graphite.wrap(hint, _font, TEXT_SIZE, _width)
	_host_lines = Graphite.wrap(host_text, _font, TEXT_SIZE, _width)
	var lines := _hint_lines.size() + _host_lines.size()
	custom_minimum_size = Vector2(_width + PAD * 2.0, qr_pixels + 104 + LINE_H * lines + (44.0 if players != null else 0.0))
	size = custom_minimum_size
	queue_redraw()


func _process(_delta: float) -> void:
	if players != null and _mask() != _phones:
		_phones = _mask()
		queue_redraw()


func _mask() -> int:
	var mask := 0
	for p in players.phones():
		mask |= 1 << p.index
	return mask


func _draw() -> void:
	_glass.clear()
	Graphite.tune_glass(get_viewport())
	var r := Rect2(Vector2.ZERO, size)
	_glass.panel(r, 32.0)
	Graphite.outline(self, r, Graphite.HAIRLINE, 32.0)
	Graphite.text(self, Vector2(PAD, 50), "PAIR YOUR IPHONE" if players == null else "ADD A PLAYER", Graphite.display(), 24, Graphite.TEXT)
	var origin := Vector2(PAD + (_width - qr_pixels) * 0.5, 70)
	Graphite.pill(self, Rect2(origin, Vector2(qr_pixels, qr_pixels)), Color.WHITE, 18.0)
	if _qr:
		_draw_qr(origin)
	var text_y := origin.y + qr_pixels + 32
	for line in _hint_lines:
		draw_string(_font, Vector2(PAD, text_y), line, HORIZONTAL_ALIGNMENT_LEFT, _width, TEXT_SIZE, Graphite.SOFT)
		text_y += LINE_H
	for line in _host_lines:
		draw_string(_font, Vector2(PAD, text_y), line, HORIZONTAL_ALIGNMENT_LEFT, _width, TEXT_SIZE, Graphite.DIM)
		text_y += LINE_H
	if players != null:
		_draw_players(text_y + 18)


func _draw_players(y: float) -> void:
	for p in players.list:
		var c := Vector2(PAD + 9 + p.index * 28, y)
		if p.receiver.connected:
			draw_circle(c, 9.0, p.color(), true, -1.0, true)
		else:
			draw_circle(c, 8.0, Graphite.FAINT, false, 2.0, true)
	Graphite.text(self, Vector2(PAD + 124, y + 6), "%d of %d connected" % [players.phones().size(), LocalPlayers.MAX], Graphite.mono(700), 16, Graphite.TEXT)


func _draw_qr(origin: Vector2) -> void:
	var quiet := 4
	var n := _qr.size
	var cell := qr_pixels / float(n + quiet * 2)
	var base := origin + Vector2(quiet, quiet) * cell
	var eyes := [Vector2i(0, 0), Vector2i(n - 7, 0), Vector2i(0, n - 7)]
	for y in n:
		for x in n:
			if not _qr.is_dark(x, y) or _in_eye(x, y, n):
				continue
			draw_circle(base + (Vector2(x, y) + Vector2(0.5, 0.5)) * cell, cell * 0.45, Graphite.INK, true, -1.0, true)
	for e: Vector2i in eyes:
		var p := base + Vector2(e) * cell
		draw_style_box(Graphite.box(Color.TRANSPARENT, cell * 2.3, cell, Graphite.INK), Rect2(p, Vector2(7, 7) * cell))
		Graphite.pill(self, Rect2(p + Vector2(2, 2) * cell, Vector2(3, 3) * cell), Graphite.INK, cell * 1.1)


static func _in_eye(x: int, y: int, n: int) -> bool:
	return (x < 7 and y < 7) or (x >= n - 7 and y < 7) or (x < 7 and y >= n - 7)
