extends SceneTree

## Drives into the water and over the sand, and saves pictures on the way.
## OUT=$PWD/shots [ONLY=lake,sand] [CAR=gt3rs] [CLIP=1] tools/capture.sh res://tests/splash_shots.gd
## CLIP=1 saves every other frame at 60 a second instead, for a film.

var drive: DriveScene
var eye := Camera3D.new()
var _frame := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_run.call_deferred()


func _out(from: Vector2, along: Vector2, out: float) -> Vector2:
	var p := from
	while drive.track.frontier.native.distance(p.x, p.y) < out:
		p += along.normalized() * 2.0
	return p


## The start near `from`, along the shore, with the most room between the rocks for `run`
## metres.
func _clear(from: Vector2, heading: Vector2, run: float) -> Vector2:
	var ahead := heading.normalized()
	var land: NativeFrontier = drive.track.frontier.native
	var d := land.distance(from.x, from.y)
	var best := from
	var most := 0.0
	for k in 120:
		var at := from + Vector2(3.0 * ((k + 1) / 2) * (1 if k % 2 else -1), 0)
		at.y += (d - land.distance(at.x, at.y)) * signf(land.distance(at.x, at.y + 2.0) - land.distance(at.x, at.y - 2.0))
		var room := 7.0
		for r: Variant in drive.track.frontier.shore.rocks:
			var off := Vector2(r.pose.origin.x, r.pose.origin.z) - at
			room = minf(room, (off - ahead * clampf(off.dot(ahead), 0.0, run)).length() - r.pose.basis.x.length() * 0.5)
		if room > most:
			most = room
			best = at
	return best


## [name, start (x, z), heading (x, z), speed (m/s), throttle, steer, seconds of each picture,
## camera from the car (right, up, back)]
func _runs() -> Array:
	var b := drive.track.bounds.grow(RaceTrack.TERRAIN_MARGIN)
	var mid := b.get_center()
	var beach := _out(Vector2(300, -760), Vector2(0, -1), 75.0)
	var dry := _out(Vector2(300, -760), Vector2(0, -1), 42.0)
	return [
		["lake", _out(Vector2(mid.x - 70, b.end.y), Vector2(0, 1), 74.0), Vector2(0.1, 1), 22.0, 1.0, 0.0, [1.0, 1.4, 1.8, 2.3, 3.2, 5.0], Vector3(4.2, 1.7, 5.0)],
		["lake_side", _out(Vector2(mid.x - 70, b.end.y), Vector2(0, 1), 74.0), Vector2(0.1, 1), 22.0, 1.0, 0.0, [1.2, 1.6, 2.0, 2.6], Vector3(7.5, 1.4, -1.5)],
		["shallows", _out(Vector2(300, -760), Vector2(0, -1), 118.0), Vector2(1, -0.12), 16.0, 1.0, 0.0, [0.8, 1.6, 2.4, 3.2], Vector3(4.0, 1.5, 4.6)],
		["sand", dry, Vector2(1, -0.05), 3.0, 1.0, 0.0, [0.5, 1.0, 1.8, 3.0], Vector3(3.6, 1.3, 4.6)],
		["sand_slide", dry, Vector2(1, -0.05), 20.0, 1.0, 0.8, [0.6, 1.1, 1.7, 2.4], Vector3(4.2, 2.2, 5.6)],
		["sand_chase", beach, Vector2(1, 0.0), 24.0, 1.0, 0.15, [0.8, 1.5, 2.2, 3.0], Vector3.ZERO],
	]


func _run() -> void:
	var only := OS.get_environment("ONLY").split(",", false)
	if OS.get_environment("SKY") != "":
		drive.set_lighting(OS.get_environment("SKY").to_int())
	if OS.get_environment("CAR") != "":
		drive.race.settings.car = float(CarCatalog.index_of(OS.get_environment("CAR")))
		drive._apply_car_choice()
	drive.get_node("UI").visible = false
	drive.line_view.visible = false
	drive.goto("track")
	drive.add_child(eye)
	eye.fov = 58
	eye.far = Frontier.VIEW_FAR
	var land: NativeFrontier = drive.track.frontier.native
	var clip := OS.get_environment("CLIP") != ""
	for r: Array in _runs():
		if not only.is_empty() and r[0] not in only:
			continue
		var at := _clear(r[1], r[2], 90.0)
		var ahead := Vector3(r[2].x, 0, r[2].y).normalized()
		var h := land.height(at.x, at.y)
		ahead.y = (land.height(at.x + ahead.x * 3.0, at.y + ahead.z * 3.0) - h) / 3.0
		var across := Vector3(-ahead.z, 0, ahead.x).normalized()
		across.y = (land.height(at.x + across.x * 2.0, at.y + across.z * 2.0) - h) / 2.0
		ahead = ahead.normalized()
		drive.car.reset_to(Transform3D(Basis.looking_at(ahead, across.cross(ahead)), Vector3(at.x, h + 0.62, at.y)))
		drive.car.linear_velocity = ahead * float(r[3])
		var from: Vector3 = r[7]
		if from != Vector3.ZERO:
			eye.make_current()
		else:
			drive.camera.make_current()
			drive.camera.snap()
		var ticks := 0
		var last := float((r[6] as Array).back())
		var due: Array = (r[6] as Array).duplicate()
		var start := Engine.get_physics_frames()
		while ticks < int(last * 120.0) + 1:
			await process_frame
			ticks = Engine.get_physics_frames() - start
			for a: Array in [[KEY_W, r[4]]]:
				var e := InputEventKey.new()
				e.physical_keycode = a[0]
				e.keycode = a[0]
				e.pressed = a[1] > 0.0
				Input.parse_input_event(e)
			if float(r[5]) > 0.3:
				var e := InputEventKey.new()
				e.physical_keycode = KEY_D
				e.keycode = KEY_D
				e.pressed = true
				Input.parse_input_event(e)
			if from != Vector3.ZERO:
				var p := drive.car.get_global_transform_interpolated().origin
				var side := ahead.cross(Vector3.UP).normalized()
				var to := p + side * from.x - ahead * from.z
				to.y = maxf(p.y + from.y - 0.45, maxf(land.height(to.x, to.z), NativeFrontier.water_level()) + 0.5)
				eye.look_at_from_position(to, p + Vector3.UP * 0.1)
			if clip:
				await _save("%s_%04d" % [r[0], _frame])
				_frame += 1
			elif not due.is_empty() and ticks >= int(float(due[0]) * 120.0):
				await _save("%s_%.1f" % [r[0], due.pop_front()])
				var w := drive.car.wheels[3]
				print("%s: %.1f m/s, depth %.2f, sand %.2f damp %.2f, afloat %.2f, load %.0f" % [r[0], drive.car.speed, w.depth, w.sand, w.damp, drive.car.afloat, w.load])
		for k: Key in [KEY_W, KEY_D]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			e.keycode = k
			Input.parse_input_event(e)
		await process_frame
	quit()


func _save(title: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("OUT"), title])
