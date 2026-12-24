extends Control

const WINDOW_USEC := 5000000
const GRAPH_MAX_MS := 40.0
const BG := Color(0.07, 0.08, 0.1)
const PANEL := Color(0.12, 0.13, 0.16)
const TEXT := Color(0.92, 0.93, 0.95)
const DIM := Color(0.55, 0.58, 0.63)
const GOOD := Color(0.35, 0.85, 0.5)
const WARN := Color(0.95, 0.75, 0.3)
const BAD := Color(0.95, 0.38, 0.35)
const ACCENT := Color(0.4, 0.65, 1.0)

@export var shaper := SteeringShaper.new()

@onready var receiver: PhoneReceiver = $PhoneReceiver

var _arrivals := PackedInt64Array()
var _offsets := PackedInt64Array()
var _addresses := ""
var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	var ips: PackedStringArray = []
	for ip in IP.get_local_addresses():
		if ip.contains(".") and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			ips.append(ip)
	_addresses = ", ".join(ips) if not ips.is_empty() else "no network address"


func _process(_delta: float) -> void:
	var samples := receiver.drain_samples()
	for i in range(0, samples.size(), 2):
		_arrivals.append(samples[i])
		_offsets.append(samples[i] - samples[i + 1])
	var cutoff := Time.get_ticks_usec() - WINDOW_USEC
	var drop := 0
	while drop < _arrivals.size() and _arrivals[drop] < cutoff:
		drop += 1
	if drop > 0:
		_arrivals = _arrivals.slice(drop)
		_offsets = _offsets.slice(drop)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	_text(Vector2(40, 56), "Roadster Racing · controller spike", 30, TEXT)
	_text(Vector2(40, 92), "Mac address: %s    UDP port %d" % [_addresses, receiver.port], 18, DIM)
	if receiver.connected:
		_text(Vector2(40, 124), "CONNECTED  %s" % receiver.peer_address, 18, GOOD)
	elif receiver.last_packet_age_usec >= 0:
		_text(Vector2(40, 124), "SIGNAL LOST  %.1f s ago" % (receiver.last_packet_age_usec / 1e6), 18, BAD)
	else:
		_text(Vector2(40, 124), "WAITING FOR PHONE", 18, WARN)
	_draw_steering(Rect2(40, 160, 520, 600))
	_draw_pedals(Rect2(590, 160, 220, 600))
	_draw_link(Rect2(840, 160, size.x - 880, 600))


func _draw_steering(r: Rect2) -> void:
	draw_rect(r, PANEL)
	_text(r.position + Vector2(20, 34), "Steering", 20, TEXT)
	var center := r.position + Vector2(r.size.x / 2, 270)
	var radius := 170.0
	var angle := receiver.steer_rad
	draw_arc(center, radius, 0, TAU, 96, DIM, 14, true)
	var up := Vector2.UP.rotated(angle)
	draw_line(center, center + up * radius, ACCENT, 10, true)
	draw_line(center - up.orthogonal() * radius, center + up.orthogonal() * radius, DIM, 6, true)
	draw_circle(center, 18, ACCENT)
	var shaped := shaper.shape(angle)
	_text(r.position + Vector2(20, 490), "Tilt %+.1f°" % rad_to_deg(angle), 20, TEXT)
	_text(r.position + Vector2(220, 490), "Steer %+.3f" % shaped, 20, TEXT)
	var bar := Rect2(r.position + Vector2(20, 520), Vector2(r.size.x - 40, 26))
	draw_rect(bar, BG)
	var mid := bar.position.x + bar.size.x / 2
	var fill_w := bar.size.x / 2 * shaped
	draw_rect(Rect2(Vector2(minf(mid, mid + fill_w), bar.position.y), Vector2(absf(fill_w), bar.size.y)), ACCENT)
	draw_line(Vector2(mid, bar.position.y - 4), Vector2(mid, bar.end.y + 4), TEXT, 2)
	_text(r.position + Vector2(20, 580), "max tilt %d°   deadzone %.2f   curve %.2f" % [shaper.max_tilt_deg, shaper.deadzone, shaper.exponent], 16, DIM)


