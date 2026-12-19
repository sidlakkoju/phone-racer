extends RefCounted

const IDS := ["stock", "apex", "forge"]
const NAMES := ["Stock", "Apex", "Forge"]
const FINISHES := ["Pearl aero", "Graphite / polished lip", "Satin bronze"]

static var _sets := {}


static func fit(car: Car) -> void:
	var style := car.roadster_rims
	for w in car.wheels:
		var node := w.spinner.find_child("wheel_*", false, false) as MeshInstance3D
		if node == null:
			continue
		if not node.has_meta("stock_mesh"):
			if style == "stock":
				continue
			node.set_meta("stock_mesh", node.mesh)
			node.set_meta("stock_basis", node.basis)
		var stock := node.get_meta("stock_mesh") as Mesh
		node.basis = node.get_meta("stock_basis")
		var mesh := stock
		if style != "stock":
			if not _sets.has(style):
				_sets[style] = _load_set(style, stock)
			mesh = _sets[style].get_meta("front" if w.front else "rear")
			# The two wheels on each axle share a mesh. Turn the left one
			# outwards without mirroring the lettering on the sidewall.
			if w.left:
				node.rotate_y(PI)
		_swap(node, mesh)
		CarPicker.refresh_mesh(node, car.definition)


## The order of the surfaces changes. Follow overrides such as wet rubber
## by material name, and put the stock finishes back with the stock mesh.
static func _swap(node: MeshInstance3D, mesh: Mesh) -> void:
	var overrides: Dictionary = node.get_meta("wheel_overrides", {})
	for i in node.mesh.get_surface_count():
		var mat := node.get_surface_override_material(i)
		if mat != null:
			overrides[node.mesh.surface_get_material(i).resource_name] = mat
	node.mesh = mesh
	if not overrides.is_empty():
		node.set_meta("wheel_overrides", overrides)
		for i in mesh.get_surface_count():
			node.set_surface_override_material(i, overrides.get(mesh.surface_get_material(i).resource_name))


## The bake contains geometry only for the two tyre surfaces. Share the
## factory materials and textures without depending on GLB subresource IDs.
static func _load_set(style: String, stock: Mesh) -> Resource:
	var parts: Resource = load("res://cars/roadster/rims_%s.res" % style)
	for axle in ["front", "rear"]:
		var mesh := parts.get_meta(axle) as ArrayMesh
		for i in stock.get_surface_count():
			var mat := stock.surface_get_material(i)
			var index := mesh.surface_find_by_name(mat.resource_name)
			if index >= 0:
				mesh.surface_set_material(index, mat)
	return parts
