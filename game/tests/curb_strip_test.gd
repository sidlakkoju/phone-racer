extends SceneTree
## A short flat run with a taper and a skirt. Check the signed UVs, offset
## indices and area-weighted normals before tiles duplicate boundary vertices.

var failures := 0


func _initialize() -> void:
	var track := NativeTrack.new()
	track.build(PackedVector2Array(RaceTrack.CONTROL_POINTS), Vector3.ZERO)
	for sign_side: float in [-1.0, 1.0]:
		_check_side(track, sign_side)
	print("curb_strip_test: %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _check_side(track: NativeTrack, sign_side: float) -> void:
	var centres := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -1), Vector3(0, 0, -2)])
	var sides := PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	var rows := PackedFloat64Array([0, 8, 0, 1, 8.5, 1, 2, 9, 0.5])
	var profile := PackedFloat64Array([0, 6.5, 0, 1, 7.9, 0.03, 1, 7.9, 0.03])
	var strip := track.curb_strip(centres, sides, rows, profile, sign_side * 2, 0.012, 0.08, 17)
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var heights := [[0.002, 0.002, -0.068], [0.012, 0.042, -0.068], [0.007, 0.022, -0.068]]
	for i in 3:
		for c in 3:
			verts.append(Vector3(sign_side * (6.5 if c == 0 else 7.9), heights[i][c], -i))
			uv.append(Vector2(i, 0 if c == 0 else 1))
			uv2.append(Vector2(8.0 + i * 0.5, sign_side * 2))
	var indices := PackedInt32Array()
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for a: int in [0, 1, 3, 4]:
		for tri in [[a, a + 3, a + 1], [a + 1, a + 3, a + 4]]:
			if sign_side < 0:
				tri = [tri[0], tri[2], tri[1]]
			var face := (verts[tri[1]] - verts[tri[0]]).cross(verts[tri[2]] - verts[tri[0]])
			for v: int in tri:
				normals[v] += face
				indices.append(17 + v)
	for i in normals.size():
		normals[i] = normals[i].normalized()
		if normals[i].y < -0.2:
			normals[i] = -normals[i]
	var expected := [verts, normals, uv, uv2, indices]
	for i in expected.size():
		if strip.size() != expected.size() or strip[i] != expected[i]:
			print("FAIL side %d array %d" % [sign_side, i])
			failures += 1
