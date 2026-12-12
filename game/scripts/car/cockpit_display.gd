extends Node2D

## One live texture for the watched cockpit. Map geometry is sampled once
## per view, telemetry at 30 Hz, and the scene releases it on camera exit.
const REFRESH := 1.0 / 30.0

var car: Car
var drive: DriveScene
var path := PackedVector2Array()
var origin := Vector2.ZERO
var scale_map := 1.0
var elapsed := 0.0
var map_center: Vector2
var map_size: Vector2
var lap := -1.0
var best := -1.0
var last := -1.0


func _attach(target: Car, screen: MeshInstance3D, size: Vector2i, center: Vector2, extent: Vector2) -> SubViewport:
	map_center = center
	map_size = extent
	car = target
	var node: Node = target
	while node != null and not node is DriveScene:
		node = node.get_parent()
	drive = node as DriveScene
	var vp := SubViewport.new()
	vp.name = "Instruments"
	vp.size = size
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	screen.add_child(vp)
	vp.add_child(self)
	return vp


func _ready() -> void:
	var track := car.track
	if track == null or track.points.size() < 2 or not track.bounds.has_area():
		return
	origin = track.bounds.get_center()
	scale_map = minf(map_size.x / track.bounds.size.x, map_size.y / track.bounds.size.y)
	# Even a long custom track only needs a few hundred points at this scale.
	for i in range(0, track.points.size(), ceili(track.points.size() / 300.0)):
		path.append(_project(track.points[i]))
	path.append(path[0])


func _project(p: Vector3) -> Vector2:
	return map_center + (Vector2(p.x, p.z) - origin) * scale_map


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= REFRESH:
		elapsed = fmod(elapsed, REFRESH)
		(get_viewport() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
		queue_redraw()


func _time(t: float) -> String:
	if t < 0.0:
		return "--:--.---"
	var ms := floori(t * 1000)
	return "%02d:%02d.%03d" % [ms / 60000, ms / 1000 % 60, ms % 1000]


func _timing() -> void:
	lap = -1.0
	best = -1.0
	last = -1.0
	if drive != null and drive.race != null and not drive.in_playground():
		var racer := drive.watched if drive.watched != null else drive.race.player
		if drive.race.racing and racer != null and racer.car == car:
			if racer.lap_start >= 0 and not racer.finished:
				lap = drive.race.race_clock - racer.lap_start
			best = racer.best_lap
			last = racer.last_lap
		elif drive.car == car:
			lap = drive.lap_time
			best = drive.best_lap
			last = drive.last_lap
