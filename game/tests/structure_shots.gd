extends SceneTree

## Close-ups of every bridge and tunnel of a drawn track, and of the tightest barrier
## bends, for checking joints by eye.
##
##   SKETCH_TRACK=stroke.json STRUCTURE_VARIANT=beam,box OUT=dir PHONE_RACER_PORT=0 \
##     godot --path game --script res://tests/structure_shots.gd
##
## PRESETS=0,2 picks the skies (0 sunny, 1 golden, 2 night), ONLY=<text> the shots whose
## name contains the text, PREFIX=<text> goes in front of every file name, and
## SPOT="name:x,y,z:x,y,z;..." adds cameras at the first point looking at the second.

const SETTLE_FRAMES := 60
const SHOT_FRAMES := 40

var drive: DriveScene
var out_dir := ""
var only := ""
var prefix := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/structures/latest")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	prefix = OS.get_environment("PREFIX")
	if OS.get_environment("WINDOWED") == "":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if OS.get_environment("RES") != "":
		var wh := OS.get_environment("RES").split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _go() -> void:
	await _wait(SETTLE_FRAMES)
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	# The pairing panel shows LAN addresses.
	drive.pairing.modulate = Color(1, 1, 1, 0)
	drive.line_view.visible = false
	var t := drive.track
	var k := t.points.size() - 30
	drive.camera.set_mode(ChaseCamera.CHASE)
	drive.car.reset_to(Transform3D(Basis.looking_at(t.tangents[k], Vector3.UP), t.points[k] + Vector3.UP * 0.7))
	drive.car.hold = true
	drive.car.visible = false
	var presets := [0, 2]
	if OS.get_environment("PRESETS") != "":
		presets = Array(OS.get_environment("PRESETS").split(",", false)).map(func(v: String) -> int: return v.to_int())
	var spots := _spots()
	# SPOT=name:x,y,z:x,y,z adds a camera at the first point looking at the second.
	for spec in OS.get_environment("SPOT").split(";", false):
		var parts := spec.split(":")
		var a := parts[1].split_floats(",")
		var b := parts[2].split_floats(",")
		spots.append([parts[0], Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]), 60.0])
	for preset: int in presets:
		drive.set_lighting(preset)
		for spot: Array in spots:
			var name: String = prefix + ["sunny_", "golden_", "night_"][preset] + spot[0]
			if only != "" and not name.contains(only):
				continue
			await _shot(name, spot[1], spot[2], spot[3])
	quit()


func _side(i: int) -> Vector3:
	var t := drive.track
	return Vector3(t.tangents[i].x, 0.0, t.tangents[i].z).normalized().cross(Vector3.UP)


## A point beside track point i: `lat` metres to the right, `up` above the road.
func _at(i: int, lat: float, up: float) -> Vector3:
	var t := drive.track
	i = posmod(i, t.points.size())
	return t.points[i] + _side(i) * lat + Vector3.UP * up


