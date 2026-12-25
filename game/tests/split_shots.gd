extends SceneTree
## Split-screen race pictures with 2 to 4 cars driving themselves, and the frame time of each.
##   SIZE=2560x1440 OUT=$PWD/logs/shots tools/heavy.py --gb 6 tools/capture.sh res://tests/split_shots.gd
## PLAYERS=1,2,4 picks the counts, DRIVE=0 skips the race for the grid, LIGHTING the sky.

const SECONDS := 9.0

var drive: DriveScene
var out := OS.get_environment("OUT")


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _run() -> void:
	await _wait(2.0)
	drive.race.settings.opponents = 5.0
	drive.race.settings.laps = 3.0
	if OS.get_environment("LIGHTING").is_valid_int():
		drive.set_lighting(OS.get_environment("LIGHTING").to_int())
	SplitDebug.bots = true
	var tag := "%dx%d_%s" % [root.size.x, root.size.y, Graphics.tier_name(Graphics.tier_index())]
	var counts := OS.get_environment("PLAYERS") if OS.get_environment("PLAYERS") != "" else "2,3,4"
	for n in counts.split_floats(","):
		SplitDebug.players = int(n)
		drive.goto("race")
		await _wait(1.0)
		if n == 2.0:
			await _save("%s_%dp_grid" % [tag, n])
		await _wait(SECONDS)
		var times := await _measure(3.0)
		var total := 0.0
		for t in times:
			total += t
		print("FRAME %s %d players: mean %.2f ms, p99 %.2f ms, %d draws" % [tag, n, total / times.size(), times[int(times.size() * 0.99)], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		await _save("%s_%dp" % [tag, n])
	quit()


func _measure(seconds: float) -> PackedFloat32Array:
	var out_ms := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	var end := last + int(seconds * 1e6)
	while last < end:
		await process_frame
		var now := Time.get_ticks_usec()
		out_ms.append((now - last) / 1000.0)
		last = now
	out_ms.sort()
	return out_ms


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
