extends RefCounted
## Cosmetic thermal model. Each friction ring heats faster than the mass
## behind it. Neither temperature feeds back into the brake or tyre forces.

const AMBIENT := Vector4(20, 20, 20, 20)
# Effective heat capacities in J/K, conductance from face to core in W/K.
const FACE_CAPACITY := 950.0
const CORE_CAPACITY := 3650.0
const CONDUCTION := 250.0
const FIRST_RED := 480.0
const MAX_TEMP := 1100.0

var surface := AMBIENT
var core := AMBIENT
var _mass_scale := Vector4.ONE
var _face_capacity := FACE_CAPACITY
var _conduction := CONDUCTION
var _rings: Array[ShaderMaterial] = []
var _displayed := Vector4.ZERO


func fit(wheels: Array[Car.Wheel], definition: CarDefinition) -> void:
	# Approximate relative thermal mass from the smaller GT3 RS rotors.
	# Use the same estimate on the simplified web mesh and the HD car.
	var porsche := definition.id == "gt3rs"
	_mass_scale = Vector4(0.77, 0.77, 0.70, 0.70) if porsche else Vector4.ONE
	# Only a thin layer of the ceramic track responds during one braking
	# zone. Keep the core as a slower reservoir for consecutive stops.
	_face_capacity = 570.0 if porsche else FACE_CAPACITY
	_conduction = 180.0 if porsche else CONDUCTION
	_rings.clear()
	_displayed = Vector4.ZERO
	for wheel in wheels:
		var disc := wheel.spinner.find_child("disc_*", false, false) as MeshInstance3D
		if disc == null:
			return
		var mesh := disc.mesh as ArrayMesh
		var slot := mesh.surface_find_by_name("ceramic_track")
		if slot < 0:
			slot = mesh.surface_find_by_name("disc")
		if slot < 0:
			return
		# Install the same program cold and hot, including on WebGL's warm-up
		# cars. Never edit a material on the shared imported mesh.
		var base := mesh.surface_get_material(slot) as StandardMaterial3D
		var ring := ShaderMaterial.new()
		ring.shader = preload("brake_heat.gdshader")
		ring.set_shader_parameter("tint", base.albedo_color)
		ring.set_shader_parameter("metal", base.metallic)
		ring.set_shader_parameter("rough", base.roughness)
		ring.set_shader_parameter("radius", mesh.get_aabb().size.z * 0.5)
		if porsche:
			# The HD disc includes an outlying rectangular plate. The
			# lightweight rear rotor has its outboard face at 60 mm.
			var hd := mesh.get_aabb().size.x > 0.10
			if hd:
				ring.set_shader_parameter("face_limit", 0.055)
			ring.set_shader_parameter("polar", true)
			ring.set_shader_parameter("ceramic", preload("res://cars/roadster/brakes_ceramic.png"))
			if definition.show_branding:
				_fit_caliper(wheel, hd)
		elif base.albedo_texture != null:
			ring.set_shader_parameter("ceramic", base.albedo_texture)
		disc.set_surface_override_material(slot, ring)
		_rings.append(ring)
	show_heat(surface)


static func _fit_caliper(wheel: Car.Wheel, hd: bool) -> void:
	var caliper := wheel.steered.find_child("caliper_*", false, false) as MeshInstance3D
	if caliper == null:
		return
	var slot := (caliper.mesh as ArrayMesh).surface_find_by_name("caliper")
	if slot < 0:
		return
	var base := caliper.mesh.surface_get_material(slot) as StandardMaterial3D
	var coat := ShaderMaterial.new()
	coat.shader = preload("gt3_caliper.gdshader")
	coat.set_shader_parameter("lettering", preload("res://cars/gt3rs/caliper_ink.svg"))
	coat.set_shader_parameter("enamel", base.albedo_color)
	coat.set_shader_parameter("side", -1.0 if wheel.left else 1.0)
	# Locate the raised centre of each casting, relative to the wheel hub.
	coat.set_shader_parameter("center_z", 0.165 if wheel.front else (0.156 if hd else -0.15))
	coat.set_shader_parameter("width", 0.14 if hd else 0.11)
	caliper.set_surface_override_material(slot, coat)


func reset() -> void:
	restore(AMBIENT, AMBIENT)


func restore(face: Vector4, body: Vector4) -> void:
	core = body
	show_heat(face)


func step(wheels: Array[Car.Wheel], speed: float, delta: float) -> void:
	if _rings.is_empty():
		return
	var watts := Vector4.ZERO
	for i in 4:
		var w := wheels[i]
		# Torque after brake bias and ABS. A locked rotor dissipates no
		# further friction work. Engine braking is separate drive torque.
		watts[i] = w.brake_torque * absf(w.spin)
	if watts == Vector4.ZERO and surface == AMBIENT:
		return
	var transfer := (surface - core) * _conduction
	var air := 9.0 + 0.65 * absf(speed)
	var cooling := (surface - AMBIENT) * air
	core += (transfer - (core - AMBIENT) * air) * (delta / CORE_CAPACITY)
	var next := surface + (watts * 0.9 / _mass_scale - transfer - cooling) * (delta / _face_capacity)
	show_heat(next.minf(MAX_TEMP))


func show_heat(degrees: Vector4) -> void:
	surface = degrees
	for i in _rings.size():
		var heat := maxf(0.0, degrees[i] - FIRST_RED)
		if heat != _displayed[i]:
			_rings[i].set_shader_parameter("heat", heat)
			_displayed[i] = heat
