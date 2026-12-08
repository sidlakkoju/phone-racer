class_name CarLights
extends Node3D

const HEAD_DAY := 2.5
const HEAD_NIGHT := 30.0
const TAIL_DAY := 1.6
const TAIL_NIGHT := 9.0
const TAIL_COLOR := Color(1.0, 0.03, 0.015)
const DRL_DAY := 6.0
const DRL_NIGHT := 22.0
const PROJECTOR_NIGHT := 10.0
const HEAD_GLARE := 8.0
const BAR_DAY := 10.0
const BAR_NIGHT := 12.0
const TAIL_GLARE := 2.2
const REFLECT_ENERGY := 0.7
const REAR_FADE_BEGIN := 18.0
const REAR_FADE_LENGTH := 10.0
const REAR_KEEP := 4
const REAR_RATE := 3.0
# Low beams: an unshadowed spot light per headlamp, toed out a little, with
# the top of its cone on the cut-off line so nothing above the lamps is lit
# and the pool runs out to the car's beam reach. Only the cars nearest the
# camera get them. The distance falloff is flat (attenuation 0): the road is
# lit at a grazing angle, so it still dims with distance, and a physical
# inverse square would leave only a puddle by the bumper. Godot's light
# projectors would give a truer pattern but light nothing in this renderer.
const BEAM_ENERGY := 40.0
const BEAM_ANGLE := 16.0
const BEAM_TOE := 7.0
const BEAM_FOCUS := 0.5
const BEAM_DECAY := 0.0
const BEAM_SPECULAR := 0.3
const BEAM_KEEP := 6
const BEAM_FADE_BEGIN := 80.0
const BEAM_FADE_LENGTH := 30.0

static var on := false
static var beam_level := 0.0
static var _all: Array[CarLights] = []
static var _ranked := -1

var head: Array[StandardMaterial3D] = []
var tail: Array[StandardMaterial3D] = []
var rear: OmniLight3D
var beams: Array[SpotLight3D] = []
var _drl: Array[MeshInstance3D] = []
var _head_glare: Array[MeshInstance3D] = []
var _tail_glare: Array[MeshInstance3D] = []
var _shown := -1
var _model: CarModel
var _drl_bar: StandardMaterial3D
# Cars whose headlights sit under covers light them only as the covers open;
# their daytime light is the light bar.
var _covered := false
var _cover := -1.0
var _rear_goal := 0.0
var _rear_level := 0.0
var _rear_snap := true
var _beam_goal := 0.0
var _beam_level := 0.0
var _beam_energy := BEAM_ENERGY


static func set_on(v: bool) -> void:
	on = v


static func set_beam(v: float) -> void:
	beam_level = v


func _init() -> void:
	name = "Lights"


func _enter_tree() -> void:
	_all.append(self)


func _exit_tree() -> void:
	_all.erase(self)


func setup(car: Car, model: CarModel) -> void:
	var front := Vector3(0.0, 0.45, -car.tuning.body_length * 0.5)
	var back := Vector3(0.0, 0.6, car.tuning.body_length * 0.5)
	var lamp_x := car.tuning.body_width * 0.5 - 0.3
	var tail_x := lamp_x
	var heads: Array[Vector3] = []
	var tails: Array[Vector3] = []
	_model = model
	if model != null:
		if model.head_material != null:
			head.append(model.head_material)
		_drl_bar = model.drl_material
		_covered = model.actuators != null and model.actuators.has_group("headlight")
		if model.tail_material != null:
			model.tail_material.emission = TAIL_COLOR
			tail.append(model.tail_material)
		var box := _bounds(model, "light_head", car)
		if box.size != Vector3.ZERO:
			front = Vector3(0.0, box.get_center().y, box.position.z)
		heads = _lamp_points(model, "light_head", car, 0.0, -1.0, 0.55)
		tails = _lamp_points(model, "light_tail", car, 0.82, 1.0, 0.0)
		for h in heads:
			_add_drl(h + Vector3(0.0, 0.0, -0.012))
	else:
		front = _box_lamps(car)
		back = Vector3(0.0, 0.1, (car.tuning.body_length - 0.1) * 0.5)
		lamp_x = (car.tuning.body_width - 0.1) * 0.5 - 0.26
		tail_x = lamp_x
	if heads.is_empty():
		for sx in [-1.0, 1.0]:
			heads.append(Vector3(sx * lamp_x, front.y, front.z))
	if tails.is_empty():
		for sx in [-1.0, 1.0]:
			tails.append(Vector3(sx * tail_x, back.y, back.z))
	for h in heads:
		var g := _glare(h + Vector3(0.0, 0.0, -0.06), Vector3(0.0, 0.0, -1.0), Color(0.95, 0.97, 1.0), 0.5)
		var gm := (g.mesh as QuadMesh).material as ShaderMaterial
		gm.set_shader_parameter("streak", 0.5)
		gm.set_shader_parameter("sharpness", 1.5)
		gm.set_shader_parameter("core", 0.2)
		_head_glare.append(g)
	for t in tails:
		_tail_glare.append(_glare(t + Vector3(0.0, 0.0, 0.015), Vector3(0.0, 0.0, 1.0), TAIL_COLOR, 0.32))
	rear = OmniLight3D.new()
	rear.name = "TailGlow"
	rear.position = back + Vector3(0.0, -0.1, 0.5)
	rear.omni_range = 6.0
	rear.omni_attenuation = 1.6
	rear.light_color = TAIL_COLOR
	rear.light_energy = REFLECT_ENERGY
	rear.light_specular = 1.0
	rear.light_cull_mask = Graphics.ALL_LAYERS & ~Graphics.CAR_LAYER & ~Graphics.WATCHED_LAYER
	rear.shadow_enabled = false
	rear.distance_fade_enabled = true
	rear.distance_fade_begin = REAR_FADE_BEGIN
	rear.distance_fade_length = REAR_FADE_LENGTH
	rear.visible = false
	add_child(rear)
	_add_beams(car, heads)
	_apply()


