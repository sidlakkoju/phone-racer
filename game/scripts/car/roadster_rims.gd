extends RefCounted

const IDS := ["stock", "open", "apex", "disc"]
const NAMES := ["Stock", "Stock Open", "Apex", "Aero Disc"]
const FINISHES := ["White aero inserts", "No aero inserts", "Graphite / polished lip", "Vented carbon"]

static var _sets := {}


## Keep the GLB and its surface overrides intact on the same spinner.
static func prepare(w: Car.Wheel) -> void:
	var fitted := MeshInstance3D.new()
	fitted.name = "FittedWheel"
	fitted.visible = false
	w.spinner.add_child(fitted)


static func active(w: Car.Wheel) -> MeshInstance3D:
	var fitted := w.spinner.get_node_or_null("FittedWheel") as MeshInstance3D
	if fitted != null and fitted.mesh != null:
		return fitted
	return w.spinner.find_child("wheel_*", false, false) as MeshInstance3D


static func fit(car: Car) -> void:
	var style := car.roadster_rims
	for w in car.wheels:
		var stock := w.spinner.find_child("wheel_*", false, false) as MeshInstance3D
		var fitted := w.spinner.get_node("FittedWheel") as MeshInstance3D
		var previous := active(w)
		stock.visible = style == "stock"
		fitted.visible = not stock.visible
		if stock.visible:
			fitted.mesh = null
		else:
			if not _sets.has(style):
				_sets[style] = _load_set(style, stock.mesh)
			fitted.mesh = _sets[style].get_meta("front" if w.front else "rear")
			# A surface slot can change from a factory alloy to a custom finish.
			for i in fitted.mesh.get_surface_count():
				fitted.set_surface_override_material(i, null)
			# Rotate the left face out without mirroring the lettering.
			fitted.transform = stock.transform
			if w.left:
				fitted.rotate_y(PI)
			sync_overrides(fitted)
		CarPicker.refresh_mesh(previous, active(w), car.definition)


## Follow the factory tyre shaders and any retained alloys across graphics
## changes. Their indices vary by wheel design.
static func sync_overrides(fitted: MeshInstance3D) -> void:
	var stock := fitted.get_parent().find_child("wheel_*", false, false) as MeshInstance3D
	for i in stock.mesh.get_surface_count():
		var index := (fitted.mesh as ArrayMesh).surface_find_by_name(stock.mesh.surface_get_material(i).resource_name)
		if index >= 0:
			fitted.set_surface_override_material(index, stock.get_surface_override_material(i))


## Link the baked factory surfaces by name, independent of GLB subresource IDs.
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
