extends SceneTree
## Inspect the transforms before submission. The headless renderer does not
## keep MultiMesh transforms or compile the desktop shaders.

const Groves := preload("groves.gd")


func _initialize() -> void:
	var track := RaceTrack.new()
	track.track_id = "circuit"
	track.prepare()
	track.finish()
	var grove := Groves.new()
	var batches := {}
	var roots := grove._layout(track.furniture, batches)
	var counts := [0, 0, 0, 0]
	var intrusions := 0
	var floating := 0
	for tile: Vector3i in batches:
		var scrub := tile.y == Groves.Kind.SCRUB
		for xf: Transform3D in batches[tile]:
			counts[tile.y] += 1
			var p := xf.origin
			if track.furniture.behind_barriers(p) < (Groves.ROOT_MARGIN if scrub else 6.5):
				intrusions += 1
			if Playground.contains(p, 15.0):
				intrusions += 1
			if p.y > track.surface_height(p.x, p.z):
				floating += 1
	var same := roots == grove._layout(track.furniture, {})
	var ok: bool = same and counts.min() > 0 and intrusions == 0 and floating == 0
	print("Groves by kind %s, %d intrusions, %d floating, reproducible %s" % [counts, intrusions, floating, same])
	# Simulate entering the desktop tier from a lightweight one, where
	# only the uploaded canopy texture remains available.
	Woodland.build(track.furniture)
	var ground := track.surfaces.terrain_material
	var original := ground.get_shader_parameter("canopy_shade") as ImageTexture
	grove.plant(track.furniture, null)
	var basic := grove.horizon.shader
	grove.horizon.set_shader_parameter("rain_sun", Vector3.UP)
	grove.activate(true)
	ok = ok and _check_meshes(grove)
	ok = ok and grove.horizon.shader != basic and grove.horizon.get_shader_parameter("rain_sun") == Vector3.UP
	grove.set_wet(true)
	ok = ok and _check_ranges(grove, batches, roots.size())
	var detailed := ground.get_shader_parameter("canopy_shade") as ImageTexture
	ok = ok and detailed != original and grove.layer.visible and grove.horizon.get_shader_parameter("canopy") == Groves.ATLAS
	ok = ok and grove.leaves.get_shader_parameter("wet") == 1.0
	grove.set_wet(false)
	grove.activate(false)
	ok = ok and grove.horizon.shader == basic and grove.horizon.get_shader_parameter("rain_sun") == Vector3.UP
	ok = ok and ground.get_shader_parameter("canopy_shade") == original and not grove.layer.visible
	ok = ok and grove.leaves.get_shader_parameter("wet") == 0.0
	grove.activate(true)
	ok = ok and ground.get_shader_parameter("canopy_shade") == detailed
	print("Placement and graphics changes: ", "PASS" if ok else "FAIL")
	track.free()
	quit(0 if ok else 1)


## Verify both variants of each tree species. RT reads the same alpha tag
## as the leaf shader to separate the solid limbs from canopy clusters.
func _check_meshes(grove: Groves) -> bool:
	var seen := {}
	for node: MultiMeshInstance3D in grove.layer.get_children():
		if node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var mesh := node.multimesh.mesh
		if seen.has(mesh):
			continue
		seen[mesh] = true
		var wood := false
		var foliage := false
		for c: Color in mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
			if c.a < 0.25:
				wood = true
			else:
				foliage = true
				var axis := Vector3(c.r, c.g, c.b) * 2.0 - Vector3.ONE
				if absf(axis.length() - 1.0) > 0.02:
					return false
		if not wood or not foliage:
			return false
	print("Shared tree meshes: ", seen.size())
	return seen.size() == 6


## Exercise the approach side of Godot's range hysteresis. A tile must
## arrive before its nearest plant has any coverage, from every direction.
func _check_ranges(grove: Groves, batches: Dictionary, mature: int) -> bool:
	var crowns := grove.layer.get_node_or_null("DistantCrowns") as MultiMeshInstance3D
	if crowns == null or grove.layer.get_child_count() < batches.size():
		return false
	if crowns.multimesh.instance_count != mature or crowns.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return false
	if crowns.multimesh.mesh.surface_get_material(0) != grove.leaves:
		return false
	var tree: Vector2 = grove.leaves.get_shader_parameter("tree_fade")
	var scrub: Vector2 = grove.leaves.get_shader_parameter("scrub_fade")
	if tree.x >= tree.y or scrub.x >= scrub.y or tree.x <= 160.0:
		return false
	var checked := 0
	for tile: Vector3i in batches:
		var node := grove.layer.get_child(checked) as MultiMeshInstance3D
		var centre := node.multimesh.custom_aabb.get_center()
		var reach := scrub.y if tile.y == Groves.Kind.SCRUB else tree.y
		var cutoff := node.visibility_range_end - node.visibility_range_end_margin
		for pose: Transform3D in batches[tile]:
			if cutoff + 0.001 < reach + centre.distance_to(pose.origin):
				print("Foliage batch %s cuts off before %s finishes fading" % [tile, pose.origin])
				return false
		checked += 1
	print("Foliage ranges: %d batches, %d matching distant crowns" % [checked, mature])
	return checked > 0
