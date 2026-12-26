extends SceneTree

## Frame cost at fixed car positions with fixed cameras, for comparing two versions of the
## world. Copy it into an older checkout to measure that one.
## OUT=... [ONLY=grid,forest] [SKY=0..3] [FRAMES=400] tools/capture.sh res://tests/frontier_bench.gd --rendering-method mobile

var drive: DriveScene
var last := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)
	_run.call_deferred()


## [name, car (x, z), look at (x, y, z)].
func _spots() -> Array:
	var t := drive.track
	var b := t.bounds.grow(250.0 + 6.0)
	var mid := b.get_center()
	var along := func(i: int) -> Array:
		var k := posmod(i, t.points.size())
		var p := t.points[k]
		var to: Vector3 = p + t.tangents[k] * 40.0
		return [Vector2(p.x, p.z), Vector3(to.x, to.y, to.z)]
	var out := []
	for s: Array in [["grid", t.points.size() - 30], ["fast_corner", 150]]:
		out.append([s[0]] + along.call(s[1]))
	out.append_array([
		["runway", Vector2(-1200, -690), Vector3(1200, 0, -690)],
		["coast", Vector2(300, -745), Vector3(500, -8, -1500)],
		["cove", Vector2(2902, -776), Vector3(2990, -8, -950)],
		["mountain", Vector2(b.end.x, mid.y), Vector3(b.end.x + 1500, 120, mid.y - 200)],
		["forest", Vector2(b.end.x, b.end.y), Vector3(b.end.x + 500, 40, b.end.y + 420)],
		["lake", Vector2(mid.x, b.end.y), Vector3(mid.x + 60, 0, b.end.y + 900)],
		["canyon", Vector2(b.position.x, mid.y), Vector3(b.position.x - 500, 0, mid.y - 260)],
		# At the invisible wall.
		["woods", b.end + Vector2(20, 20), Vector3(b.end.x + 220, 12, b.end.y + 60)],
		["beach", Vector2(-300, -905), Vector3(-900, -16, -1060)],
	])
	return out


func _run() -> void:
	for k in 60:
		await process_frame
	if OS.get_environment("SKY") != "":
		drive.set_lighting(OS.get_environment("SKY").to_int())
	drive.line_view.visible = false
	Engine.max_fps = 0  # the phone tier caps it again while loading
	drive.camera.process_mode = Node.PROCESS_MODE_DISABLED
	drive.camera.fov = 68
	var view := drive.view_3d()
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	print("BENCH %s %s %s view %s" % [RenderingServer.get_current_rendering_method(), Graphics.tier, "light" if Graphics.mobile() else "full", view.size])
	var only := OS.get_environment("ONLY").split(",", false)
	var frames := maxi(OS.get_environment("FRAMES").to_int(), 400)
	for s: Array in _spots():
		if not only.is_empty() and s[0] not in only:
			continue
		await _measure(s, view, frames)
	quit()


func _measure(s: Array, view: Viewport, frames: int) -> void:
	var at: Vector2 = s[1]
	var y := drive.track.surface_height(at.x, at.y)
	var car := Vector3(at.x, y + 0.7, at.y)
	var ahead: Vector3 = ((s[2] as Vector3) - car) * Vector3(1, 0, 1)
	drive.car.reset_to(Transform3D(Basis.looking_at(ahead, Vector3.UP), car))
	drive.car.hold = true
	drive.camera.look_at_from_position(car - ahead.normalized() * 6.5 + Vector3.UP * 1.5, s[2])
	drive.camera.reset_physics_interpolation()
	for k in 60:
		await process_frame
	var frame := PackedFloat32Array()
	var gpu := PackedFloat32Array()
	var cpu := PackedFloat32Array()
	last = Time.get_ticks_usec()
	for k in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		frame.append((now - last) / 1000.0)
		last = now
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid()))
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu())
	print("SPOT %s frame %s gpu %s cpu %s draws %d tris %d" % [s[0], _stats(frame), _stats(gpu), _stats(cpu),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	if OS.get_environment("SHOTS") == "1":
		await RenderingServer.frame_post_draw
		get_root().get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("OUT"), s[0]])


## Median and the slowest 1%, in milliseconds.
func _stats(v: PackedFloat32Array) -> String:
	v.sort()
	return "%.3f/%.3f" % [v[v.size() / 2], v[int(v.size() * 0.99)]]
