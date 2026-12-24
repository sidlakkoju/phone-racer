class_name PairingPanel
extends Control

@export var port := 47800
@export var qr_pixels := 300.0

const TEXT_SIZE := 13
const LINE_H := 20.0
const MAX_TEXT_WIDTH := 448.0
const PAD := 26.0

var _qr: QrCode
var _url := ""
var _hosts := ""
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


func _ready() -> void:
	_font = Graphite.mono(500)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh()


func refresh() -> void:
	_url = PairingInfo.pairing_url(port)
	_qr = QrCode.encode(_url)
	var hosts := PairingInfo.local_hosts()
	_hosts = ", ".join(hosts) if not hosts.is_empty() else "no network address"
	var hint := "Scan with Roadster Racing Controller or Camera"
	var host_text := "%s  port %d" % [_hosts, port]
	if OS.has_feature("web"):
		hint = "Scan with Roadster Racing Controller on your iPhone. The phone connects straight to this browser, so use the same Wi-Fi."
		host_text = "Room %s" % WebPhoneLink.room
	_width = maxf(qr_pixels, MAX_TEXT_WIDTH)
	_hint_lines = _wrap(hint, _width)
	_host_lines = _wrap(host_text, _width)
	var lines := _hint_lines.size() + _host_lines.size()
	custom_minimum_size = Vector2(_width + PAD * 2.0, qr_pixels + 104 + LINE_H * lines)
	size = custom_minimum_size
	queue_redraw()


func _text_width(s: String) -> float:
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x


func _wrap(s: String, max_w: float) -> PackedStringArray:
	var lines: PackedStringArray = []
	var line := ""
	for word: String in s.split(" ", false):
		var candidate := word if line == "" else line + " " + word
		if line != "" and _text_width(candidate) > max_w:
			lines.append(line)
			line = word
		else:
			line = candidate
	if line != "" or lines.is_empty():
		lines.append(line)
	return lines


func _draw() -> void:
	_glass.clear()
	Graphite.tune_glass(get_viewport())
	var r := Rect2(Vector2.ZERO, size)
	_glass.panel(r, 32.0)
	Graphite.outline(self, r, Graphite.HAIRLINE, 32.0)
	Graphite.text(self, Vector2(PAD, 50), "PAIR YOUR IPHONE", Graphite.display(), 24, Graphite.TEXT)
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


func save_png(path: String, module_pixels := 8) -> Error:
	var quiet := 4
	var dim := (_qr.size + quiet * 2) * module_pixels
	var image := Image.create(dim, dim, false, Image.FORMAT_L8)
	image.fill(Color.WHITE)
	for y in _qr.size:
		for x in _qr.size:
			if _qr.is_dark(x, y):
				image.fill_rect(Rect2i((x + quiet) * module_pixels, (y + quiet) * module_pixels, module_pixels, module_pixels), Color.BLACK)
	return image.save_png(path)
