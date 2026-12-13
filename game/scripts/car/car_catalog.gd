class_name CarCatalog
extends RefCounted

const PATHS := ["res://cars/gt3rs/gt3rs.tres", "res://cars/classic/classic.tres", "res://cars/roadster/roadster.tres"]

## Saved choices use PATHS indices. The grid, picker and phone catalog use
## this order, from pole to the back of the grid.
const LINEUP: Array[int] = [2, 0, 1]  # Roadster, GT3 RS, Classic

const HELD_BACK := []

static var _cache := {}


static func count() -> int:
	return PATHS.size()


static func get_car(i: int) -> CarDefinition:
	var k := clampi(i, 0, PATHS.size() - 1)
	if not _cache.has(k):
		_cache[k] = load(PATHS[k])
	return _cache[k]


static func available(i: int) -> bool:
	return not get_car(i).id in HELD_BACK


static func index_of(id: String) -> int:
	for i in PATHS.size():
		if get_car(i).id == id:
			return i
	return -1


static func find(id: String) -> CarDefinition:
	for i in PATHS.size():
		var d := get_car(i)
		if d.id == id:
			return d
	return null
