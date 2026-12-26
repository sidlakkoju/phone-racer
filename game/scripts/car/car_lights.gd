class_name CarLights
extends Node3D

signal lamps_changed

const HEAD_DAY := 2.5
const HEAD_NIGHT := 30.0
const TAIL_DAY := 1.6
const TAIL_NIGHT := 9.0
# The Roadster has a continuous red ribbon. The discrete lamp setting
# clips to white across its entire width under the track exposure.
const RIBBON_DAY := 0.85
const RIBBON_NIGHT := 2.15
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
# Low beams: one spot light per car, centred between the headlamps, shaped by
# a projector texture worked out for that car: an even carpet of light over
# the road and verges that ends at a hard cut-off (LED and laser lamps), or a
# warmer, shorter pool with a soft hot centre (halogen). Only the cars nearest
# the camera get one. Godot only maps a projector for a light with shadows on,
# so the beam has shadows enabled with no shadow casters, which keeps the
# shadow pass empty.
const BEAM_LIGHT := 3.0
const BEAM_ANGLE := 40.0
# Distance falloff of -1 cancels the 1/d of light grazing a flat road, so
# each texel holds the road light wanted there and the 8-bit projector keeps
# its full range for the shape (no banding near the car). Upright surfaces
# keep the same brightness relative to the road whatever this is.
const BEAM_DECAY := -1.0
const BEAM_SPECULAR := 0.3
const BEAM_KEEP := 6
const BEAM_FADE_BEGIN := 80.0
const BEAM_FADE_LENGTH := 30.0
const BEAM_TEX_W := 256
const BEAM_TEX_H := 1024

static var on := false
static var beam_level := 0.0
# Floodlit venues (the circuit) light the road themselves, and a grid of
# beams there is distracting, so the beams only shine where there are no
# track lights, like the playground.
static var floodlit := true
static var _patterns := {}
# Last head and tail positions in car space. Keep no mesh or car alive.
static var _lamp_positions := {}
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
var _ribbon := false
var _cover := -1.0
var _rear_goal := 0.0
var _rear_level := 0.0
var _rear_snap := true
var _beam_goal := 0.0
var _beam_level := 0.0
var _beam_energy := 0.0


static func beam_strength() -> float:
	return 0.0 if floodlit else beam_level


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
	var heads: Array[Vector3] = []
	_model = model
	var projectors := model != null and car.definition.id == "gt3rs" \
		and model.scene.has_node("glass_headlights") and model.scene.has_node("light_head")
	if model != null:
		if model.head_material != null:
			head.append(model.head_material)
		_drl_bar = model.drl_material
		_covered = model.actuators != null and model.actuators.has_group("headlight")
		_ribbon = car.definition.id == "roadster"
		if model.tail_material != null:
			model.tail_material.emission = TAIL_COLOR
			tail.append(model.tail_material)
		heads = _lamp_points(model, "light_head", car, 0.0, -1.0, 0.55)
		# The sprite draws a generic lamp face (four running-light dots and a
		# projector). A car with covered lamps models its own LED row, so it
		# would float in front of that.
		if not _covered and not projectors:
			for h in heads:
				_add_drl(h + Vector3(0.0, 0.0, -0.012))
	else:
		front = _box_lamps(car)
		back = Vector3(0.0, 0.1, (car.tuning.body_length - 0.1) * 0.5)
		lamp_x = (car.tuning.body_width - 0.1) * 0.5 - 0.26
	if heads.is_empty():
		for sx in [-1.0, 1.0]:
			heads.append(Vector3(sx * lamp_x, front.y, front.z))
	for h in heads:
		var g := _glare(h + Vector3(0.0, 0.0, -0.018 if _covered else -0.06), Vector3(0.0, 0.0, -1.0), Color(0.95, 0.97, 1.0), 0.22 if _covered else 0.5)
		# On the web the sprite draws its own copy of the material (InstanceParam).
		var gm := g.get_active_material(0) as ShaderMaterial
		gm.set_shader_parameter("streak", 0.5)
		gm.set_shader_parameter("sharpness", 1.5)
		gm.set_shader_parameter("core", 0.07 if _covered else 0.2)
		_head_glare.append(g)
	# The continuous rear ribbon has no pair of point sources at its ends.
	if not _ribbon:
		var tails: Array[Vector3] = []
		if model != null:
			tails = _lamp_points(model, "light_tail", car, 0.82, 1.0, 0.0)
		if tails.is_empty():
			for sx in [-1.0, 1.0]:
				tails.append(Vector3(sx * lamp_x, back.y, back.z))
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
	if projectors:
		preload("res://scripts/rain/gt3.gd").lamps(model, self)
	_apply()


