extends SceneTree
## Split interleaved triangles across positive, negative and exact tile boundaries.
## A shared vertex needs a different local index in each tile. The last triangle
## revisits the first tile in a new partition batch.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var src := []
	src.resize(Mesh.ARRAY_MAX)
	src[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-5, 0, 0), Vector3.ZERO, Vector3(0, 0, 1), Vector3(3, 0, 0), Vector3(0, 0, -3),
	])
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var tangents := PackedFloat32Array()
	for i in 5:
		normals.append(Vector3(i, 1, 0))
		uvs.append(Vector2(i, 0))
		uv2s.append(Vector2(0, i))
		tangents.append_array([i, i + 1, i + 2, -1])
	src[Mesh.ARRAY_NORMAL] = normals
	src[Mesh.ARRAY_TEX_UV] = uvs
	src[Mesh.ARRAY_TEX_UV2] = uv2s
	src[Mesh.ARRAY_TANGENT] = tangents
	var idx := PackedInt32Array([3, 1, 2, 2, 1, 0])
	var repeated := PackedInt32Array()
	for i in 4094:
		idx.append_array([3, 2, 4])
		repeated.append_array([0, 1, 2])
	idx.append_array([1, 3, 2])
	src[Mesh.ARRAY_INDEX] = idx
	var want: Array[Array] = [
		_part(src, [3, 1, 2], [0, 1, 2, 1, 0, 2]),
		_part(src, [2, 1, 0], [0, 1, 2]),
		_part(src, [3, 2, 4], repeated),
	]
	var direct := await MeshTiles.split(src, 1.0)
	var pacer := BuildPacer.new()
	pacer.slice_usec = -1
	var paced := await MeshTiles.split(src, 1.0, pacer)
	src[Mesh.ARRAY_INDEX] = PackedInt32Array()
	var empty := await MeshTiles.split(src, 1.0)
	var ok := direct == want and paced == want and pacer.frames > 0 and empty.is_empty()
	print("Mesh tiles, direct and paced: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _part(src: Array, used: Array, indices: PackedInt32Array) -> Array:
	var part := []
	part.resize(Mesh.ARRAY_MAX)
	part[Mesh.ARRAY_INDEX] = indices
	for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_TANGENT]:
		part[a] = MeshTiles._gather(src[a], PackedInt32Array(used), 4 if a == Mesh.ARRAY_TANGENT else 1)
	return part
