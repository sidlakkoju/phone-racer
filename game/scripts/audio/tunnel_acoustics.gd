class_name TunnelAcoustics
extends RefCounted

## Where the tunnels and bridges of a drawn track cover the road, and how each sounds.
##
## Each crossing covers a stretch of its lower road (TrackStructures.covers). A point on
## the lap is located in a cover by its track index: the upper road at a crossing has
## other indices, so a car on the deck is in the open, as it should be. The acoustics
## themselves are in racer_core::tunnel_audio (NativeTunnelEffect); this keeps the
## per-variant materials and finds the cover nearest a point.

## Cover fields after length, half width and ceiling (racer_core::tunnel_audio::Cover):
## roof, walls, reflect, bright (Hz), low cut (Hz), early, rt60 (s, for a long tunnel),
## late, face, depth. Calibrated against recordings of real tunnels and bridges: a short
## tunnel lifts 1-4 kHz by 5-7 dB and leaves the bass alone, a long one keeps building to
## about +10 dB, and a bridge adds 1-2 dB around 1-2 kHz for a moment. `early` above 1
## stands for the noise a car sends forwards and sideways, which only comes back to the
## listener when there are walls and a roof to send it.
const VARIANTS := {
	# Tiled walls and a flat slab roof: hard and smooth, the brightest and longest.
	"box": [1.0, 1.0, 0.92, 9000.0, 800.0, 3.0, 2.2, 3.0, 0.55, 1.0],
	# A brick vault: rough and more absorbent, so darker and shorter.
	"brick": [1.0, 1.0, 0.86, 6000.0, 700.0, 2.7, 1.7, 2.6, 0.5, 1.0],
	# Precast concrete vault with ribs: between the two.
	"green": [1.0, 1.0, 0.9, 7500.0, 800.0, 2.9, 2.0, 2.8, 0.55, 1.0],
	# Bridges: a roof (the deck) but the abutments stand back and the sides are open.
	"beam": [1.0, 0.3, 0.88, 10000.0, 1000.0, 2.0, 0.4, 0.5, 0.2, 0.55],
	# Riveted plate girders and stone abutments: the cross girders and the stone scatter.
	"steel": [0.85, 0.3, 0.85, 7000.0, 1000.0, 1.8, 0.4, 0.5, 0.2, 0.55],
	# A concrete arch: its walls rise to the springing, so a little more enclosed.
	"arch": [1.0, 0.6, 0.88, 9000.0, 1000.0, 2.2, 0.5, 0.6, 0.25, 0.6],
}
## How far beyond a cover's ends it is still looked for (its face is heard from there).
const REACH := 70.0

var track: RaceTrack
## Per cover: the native Cover fields, the lower road's middle point and the half-length.
var fields: Array[PackedFloat32Array] = []
var unders := PackedInt32Array()
var halves := PackedFloat32Array()
var _n := 0


## Null when the track has nothing overhead (the built-in circuit).
static func for_track(t: RaceTrack) -> TunnelAcoustics:
	if t == null or t.structures == null or t.structures.covers.is_empty():
		return null
	var a := TunnelAcoustics.new()
	a.track = t
	a._n = t.points.size()
	for c: Dictionary in t.structures.covers:
		var v: Array = VARIANTS.get(c["variant"], VARIANTS["box"])
		var f := PackedFloat32Array([2.0 * float(c["half"]), float(c["wall"]), float(c["ceiling"])])
		f.append_array(PackedFloat32Array(v))
		a.fields.append(f)
		a.unders.append(int(c["under"]))
		a.halves.append(float(c["half"]))
	return a


## Metres from cover k's entry to track point `index` plus `offset` metres along the road.
func along(k: int, index: int, offset: float) -> float:
	var d := posmod(index - unders[k] + _n / 2, _n) - _n / 2
	return d * RaceTrack.SAMPLE_SPACING + offset + halves[k]


## The cover nearest point `index` (+ `offset` m), or -1 if none is within reach.
## Returns [k, along].
func locate(index: int, offset := 0.0) -> Array:
	var best := -1
	var best_d := INF
	var best_along := 0.0
	for k in fields.size():
		var a := along(k, index, offset)
		var length := 2.0 * halves[k]
		var outside := maxf(-a, a - length)
		if outside < REACH and outside < best_d:
			best_d = outside
			best = k
			best_along = a
	return [best, best_along]


## How enclosed track point `index` is (0 in the open).
func enclosure(index: int, offset := 0.0) -> float:
	var at := locate(index, offset)
	if at[0] < 0:
		return 0.0
	return NativeTunnelEffect.enclosure(fields[at[0]], at[1])
