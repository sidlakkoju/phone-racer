extends SceneTree

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _lamps(width: float, mesh := ArrayMesh.new()) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-width, 1, 0), Vector3(width, 1, 0), Vector3.ZERO])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Each car gets its own scene, even when all the lamps use one mesh.
func _points(mesh: Mesh, offset := Vector3.ZERO, extra: Mesh = null) -> Array[Vector3]:
	var car := Car.new()
	var model := CarModel.new()
	car.add_child(model)
	model.position = offset
	model.scene = Node3D.new()
	model.add_child(model.scene)
	for source in [mesh, extra]:
		if source != null:
			var lamp := MeshInstance3D.new()
			lamp.name = "light_head%d" % model.scene.get_child_count()
			lamp.mesh = source
			model.scene.add_child(lamp)
	var points := CarLights._lamp_points(model, "light_head", car, 0.0, -1.0, 0.55)
	car.free()
	return points


func _initialize() -> void:
	var mesh := _lamps(1.0)
	var first := _points(mesh)
	_check(first == [Vector3(-1, 1, 0), Vector3(1, 1, 0)], "both upper lamp tips")
	first.clear()
	var second := _points(mesh)
	_check(second == [Vector3(-1, 1, 0), Vector3(1, 1, 0)], "a second car has independent positions")
	_check(_points(mesh, Vector3.UP) == [Vector3(-1, 2, 0), Vector3(1, 2, 0)], "moving a parent moves both lamps")
	var other := _lamps(3.0)
	_check(_points(other, Vector3.UP) == [Vector3(-3, 2, 0), Vector3(3, 2, 0)], "a different model at the same offset")
	_check(_points(other, Vector3.UP, mesh) == [Vector3(-2, 2, 0), Vector3(2, 2, 0)], "a split lamp uses both meshes")
	other.clear_surfaces()
	_lamps(4.0, other)
	_check(_points(other, Vector3.UP) == [Vector3(-4, 2, 0), Vector3(4, 2, 0)], "changed geometry after the first car is gone")
	quit(1 if failures else 0)