func _process(delta: float) -> void:
	if (1 if on else 0) != _shown or (_covered and _cover_open() != _cover):
		_apply()
	if rear == null or (not on and beam_level <= 0.0):
		return
	var frame := Engine.get_process_frames()
	if frame != _ranked:
		_ranked = frame
		_rank(get_viewport().get_camera_3d())
	var rate := delta * REAR_RATE
	var rear_goal := _rear_goal if on else 0.0
	_rear_level = rear_goal if _rear_snap else move_toward(_rear_level, rear_goal, rate)
	_beam_level = _beam_goal if _rear_snap else move_toward(_beam_level, _beam_goal, rate)
	_rear_snap = false
	rear.light_energy = REFLECT_ENERGY * _rear_level
	rear.visible = _rear_level > 0.0
	var e := _beam_energy * beam_level * _cover * _beam_level
	for b in beams:
		b.light_energy = e
		b.visible = e > 0.0


static func _rank(cam: Camera3D) -> void:
	if cam == null:
		return
	var at := cam.global_position
	var live: Array[CarLights] = []
	var lit: Array[CarLights] = []
	for l in _all:
		l._rear_goal = 0.0
		l._beam_goal = 0.0
		if l.rear == null or not l.is_visible_in_tree():
			continue
		lit.append(l)
		if l._model == null or not l._model.interior_view:
			live.append(l)
	live.sort_custom(func(a: CarLights, b: CarLights) -> bool: return at.distance_squared_to(a.rear.global_position) < at.distance_squared_to(b.rear.global_position))
	for k in live.size():
		live[k]._rear_goal = 1.0 if k < REAR_KEEP else 0.0
	# The beams light the road ahead of the car, so rank by that point.
	lit.sort_custom(func(a: CarLights, b: CarLights) -> bool: return at.distance_squared_to(a._beam_point()) < at.distance_squared_to(b._beam_point()))
	for k in lit.size():
		lit[k]._beam_goal = 1.0 if k < BEAM_KEEP else 0.0


func _beam_point() -> Vector3:
	return global_transform * Vector3(0.0, 0.0, -12.0)


func _cover_open() -> float:
	return _model.actuators.state("headlight") if _covered else 1.0


func _apply() -> void:
	_shown = 1 if on else 0
	_cover = _cover_open()
	var c := _cover
	for m in head:
		m.emission_energy_multiplier = (HEAD_NIGHT if on else HEAD_DAY) * c
	if _drl_bar != null:
		_drl_bar.emission_energy_multiplier = BAR_NIGHT if on else BAR_DAY
	for m in tail:
		m.emission_energy_multiplier = TAIL_NIGHT if on else TAIL_DAY
	if rear != null:
		rear.visible = false
		_rear_snap = true
	for b in beams:
		b.visible = false
	for mi in _drl:
		mi.set_instance_shader_parameter("drl_energy", (DRL_NIGHT if on else DRL_DAY) * c)
		mi.set_instance_shader_parameter("beam_energy", (PROJECTOR_NIGHT if on else 0.0) * c)
		mi.visible = c > 0.0
	for mi in _head_glare:
		mi.set_instance_shader_parameter("glare_energy", HEAD_GLARE * c if on else 0.0)
		mi.visible = on and c > 0.0
	for mi in _tail_glare:
		mi.set_instance_shader_parameter("glare_energy", TAIL_GLARE if on else 0.0)
		mi.visible = on


