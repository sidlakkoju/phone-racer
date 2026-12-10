class_name MeshTiles
extends RefCounted


## With a pacer (the web build), the work is spread over frames; callers await it.
static func build(name: String, arrays: Array, material: Material, tile: float, pacer: BuildPacer = null) -> Node3D:
	var root := Node3D.new()
	root.name = name
	var parts: Array[Array] = await split(arrays, tile, pacer)
	for i in parts.size():
		if pacer != null and pacer.due():
			await pacer.frame()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[i])
		mesh.surface_set_material(0, material)
		var mi := MeshInstance3D.new()
		mi.name = "%s%d" % [name, i]
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


static func split(arrays: Array, tile: float, pacer: BuildPacer = null) -> Array[Array]:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var tris := idx.size() / 3
	var tri_tile := PackedInt32Array()
	tri_tile.resize(tris)
	var keys := {}
	for t in tris:
		if pacer != null and t & 4095 == 0 and pacer.due():
			await pacer.frame()
		var c := verts[idx[t * 3]] + verts[idx[t * 3 + 1]] + verts[idx[t * 3 + 2]]
		var key := Vector2i(floori(c.x / (3.0 * tile)), floori(c.z / (3.0 * tile)))
		var k: int = keys.get(key, -1)
		if k < 0:
			k = keys.size()
			keys[key] = k
		tri_tile[t] = k
	var counts := PackedInt32Array()
	counts.resize(keys.size() + 1)
	for t in tris:
		counts[tri_tile[t] + 1] += 1
	for i in keys.size():
		counts[i + 1] += counts[i]
	var fill := counts.duplicate()
	var order := PackedInt32Array()
	order.resize(tris)
	for t in tris:
		order[fill[tri_tile[t]]] = t
		fill[tri_tile[t]] += 1
	var remap := PackedInt32Array()
	remap.resize(verts.size())
	remap.fill(-1)
	var out: Array[Array] = []
	for k in keys.size():
		if pacer != null and pacer.due():
			await pacer.frame()
		var used := PackedInt32Array()
		var ti := PackedInt32Array()
		ti.resize((counts[k + 1] - counts[k]) * 3)
		var w := 0
		for o in range(counts[k], counts[k + 1]):
			if pacer != null and o & 4095 == 0 and pacer.due():
				await pacer.frame()
			var t := order[o]
			for j in 3:
				var v := idx[t * 3 + j]
				if remap[v] < 0:
					remap[v] = used.size()
					used.append(v)
				ti[w] = remap[v]
				w += 1
		for v in used:
			remap[v] = -1
		var part := []
		part.resize(Mesh.ARRAY_MAX)
		part[Mesh.ARRAY_INDEX] = ti
		for a in Mesh.ARRAY_MAX:
			if a == Mesh.ARRAY_INDEX or arrays[a] == null:
				continue
			part[a] = _gather(arrays[a], used, 4 if a == Mesh.ARRAY_TANGENT else 1)
			if pacer != null and pacer.due():
				await pacer.frame()
		out.append(part)
	return out


static func _gather(src: Variant, used: PackedInt32Array, stride: int) -> Variant:
	var dst: Variant = src.duplicate()
	dst.resize(used.size() * stride)
	for i in used.size():
		for s in stride:
			dst[i * stride + s] = src[used[i] * stride + s]
	return dst
