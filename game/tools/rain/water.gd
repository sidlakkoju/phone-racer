extends Node
## The two cleared paths are stored in road coordinates, so they stay on the
## banked surface. Each texel holds the last lateral position and time at
## which each rear wheel passed this cross-section of the track.

const SLICES := 4 # samples per two-metre road segment
var car: Car
var track: RaceTrack
var paths: Image
var texture: ImageTexture
var previous := [Vector2.INF, Vector2.INF]
var clock := 10.0
var dirty := false


func _ready() -> void:
	car = get_parent()
	track = car.track
	paths = Image.create(track.points.size() * SLICES, 1, false, Image.FORMAT_RGBAF)
	texture = ImageTexture.create_from_image(paths)
	for m in [track.surfaces.road_material, track.surfaces.road_far_material]:
		m.set_shader_parameter("wheel_paths", texture)


func _physics_process(delta: float) -> void:
	clock += delta
	for side in 2:
		var wheel := car.wheels[side + 2]
		if not car.visible or not wheel.grounded or absf(car.speed) < 3.0 or wheel.surface_kind != RaceTrack.Surface.ROAD:
			previous[side] = Vector2.INF
			continue
		var p := wheel.contact
		var i := track.nearest(p, wheel.track_hint)
		var f := (p - track.points[i]).dot(track.tangents[i]) / RaceTrack.SAMPLE_SPACING
		var at := (i + f) * SLICES
		var offset := track.lateral_offset(p, i)
		var last: Vector2 = previous[side]
		previous[side] = Vector2(at, offset)
		if not last.is_finite():
			continue
		var width := paths.get_width()
		var step := wrapf(at - last.x, -width * 0.5, width * 0.5)
		if absf(step) > 10.0 or absf(offset - last.y) > 0.9:
			continue
		var begin := roundi(last.x)
		var end := roundi(last.x + step)
		if end == begin:
			continue
		var direction := signi(end - begin)
		for k in range(begin + direction, end + direction, direction):
			var x := posmod(k, width)
			var sample := paths.get_pixel(x, 0)
			sample[side * 2] = lerpf(last.y, offset, clampf((k - last.x) / step, 0.0, 1.0))
			sample[side * 2 + 1] = clock
			paths.set_pixel(x, 0, sample)
			dirty = true


func _process(_delta: float) -> void:
	if dirty:
		texture.update(paths)
		dirty = false
	for m in [track.surfaces.road_material, track.surfaces.road_far_material]:
		m.set_shader_parameter("wet_time", clock)
