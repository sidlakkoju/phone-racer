class_name TrackCatalog
extends RefCounted

const TRACKS := [
	{"id": "circuit", "name": "Hillside circuit", "modes": ["race", "free", "hotlap"]},
	{"id": "playground", "name": "Roadster playground", "modes": ["free", "topspeed"], "detail": "Ramps, jumps and a 4-mile runway"},
]
const CORNER_CURVATURE := 1.0 / 400.0
const CORNER_TURN_DEG := 15.0


static func count() -> int:
	return TRACKS.size()


static func index_of(id: String) -> int:
	for i in TRACKS.size():
		if TRACKS[i]["id"] == id:
			return i
	return -1


static func id_at(i: int) -> String:
	return TRACKS[clampi(i, 0, TRACKS.size() - 1)]["id"]


static func entry(id: String) -> Dictionary:
	var i := index_of(id)
	return TRACKS[i] if i >= 0 else TRACKS[0]


static func modes(id: String) -> Array:
	return entry(id)["modes"]


static func display_name(id: String) -> String:
	return entry(id)["name"]


static func detail(id: String, track: RaceTrack) -> String:
	var e := entry(id)
	if e.has("detail") or track == null:
		return e.get("detail", "")
	return "%.1f km · %d turns" % [track.length / 1000.0, turns(track)]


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
