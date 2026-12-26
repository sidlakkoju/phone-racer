extends SceneTree

## Views toward every kind of natural boundary.
## OUT=$PWD/shots [ONLY=coast,canyon] [SKY=0..3] tools/capture.sh res://tests/frontier_shots.gd

var drive: DriveScene
var eye := Camera3D.new()


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_run.call_deferred()


## [name, eye (x, z), eye height above ground, look at (x, y, z)]
func _views() -> Array:
	var b := drive.track.bounds.grow(RaceTrack.TERRAIN_MARGIN)
	var mid := b.get_center()
	return [
		["coast", Vector2(300, -760), 2.0, Vector3(500, -10, -1500)],
		["coast_beach", _out(Vector2(-300, -760), Vector2(-0.3, -1), 60.0), 1.8, Vector3(-900, -14, -1300)],
		["runway_chase", Vector2(-1200, -690), 2.2, Vector3(1200, 0, -720)],
		["sea_cliff", _out(Vector2(2900, -760), Vector2(0.2, -1), 60.0), 3.0, Vector3(3300, -12, -1150)],
		["near_cove", _out(Vector2(2900, -760), Vector2(0.2, -1), 24.0), 1.7, Vector3(2965, -11, -860)],
		["cove_shore", _out(Vector2(2900, -760), Vector2(0.2, -1), 40.0), 1.7, Vector3(2820, -9, -840)],
		["mountain", Vector2(b.end.x - 60, mid.y), 2.0, Vector3(b.end.x + 1500, 160, mid.y - 200)],
		["runway_mountain", Vector2(1900, -690), 2.2, Vector3(3600, 60, -500)],
		["forest", Vector2(b.end.x - 30, b.end.y - 60), 2.0, Vector3(b.end.x + 500, 40, b.end.y + 420)],
		["lake", Vector2(mid.x, b.end.y), 2.0, Vector3(mid.x + 60, 10, b.end.y + 900)],
		["canyon", _out(Vector2(b.position.x, mid.y), Vector2(-1, 0), 22.0), 2.5, Vector3(b.position.x - 500, 0, mid.y - 260)],
		["runway_canyon", Vector2(-2300, -690), 2.2, Vector3(-3300, 20, -420)],
		["near_shore", _out(Vector2(-300, -760), Vector2(-0.3, -1), 150.0), 1.4, Vector3(-900, -16, -1060)],
		["near_rock", _out(Vector2(b.end.x, mid.y), Vector2(1, 0), 112.0), 1.6, Vector3(b.end.x + 420, 70, mid.y - 160)],
		["near_forest", _out(Vector2(b.end.x, b.end.y), Vector2(1, 1), 28.0), 1.6, Vector3(b.end.x + 220, 12, b.end.y + 60)],
		["near_canyon", _out(Vector2(b.position.x, mid.y), Vector2(-1, 0), 36.0), 1.8, Vector3(b.position.x - 260, -6, mid.y - 160)],
		["near_lake", _out(Vector2(mid.x, b.end.y), Vector2(0, 1), 105.0), 1.8, Vector3(mid.x + 160, -18, b.end.y + 420)],
		["air_north", Vector2(0, 700), 170.0, Vector3(0, 0, -900)],
		["air_east", Vector2(-700, 200), 170.0, Vector3(1800, 60, 100)],
		["air_south", Vector2(0, -500), 170.0, Vector3(0, 20, 1500)],
		["air_west", Vector2(700, 200), 170.0, Vector3(-1800, 20, 100)],
	]


## [name, car (x, z), heading (x, z)]: what a driver sees, through the chase camera.
func _drives() -> Array:
	var b := drive.track.bounds.grow(RaceTrack.TERRAIN_MARGIN)
	var mid := b.get_center()
	return [
		["car_coast", _out(Vector2(300, -760), Vector2(0, -1), 20.0), Vector2(0.6, -1)],
		["car_sea_cliff", _out(Vector2(2900, -760), Vector2(0.2, -1), 12.0), Vector2(0.5, -1)],
		["car_mountain", Vector2(b.end.x + 40, mid.y), Vector2(1, -0.25)],
		["car_forest", _out(b.end, Vector2(1, 1), 12.0), Vector2(1, 0.45)],
		["car_lake", _out(Vector2(mid.x, b.end.y), Vector2(0, 1), 8.0), Vector2(0.25, 1)],
		["car_canyon", _out(Vector2(b.position.x, mid.y), Vector2(-1, 0), 4.0), Vector2(-1, -0.5)],
		["car_meadow", Vector2(b.end.x + 60, b.position.y - 60), Vector2(1, 0.3)],
	]


## The point `out` metres outside the playable world along a direction.
func _out(from: Vector2, along: Vector2, out: float) -> Vector2:
	var p := from
	for k in 200:
		if drive.track.frontier.native.distance(p.x, p.y) >= out:
			break
		p += along.normalized() * 5.0
	return p


func _run() -> void:
	var out := OS.get_environment("OUT")
	DirAccess.make_dir_recursive_absolute(out)
	var only := OS.get_environment("ONLY").split(",", false)
	if OS.get_environment("SKY") != "":
		drive.set_lighting(OS.get_environment("SKY").to_int())
	drive.get_node("UI").visible = false
	drive.line_view.visible = false
	for v: Array in _drives():
		if not only.is_empty() and v[0] not in only:
			continue
		var at: Vector2 = v[1]
		var ahead := Vector3(v[2].x, 0, v[2].y).normalized()
		var y := maxf(drive.track.surface_height(at.x, at.y), drive.track.frontier.native.height(at.x, at.y))
		drive.car.reset_to(Transform3D(Basis.looking_at(ahead, Vector3.UP), Vector3(at.x, y + 0.7, at.y)))
		drive.car.hold = true
		for k in 90:
			await physics_frame
		await _save(v[0])
	drive.add_child(eye)
	eye.fov = 68
	eye.far = Frontier.VIEW_FAR
	for v: Array in _views():
		if not only.is_empty() and v[0] not in only:
			continue
		var at: Vector2 = v[1]
		var y := maxf(drive.track.surface_height(at.x, at.y), drive.track.frontier.native.height(at.x, at.y))
		eye.look_at_from_position(Vector3(at.x, y + float(v[2]), at.y), v[3])
		eye.make_current()
		for k in 24:
			await process_frame
		await _save(v[0])
	quit()


func _save(title: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("OUT"), title])
