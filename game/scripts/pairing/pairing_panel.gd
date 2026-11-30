class_name PairingPanel
extends Control

@export var port := 47800
@export var qr_pixels := 300.0

var _qr: QrCode
var _url := ""
var _hosts := ""
var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	refresh()


func refresh() -> void:
	_url = PairingInfo.pairing_url(port)
	_qr = QrCode.encode(_url)
	var hosts := PairingInfo.local_hosts()
	_hosts = ", ".join(hosts) if not hosts.is_empty() else "no network address"
	custom_minimum_size = Vector2(qr_pixels + 48, qr_pixels + 130)
	size = custom_minimum_size
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.1, 0.11, 0.14, 0.94))
	draw_string(_font, Vector2(24, 40), "Pair your iPhone", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	var origin := Vector2(24, 58)
	draw_rect(Rect2(origin, Vector2(qr_pixels, qr_pixels)), Color.WHITE)
	if _qr:
		var quiet := 4
		var cell := qr_pixels / float(_qr.size + quiet * 2)
		for y in _qr.size:
			for x in _qr.size:
				if _qr.is_dark(x, y):
					draw_rect(Rect2(origin + Vector2(x + quiet, y + quiet) * cell, Vector2(cell, cell) + Vector2(0.5, 0.5)), Color.BLACK)
	var text_y := origin.y + qr_pixels + 28
	draw_string(_font, Vector2(24, text_y), "Scan with the iPhone app or Camera", HORIZONTAL_ALIGNMENT_LEFT, qr_pixels, 14, Color(0.75, 0.77, 0.8))
	draw_string(_font, Vector2(24, text_y + 22), "%s  port %d" % [_hosts, port], HORIZONTAL_ALIGNMENT_LEFT, qr_pixels, 14, Color(0.55, 0.58, 0.63))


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
