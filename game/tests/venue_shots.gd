extends SceneTree

const SETTLE_FRAMES := 60
const SHOT_FRAMES := 45
const STAND_GAP := 6.2
const STAND_STAIR := 1.4

var drive: DriveScene
var out_dir := ""
var only := ""
var venue := "M"


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/venues/latest")
	DirAccess.make_dir_recursive_absolute(out_dir)
	only = OS.get_environment("ONLY")
	if OS.get_environment("VENUE") != "":
		venue = OS.get_environment("VENUE")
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


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir + "/" + name + ".png")
	print("shot %s %dx%d" % [name, img.get_width(), img.get_height()])


func _go() -> void:
	await _wait(SETTLE_FRAMES)
	drive.hud.visible = false
	drive.get_node("UI").visible = false
	drive.pairing.modulate = Color(1, 1, 1, 0)
	drive.line_view.visible = false
	if drive.track.furniture == null or drive.track.furniture.pad.size() < 10:
		push_error("venue_shots: this track has no pit lane")
		quit(1)
		return
	if venue != "L":
		await _swap()
	await _wait(10)
	var presets := [0, 1, 2]
	if OS.get_environment("PRESETS") != "":
		presets = Array(OS.get_environment("PRESETS").split(",", false)).map(func(v: String) -> int: return v.to_int())
	for preset: int in presets:
		var prefix: String = venue.to_lower() + "_" + ["sunny_", "golden_", "night_"][preset]
		drive.set_lighting(preset)
		for spot: Array in _spots():
			var name: String = prefix + spot[0]
			if only != "" and not name.contains(only):
				continue
			await _free_shot(name, spot[1], spot[2], spot[3])
		if venue != "XL" and (only == "" or (prefix + "garage").contains(only)):
			await _garage_shots(prefix)
	quit()


func _item(kind: String) -> Array:
	for it: Array in drive.track.furniture.items:
		if FurnitureCatalog.kind(it[3]) == kind:
			return it
	return []


func _wall_centre(f: TrackFurniture, length: float) -> float:
	var ps := int(f.pit_side)
	var c := f._pit_centre()
	var wh := length * 0.5
	var edge := -(c - wh) if ps < 0 else c + wh
	var shift := roundf(edge / FurnitureCatalog.PIT_WALL_PITCH) * FurnitureCatalog.PIT_WALL_PITCH - edge
	if edge < 0.0 or edge > length:
		shift = 0.0
	return c - shift if ps < 0 else c + shift


