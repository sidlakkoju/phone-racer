extends SceneTree

var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		print("FAIL ", message)
		failures += 1


func _initialize() -> void:
	var face := Graphite.display()
	_check(face.get_font_name() == "Roadster Display", "Wrong display face")
	_check(face.get_fallbacks().has(Graphite.title()), "Missing text fallback")
	for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:/+−%°×→←↗":
		_check(face.has_char(ch.unicode_at(0)), "Missing " + ch)
	# Check shaped strings at actual dashboard sizes, including the narrow 1.
	for px in [53, 60, 74, 76, 112]:
		var w := Graphite.width(face, "0:00.000", px)
		for digit in "123456789":
			_check(Graphite.width(face, "0:00.000".replace("0", digit), px) == w, "Timer shifts at %d px" % px)
	var card := DriveHud.CARD_W - 48
	for clock in ["0:00.000", "12:34.567", "123:45.678"]:
		var fs := Graphite.display_size(clock, 74, card)
		_check(Graphite.width(face, clock, fs) <= card, "Timer clips " + clock)
	_check(Graphite.width(face, "RIMS + BRAKES ↗", 21) <= 220, "Garage wheel action clips")
	var state_end := FlightPanel.PAD + Graphite.width(face, "FLIGHT LAB", 29) + 33 + Graphite.width(Graphite.caps(), "REPLAY", 14)
	_check(state_end < FlightPanel.RIGHT - 80, "Flight lab status overlaps close hint")
	_check(Graphite.width(face, "LAP 12 / 12", 24) <= 194, "Lap badge clips")
	_check(Graphite.width(face, "888", 112) <= DriveHud.SPEED.x, "Speedometer clips")
	print("typography_test: %d failures" % failures)
	quit(1 if failures else 0)
