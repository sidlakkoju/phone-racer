extends RefCounted

const IDS := ["red", "orange", "yellow", "lime", "blue", "silver", "black"]
const COLORS := [Color("ef2419"), Color("ff710b"), Color("ffcd12"), Color("a6e92a"),
		Color("1a78ee"), Color("bfc4ca"), Color("28292d")]

static var _rotor: Mesh
static var _front: ArrayMesh
static var _rear: ArrayMesh
static var _paints := {}


## The desktop picker needs the same replacements before the first car is built.
static func load_meshes() -> Array[Mesh]:
	if _rotor == null:
		var parts := load("res://cars/roadster/brakes.glb").instantiate() as Node3D
		_rotor = parts.get_node("Rotor").mesh
		_front = parts.get_node("FrontCaliper").mesh
		_rear = parts.get_node("RearCaliper").mesh
		parts.free()
	return [_rotor, _front, _rear]


## Reuse the factory attachment points. The disc spins with the hub, while
## the caliper follows steering and suspension only. Turn both left parts
## around the car's longitudinal axis so their outside faces stay readable.
static func fit(car: Car) -> void:
	if _rotor == null:
		load_meshes()
	for w in car.wheels:
		var rotor := w.spinner.find_child("disc_*", false, false) as MeshInstance3D
		var caliper := w.steered.find_child("caliper_*", false, false) as MeshInstance3D
		rotor.mesh = _rotor
		caliper.mesh = _front if w.front else _rear
		var basis := Basis(Vector3.BACK, PI) if w.left else Basis.IDENTITY
		rotor.basis = basis
		caliper.basis = basis
	paint(car)


static func paint(car: Car) -> void:
	var id := car.roadster_calipers
	for w in car.wheels:
		var caliper := w.steered.find_child("caliper_*", false, false) as MeshInstance3D
		var mesh := caliper.mesh as ArrayMesh
		var coat := mesh.surface_find_by_name("caliper_enamel")
		var letters := mesh.surface_find_by_name("caliper_ink")
		if not _paints.has(id):
			var enamel := mesh.surface_get_material(coat).duplicate() as StandardMaterial3D
			var ink := mesh.surface_get_material(letters).duplicate() as StandardMaterial3D
			enamel.albedo_color = COLORS[IDS.find(id)]
			if id == "red" or enamel.albedo_color.get_luminance() > 0.55:
				ink.albedo_color = Color("141518")
			_paints[id] = [enamel, ink]
		var paint: Array = _paints[id]
		caliper.set_surface_override_material(coat, paint[0])
		caliper.set_surface_override_material(letters, paint[1] if car.definition.show_branding else paint[0])