func _swap() -> void:
	var f := drive.track.furniture
	var size := "L" if venue == "XL" else venue
	var v: Dictionary = FurnitureCatalog.VENUES[size]
	var large: Dictionary = FurnitureCatalog.VENUES["L"]
	var ps := int(f.pit_side)
	var far := -ps
	var c := f._pit_centre()
	var wall: float = f.pad[5]
	var old_pit: Transform3D = (_item("pit_building")[2] as Transform3D).orthonormalized()
	var had_paddock := not _item("paddock").is_empty()
	var stand_name: String = "grandstand_large" if venue == "XL" else v["grandstand"]
	var stand_length: float = FurnitureCatalog.STANDS[stand_name]["length"]
	var stand_half := stand_length * 0.5 + STAND_STAIR
	var centres: Array[float] = [-(STAND_GAP + stand_half)]
	if venue != "XL" and int(v["grandstands"]) > 1:
		centres.append(STAND_GAP + stand_half)
	var kept: Array = []
	for it: Array in f.items:
		var kind := FurnitureCatalog.kind(it[3])
		var drop := kind == "grandstand"
		if size != "L":
			drop = drop or kind in ["pit_building", "pit_wall", "paddock"]
			if kind in ["flag_pole", "floodlight"]:
				var p := old_pit.affine_inverse() * (it[2] as Transform3D).origin
				drop = (p.x < 0.0 or p.x > float(large["building_length"])) and p.z < 0.0 and p.z > -90.0
		if venue == "XL" and kind == "floodlight":
			var i := f.track.nearest((it[2] as Transform3D).origin, -1)
			var fr := f.frame_at(f.s_at[i])
			var s := f.s_rel(i)
			var on_far := ((it[2] as Transform3D).origin - (fr[0] as Vector3)).dot(fr[2] as Vector3) * float(far) > 0.0
			drop = on_far and s < 0.0 and s > centres[0] - stand_half - 3.0
		if not drop:
			kept.append(it)
	f.items = kept
	if size != "L":
		var wl: float = v["pit_wall_length"]
		var wc := _wall_centre(f, wl)
		var old_wc := _wall_centre(f, large["pit_wall_length"])
		var old_wh := float(large["pit_wall_length"]) * 0.5
		var pw := f._prop_span(wc - wl * 0.5, wc + wl * 0.5, ps, wall)
		pw = f._seat(pw, Vector3(wl, 0.0, 2.5), 0.03)
		f._add(v["pit_wall"], "stand", pw, v["pit_wall"], false)
		f._wall_segment(old_wc - old_wh, wc - wl * 0.5, ps, wall)
		f._wall_segment(wc + wl * 0.5, old_wc + old_wh, ps, wall)
		var half := float(v["building_length"]) * 0.5
		var pb := f._prop_span(c - half, c + half, ps, f.pad[7])
		pb = f._seat(pb, Vector3(half * 2.0, 0.0, FurnitureCatalog.PIT_DEPTH), 0.05)
		f._add(v["pit_building"], "building", pb, v["pit_building"], false)
		if had_paddock:
			for k in 3:
				f._flag(pb * Vector3(1.5 + k * 3.0, 0.0, -(FurnitureCatalog.PIT_DEPTH + 14.5)))
			f._add(v["paddock"], "stand", pb * Transform3D(Basis(), Vector3(0.0, 0.0, -FurnitureCatalog.PIT_DEPTH)), v["paddock"], false)
		for k in 3:
			var fr := f.frame_at(c + half + (TrackFurniture.PADDOCK_RETURN if had_paddock else 0.0) + 5.0 + k * 5.5)
			f._flag(fr[0] + (fr[2] as Vector3) * float(ps) * (float(f.pad[7]) + 2.5))
		for s: float in [c - half - 2.0, c + half + 2.0]:
			var fr := f.frame_at(s)
			f._tower(fr[0] + (fr[2] as Vector3) * float(ps) * (float(f.pad[8]) + 8.0), -(fr[2] as Vector3) * float(ps))
	var lo := minf(-46.0, centres[0] - stand_half)
	var stand_front := 0.0
	var k0 := f.index_at(lo)
	for k in posmod(f.index_at(46.0) - k0, f.n) + 1:
		stand_front = maxf(stand_front, f._barrier_back(k0 + k, far))
	stand_front += TrackFurniture.WALK
	for centre in centres:
		var st := f._prop_span(centre - stand_half, centre + stand_half, far, stand_front)
		st.origin += st.basis.x * STAND_STAIR
		st = f._seat(st, Vector3(stand_length, 0.0, FurnitureCatalog.STAND_DEPTH), 0.05)
		f._add(stand_name, "stand", st, stand_name, false)
	if venue == "XL":
		var fr := f.frame_at(centres[0] - stand_half - 6.0)
		f._tower(fr[0] + (fr[2] as Vector3) * float(far) * (stand_front + FurnitureCatalog.STAND_DEPTH + 3.0), -(fr[2] as Vector3) * float(far))
	f._body.queue_free()
	if f.garages != null:
		f.garages.queue_free()
		f.garages = null
	f._visual_root.queue_free()
	f.start_lights.clear()
	f.panel_spills.clear()
	f.lit_count = -1
	if f._lights != null:
		f._lights.queue_free()
		f._lights = null
	await process_frame
	f._build_collision()
	f._build_garages()
	f._visual_root = Node3D.new()
	f._visual_root.name = "Visuals"
	f.add_child(f._visual_root)
	f._render(f.items, f._visual_root)
	if f.garages != null:
		f.garages.drive = drive
		if drive.track.surfaces != null:
			drive.track.surfaces.set_pit_boxes(f.garages)
	print("venue %s: %d garages, stand front %.1f m, straight %.0f..%.0f m" % [venue, f.garages.count if f.garages != null else 0, stand_front, f.straight_from, f.straight_to])


