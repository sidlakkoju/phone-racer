extends SceneTree
## Validate the acceleration structure inputs without a RenderingDevice.

const Track := preload("track.gd")
const Groves := preload("res://tools/woodland/groves.gd")

var failures := 0
var triangles := 0
var instances := 0
var by_kind := {}
var leaves := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failures += 1


func _accept(vertices: PackedVector3Array, indices: PackedInt32Array, _base: Color,
		kind: int, poses: Array[Transform3D]) -> void:
	_check(not poses.is_empty(), "Empty ray instance group")
	_check(indices.size() >= 3 and indices.size() % 3 == 0, "Incomplete triangle list")
	for i in indices:
		if i < 0 or i >= vertices.size():
			_check(false, "Ray index outside vertex buffer")
			break
	for v in vertices:
		if not v.is_finite():
			_check(false, "Non-finite ray geometry")
			break
	for pose in poses:
		if not pose.is_finite() or is_zero_approx(pose.basis.determinant()):
			_check(false, "Invalid instance transform")
			break
	triangles += (indices.size() / 3) * poses.size()
	instances += poses.size()
	by_kind[kind] = by_kind.get(kind, 0) + poses.size()


func _branches(v: PackedVector3Array, idx: PackedInt32Array, _base: Color,
		kind: int, _poses: Array[Transform3D], uv := PackedVector2Array()) -> void:
	if kind != Track.FOLIAGE:
		_check(uv.is_empty(), "Bark should be opaque")
		return
	leaves += 1
	_check(idx.size() >= 3 and idx.size() % 3 == 0, "Missing branch triangles")
	_check(v.size() == uv.size(), "Alpha-tested leaves need one UV per vertex")
	for i in idx:
		if i < 0 or i >= uv.size() or not uv[i].is_finite():
			_check(false, "Invalid ray query leaf UV")
			return


func _run() -> void:
	var drive := DriveScene.new()
	drive.track = RaceTrack.new()
	drive.track.track_id = "circuit"
	root.add_child(drive.track)
	var scene := Track.new()
	scene.collect(drive, _accept)
	for kind in [Track.DIFFUSE, Track.GROUND, Track.METAL, Track.LIGHT]:
		_check(by_kind.has(kind), "Missing track material %d" % kind)

	# The headless renderer discards MultiMesh placements. Pass the same
	# generated transforms directly to the canopy builder.
	var grove := Groves.new()
	grove.rng.seed = 15763
	var meshes := [grove._deciduous(false), grove._deciduous(true), grove._spruce()]
	var cells := {}
	var roots := grove._layout(drive.track.furniture, cells)
	for kind in meshes.size():
		var poses: Array[Transform3D] = []
		for tile: Vector3i in cells:
			if tile.y == kind:
				poses.append_array(cells[tile])
		scene._crown(meshes[kind], poses, _accept)
	_check(by_kind.get(Track.FOLIAGE, 0) == roots.size(), "Missing or duplicated tree crowns")
	_check(instances < 12000 and triangles < 2000000, "Stock track ray geometry exceeds budget")
	print("Static circuit instances ", instances, " expanded triangles ", triangles)

	scene.trace_leaves = true
	for mesh in meshes:
		var poses: Array[Transform3D] = [Transform3D.IDENTITY]
		scene._crown(mesh, poses, _branches)
	_check(leaves == meshes.size(), "All tree species have ray-traced leaves")
	var fence := FurnitureCatalog.lod("concrete_fence", 1)
	var solid := 0
	for i in fence.get_surface_count():
		if fence.surface_get_material(i).resource_name != "env_fence":
			solid += fence.surface_get_array_index_len(i) / 3
	var before := triangles
	scene._asset(fence, [Transform3D.IDENTITY], _accept)
	_check(solid > 0 and triangles - before == solid, "Fence must retain uprights and omit netting")
	grove.layer.free()
	drive.track.free()
	drive.free()
	print("Track ray geometry failures ", failures)
	quit(1 if failures else 0)