func _process(delta: float) -> void:
	var lit := is_lit()
	if (1 if lit else 0) != _shown or (_covered and _cover_open() != _cover):
		_apply()
	if (not lit and beam_strength() <= 0.0) or _forced() == 0:
		for b in beams:
			b.visible = false
		return
	var frame := Engine.get_process_frames()
	if frame != _ranked:
		_ranked = frame
		_rank(get_viewport().get_camera_3d())
	var rate := delta * REAR_RATE
	var rear_goal := _rear_goal if lit else 0.0
	_rear_level = rear_goal if _rear_snap else move_toward(_rear_level, rear_goal, rate)
	_beam_level = _beam_goal if _rear_snap else move_toward(_beam_level, _beam_goal, rate)
	_rear_snap = false
	rear.light_energy = REFLECT_ENERGY * _rear_level
	rear.visible = _rear_level > 0.0
	var e := _beam_energy * beam_strength() * _cover * _beam_level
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
		if not l.is_visible_in_tree():
			continue
		lit.append(l)
		if l._model == null or not l._model.interior_view:
			live.append(l)
	if not View3D.eyes.is_empty():
		live.sort_custom(func(a: CarLights, b: CarLights) -> bool: return View3D.near2(a.rear.global_position) < View3D.near2(b.rear.global_position))
	else:
		live.sort_custom(func(a: CarLights, b: CarLights) -> bool: return at.distance_squared_to(a.rear.global_position) < at.distance_squared_to(b.rear.global_position))
	for k in live.size():
		live[k]._rear_goal = 1.0 if k < REAR_KEEP else 0.0
	# The beams light the road ahead of the car, so rank by that point.
	if not View3D.eyes.is_empty():
		lit.sort_custom(func(a: CarLights, b: CarLights) -> bool: return View3D.near2(a._beam_point()) < View3D.near2(b._beam_point()))
	else:
		lit.sort_custom(func(a: CarLights, b: CarLights) -> bool: return at.distance_squared_to(a._beam_point()) < at.distance_squared_to(b._beam_point()))
	for k in lit.size():
		lit[k]._beam_goal = 1.0 if k < BEAM_KEEP else 0.0


func _beam_point() -> Vector3:
	return global_transform * Vector3(0.0, 0.0, -12.0)


## -1 when this car's headlights follow the lighting, else the player's 0 (off)
## or 1 (on) from the car controls.
func _forced() -> int:
	return _model.actuators.lights_forced() if _model != null and _model.actuators != null else -1


## Whether this car's lights are on: the lighting's choice unless the player set them.
func is_lit() -> bool:
	var f := _forced()
	return on if f < 0 else f == 1


func _cover_open() -> float:
	return _model.actuators.state("headlight") if _covered else 1.0


func _apply() -> void:
	var on := is_lit()
	_shown = 1 if on else 0
	_cover = _cover_open()
	var c := _cover
	for m in head:
		m.emission_energy_multiplier = (HEAD_NIGHT if on else HEAD_DAY) * c
	if _drl_bar != null:
		_drl_bar.emission_energy_multiplier = BAR_NIGHT if on else BAR_DAY
	for m in tail:
		if _ribbon:
			m.emission_energy_multiplier = RIBBON_NIGHT if on else RIBBON_DAY
		else:
			m.emission_energy_multiplier = TAIL_NIGHT if on else TAIL_DAY
	rear.visible = false
	_rear_snap = true
	for b in beams:
		b.visible = false
	for mi in _drl:
		InstanceParam.put(mi, "drl_energy", (DRL_NIGHT if on else DRL_DAY) * c)
		InstanceParam.put(mi, "beam_energy", (PROJECTOR_NIGHT if on else 0.0) * c)
		mi.visible = c > 0.0
	for mi in _head_glare:
		InstanceParam.put(mi, "glare_energy", (1.6 if _covered else HEAD_GLARE) * c if on else 0.0)
		mi.visible = on and c > 0.0
	for mi in _tail_glare:
		InstanceParam.put(mi, "glare_energy", TAIL_GLARE if on else 0.0)
		mi.visible = on
	lamps_changed.emit()


# The beam sits between the headlamps, just ahead of the lenses, pitched
# down so the middle row of its pattern (the cut-off) meets the road at the
# car's beam reach. Colour, reach, width, power and lamp type come from the
# car's definition.
func _add_beams(car: Car, heads: Array[Vector3]) -> void:
	var def := car.definition
	var at := Vector3.ZERO
	for h in heads:
		at += h
	at /= float(heads.size())
	var height := maxf(at.y - car.visual_ground_offset(), 0.3)
	var pattern: Array = _beam_pattern(height, def.beam_reach, def.beam_width, def.beam_halogen)
	_beam_energy = BEAM_LIGHT * float(pattern[1]) * def.beam_power
	var b := SpotLight3D.new()
	b.name = "LowBeam"
	b.position = at + Vector3(0.0, 0.0, -0.1)
	b.rotation = Vector3(-atan2(height, def.beam_reach), 0.0, 0.0)
	b.light_color = def.beam_color
	b.light_projector = pattern[0]
	b.spot_angle = BEAM_ANGLE
	# Godot uses the reciprocal as the cone exponent. Zero gives infinity
	# and can leak the projector outside the cone on Metal. Keep the edge
	# steep so the texture still shapes the light inside it.
	b.spot_angle_attenuation = 1.0 / 16.0
	b.spot_range = def.beam_reach * 1.6
	b.spot_attenuation = BEAM_DECAY
	b.light_specular = BEAM_SPECULAR
	b.shadow_enabled = true
	b.shadow_caster_mask = 0
	b.distance_fade_enabled = true
	b.distance_fade_begin = BEAM_FADE_BEGIN
	b.distance_fade_length = BEAM_FADE_LENGTH
	b.visible = false
	add_child(b)
	beams.append(b)


