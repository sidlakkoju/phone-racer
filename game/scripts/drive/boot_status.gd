extends Control
## The spinner and label on the desktop boot scene.

const DIM := Color(0.604, 0.604, 0.604)
const FAINT := Color(1, 1, 1, 0.12)

var _turn := 0.0
var _font: Font = load("res://ui/fonts/InterTight.ttf")


func _process(delta: float) -> void:
	_turn = fmod(_turn + minf(delta, 0.05) * 5.0, TAU)
	queue_redraw()


func _draw() -> void:
	var at := Vector2(size.x * 0.5, size.y * 0.72)
	draw_arc(at, 15.0, 0.0, TAU, 48, FAINT, 3.0, true)
	draw_arc(at, 15.0, _turn, _turn + 1.7, 20, Color.WHITE, 3.0, true)
	draw_string(_font, at + Vector2(-100, 52), "Loading…", HORIZONTAL_ALIGNMENT_CENTER, 200, 18, DIM)
