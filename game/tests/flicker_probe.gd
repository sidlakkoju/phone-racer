extends SceneTree

const FRAMES := 8
const JITTER := 0.0006
const THRESHOLD := 0.1

var drive: DriveScene
var out_dir := ""


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/env/flicker")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var res := OS.get_environment("RES")
	if res == "":
		res = "1600x900"
	var wh := res.split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _item(family: String) -> Transform3D:
	var f := drive.track.furniture
	for it: Array in f.items:
		if String(it[3]) == family:
			return (it[2] as Transform3D).orthonormalized()
	return Transform3D.IDENTITY


func _spots() -> Array:
	var pit := _item("pit_building")
	var flood := _item("floodlight")
	var armco := _item("armco")
	var stand := _item("grandstand")
	return [
		["pit_garages", pit * Vector3(14.0, 1.2, 27.0), pit * Vector3(40.0, 2.6, 0.0), 40.0],
		["pit_garages_tele", pit * Vector3(-30.0, 1.2, 25.0), pit * Vector3(40.0, 2.6, 0.0), 18.0],
		["pit_lane", pit * Vector3(4.0, 1.7, 11.0), pit * Vector3(16.0, 3.2, 0.0), 55.0],
		["floodlight_250", flood * Vector3(150.0, 3.0, 200.0), flood * Vector3(0.0, 20.0, 0.0), 30.0],
		["armco_15m", armco * Vector3(-12.0, 1.3, 9.0), armco * Vector3(4.0, 0.4, 0.0), 45.0],
		["grandstand", stand * Vector3(20.0, 1.5, 30.0), stand * Vector3(20.0, 6.0, -6.0), 60.0],
	]


func _go() -> void:
	await _wait(60)
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	drive.line_view.visible = false
	drive.car.hold = true
	drive.car.visible = false
	var only := OS.get_environment("ONLY")
	for spot: Array in _spots():
		if only != "" and not String(spot[0]).contains(only):
			continue
		var cam := Camera3D.new()
		drive.add_child(cam)
		cam.position = spot[1]
		cam.look_at(spot[2], Vector3.UP)
		cam.fov = spot[3]
		cam.far = 6000.0
		cam.make_current()
		await _wait(40)
		var base: Vector3 = cam.position
		var lo: PackedFloat32Array
		var hi: PackedFloat32Array
		var w := 0
		var h := 0
		for k in FRAMES:
			cam.position = base + cam.global_transform.basis.x * JITTER * sin(k * 2.4) + cam.global_transform.basis.y * JITTER * cos(k * 1.7)
			await process_frame
			await RenderingServer.frame_post_draw
			var img := get_root().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			var data := img.get_data()
			w = img.get_width()
			h = img.get_height()
			if k == 0:
				img.save_png("%s/%s.png" % [out_dir, spot[0]])
				lo.resize(w * h)
				hi.resize(w * h)
				lo.fill(1.0)
				hi.fill(0.0)
			for i in w * h:
				var l := (data[i * 3] * 0.3 + data[i * 3 + 1] * 0.6 + data[i * 3 + 2] * 0.1) / 255.0
				if l < lo[i]:
					lo[i] = l
				if l > hi[i]:
					hi[i] = l
		var heat := Image.create(w, h, false, Image.FORMAT_L8)
		var bytes := PackedByteArray()
		bytes.resize(w * h)
		var count := 0
		var total := 0.0
		for i in w * h:
			var d := hi[i] - lo[i]
			total += d
			if d > THRESHOLD:
				count += 1
			bytes[i] = int(clampf(d * 4.0, 0.0, 1.0) * 255.0)
		heat.set_data(w, h, false, Image.FORMAT_L8, bytes)
		heat.save_png("%s/%s_heat.png" % [out_dir, spot[0]])
		print("flicker %s: %.3f%% of pixels change by more than %.2f, mean change %.4f" % [spot[0], 100.0 * count / float(w * h), THRESHOLD, total / float(w * h)])
		cam.queue_free()
	quit()
