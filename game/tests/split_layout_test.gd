extends SceneTree
## Every split covers the screen with equal whole-pixel panes, in the expected direction.

const SCREENS := {"16:9": Vector2(2560, 1440), "16:10": Vector2(1920, 1200), "21:9": Vector2(3440, 1440), "32:9": Vector2(5120, 1440), "odd": Vector2(1367, 771)}
## Columns and rows for 2, 3 and 4 players.
const EXPECTED := {
	"16:9 auto": [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 2)],
	"16:10 auto": [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 2)],
	"21:9 auto": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(2, 2)],
	"32:9 auto": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)],
	"16:9 vertical": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(2, 2)],
	"21:9 vertical": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)],
	"21:9 horizontal": [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 2)],
	"32:9 horizontal": [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 2)],
}

var failures := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	for screen: String in SCREENS:
		for direction: String in SplitLayout.DIRECTIONS:
			for count in range(1, 5):
				_tiles(count, SCREENS[screen], direction, "%s %s, %d" % [screen, direction, count])
			if EXPECTED.has(screen + " " + direction):
				var got := []
				for count in [2, 3, 4]:
					got.append(SplitLayout.grid(count, SCREENS[screen].aspect(), direction))
				_check(got == EXPECTED[screen + " " + direction], "%s %s is %s" % [screen, direction, got])
	_check(SplitLayout.letterbox(Vector2(2560, 1440), 21.0 / 9.0) == Rect2(0, 171, 2560, 1097), "21:9 letterboxed on 16:9")
	_check(SplitLayout.letterbox(Vector2(3440, 1440), 16.0 / 9.0) == Rect2(440, 0, 2560, 1440), "16:9 letterboxed on 21:9")
	_check(SplitLayout.letterbox(Vector2(1600, 900), 0.0) == Rect2(0, 0, 1600, 900), "no forced aspect fills the window")
	print("FAILED %d" % failures if failures else "all ok")
	quit(1 if failures else 0)


func _tiles(count: int, size: Vector2, direction: String, what: String) -> void:
	var rects := SplitLayout.rects(count, size, direction)
	var cells := SplitLayout.cells(count, size, direction)
	var n := SplitLayout.grid(count, size.aspect(), direction)
	var gap := maxf(roundf(size.y * SplitLayout.DIVIDER), 2.0) + 1.0
	var ok := rects.size() == count and cells.size() == n.x * n.y and rects == cells.slice(0, count)
	var all := cells[0]
	for i in cells.size():
		var r := cells[i]
		all = all.merge(r)
		ok = ok and r.position == r.position.round() and r.size == cells[0].size and r.has_area()
		for j in i:
			ok = ok and not r.intersects(cells[j])
		# The neighbours start right after the divider.
		if i % n.x > 0:
			ok = ok and r.position.x - cells[i - 1].end.x <= gap
		if i >= n.x:
			ok = ok and r.position.y - cells[i - n.x].end.y <= gap
	_check(ok and all == Rect2(Vector2.ZERO, size), "%s covers the screen" % what)
