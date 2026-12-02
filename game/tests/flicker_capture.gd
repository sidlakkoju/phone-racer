extends SceneTree

const SETTLE_FRAMES := 90
const WARM_FRAMES := 30

var drive: DriveScene
var out_dir := ""
var only := ""
var cam: Camera3D
var view: SubViewport
var follow: Camera3D


class Follower extends Node:
	var owner_tree: SceneTree

	func _process(_d: float) -> void:
		owner_tree.call("_follow")


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/env/flicker/latest")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	var size := Vector2i(3456, 2168)
	if OS.get_environment("RES") != "":
		var wh := OS.get_environment("RES").split("x")
		size = Vector2i(int(wh[0]), int(wh[1]))
	var root := get_root()
	root.always_on_top = true
	root.unfocusable = true
	root.size = Vector2i(240, 150)
	var screen := DisplayServer.screen_get_usable_rect()
	root.position = screen.position + screen.size - Vector2i(260, 170)
	view = SubViewport.new()
	view.size = size
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.add_child(cam)
	cam.make_current()
	var f := Follower.new()
	f.owner_tree = self
	f.process_priority = 1000000
	root.add_child(f)
	drive = load("res://scenes/drive.tscn").instantiate()
	root.add_child(drive)
	_go.call_deferred()


func _follow() -> void:
	if follow == null:
		return
	cam.global_transform = follow.global_transform
	cam.fov = follow.fov
	cam.near = follow.near
	cam.far = follow.far


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _want(name: String) -> bool:
	return only == "" or name in only.split(",")


func _save(dir: String, k: int, png: bool) -> void:
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	if png:
		img.convert(Image.FORMAT_RGB8)
		var fa := FileAccess.open("%s/f%04d.raw" % [dir, k], FileAccess.WRITE)
		fa.store_32(img.get_width())
		fa.store_32(img.get_height())
		fa.store_buffer(img.get_data())
		fa.close()
	else:
		img.save_jpg("%s/f%04d.jpg" % [dir, k], 0.9)


func _begin(name: String) -> String:
	var dir := out_dir + "/" + name
	DirAccess.make_dir_recursive_absolute(dir)
	print("capture %s -> %s" % [name, dir])
	return dir


func _free_cam() -> void:
	follow = null
	cam.fov = 60.0
	cam.near = 0.05
	cam.far = 4000.0


func _ground(p: Vector3, up: float) -> Vector3:
	return Vector3(p.x, drive.track.surface_height(p.x, p.z) + up, p.z)


func _go() -> void:
	if OS.get_environment("LIGHTING").is_valid_int():
		drive.set_lighting(OS.get_environment("LIGHTING").to_int())
	await _wait(SETTLE_FRAMES)
	view.world_3d = get_root().find_world_3d()
	Graphics.apply(view)
	get_root().disable_3d = true
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	var f := drive.track.furniture
	print("graphics tier %s aa %s taa %s" % [Graphics.tier, Graphics.settings.aa, view.use_taa])
	if f != null:
		if _want("flood"):
			await _flood(f)
		if _want("garage_static"):
			await _garage_static(f)
		if _want("garage_car"):
			await _garage_car(f)
		if _want("fence_pass"):
			await _fence_pass(f)
	if _want("grid"):
		await _grid()
	if _want("race"):
		await _race()
	quit()


func _grid() -> void:
	drive.race.settings.opponents = 11.0
	drive.race.bot_level = 3
	drive.set_physics_process(false)
	drive.line_view.visible = false
	drive.goto("race")
	await _wait(90)
	var cars: Array = []
	for c: Car in drive._marking_cars():
		cars.append(c)
	var back := drive.car.global_position
	var ahead := drive.car.global_position
	var far := -1.0
	for c: Car in cars:
		var d := c.global_position.distance_to(drive.car.global_position)
		if d > far:
			far = d
			ahead = c.global_position
	var fwd := (ahead - back).normalized()
	_free_cam()
	cam.global_position = back - fwd * 6.0 + Vector3.UP * 1.3
	cam.look_at(ahead + Vector3.UP * 0.5, Vector3.UP)
	cam.fov = float(OS.get_environment("GRID_FOV")) if OS.get_environment("GRID_FOV") != "" else 60.0
	await _wait(30)
	var dir := _begin("grid")
	await _save(dir, 0, true)
	await _save(dir, 1, false)


func _s_of(f: TrackFurniture, p: Vector3) -> float:
	return f.s_at[drive.track.nearest(p, -1)]


func _pick_flood(f: TrackFurniture) -> Array:
	var best := []
	var best_score := INF
	for it: Array in f.items:
		if it[0] != "floodlight":
			continue
		var o: Vector3 = (it[2] as Transform3D).origin
		var s := _s_of(f, o)
		var score := 0.0
		var d := -700.0
		while d < 0.0:
			score += absf(drive.track.curvature[f.index_at(s + d)])
			d += 10.0
		if score < best_score:
			best_score = score
			best = [s, o]
	return best


