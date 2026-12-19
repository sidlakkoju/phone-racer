extends RefCounted

const IDS := ["red", "orange", "yellow", "lime", "blue", "silver", "black"]
const COLORS := [Color("ef2419"), Color("ff710b"), Color("ffcd12"), Color("a6e92a"),
		Color("1a78ee"), Color("bfc4ca"), Color("28292d")]

static var _rotor: Mesh
static var _caliper: Mesh
static var _enamel: int
static var _ink: int
static var _paints := {}


## Reuse the factory attachment points. The disc spins with the hub, while
## the caliper follows steering and suspension only. Turn both left parts
## around the car's longitudinal axis so their outside faces stay readable.
static func fit(car: Car) -> void:
	if _rotor == null:
		var parts := load("res://cars/roadster/brakes.glb").instantiate() as Node3D
		_rotor = parts.get_node("Rotor").mesh
		_caliper = parts.get_node("Caliper").mesh
		parts.free()
		for i in _caliper.get_surface_count():
			match _caliper.surface_get_material(i).resource_name:
				"caliper_enamel":
					_enamel = i
				"caliper_ink":
					_ink = i
	for w in car.wheels:
		var rotor := w.spinner.find_child("disc_*", false, false) as MeshInstance3D
		var caliper := w.steered.find_child("caliper_*", false, false) as MeshInstance3D
		rotor.mesh = _rotor
		caliper.mesh = _caliper
		var basis := Basis(Vector3.BACK, PI) if w.left else Basis.IDENTITY
		rotor.basis = basis
		caliper.basis = basis
	paint(car)


static func paint(car: Car) -> void:
	var id := car.roadster_calipers
	if not _paints.has(id):
		var enamel := _caliper.surface_get_material(_enamel).duplicate() as StandardMaterial3D
		var ink := _caliper.surface_get_material(_ink).duplicate() as StandardMaterial3D
		enamel.albedo_color = COLORS[IDS.find(id)]
		if enamel.albedo_color.get_luminance() > 0.55:
			ink.albedo_color = Color("141518")
		_paints[id] = [enamel, ink]
	for w in car.wheels:
		var caliper := w.steered.find_child("caliper_*", false, false) as MeshInstance3D
		caliper.set_surface_override_material(_enamel, _paints[id][0])
		caliper.set_surface_override_material(_ink, _paints[id][1])
