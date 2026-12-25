class_name RefillHud
extends RefCounted
## What the drive HUD shows for the refill pad: the countdown card and the map marker.

const BLUE := Color(0.24, 0.62, 1.0)


static func on_pad(hud: DriveHud) -> bool:
	var pad := hud.drive.refill_pad
	return pad != null and hud.watched == null and pad.serves(hud.car) and pad.holds(hud.car)


## The countdown while the car stands on the pad, or what to do as it rolls over it.
## Returns the card's bottom edge.
static func card(hud: DriveHud, top: float) -> float:
	var drive := hud.drive
	if not on_pad(hud):
		return top
	var frame := drive.time.displayed_frame()
	var supply: float = hud.car._core.copv_levels(frame).y
	var time: float = hud.car._core.refill_time(frame)
	var full := supply >= 1.0
	var title := "COPV full" if full else ("Refilling COPV" if time > 0.0 else "Stop to refill COPV")
	var col := DriveHud.GOOD if full else BLUE
	var r := Rect2(hud.size.x * 0.5 - 200.0, top + 2.0, 400.0, 84.0)
	hud.draw_rect(r, Color(Graphite.BLACK, 0.78))
	hud.draw_rect(Rect2(r.position, Vector2(5.0, r.size.y)), col)
	hud.draw_texture_rect(RefillPad.TANK, Rect2(r.position + Vector2(14, 14), Vector2(56, 56)), false)
	Graphite.text(hud, r.position + Vector2(80, 35), title.to_upper(), Graphite.caps(), 18, col if full else Graphite.CREAM)
	var right := "%d%%" % floori(supply * 100.0)
	if time > 0.0 and not full:
		right = "%.1f s" % (RefillPad.SECONDS - time)
	Graphite.text_r(hud, Vector2(r.end.x - 24, r.position.y + 35), right, Graphite.mono(700), 20, Graphite.CREAM)
	var bar := Rect2(r.position + Vector2(80, 53), Vector2(r.size.x - 104, 12))
	hud.draw_rect(bar, Color(1, 1, 1, 0.16))
	var part := 1.0 if full else time / RefillPad.SECONDS
	hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * part, bar.size.y)), col)
	return r.end.y + 10.0


static func marker(hud: DriveHud, xf: Transform2D, clip := PackedVector2Array()) -> void:
	var pad := hud.drive.refill_pad
	if pad == null or not pad.visible or not (hud.board or pad.serves(hud.car)):
		return
	var at: Vector2 = xf * Vector2(pad.place.origin.x, pad.place.origin.z)
	if not clip.is_empty() and not Geometry2D.is_point_in_polygon(at, clip):
		return
	hud.draw_rect(Rect2(at - Vector2(7, 7), Vector2(14, 14)), Graphite.INK)
	hud.draw_rect(Rect2(at - Vector2(5, 5), Vector2(10, 10)), BLUE)
