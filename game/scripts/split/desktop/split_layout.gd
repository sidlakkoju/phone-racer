class_name SplitLayout
extends RefCounted
## Where each player's picture goes. Pure functions, so tests need no scene.

## RaceSettings.split_direction. Horizontal puts the halves one above the other.
const AUTO := "auto"
const HORIZONTAL := "horizontal"
const VERTICAL := "vertical"
const DIRECTIONS := [AUTO, HORIZONTAL, VERTICAL]
## Width over height from which panes sit side by side: 16:9 is 1.78, 21:9 is 2.33 and 32:9 is 3.56.
const WIDE := 2.1
const VERY_WIDE := 3.2
const DIVIDER := 1.0 / 360.0


## Columns and rows. Three players on a grid leave the last cell free: every pane then
## has the same shape, so nobody sees more of the road.
static func grid(count: int, aspect: float, direction := AUTO) -> Vector2i:
	if count <= 1:
		return Vector2i.ONE
	var row := aspect >= (VERY_WIDE if count == 4 else WIDE)
	if direction == HORIZONTAL:
		row = false
	elif direction == VERTICAL:
		# Four columns on 16:9 would each be narrower than a phone held upright.
		row = count < 4 or aspect >= WIDE
	if row:
		return Vector2i(count, 1)
	return Vector2i(1, 2) if count == 2 else Vector2i(2, 2)


## Every cell of the grid in whole pixels, row by row. They are all the same size, as the
## renderer rebuilds the sky's reflections when views of different sizes share it. The
## dividers take the odd pixels.
static func cells(count: int, size: Vector2, direction := AUTO) -> Array[Rect2]:
	var n := grid(count, size.x / maxf(size.y, 1.0), direction)
	var gap := maxf(roundf(size.y * DIVIDER), 2.0)
	var cell := ((size - Vector2(n - Vector2i.ONE) * gap) / Vector2(n)).floor().max(Vector2.ONE)
	var step := (size - cell) / Vector2((n - Vector2i.ONE).max(Vector2i.ONE))
	var out: Array[Rect2] = []
	for y in n.y:
		for x in n.x:
			out.append(Rect2((Vector2(x, y) * step).floor(), cell))
	return out


## Rects in pixels, in player order, for `count` players on a picture of `size`.
static func rects(count: int, size: Vector2, direction := AUTO) -> Array[Rect2]:
	return cells(count, size, direction).slice(0, maxi(count, 1))


## The largest whole-pixel picture of that aspect centred in `size`; all of it for 0.
static func letterbox(size: Vector2, aspect: float) -> Rect2:
	if aspect <= 0.0:
		return Rect2(Vector2.ZERO, size)
	var fit := Vector2(minf(size.x, size.y * aspect), minf(size.y, size.x / aspect)).round()
	return Rect2(((size - fit) * 0.5).floor(), fit)