func _spots() -> Array:
	var t := drive.track
	var n := t.points.size()
	var spots := []
	var c := t.crossings
	for x in range(0, c.size(), 5):
		var over := int(c[x])
		var under := int(c[x + 1])
		var reach := int(c[x + 3]) + TrackStructures.DECK_OVERLAP
		var tag := "x%d_%s_" % [x / 5, t.structures.variants[x / 5] if t.structures != null else "none"]
		# The tightest bend of the deck, seen like a driver who has stopped on it.
		var tight := over
		for j in range(-reach + 3, reach - 3):
			if absf(t.curvature[posmod(over + j, n)]) > absf(t.curvature[posmod(tight, n)]):
				tight = over + j
		var out := -1.0 if t.curvature[posmod(tight, n)] > 0.0 else 1.0
		if _side(posmod(tight, n)).dot(t.points[posmod(tight + 3, n)] - t.points[posmod(tight - 3, n)]) != 0.0:
			# The outside of the bend is the side the road turns away from.
			var turn := (t.points[posmod(tight + 4, n)] - t.points[posmod(tight, n)]).dot(_side(posmod(tight, n)))
			out = -1.0 if turn > 0.0 else 1.0
		spots.append([tag + "deck_outside", _at(tight - 5, out * 4.6, 1.7), _at(tight + 3, out * 7.9, 0.0), 62.0])
		spots.append([tag + "deck_inside", _at(tight - 5, -out * 4.6, 1.7), _at(tight + 3, -out * 7.9, 0.0), 62.0])
		spots.append([tag + "parapet_outside_back", _at(tight - 4, out * 12.5, 2.4), _at(tight + 1, out * 8.9, 0.3), 55.0])
		spots.append([tag + "deck_top", _at(tight, 0.0, 26.0), _at(tight + 1, 0.0, 0.0), 60.0])
		for e: int in [-1, 1]:
			var end := over + e * reach
			var name := tag + ("deck_end_a" if e < 0 else "deck_end_b")
			spots.append([name, _at(end + e * 13, 3.0, 3.2), _at(end, -6.0, 0.4), 62.0])
			spots.append([name + "_r", _at(end + e * 13, -3.0, 3.2), _at(end, 6.0, 0.4), 62.0])
		for e: int in [-1, 1]:
			var name := tag + ("under_a" if e < 0 else "under_b")
			spots.append([name, _at(under + e * 24, 2.0, 1.9), _at(under, 0.0, 2.6), 70.0])
			spots.append([name + "_wall", _at(under + e * 9, -3.0, 1.7), _at(under + e * 2, 9.9, 1.8), 68.0])
			spots.append([name + "_wall_r", _at(under + e * 9, 3.0, 1.7), _at(under + e * 2, -9.9, 1.8), 68.0])
		spots.append([tag + "inside", _at(under - 3, 1.0, 1.6), _at(under + 6, 0.0, 2.4), 80.0])
		spots.append([tag + "aerial", t.points[over] + Vector3(34.0, 30.0, 34.0), t.points[over], 60.0])
		spots.append([tag + "aerial_b", t.points[over] + Vector3(-34.0, 26.0, -30.0), t.points[over], 60.0])
	# The tightest bends of the whole lap, for the trackside barriers.
	var order := range(n)
	order.sort_custom(func(a: int, b: int) -> bool: return absf(t.curvature[a]) > absf(t.curvature[b]))
	var picked: Array[int] = []
	for i: int in order:
		var far := true
		for p in picked:
			far = far and mini(absi(i - p), n - absi(i - p)) > 60
		if far:
			picked.append(i)
		if picked.size() >= 3:
			break
	for j in picked.size():
		var i := picked[j]
		var turn := (t.points[posmod(i + 4, n)] - t.points[i]).dot(_side(i))
		var out := -1.0 if turn > 0.0 else 1.0
		var d := 14.0
		if t.furniture != null and t.furniture.line_d.has(int(out)):
			d = maxf((t.furniture.line_d[int(out)] as PackedFloat32Array)[i], 9.0)
		spots.append(["bend%d_outside" % j, _at(i - 6, out * (d - 5.0), 2.0), _at(i + 1, out * (d + 0.4), 0.6), 60.0])
		spots.append(["bend%d_outside_back" % j, _at(i - 4, out * (d + 5.0), 2.6), _at(i + 1, out * (d + 0.6), 0.5), 55.0])
		spots.append(["bend%d_inside" % j, _at(i - 6, -out * 4.0, 2.0), _at(i + 1, -out * 12.0, 0.6), 62.0])
	return spots


func _shot(name: String, pos: Vector3, look: Vector3, fov: float) -> void:
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.position = pos
	cam.look_at(look, Vector3.UP)
	cam.fov = fov
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir + "/" + name + ".png")
	print("shot %s %dx%d" % [name, img.get_width(), img.get_height()])
	drive.camera.make_current()
	cam.queue_free()