# The pattern as seen from the lamp: a texture over the spot's square, linear
# in the tangent of the angle off its axis, with the cut-off on the middle
# row. Each texel gets the intensity that puts the wanted light on a flat road
# at its distance d and side offset x (road light = intensity * height /
# d^(decay + 1)), so the carpet is even however far away it is. Returns the
# texture and the peak it was normalised by.
static func _beam_pattern(height: float, reach: float, width: float, halogen: bool) -> Array:
	var key := "%.2f|%.1f|%.1f|%s" % [height, reach, width, halogen]
	if _patterns.has(key):
		return _patterns[key]
	var span := tan(deg_to_rad(BEAM_ANGLE))
	var cut := atan2(height, reach)
	var px := span * 2.0 / float(BEAM_TEX_H)
	var soft := px * (4.0 if halogen else 1.0)
	var vals := PackedFloat32Array()
	vals.resize(BEAM_TEX_W * BEAM_TEX_H)
	var peak := 0.0
	for y in BEAM_TEX_H:
		var v := (1.0 - (float(y) + 0.5) / float(BEAM_TEX_H) * 2.0) * -span
		var edge := smoothstep(-soft, soft, v)
		if edge <= 0.0:
			continue
		var d := height / tan(maxf(cut + atan(v), cut * 0.5))
		var ground: float
		if halogen:
			ground = (0.3 + 0.7 * smoothstep(1.0, 5.0, d)) * exp(-pow(maxf(d - 8.0, 0.0) / (0.5 * reach), 2.0))
		else:
			ground = (0.55 + 0.45 * smoothstep(2.0, 10.0, d)) * (1.0 - 0.6 * smoothstep(0.35 * reach, reach, d))
		for x in BEAM_TEX_W:
			var u := ((float(x) + 0.5) / float(BEAM_TEX_W) * 2.0 - 1.0) * span
			var side := absf(d * u)
			# Halogen: a soft hot centre. LED: brightest down the middle, fading
			# gently over the verges rather than ending at a hard side edge.
			var spread := exp(-pow(side / (width * 0.75), 2.0)) if halogen else (1.0 - smoothstep(width * 0.3, width * 1.25, side)) * (0.7 + 0.3 * exp(-pow(u / 0.2, 2.0)))
			spread *= 1.0 - smoothstep(0.7 * span, span, absf(u))
			var ray := d * sqrt(1.0 + u * u)
			var i := edge * ground * spread * pow(ray, BEAM_DECAY + 1.0) / height
			vals[y * BEAM_TEX_W + x] = i
			peak = maxf(peak, i)
	var data := PackedByteArray()
	data.resize(BEAM_TEX_W * BEAM_TEX_H * 4)
	for k in vals.size():
		var g := int(clampf(vals[k] / peak, 0.0, 1.0) * 255.0 + 0.5)
		data[k * 4] = g
		data[k * 4 + 1] = g
		data[k * 4 + 2] = g
		data[k * 4 + 3] = 255
	var img := Image.create_from_data(BEAM_TEX_W, BEAM_TEX_H, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	var out := [ImageTexture.create_from_image(img), peak]
	_patterns[key] = out
	return out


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
	InstanceParam.put(mi, "glare_color", color)
	InstanceParam.put(mi, "glare_axis", axis)
	mi.visible = false
	add_child(mi)
	return mi


static func _shader(name: String) -> Shader:
	return load("res://scripts/car/%s.gdshader" % name)


static func _clear_lamp_positions() -> void:
	_lamp_positions.clear()


static func _lamp_points(model: CarModel, prefix: String, car: Car, outer: float, toward: float, upper: float) -> Array[Vector3]:
	var verts := PackedVector3Array()
	var lamps := model.scene.find_children(prefix + "*", "MeshInstance3D", true, false)
	var key := []
	for n in lamps:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := mi.transform
		var p := mi.get_parent()
		while p != null and p != car:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		# A grid shares the imported mesh. Only reuse its measurement when
		# the whole lamp and its placement match, including parent transforms.
		if lamps.size() == 1 and mi.mesh is ArrayMesh:
			key = [mi.mesh.get_instance_id(), xf, outer, toward, upper]
			var cached: Array = _lamp_positions.get(prefix, [])
			if not cached.is_empty() and cached[0] == key:
				return cached[1].duplicate()
			if not mi.mesh.changed.is_connected(_clear_lamp_positions):
				mi.mesh.changed.connect(_clear_lamp_positions, CONNECT_ONE_SHOT)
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
	if not key.is_empty():
		_lamp_positions[prefix] = [key, out.duplicate()]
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