func _flood(f: TrackFurniture) -> void:
	var pick := _pick_flood(f)
	if pick.is_empty():
		return
	var sf: float = pick[0]
	print("flood target s %.1f at %s" % [sf, pick[1]])
	drive.car.visible = false
	drive.line_view.visible = false
	_free_cam()
	var dir := _begin("flood")
	var step := 1.5
	var s := sf - 660.0
	var k := 0
	var frames := int(640.0 / step)
	var base: Vector3 = pick[1]
	var csv := FileAccess.open(dir + "/frames.csv", FileAccess.WRITE)
	csv.store_line("frame,distance,x0,y0,x1,y1")
	for i in WARM_FRAMES + frames:
		var fr := f.frame_at(s)
		var ahead := f.frame_at(s + 80.0)
		cam.global_position = _ground(fr[0], 2.2)
		cam.look_at(_ground(ahead[0], 4.0), Vector3.UP)
		if i >= WARM_FRAMES:
			var a := cam.unproject_position(base)
			var b := cam.unproject_position(base + Vector3.UP * 33.0)
			csv.store_line("%d,%.1f,%d,%d,%d,%d" % [k, cam.global_position.distance_to(base + Vector3.UP * 16.0), int(minf(a.x, b.x)), int(b.y), int(maxf(a.x, b.x)), int(a.y)])
			s += step
			await _save(dir, k, false)
			k += 1
		else:
			await process_frame
	csv.close()
	drive.car.visible = true


func _pit(f: TrackFurniture) -> Array:
	for it: Array in f.items:
		if it[0] == "pit_building":
			var xf: Transform3D = it[2]
			var c: Vector3 = xf * Vector3(43.0, 0.0, -7.0)
			return [_s_of(f, c), c, signf(f.pit_side) if f.pit_side != 0.0 else 1.0]
	return []


func _static_seq(dir: String, frames: int) -> void:
	for i in WARM_FRAMES:
		await process_frame
	for k in frames:
		await _save(dir, k, true)


func _garage_static(f: TrackFurniture) -> void:
	var pit := _pit(f)
	if pit.is_empty():
		return
	var sp: float = pit[0]
	var ps: float = pit[2]
	drive.car.visible = false
	drive.line_view.visible = false
	_free_cam()
	for v: Array in [["garage_static_near", -55.0, -1.0, 1.3], ["garage_static_far", -110.0, 4.0, 1.2]]:
		if not _want("garage_static") and not _want(v[0]):
			continue
		var fr := f.frame_at(sp + float(v[1]))
		cam.global_position = _ground(fr[0] + (fr[2] as Vector3) * ps * float(v[2]), float(v[3]))
		cam.look_at(_ground(pit[1], 4.0), Vector3.UP)
		await _static_seq(_begin(v[0]), 90)
	drive.car.visible = true


func _garage_car(f: TrackFurniture) -> void:
	var pit := _pit(f)
	if pit.is_empty():
		return
	var sp: float = pit[0]
	var ps: float = pit[2]
	var fr := f.frame_at(sp - 60.0)
	var p := _ground(fr[0] + (fr[2] as Vector3) * ps * -2.0, 0.7)
	var to := _ground(pit[1], 0.7) - p
	to.y = 0.0
	var fwd := ((fr[1] as Vector3) * 0.8 + to.normalized() * 0.2).normalized()
	follow = drive.camera
	drive.camera.set_mode(ChaseCamera.CHASE)
	drive.car.reset_to(Transform3D(Basis.looking_at(fwd, Vector3.UP), p))
	drive.car.hold = true
	drive.camera.snap()
	await _wait(120)
	await _static_seq(_begin("garage_car"), 90)
	drive.car.hold = false


func _fence_pass(f: TrackFurniture) -> void:
	var pit := _pit(f)
	if pit.is_empty():
		return
	var sp: float = pit[0]
	var ps: float = pit[2]
	drive.car.visible = false
	drive.line_view.visible = false
	_free_cam()
	var dir := _begin("fence_pass")
	var s := sp - 240.0
	var k := 0
	for i in WARM_FRAMES + 240:
		var fr := f.frame_at(s)
		var pos := _ground(fr[0] + (fr[2] as Vector3) * ps * -1.5, 1.2)
		var look: Vector3 = pos + (fr[1] as Vector3) * 10.0 + (fr[2] as Vector3) * ps * 5.0
		cam.global_position = pos
		cam.look_at(Vector3(look.x, pos.y + 0.6, look.z), Vector3.UP)
		if i >= WARM_FRAMES:
			s += 1.0
			await _save(dir, k, false)
			k += 1
		else:
			await process_frame
	drive.car.visible = true


func _race() -> void:
	follow = drive.camera
	drive.race.settings.opponents = 11.0
	drive.race.settings.laps = 5.0
	drive.race.settings.ai_level = 3.0
	drive.race.bot_level = 3
	drive.set_physics_process(false)
	drive.line_view.visible = true
	drive.goto("race")
	drive.camera.set_mode(ChaseCamera.CHASE)
	await _wait(60 * 16)
	if _want("race") or _want("race_chase"):
		var dir := _begin("race_chase")
		for k in 300:
			await _save(dir, k, false)
	drive.camera.set_mode(ChaseCamera.COCKPIT)
	await _wait(60)
	var dir2 := _begin("race_cockpit")
	for k in 240:
		await _save(dir2, k, false)