# One spot per headlamp, just ahead of the lens. Each is pitched down by its
# cone angle plus the cut-off angle, so the top of the cone meets the road at
# the car's beam reach, and toed out so the two pools merge into one wide
# beam. Colour, reach and power come from the car's definition.
func _add_beams(car: Car, heads: Array[Vector3]) -> void:
	var def := car.definition
	var reach := def.beam_reach if def != null else 32.0
	_beam_energy = BEAM_ENERGY * (def.beam_power if def != null else 0.8)
	for h in heads:
		var height := maxf(h.y - car.tuning.ground_offset(), 0.3)
		var b := SpotLight3D.new()
		b.name = "LowBeam"
		b.position = h + Vector3(0.0, 0.0, -0.1)
		b.rotation = Vector3(-deg_to_rad(BEAM_ANGLE) - atan2(height, reach), deg_to_rad(BEAM_TOE) * -signf(h.x), 0.0)
		b.light_color = def.beam_color if def != null else Color(1.0, 0.84, 0.64)
		b.spot_angle = BEAM_ANGLE
		b.spot_angle_attenuation = BEAM_FOCUS
		b.spot_range = reach * 1.4
		b.spot_attenuation = BEAM_DECAY
		b.light_specular = BEAM_SPECULAR
		b.shadow_enabled = false
		b.distance_fade_enabled = true
		b.distance_fade_begin = BEAM_FADE_BEGIN
		b.distance_fade_length = BEAM_FADE_LENGTH
		b.visible = false
		add_child(b)
		beams.append(b)


func _add_drl(pos: Vector3) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.16)
	var m := ShaderMaterial.new()
	m.shader = _shader("car_drl")
	q.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.position = pos
	mi.rotation = Vector3(0.0, PI, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_drl.append(mi)


func _glare(pos: Vector3, axis: Vector3, color: Color, size: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := ShaderMaterial.new()
	m.shader = _shader("car_glare")
	q.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("glare_color", color)
	mi.set_instance_shader_parameter("glare_axis", axis)
	mi.visible = false
	add_child(mi)
	return mi


static func _shader(name: String) -> Shader:
	return load("res://scripts/car/%s.gdshader" % name)


func _lamp_points(model: CarModel, prefix: String, car: Car, outer: float, toward: float, upper: float) -> Array[Vector3]:
	var verts := PackedVector3Array()
	for n in model.scene.find_children(prefix + "*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := mi.transform
		var p := mi.get_parent()
		while p != null and p != car:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		for si in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				verts.append(xf * v)
	var out: Array[Vector3] = []
	if verts.is_empty():
		return out
	var lo := INF
	var hi := -INF
	for v in verts:
		lo = minf(lo, v.y)
		hi = maxf(hi, v.y)
	var floor_y := lo + (hi - lo) * upper
	var kept := PackedVector3Array()
	for v in verts:
		if v.y >= floor_y:
			kept.append(v)
	verts = kept
	var reach := 0.0
	for v in verts:
		reach = maxf(reach, absf(v.x))
	for sx in [-1.0, 1.0]:
		var sum := Vector3.ZERO
		var cnt := 0
		var tip := -INF
		for v in verts:
			if v.x * sx > outer * reach:
				sum += v
				cnt += 1
				tip = maxf(tip, v.z * toward)
		if cnt > 0:
			var c := sum / cnt
			out.append(Vector3(c.x, c.y, lerpf(c.z, tip * toward, 0.6)))
	return out


func _bounds(model: CarModel, prefix: String, car: Car) -> AABB:
	var out := AABB()
	var first := true
	for n in model.scene.find_children(prefix + "*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := mi.transform
		var p := mi.get_parent()
		while p != null and p != car:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var b := xf * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func _box_lamps(car: Car) -> Vector3:
	var w := car.tuning.body_width - 0.1
	var l := car.tuning.body_length - 0.1
	var h := _lamp_material(Color(0.9, 0.92, 0.95), Color(1.0, 0.97, 0.9))
	var t := _lamp_material(Color(0.5, 0.02, 0.02), TAIL_COLOR)
	head.append(h)
	tail.append(t)
	for sx in [-1.0, 1.0]:
		_lamp_box(Vector3(0.34, 0.1, 0.03), Vector3(sx * (w * 0.5 - 0.26), 0.06, -l * 0.5 - 0.01), h)
		_lamp_box(Vector3(0.3, 0.08, 0.03), Vector3(sx * (w * 0.5 - 0.24), 0.1, l * 0.5 + 0.01), t)
	return Vector3(0.0, 0.06, -l * 0.5)


func _lamp_material(albedo: Color, glow: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = 0.2
	m.emission_enabled = true
	m.emission = glow
	return m


func _lamp_box(size: Vector3, pos: Vector3, m: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

