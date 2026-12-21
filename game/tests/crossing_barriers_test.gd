extends SceneTree

## Two successive decks with too little space for ordinary trackside barriers
## between them. A link to the far side of either deck would block a tunnel.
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

	# Check the full asphalt width at car height, following the bank on both levels.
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
	if fixture:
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
				quit(1)
				return
	print("crossing_barriers_test: %d of %d points blocked" % [blocked, track.points.size()])
	quit(1 if blocked else 0)
