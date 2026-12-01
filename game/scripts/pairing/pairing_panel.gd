class_name PairingPanel
extends Control

@export var port := 47800
@export var qr_pixels := 300.0

const TEXT_SIZE := 14
const LINE_H := 22.0
const MAX_TEXT_WIDTH := 360.0

var _qr: QrCode
var _url := ""
var _hosts := ""
var _font: Font
var _hint_lines: PackedStringArray = []
var _host_lines: PackedStringArray = []
var _width := 0.0


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh()


func refresh() -> void:
	_url = PairingInfo.pairing_url(port)
	_qr = QrCode.encode(_url)
	var hosts := PairingInfo.local_hosts()
	_hosts = ", ".join(hosts) if not hosts.is_empty() else "no network address"
	var hint := "Scan with the iPhone app or Camera"
	var host_text := "%s  port %d" % [_hosts, port]
	_width = clampf(maxf(_text_width(hint), _text_width(host_text)), qr_pixels, MAX_TEXT_WIDTH)
	_hint_lines = _wrap(hint, _width)
	_host_lines = _wrap(host_text, _width)
	var lines := _hint_lines.size() + _host_lines.size()
	custom_minimum_size = Vector2(_width + 48, qr_pixels + 86 + LINE_H * lines)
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
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.1, 0.11, 0.14, 0.94))
	draw_string(_font, Vector2(24, 40), "Pair your iPhone", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	var origin := Vector2(24 + (_width - qr_pixels) * 0.5, 58)
	draw_rect(Rect2(origin, Vector2(qr_pixels, qr_pixels)), Color.WHITE)
	if _qr:
		var quiet := 4
		var cell := qr_pixels / float(_qr.size + quiet * 2)
		for y in _qr.size:
			for x in _qr.size:
				if _qr.is_dark(x, y):
					draw_rect(Rect2(origin + Vector2(x + quiet, y + quiet) * cell, Vector2(cell, cell) + Vector2(0.5, 0.5)), Color.BLACK)
	var text_y := origin.y + qr_pixels + 28
	for line in _hint_lines:
		draw_string(_font, Vector2(24, text_y), line, HORIZONTAL_ALIGNMENT_LEFT, _width, TEXT_SIZE, Color(0.75, 0.77, 0.8))
		text_y += LINE_H
	for line in _host_lines:
		draw_string(_font, Vector2(24, text_y), line, HORIZONTAL_ALIGNMENT_LEFT, _width, TEXT_SIZE, Color(0.55, 0.58, 0.63))
		text_y += LINE_H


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
