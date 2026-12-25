class_name TrackCatalog
extends RefCounted

const TRACKS := [
	{"id": "circuit", "name": "Monkey Raceway", "modes": ["race", "free", "hotlap"]},
	{"id": "playground", "name": "Roadster playground", "modes": ["free", "topspeed"], "detail": "Ramps, jumps and a 4-mile runway"},
]
const DRAWN_MODES := ["race", "free", "hotlap"]
const CORNER_CURVATURE := 1.0 / 400.0
const CORNER_TURN_DEG := 15.0

static var _builtin_outline := PackedVector2Array()
static var _ids := PackedStringArray()
static var _ids_at := -1


## The built-in tracks, then the player's saved ones (see UserTracks), in list order.
static func ids() -> PackedStringArray:
	return _all().duplicate()


## The menus ask for this many times a frame, so it is only built again when the saved
## tracks change. Shared: ids() hands out copies.
static func _all() -> PackedStringArray:
	var now := UserTracks.revision()
	if _ids_at != now:
		_ids = PackedStringArray()
		for t: Dictionary in TRACKS:
			_ids.append(t["id"])
		for rec: Dictionary in UserTracks.list():
			_ids.append(UserTracks.catalog_id(rec))
		_ids_at = now
	return _ids


static func count() -> int:
	return _all().size()


static func index_of(id: String) -> int:
	return _all().find(id)


static func id_at(i: int) -> String:
	var all := _all()
	return all[clampi(i, 0, all.size() - 1)]


static func is_drawn(id: String) -> bool:
	return UserTracks.is_user_id(id)


static func entry(id: String) -> Dictionary:
	for t: Dictionary in TRACKS:
		if t["id"] == id:
			return t
	if is_drawn(id):
		var rec := UserTracks.find(id)
		if not rec.is_empty():
			return {"id": id, "name": String(rec.get("name", "Drawn track")), "modes": DRAWN_MODES, "detail": UserTracks.detail(rec), "record": rec}
	return TRACKS[0]


static func modes(id: String) -> Array:
	return entry(id)["modes"]


static func display_name(id: String) -> String:
	return entry(id)["name"]


static func detail(id: String, track: RaceTrack) -> String:
	var e := entry(id)
	if e.has("detail") or track == null:
		return e.get("detail", "")
	return "%.1f km · %d turns" % [track.length / 1000.0, turns(track)]


## A small outline of the track in metres (x, z), for thumbnails and the map card.
static func outline(id: String) -> PackedVector2Array:
	var e := entry(id)
	if e.has("record"):
		return UserTracks.outline(e["record"])
	if _builtin_outline.is_empty():
		var cps: Array = RaceTrack.CONTROL_POINTS
		var n := cps.size()
		for i in n:
			for k in 4:
				_builtin_outline.append(cps[i].cubic_interpolate(cps[(i + 1) % n], cps[wrapi(i - 1, 0, n)], cps[(i + 2) % n], k / 4.0))
	return _builtin_outline


static func bounds(points: PackedVector2Array) -> Rect2:
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	return r


## Scales `from` to fit inside `to`, centred. For drawing a track in a rectangle.
static func fit(from: Rect2, to: Rect2) -> Transform2D:
	var k := minf(to.size.x / maxf(from.size.x, 1.0), to.size.y / maxf(from.size.y, 1.0))
	return Transform2D(0.0, Vector2(k, k), 0.0, to.get_center() - from.get_center() * k)


static func start(id: String, track: RaceTrack) -> Vector3:
	if id == "playground":
		return Playground.spawn_transform().origin - Vector3(0, 0.7, 0)
	if track != null:
		return track.start_transform().origin - Vector3(0, 0.7, 0)
	return DriveScene.PARK_SPAWN.origin - Vector3(0, 0.7, 0)


static func turns(track: RaceTrack) -> int:
	var n := track.curvature.size()
	if n == 0:
		return 0
	var first := 0
	while first < n and absf(track.curvature[first]) > CORNER_CURVATURE:
		first += 1
	var count := 0
	var turned := 0.0
	var sign_run := 0.0
	for k in range(first, first + n + 1):
		var c := track.curvature[k % n]
		var s := signf(c) if absf(c) > CORNER_CURVATURE and k < first + n else 0.0
		if s != sign_run:
			if sign_run != 0.0 and rad_to_deg(turned) > CORNER_TURN_DEG:
				count += 1
			turned = 0.0
			sign_run = s
		if s != 0.0:
			turned += absf(c) * RaceTrack.SAMPLE_SPACING
	return count
