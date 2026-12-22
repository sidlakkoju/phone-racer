class_name RunBend
extends RefCounted

## Bends a straight kit module between two joint frames.
##
## A module that tiles along a run (a parapet, a deck slab, a tunnel ring) is modelled
## straight. Placing each one with its own rigid transform leaves a wedge open between
## neighbours on the outside of every bend and makes them overlap on the inside, and a
## change of bank or grade opens a step. Here a run is a list of joint frames instead,
## one per joint, and neighbours share the frame between them: the module's start
## section is drawn in frame `a`, its end section in frame `b`, and everything between
## is interpolated. Both faces of every joint then meet exactly, whatever the curve,
## crest or bank, because both modules put the same section in the same frame.
##
## A frame's origin is the joint on the run's reference line. Its basis maps the
## module's cross-section; the column along the run is not used for positions.

## Run axes: the module runs along +X (walls, parapets, decks, barriers) or along -Z
## (tunnel linings, whose X spans the road).
enum { ALONG_X, ALONG_NEG_Z }

static var _sources := {}


## Where the module-space point `v` of a module `length` long ends up.
static func point(v: Vector3, a: Transform3D, b: Transform3D, axis: int, length: float) -> Vector3:
	var u := v.x / length
	var c := Vector3(0.0, v.y, v.z)
	if axis == ALONG_NEG_Z:
		u = -v.z / length
		c = Vector3(v.x, v.y, 0.0)
	return (a * c).lerp(b * c, u)


## The matrix that carries module-space directions at `v` to world space.
static func jacobian(v: Vector3, a: Transform3D, b: Transform3D, axis: int, length: float) -> Basis:
	if axis == ALONG_NEG_Z:
		var u := -v.z / length
		var c := Vector3(v.x, v.y, 0.0)
		return Basis(a.basis.x.lerp(b.basis.x, u), a.basis.y.lerp(b.basis.y, u), (a * c - b * c) / length)
	var u := v.x / length
	var c := Vector3(0.0, v.y, v.z)
	return Basis((b * c - a * c) / length, a.basis.y.lerp(b.basis.y, u), a.basis.z.lerp(b.basis.z, u))


## The rigid placement the bend replaces: frame `a` carried along the chord.
static func rigid_end(a: Transform3D, b: Transform3D) -> Transform3D:
	return Transform3D(a.basis, b.origin)


## A joint frame for a run piece along +X: `face` is the horizontal direction the front
## face looks in (it may be longer than 1 at a mitre), `up` the direction of the
## module's height.
static func frame(origin: Vector3, along: Vector3, face: Vector3, up := Vector3.UP) -> Transform3D:
	return Transform3D(Basis(along, up, face), origin)


## Mitred joint frames along a polyline whose front face is on the right of the
## direction of travel. Each frame's face direction bisects the two segments it joins
## and is lengthened so the run keeps its thickness through the corner.
static func mitred(pts: Array[Vector3]) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var count := pts.size()
	var normals: Array[Vector3] = []
	var dirs: Array[Vector3] = []
	for i in count - 1:
		var d := Vector3(pts[i + 1].x - pts[i].x, 0.0, pts[i + 1].z - pts[i].z).normalized()
		dirs.append(d)
		normals.append(d.cross(Vector3.UP))
	for i in count:
		var n0 := normals[maxi(i - 1, 0)]
		var n1 := normals[mini(i, count - 2)]
		var d := (dirs[maxi(i - 1, 0)] + dirs[mini(i, count - 2)]).normalized()
		var k := 1.0 + n0.dot(n1)
		# Past about 130 degrees a mitre would run away; such a corner needs a post.
		var face := (n0 + n1) / k if k > 0.3 else n1
		out.append(frame(pts[i], d, face))
	return out


## The mesh arrays of `mesh`, read once.
static func source(mesh: Mesh) -> Array:
	var key := mesh.get_instance_id()
	if not _sources.has(key):
		var surfaces := []
		for s in mesh.get_surface_count():
			surfaces.append([mesh.surface_get_arrays(s), mesh.surface_get_material(s)])
		_sources[key] = surfaces
	return _sources[key]


## One mesh holding `mesh` bent into every piece ([a, b] frames), relative to `origin`.
## An optional pair of Vector2s on each piece is interpolated into UV2.
static func bake(mesh: Mesh, pieces: Array, axis: int, length: float, origin: Vector3) -> ArrayMesh:
	var out := ArrayMesh.new()
	for surface: Array in source(mesh):
		var src: Array = surface[0]
		var sv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var sn = src[Mesh.ARRAY_NORMAL]
		var st = src[Mesh.ARRAY_TANGENT]
		var si = src[Mesh.ARRAY_INDEX]
		var vc := sv.size()
		var total := vc * pieces.size()
		var verts := PackedVector3Array()
		verts.resize(total)
		var levels := PackedVector2Array()
		if pieces[0].size() == 4:
			levels.resize(total)
		var normals := PackedVector3Array()
		var tangents := PackedFloat32Array()
		if sn != null:
			normals.resize(total)
		if st != null:
			tangents.resize(total * 4)
		var indices := PackedInt32Array()
		if si != null:
			indices.resize((si as PackedInt32Array).size() * pieces.size())
		for p in pieces.size():
			var a: Transform3D = pieces[p][0]
			var b: Transform3D = pieces[p][1]
			a.origin -= origin
			b.origin -= origin
			var base := p * vc
			for i in vc:
				var v := sv[i]
				verts[base + i] = point(v, a, b, axis, length)
				if not levels.is_empty():
					var along := v.x if axis == ALONG_X else -v.z
					levels[base + i] = (pieces[p][2] as Vector2).lerp(pieces[p][3], along / length)
				if sn != null or st != null:
					var j := jacobian(v, a, b, axis, length)
					if sn != null:
						normals[base + i] = (j.inverse().transposed() * (sn as PackedVector3Array)[i]).normalized()
					if st != null:
						var t4 := st as PackedFloat32Array
						var t := (j * Vector3(t4[i * 4], t4[i * 4 + 1], t4[i * 4 + 2])).normalized()
						var o := (base + i) * 4
						tangents[o] = t.x
						tangents[o + 1] = t.y
						tangents[o + 2] = t.z
						tangents[o + 3] = t4[i * 4 + 3]
			if si != null:
				var ic := (si as PackedInt32Array).size()
				for i in ic:
					indices[p * ic + i] = (si as PackedInt32Array)[i] + base
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		if sn != null:
			arrays[Mesh.ARRAY_NORMAL] = normals
		if st != null:
			arrays[Mesh.ARRAY_TANGENT] = tangents
		if si != null:
			arrays[Mesh.ARRAY_INDEX] = indices
		for channel: int in [Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			if src[channel] != null:
				var tiled = src[channel].duplicate()
				for p in pieces.size() - 1:
					tiled.append_array(src[channel])
				arrays[channel] = tiled
		if not levels.is_empty():
			arrays[Mesh.ARRAY_TEX_UV2] = levels
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, surface[1])
	return out