func _spots() -> Array:
	var spots := []
	var size := "L" if venue == "XL" else venue
	var v: Dictionary = FurnitureCatalog.VENUES[size]
	var b: float = v["building_length"]
	var w: float = v["pit_wall_length"]
	var stand: Array = _item("grandstand")
	var g: float = FurnitureCatalog.STANDS[stand[3]]["length"] if not stand.is_empty() else 40.0
	if venue != "XL":
		var top: float = {"S": 7.0, "M": 9.5, "L": 12.0}[size]
		_add(spots, "pit_track", "pit_building", Vector3(-0.19 * b, 2.0, 27.0), Vector3(0.4 * b, 6.0, 0.0), 50.0)
		_add(spots, "pit_lane", "pit_building", Vector3(-8.0, 1.7, 8.0), Vector3(minf(40.0, 0.5 * b), 5.0, -2.0), 60.0)
		_add(spots, "pit_upper", "pit_building", Vector3(0.22 * b, 7.4, 6.0), Vector3(0.6 * b, 5.0, -5.0), 60.0)
		_add(spots, "race_control", "pit_building", Vector3(b + 16.0, 1.7, 15.0), Vector3(b - 4.0, top, -6.0), 55.0)
		_add(spots, "pit_rear", "pit_building", Vector3(0.2 * b, 1.7, -27.0), Vector3(0.45 * b, 5.0, -12.5), 60.0)
		_add(spots, "overview", "pit_building", Vector3(-0.42 * b, 14.0 + 0.26 * b, 20.0 + 0.42 * b), Vector3(0.5 * b, 2.0, -18.0), 60.0)
		_add(spots, "paddock", "paddock", Vector3(-12.0, 12.0, -6.0), Vector3(0.45 * b, 3.0, -18.0), 65.0)
		_add(spots, "paddock_lane", "paddock", Vector3(6.0, 1.7, -11.0), Vector3(0.55 * b, 4.0, -14.0), 65.0)
		_add(spots, "paddock_overview", "paddock", Vector3(0.5 * b, 30.0 + 0.17 * b, -(66.0 + 0.22 * b)), Vector3(0.5 * b, 0.0, -18.0), 55.0)
		_add(spots, "hospitality", "paddock", Vector3(0.3 * b, 1.7, -7.0), Vector3(0.42 * b, 4.5, -24.0), 62.0)
		_add(spots, "pit_wall", "pit_wall", Vector3(0.16 * w, 1.7, -7.5), Vector3(0.16 * w + 13.0, 1.5, -1.2), 55.0)
		_add(spots, "pit_wall_track", "pit_wall", Vector3(0.1 * w, 1.4, 5.5), Vector3(0.1 * w + 28.0, 2.0, 0.0), 55.0)
	_add(spots, "stand_front", "grandstand", Vector3(-12.0, 1.6, 14.0), Vector3(0.5 * g, 8.0, -8.0), 60.0)
	_add(spots, "stand_wide", "grandstand", Vector3(0.35 * g, 2.6, 19.0 + 0.12 * g), Vector3(0.55 * g, 7.5, -4.0), 75.0)
	_add(spots, "stand_seats", "grandstand", Vector3(6.0, 7.2, -1.5), Vector3(18.0, 5.0, -8.0), 60.0)
	_add(spots, "stand_top", "grandstand", Vector3(0.2 * g, 10.9, -12.6), Vector3(0.7 * g, 9.6, -16.0), 70.0)
	_add(spots, "stand_rear", "grandstand", Vector3(-10.0, 5.0, -44.0), Vector3(0.55 * g, 7.0, -14.0), 60.0)
	_add(spots, "stand_end", "grandstand", Vector3(-16.0, 9.0, 4.0), Vector3(0.3 * g, 8.5, -10.0), 60.0)
	return spots


func _add(spots: Array, name: String, kind: String, pos: Vector3, look: Vector3, fov: float) -> void:
	var it := _item(kind)
	if it.is_empty():
		return
	var xf := (it[2] as Transform3D).orthonormalized()
	var p := xf * pos
	p.y = maxf(p.y, drive.track.furniture.ground(PackedVector2Array([Vector2(p.x, p.z)]))[0] + 1.6)
	spots.append([name, p, xf * look, fov])


func _free_shot(name: String, pos: Vector3, look: Vector3, fov: float) -> void:
	drive.camera.set_mode(ChaseCamera.CHASE)
	var k := drive.track.points.size() - 30
	var tan: Vector3 = drive.track.tangents[k]
	var p: Vector3 = drive.track.points[k]
	drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, drive.track.surface_height(p.x, p.z) + 0.7, p.z)))
	drive.car.hold = true
	drive.car.visible = false
	var cam := Camera3D.new()
	drive.add_child(cam)
	cam.position = pos
	cam.look_at(look, Vector3.UP)
	cam.fov = fov
	cam.far = 6000
	cam.make_current()
	await _wait(SHOT_FRAMES)
	await _shot(name)
	drive.camera.make_current()
	drive.car.visible = true
	cam.queue_free()


func _garage_shots(prefix: String) -> void:
	var g := drive.track.furniture.garages
	if g == null:
		return
	var bay := mini(5, g.count - 2)
	var cx := (bay + 0.5) * g.pitch
	for spot: Array in [
		["garage_closeup", -6.5, Vector3(cx - 9.0, 1.5, 11.0), Vector3(cx + 1.0, 1.7, -3.0), 55.0],
		["garage_interior", 4.6, Vector3(cx + 1.8, 1.7, 3.8), Vector3(cx - 0.4, 1.0, -6.0), 60.0],
	]:
		var xf := g.bay(bay, spot[1], float(spot[1]) < 0.0)
		xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
		drive.camera.set_mode(ChaseCamera.CHASE)
		drive.car.reset_to(xf)
		drive.car.hold = true
		drive.car.visible = true
		var cam := Camera3D.new()
		drive.add_child(cam)
		cam.position = g.building * (spot[2] as Vector3)
		cam.look_at(g.building * (spot[3] as Vector3), Vector3.UP)
		cam.fov = spot[4]
		cam.far = 6000
		cam.make_current()
		await _wait(170)
		await _shot(prefix + spot[0])
		drive.camera.make_current()
		cam.queue_free()
