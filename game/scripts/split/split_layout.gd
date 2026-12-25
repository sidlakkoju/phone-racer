class_name SplitLayout
extends RefCounted
## Where each player's picture goes. Pure functions, so tests need no scene.

## RaceSettings.split_direction. Horizontal puts the halves one above the other.
const AUTO := "auto"
const HORIZONTAL := "horizontal"
const VERTICAL := "vertical"
const DIRECTIONS := [AUTO, HORIZONTAL, VERTICAL]


## Rects in pixels, in player order, for `count` players on a picture of `size`.
static func rects(count: int, size: Vector2, direction := AUTO) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in maxi(count, 1):
		out.append(Rect2(0, size.y / count * i, size.x, size.y / count))
	return out
