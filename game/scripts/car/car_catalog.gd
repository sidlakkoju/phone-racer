class_name CarCatalog
extends RefCounted

const PATHS := ["res://cars/gt3rs/gt3rs.tres", "res://cars/classic/classic.tres", "res://cars/roadster/roadster.tres"]

static var _cache := {}


static func count() -> int:
	return PATHS.size()


static func get_car(i: int) -> CarDefinition:
	var k := clampi(i, 0, PATHS.size() - 1)
	if not _cache.has(k):
		_cache[k] = load(PATHS[k])
	return _cache[k]


static func find(id: String) -> CarDefinition:
	for i in PATHS.size():
		var d := get_car(i)
		if d.id == id:
			return d
	return null
