extends SceneTree
## Windowed benchmark from pressing Save track on the drawing screen to successfully
## clicking Next on the fully built track. Use a fresh user data directory to include
## the line cache write, e.g. on Linux:
##   PHONE_RACER_PORT=0 XDG_DATA_HOME=$(mktemp -d) godot --path game --script res://tests/new_track_bench.gd


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TRACKS_DIR", "user://bench_tracks_%d" % OS.get_process_id())
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	root.add_child(drive)
	_run()


func _run() -> void:
	for i in 40:
		await process_frame
	for case in ["short", "eight", "long", "trefoil"]:
		var drive := DriveScene.current
		drive.menu.set_screen("track")
		drive.menu_ui.open_draw()
		for i in 10:
			await process_frame
		var sketch := drive.track_sketch
		sketch.set_length(0 if case == "short" else (1 if case == "eight" else 2))
		for i in 240:
			var t := TAU * i / 240.0
			var p := Vector2(380 * cos(t), 190 * sin(t) + 30 * sin(3 * t))
			if case == "eight":
				p = Vector2(400 * sin(t), 300 * sin(t) * cos(t))
			elif case == "trefoil":
				p = 100 * Vector2(sin(t) + 2 * sin(2 * t), cos(t) - 2 * cos(2 * t))
			sketch.stroke.append(sketch.canvas().get_center() + p)
		sketch.clean()
		await process_frame
		if not sketch.result.get("ok", false):
			push_error(sketch.message)
			quit(1)
			return
		# Never measure a cache hit or delete someone else's saved line.
		var path := "%s/%s.tres" % [RacingLine.USER_CACHE_DIR, str(sketch.result.layout_hash)]
		OS.set_environment("LINE_FILE", UserTracks.dir() + "/uncached.tres" if FileAccess.file_exists(path) else "")
		var start := Time.get_ticks_msec()
		if not _click(sketch, "save") or not UserTracks.is_user_id(drive.menu.track_id()) or drive.menu.screen != "track":
			push_error("Could not save " + case)
			quit(1)
			return
		var id := drive.menu.track_id()
		while Time.get_ticks_msec() - start < 90000:
			await process_frame
			var fresh := DriveScene.current
			if fresh == null or fresh == drive or fresh.cover != null or fresh.menu.rebuild_pending():
				continue
			if fresh.menu_ui.visible and fresh.built_track_id() == id and _click(fresh.menu_ui, "next"):
				break
		await process_frame
		var elapsed := Time.get_ticks_msec() - start
		var ready := DriveScene.current
		if ready == null or ready.menu.screen != "mode" or ready.built_track_id() != id or ready.menu.needs_rebuild():
			push_error("Could not proceed on " + case)
			quit(1)
			return
		print("BENCH %s Save to mode %d ms, line hash %d" % [case, elapsed, hash(ready.race.line.line_d)])
		UserTracks.remove(id)
		for i in 40:
			await process_frame
	DriveScene.current.queue_free()
	await process_frame
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(UserTracks.dir()))
	quit()


func _click(control: MenuDraw, key: String) -> bool:
	for hit: Array in control._hits:
		if hit[2] == key:
			for pressed in [true, false]:
				var event := InputEventMouseButton.new()
				event.button_index = MOUSE_BUTTON_LEFT
				event.position = control.get_global_transform_with_canvas() * (hit[0] as Rect2).get_center()
				event.pressed = pressed
				root.push_input(event, true)
			return true
	return false
