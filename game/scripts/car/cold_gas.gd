extends MultiMeshInstance3D
## The fast part is rigidly attached to each bell. Only the slower, expanding
## condensation beyond it stays in the world when the car moves or rolls.

const MAX_PUFFS := 64
const INTERVAL := 1.0 / 24.0
const LENGTH := 6.5

class Puff:
	var position: Vector3
	var velocity: Vector3
	var age: float
	var strength: float
	var radius: float
	var seed: float
	var surface: Plane

var plumes: Array[MeshInstance3D] = []
var _puffs: Array[Puff] = []
var _idle := true
var _next := 0
var _mist := ShaderMaterial.new()
var _elapsed := 0.0
var _until_emit := PackedFloat32Array()
var _surface: Array[Plane] = []
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.new()


# Share the same noise across the web warm-up and the first actual landing.
static var _turbulence: ImageTexture


static func _noise_texture() -> ImageTexture:
	if _turbulence != null:
		return _turbulence
	var noise := FastNoiseLite.new()
	noise.frequency = 0.065
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(128, 128)
	image.generate_mipmaps()
	_turbulence = ImageTexture.create_from_image(image)
	return _turbulence


func _init(nozzles: Array[Node3D]) -> void:
	_rng.seed = 9283
	_ray.collision_mask = Car.GROUND_LAYER
	var texture := _noise_texture()
	var core := ShaderMaterial.new()
	core.shader = preload("res://scripts/car/cold_gas.gdshader")
	core.set_shader_parameter("turbulence", texture)
	var column := _column_mesh(core)
	for nozzle in nozzles:
		var plume := MeshInstance3D.new()
		plume.mesh = column
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plume.extra_cull_margin = 7.0
		plume.visible = false
		# Local +Z is exhaust, opposite the -Z force passed to the controller.
		# Inherit the visible shell's suspension correction and interpolation.
		nozzle.add_child(plume)
		InstanceParam.put(plume, &"phase", plumes.size() * 0.618)
		plumes.append(plume)
		_until_emit.append(0.0)
		_surface.append(Plane())

	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mist.shader = preload("res://scripts/car/cold_gas_mist.gdshader")
	_mist.set_shader_parameter("turbulence", texture)
	var sprite := QuadMesh.new()
	sprite.material = _mist
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = sprite
	multimesh.instance_count = MAX_PUFFS
	multimesh.visible_instance_count = 0
	extra_cull_margin = 3.0


# One draw per valve. Z = 0 identifies the axial sheet. The other quads
# are cross sections at fractions of the reach, seen only looking end-on.
static func _column_mesh(material: ShaderMaterial) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for z: float in [0.0, 0.06, 0.22, 0.45]:
		var b := vertices.size()
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			vertices.append(Vector3(corner.x, corner.y, z))
		indices.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var column := ArrayMesh.new()
	column.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	column.surface_set_material(0, material)
	return column


func update_jets(forces: PackedFloat64Array, delta: float) -> void:
	if _idle and forces.is_empty():
		return
	# Reset and rewind show only the valves in the selected snapshot. Never
	# leave a cloud from the future, or emit while scrubbing through history.
	if delta == 0.0:
		_puffs.clear()
		_until_emit.fill(0.0)
		_surface.fill(Plane())
		multimesh.visible_instance_count = 0
		_next = 0
	_elapsed += delta
	for i in plumes.size():
		var thrust := 0.0 if forces.is_empty() else forces[i]
		var plume := plumes[i]
		plume.visible = thrust > 50.0
		if not plume.visible:
			_until_emit[i] = 0.0
			_surface[i] = Plane()
			continue
		var power := sqrt(thrust / 20000.0)
		var mount := plume.global_transform
		if delta > 0.0 and power > 0.22:
			_until_emit[i] -= delta
			if _until_emit[i] <= 0.0:
				_until_emit[i] += INTERVAL
				_surface[i] = _emit(mount, power)
		# Reuse the last impact plane between emissions. Fade into the
		# spreading mist just before the depth test cuts the column off.
		var reach := LENGTH * power
		var incidence := -_surface[i].normal.dot(mount.basis.z)
		if incidence > 0.1:
			reach = clampf(_surface[i].distance_to(mount.origin) / incidence, 0.05, reach)
		InstanceParam.put(plume, &"flow", Vector4(power, _elapsed, reach, float(CarLights.on)))
	if not _puffs.is_empty():
		_advance(delta)
	_idle = forces.is_empty() and _puffs.is_empty()


func _emit(mount: Transform3D, power: float) -> Plane:
	var puff: Puff
	if _puffs.size() < MAX_PUFFS:
		puff = Puff.new()
		_puffs.append(puff)
	else:
		puff = _puffs[_next]
		_next = (_next + 1) % MAX_PUFFS
	puff.age = 0.0
	puff.seed = _rng.randf()
	puff.strength = power
	var axis := mount.basis.z.normalized()
	var distance := power * _rng.randf_range(2.8, 4.1)
	_ray.from = mount.origin
	_ray.to = mount.origin + axis * (LENGTH * power)
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	var drift := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	if hit.is_empty():
		puff.position = mount.origin + axis * distance
		puff.surface = Plane()
		puff.velocity = axis * (13.0 * power) + drift * 2.0
		puff.radius = 0.19 * distance
	else:
		# Turn the flow along the surface and let it billow up after impact.
		var n: Vector3 = hit.normal
		puff.position = hit.position + n * 0.19
		puff.surface = Plane(n, hit.position)
		puff.velocity = (axis * 8.0 + drift * 6.0).slide(n) * power + n * 1.3
		puff.radius = 0.57 * power
	return puff.surface


func _advance(delta: float) -> void:
	_mist.set_shader_parameter("night", float(CarLights.on))
	var drag := exp(-4.0 * delta)
	var count := 0
	for puff in _puffs:
		puff.age += delta
		var t := puff.age / 0.64
		if t >= 1.0:
			continue
		puff.position += puff.velocity * delta
		puff.velocity *= drag
		var radius := puff.radius + puff.strength * t * 1.9
		multimesh.set_instance_transform(count, Transform3D(Basis.from_scale(Vector3.ONE * radius), puff.position))
		var height := 2.0 if puff.surface.normal == Vector3.ZERO else puff.surface.distance_to(puff.position) / radius
		multimesh.set_instance_custom_data(count, Color(height, t, puff.seed, puff.strength))
		count += 1
	multimesh.visible_instance_count = count
	if count == 0:
		_puffs.clear()
		_next = 0
