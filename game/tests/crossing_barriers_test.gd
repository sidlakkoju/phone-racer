extends SceneTree

## Two successive decks with too little space for ordinary trackside barriers
## between them. A link to the far side of either deck would block a tunnel.
## Then four roads that share one crossing, plus a separate two-road crossing.
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/crossing_barriers_test.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := OS.get_environment("SKETCH_TRACK") == ""
	if fixture:
		RaceTrack.sketch_stroke = PackedVector2Array([
			Vector2(0, 0), Vector2(400, 0), Vector2(700, 15), Vector2(840, 15),
			Vector2(880, -20), Vector2(860, -100), Vector2(780, -155), Vector2(720, -155),
			Vector2(680, -100), Vector2(640, 40), Vector2(665, 90), Vector2(740, 110),
			Vector2(790, 55), Vector2(780, -10), Vector2(710, -55), Vector2(620, -60),
			Vector2(510, -10), Vector2(410, 90), Vector2(330, 105), Vector2(260, 60),
			Vector2(150, -80), Vector2(65, -100), Vector2(10, -70), Vector2(0, 0),
		])
	var track := RaceTrack.new()
	root.add_child(track)
	await physics_frame
	await physics_frame
	if not track.custom or track.structures == null or track.furniture == null or (fixture and track.crossings.size() < 10):
		push_error("Expected a drawn track with crossings and barriers")
		quit(1)
		return

	if not _road_clear(track, fixture) or not _banks_clear(track):
		quit(1)
		return
	if fixture:
		track.queue_free()
		await physics_frame
		if not await _stack_clear():
			quit(1)
			return
	quit(0)


func _stack_clear() -> bool:
	RaceTrack.sketch_stroke = PackedVector2Array([
		Vector2(0, -320), Vector2(180, -310), Vector2(260, -240), Vector2(290, -110),
		Vector2(260, -20), Vector2(100, -80), Vector2(40, -60), Vector2.ZERO,
		Vector2(-40, 60), Vector2(0, 130), Vector2(90, 100), Vector2(70, 20),
		Vector2.ZERO, Vector2(-90, -30), Vector2(-130, -110), Vector2(-70, -140),
		Vector2(-30, -60), Vector2.ZERO, Vector2(50, 100), Vector2(120, 170),
		Vector2(180, 130), Vector2(170, 10), Vector2(80, 0), Vector2.ZERO,
		Vector2(-60, 45), Vector2(-150, 70), Vector2(-250, 10), Vector2(-300, -140),
		Vector2(-240, -290), Vector2(-120, -340), Vector2(0, -320),
	])
	var track := RaceTrack.new()
	root.add_child(track)
	await physics_frame
	await physics_frame
	var pairs := 0
	for k in range(2, track.crossings.size(), 5):
		if int(track.crossings[k]) == TrackStructures.FLYOVER:
			pairs += 1
	if pairs != 6 or track.crossings.size() != 35 or track.structures == null:
		push_error("Expected six pairs in a stack and one isolated crossing")
		return false
	var decks := 0
	for run in track.structures.runs:
		if run.name == "deck":
			decks += 1
	if decks != 4 or track.structures.covers.size() != 7:
		push_error("Expected three shared flyovers, one separate deck and sound under each crossing")
		return false
	return _road_clear(track, false) and _banks_clear(track, true)


## Headless builds omit the forest. Exercise the same placement used by
## both renderers and check each road, including decks above the plants.
func _banks_clear(track: RaceTrack, stacked := false) -> bool:
	var area := track.bounds.grow(Woodland.BORDER)
	var shade := Image.create(ceili(area.size.x * 0.5), ceili(area.size.y * 0.5), false, Image.FORMAT_RGBA8)
	shade.fill(Color.WHITE)
	var poses := preload("res://scripts/world/flyover_planting.gd").plant(track.furniture, shade)
	var feet := track.structures.footings
	if stacked and (poses.is_empty() or feet.is_empty()):
		push_error("Missing flyover planting or pile caps")
		return false
	Woodland.finish_shade(track.furniture, shade)
	for foot in feet:
		var p := foot.origin
		var px := Vector2i((Vector2(p.x, p.z) - area.position) * 0.5)
		if shade.get_pixelv(px).g < 0.9 or foot.basis.y != Vector3.UP:
			push_error("Unseated flyover pile cap at %s" % p)
			return false
	for xf in poses:
		var p := xf.origin
		for i in track.points.size():
			var q := track.points[i]
			if Vector2(q.x - p.x, q.z - p.z).length_squared() > 10.5 * 10.5:
				continue
			if not track.on_deck(i) or p.y + xf.basis.y.y > q.y - 1.6:
				push_error("Plant at %s reaches the road at station %d" % [p, i])
				return false
	print("crossing banks: %d pile caps, %d plants clear of the road" % [feet.size(), poses.size()])
	return true


func _road_clear(track: RaceTrack, check_link: bool) -> bool:
	# Check the full asphalt width at car height, following the bank on every level.
	var box := BoxShape3D.new()
	box.size = Vector3(2.0 * RaceTrack.HALF_WIDTH, 1.4, RaceTrack.SAMPLE_SPACING + 0.2)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = Car.WALL_LAYER
	var space := track.get_world_3d().direct_space_state
	var blocked := 0
	for i in track.points.size():
		var f := track.tangents[i].normalized()
		var basis := Basis.looking_at(f).rotated(f, -atan(track.bank[i]))
		query.transform = Transform3D(basis, track.points[i] + Vector3.UP * 0.8)
		var hits := space.intersect_shape(query, 1)
		if not hits.is_empty():
			print("Wall on road at point %d, %s (%s)" % [i, track.points[i], hits[0].collider.name])
			blocked += 1
	# Removing both links would clear the tunnels but leave the upper road open.
	if check_link:
		var c := track.crossings
		var mid := int((c[0] + c[5]) * 0.5)
		var side := track.tangents[mid].cross(Vector3.UP).normalized()
		box.size = Vector3(0.5, 0.5, 0.5)
		for sd in [-1, 1]:
			var offset := float(sd) * (TrackStructures.DECK_HALF - TrackStructures.PARAPET_THICK + 0.3)
			var p := track.points[mid] + side * offset + Vector3.UP * (track.bank[mid] * offset + 0.5)
			query.transform = Transform3D(Basis.IDENTITY, p)
			if space.intersect_shape(query, 1).is_empty():
				push_error("Missing barrier between decks at %s" % p)
				return false
	print("crossing_barriers_test: %d of %d points blocked" % [blocked, track.points.size()])
	return blocked == 0