func _draw_pedals(r: Rect2) -> void:
	draw_rect(r, PANEL)
	_text(r.position + Vector2(20, 34), "Pedals", 20, TEXT)
	_draw_vbar(Rect2(r.position + Vector2(30, 60), Vector2(60, 470)), receiver.brake, BAD, "BRK")
	_draw_vbar(Rect2(r.position + Vector2(130, 60), Vector2(60, 470)), receiver.throttle, GOOD, "THR")


func _draw_vbar(r: Rect2, value: float, color: Color, label: String) -> void:
	draw_rect(r, BG)
	var h := r.size.y * value
	draw_rect(Rect2(Vector2(r.position.x, r.end.y - h), Vector2(r.size.x, h)), color)
	_text(Vector2(r.position.x, r.end.y + 30), label, 16, DIM)
	_text(Vector2(r.position.x, r.end.y + 54), "%3d%%" % roundi(value * 100), 16, TEXT)


func _draw_link(r: Rect2) -> void:
	draw_rect(r, PANEL)
	_text(r.position + Vector2(20, 34), "Link quality (last 5 s)", 20, TEXT)
	var now := Time.get_ticks_usec()
	var rate := 0
	for t in _arrivals:
		if t >= now - 1000000:
			rate += 1
	var variation := PackedFloat64Array()
	var max_gap_ms := 0.0
	if not _offsets.is_empty():
		var floor_offset: int = _offsets[0]
		for o in _offsets:
			floor_offset = mini(floor_offset, o)
		variation.resize(_offsets.size())
		for i in _offsets.size():
			variation[i] = (_offsets[i] - floor_offset) / 1000.0
			if i > 0:
				max_gap_ms = maxf(max_gap_ms, (_arrivals[i] - _arrivals[i - 1]) / 1000.0)
	var sorted := variation.duplicate()
	sorted.sort()
	var lines := [
		["Packets/s", "%d" % rate, GOOD if rate >= 90 else WARN],
		["Lost / out of order", "%d / %d" % [receiver.lost, receiver.out_of_order], GOOD if receiver.lost == 0 else WARN],
		["Other senders ignored", "%d" % receiver.ignored, GOOD if receiver.ignored == 0 else WARN],
		["Delay jitter p50", _ms(_pct(sorted, 0.5)), TEXT],
		["Delay jitter p95", _ms(_pct(sorted, 0.95)), _grade(_pct(sorted, 0.95))],
		["Delay jitter max", _ms(_pct(sorted, 1.0)), _grade(_pct(sorted, 1.0))],
		["Longest gap", _ms(max_gap_ms), _grade(max_gap_ms - 10.0)],
		["Packet age", _ms(receiver.last_packet_age_usec / 1000.0) if receiver.last_packet_age_usec >= 0 else "-", TEXT],
	]
	var y := r.position.y + 76
	for line in lines:
		_text(Vector2(r.position.x + 20, y), line[0], 18, DIM)
		_text(Vector2(r.position.x + 260, y), line[1], 18, line[2])
		y += 30
	var g := Rect2(r.position + Vector2(20, 300), Vector2(r.size.x - 40, 270))
	draw_rect(g, BG)
	for ms: float in [5.0, 10.0, 20.0, 30.0]:
		var gy := g.end.y - g.size.y * ms / GRAPH_MAX_MS
		draw_line(Vector2(g.position.x, gy), Vector2(g.end.x, gy), Color(1, 1, 1, 0.08), 1)
		_text(Vector2(g.end.x - 52, gy - 4), "%d ms" % ms, 13, DIM)
	_text(g.position + Vector2(8, 20), "one-way delay above the window minimum", 13, DIM)
	if variation.size() < 2:
		return
	var points := PackedVector2Array()
	points.resize(variation.size())
	for i in variation.size():
		var x := g.position.x + g.size.x * (1.0 - float(now - _arrivals[i]) / WINDOW_USEC)
		var v := minf(variation[i], GRAPH_MAX_MS)
		points[i] = Vector2(x, g.end.y - g.size.y * v / GRAPH_MAX_MS)
	draw_polyline(points, ACCENT, 2, true)


func _pct(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(round(p * (sorted.size() - 1))), 0, sorted.size() - 1)]


func _grade(ms: float) -> Color:
	if ms < 8.0:
		return GOOD
	if ms < 20.0:
		return WARN
	return BAD


func _ms(value: float) -> String:
	return "%.1f ms" % value


func _text(pos: Vector2, s: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
