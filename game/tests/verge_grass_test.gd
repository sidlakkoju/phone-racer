extends SceneTree
## Validate placement before instancing. The headless renderer does not retain
## MultiMesh transforms, so inspect the batches sent to it instead of reading back.

class GrassProbe extends VergeGrass:
	var track: RaceTrack
	var count := 0
	var misplaced := 0
	var floating := 0

	func _batch(_mesh: Mesh, tiles: Array[Transform3D], warps: Array[Color]) -> void:
		for i in tiles.size():
			var w := warps[i]
			var centre := tiles[i] * (Vector3(0.5, 0.0, 0.5) + 0.25 * Vector3(w.r, w.g, w.b))
			if track.surface_kind(centre, track.nearest(centre, -1)) != RaceTrack.Surface.GRASS:
				misplaced += 1
			# Roots sit 55 mm below the surface height and the terrain 20 mm.
			if centre.y > track.surface_height(centre.x, centre.z) + 0.035:
				floating += 1
			count += 1


func _initialize() -> void:
	var track := RaceTrack.new()
	track.track_id = "circuit"
	track.prepare()
	var f := track.native.surface_coords(TrackSurfaces.FIELD_CELL)
	var size: Vector2i = f[1]
	var data: PackedFloat32Array = f[2]
	var field := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGF, data.to_byte_array())
	var grass := GrassProbe.new()
	grass.track = track
	grass.build(track.surfaces, field, f[0])
	var ok := grass.count > 0 and grass.misplaced == 0 and grass.floating == 0
	print("Verge grass: %d patches, %d misplaced, %d floating" % [grass.count, grass.misplaced, grass.floating])
	grass.free()
	track.free()
	quit(0 if ok else 1)
