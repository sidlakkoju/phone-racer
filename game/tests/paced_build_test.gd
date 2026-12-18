extends SceneTree
## Rebuilds the circuit and a drawn figure-eight (with a bridge) the way the game does,
## on a worker thread and then paced on the main thread as the web build does
## (PHONE_RACER_PACED=1), and checks both give the same track: every mesh, MultiMesh,
## collision shape and transform under RaceTrack, and the racing line. It prints the
## hashes, so a run on another branch can be compared with this one.
##
##   PHONE_RACER_PORT=0 godot --headless --path . --script res://tests/paced_build_test.gd
##
## Headless skips the furniture and structure visuals; run it in a window to cover them.

const EIGHT_NAME := "Paced test eight"

var failures: PackedStringArray = []
## HASH_DUMP=<dir> writes each build's per-node hashes there, to find what differs.
var _dump := OS.get_environment("HASH_DUMP")
var _lines: PackedStringArray = []
var _paced_available := ResourceLoader.exists("res://scripts/world/build_pacer.gd")


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TRACKS_DIR", "user://paced_build_test_tracks")
	var dir := ProjectSettings.globalize_path("user://paced_build_test_tracks")
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir + "/" + f)
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	get_root().add_child(drive)
	_run()


func _run() -> void:
	await _settle()
	print("HASH startup circuit %s" % _scene_hash(DriveScene.current))
	var circuit := {}
	for mode in _modes():
		circuit[mode] = await _rebuild("circuit", mode)
	_same(circuit, "circuit")
	var rec := UserTracks.create(_eight(), 2400.0, EIGHT_NAME)
	if rec.has("error"):
		failures.append("figure-eight could not be saved: %s" % rec["error"])
	else:
		var id := UserTracks.catalog_id(rec)
		var eight := {}
		for mode in _modes():
			# Solve the line each time rather than load the first run's.
			_drop_line_cache()
			eight[mode] = await _rebuild(id, mode)
		_same(eight, "figure-eight")
	for f in failures:
		print("FAIL  ", f)
	print("RESULT paced build test %s" % ("passed" if failures.is_empty() else "failed"))
	quit(0 if failures.is_empty() else 1)


func _modes() -> Array:
	return ["worker", "paced"] if _paced_available else ["worker"]


func _same(hashes: Dictionary, what: String) -> void:
	if hashes.size() < 2:
		return
	if hashes["worker"] != hashes["paced"]:
		failures.append("%s: the paced build differs from the worker build" % what)
	else:
		print("PASS  %s: paced build matches the worker build" % what)


func _rebuild(id: String, mode: String) -> String:
	OS.set_environment("PHONE_RACER_PACED", "1" if mode == "paced" else "0")
	var old := DriveScene.current
	var t := Time.get_ticks_msec()
	old.rebuild_for_track(id, "track")
	while DriveScene.current == old or DriveScene.current == null:
		await process_frame
	await _settle()
	_lines.clear()
	var h := _scene_hash(DriveScene.current)
	print("HASH %s %s %s (%d ms)" % [id.get_slice(":", 0), mode, h, Time.get_ticks_msec() - t])
	if _dump != "":
		DirAccess.make_dir_recursive_absolute(_dump)
		var f := FileAccess.open("%s/%s_%s.txt" % [_dump, id.get_slice(":", 0), mode], FileAccess.WRITE)
		f.store_string("\n".join(_lines))
	return h


func _settle() -> void:
	for i in 30:
		await process_frame


func _drop_line_cache() -> void:
	var dir := ProjectSettings.globalize_path(RacingLine.USER_CACHE_DIR)
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir + "/" + f)


func _scene_hash(drive: DriveScene) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_hash_node(ctx, drive.track, "")
	var line := drive.race.line
	for arr: Variant in [line.line_d, line.line_kappa, line.line_v, line.line_t, line.wmax_at, line.apexes, line.zone_of, line.lane_d, line.lane_v, line.lane_t, line.lane_ok, line.station_loss, line.lap_time]:
		ctx.update(var_to_bytes(arr))
	return ctx.finish().hex_encode().substr(0, 16)


func _hash_node(ctx: HashingContext, n: Node, path: String) -> void:
	var tag := "%s/%s:%s" % [path, n.name if not String(n.name).begins_with("@") else "", n.get_class()]
	ctx.update(tag.to_utf8_buffer())
	var own: HashingContext
	if _dump != "":
		own = ctx
		ctx = HashingContext.new()
		ctx.start(HashingContext.HASH_MD5)
	if n is Node3D:
		ctx.update(var_to_bytes((n as Node3D).transform))
		ctx.update(var_to_bytes((n as Node3D).visible))
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		_hash_mesh(ctx, (n as MeshInstance3D).mesh)
	if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null:
		var mm := (n as MultiMeshInstance3D).multimesh
		# Tyre marks are drawn while the scene runs; the rest is built once.
		ctx.update(var_to_bytes([mm.instance_count, mm.buffer if not n is TyreMarks else PackedFloat32Array()]))
		if mm.mesh != null:
			ctx.update(("%s:%s" % [mm.mesh.get_class(), mm.mesh.resource_path]).to_utf8_buffer())
	# The paced build splits the terrain's collision into tiles of the same triangles
	# (RaceTrack._add_collision_tiles): hash the triangles, whichever shapes hold them.
	if n is StaticBody3D and n.name == &"TerrainBody":
		var faces := PackedVector3Array()
		for c in n.get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape is ConcavePolygonShape3D:
				faces.append_array(((c as CollisionShape3D).shape as ConcavePolygonShape3D).get_faces())
		ctx.update(var_to_bytes(faces))
		if own != null:
			var d := ctx.finish()
			_lines.append("%s %s" % [tag, d.hex_encode()])
			own.update(d)
		return
	if n is CollisionShape3D and (n as CollisionShape3D).shape != null:
		var shape := (n as CollisionShape3D).shape
		if shape is ConcavePolygonShape3D:
			ctx.update(var_to_bytes((shape as ConcavePolygonShape3D).get_faces()))
		elif shape is BoxShape3D:
			ctx.update(var_to_bytes((shape as BoxShape3D).size))
	if own != null:
		var d := ctx.finish()
		_lines.append("%s %s" % [tag, d.hex_encode()])
		own.update(d)
		ctx = own
	var i := 0
	for c in n.get_children():
		_hash_node(ctx, c, "%s/%d" % [path, i])
		i += 1


func _hash_mesh(ctx: HashingContext, mesh: Mesh) -> void:
	if mesh is ArrayMesh:
		for s in mesh.get_surface_count():
			ctx.update(var_to_bytes(mesh.surface_get_arrays(s)))
	else:
		ctx.update(mesh.get_class().to_utf8_buffer())


func _eight() -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 240:
		var t := TAU * k / 240.0
		out.append(Vector2(sin(t) * 400.0, sin(t) * cos(t) * 300.0))
	return out
