extends "res://tests/venue_shots.gd"
## OUT=/path VENUE=L ONLY=truck PHONE_RACER_PORT=0 godot --path game \
##   --script res://tests/truck_shots.gd


func _spots() -> Array:
	var item := _item("paddock")
	assert(not item.is_empty(), "truck_shots needs a paddock")
	if OS.get_environment("TRUCK_LOD") != "":
		var level := clampi(OS.get_environment("TRUCK_LOD").to_int(), 0, 2)
		var meshes := FurnitureCatalog.asset(item[0]).values()
		var mesh := FurnitureCatalog.lod(item[0], level)
		FurnitureMaterials.fix_mesh(mesh)
		for node: MultiMeshInstance3D in drive.track.furniture._visual_root.find_children("*", "MultiMeshInstance3D", true, false):
			if meshes.has(node.multimesh.mesh):
				node.multimesh.mesh = mesh
	var xf: Transform3D = (item[2] as Transform3D).orthonormalized()
	var x: float = {"L": 8.0, "M": 6.0, "S": 5.0}.get(venue, 8.0)
	var spots := []
	for view: Array in [
		["truck_front", Vector3(22.5, 3.0, -45.8), Vector3(14.0, 2.0, -40.8), 48.0],
		["truck_cab", Vector3(20.4, 1.8, -44.2), Vector3(15.0, 2.05, -40.8), 43.0],
		["truck_side", Vector3(12.0, 3.2, -55.0), Vector3(8.1, 2.0, -40.8), 58.0],
		["truck_rear", Vector3(-6.0, 2.7, -45.5), Vector3(3.0, 1.9, -40.8), 48.0],
		["truck_yard", Vector3(29.0, 5.0, -47.0), Vector3(5.0, 2.2, -41.0), 55.0],
	]:
		spots.append([view[0], xf * (view[1] + Vector3(x, 0, 0)), xf * (view[2] + Vector3(x, 0, 0)), view[3]])
	return spots
