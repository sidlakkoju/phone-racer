class_name CarContactShadow
extends MeshInstance3D

## A soft darkening on the ground under a car's body and under each tyre.
##
## Only the web build draws one. WebGL's sun shadow under a car is coarse and
## crawls as the car moves, so the car looks pasted onto the road; this grounds it
## the way ambient occlusion would. Desktop and iPhone builds never create one and
## render exactly as before.
##
## It is one draw per car: five quads whose corners the shader places from two
## uniform arrays, so nothing is rebuilt per frame. They lie on the ground plane
## under the car, found by one ray per physics tick, and follow the car's
## interpolated transform every rendered frame.

## Overall strength, as a multiple of the opacities below. The web page's
## ?CONTACT_SHADOW=<x> scales it, and ?CONTACT_SHADOW=0 turns the shadow off.
const STRENGTH := 1.0
const BODY_ALPHA := 0.58
const TYRE_ALPHA := 0.8
## How far the body's shadow reaches past the car's outline, in metres.
const BODY_SOFT := 0.25
const TYRE_SOFT := 0.2
## How far each tyre's shadow sits outboard of the tyre, so it reads beside the sills.
const TYRE_OUT := 0.05
## Height above the ground, so the quads don't fight the road for depth.
const LIFT := 0.02
## Rise of the body above its resting height, in metres, over which its shadow fades out.
const BODY_FADE := Vector2(0.06, 0.9)
## Height of a tyre's bottom above the ground over which its shadow fades out.
const TYRE_FADE := Vector2(0.03, 0.35)
## Time constants that settle the ground's tilt and each tyre's ground height.
const NORMAL_TIME := 0.05
const TYRE_TIME := 0.03
const RAY_UP := 1.0
const RAY_DOWN := 4.0

static var _strength := -1.0
## Tests set this to build the shadow on a native build, which otherwise never has one.
static var force := false
# Held for the session: a car switch frees every car's shadow, and the next load would
# compile the shader again mid-menu, outside the warm-up's loading card.
static var _shader: Shader

var car: Car

var _material := ShaderMaterial.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _have := false
# Set by snap() until the next physics tick: the interpolated transform still holds the
# car's old place for the rest of that frame.
var _snapped := false
# Physics ticks to wait before trusting the car's wheel contacts again after a snap.
var _stale_wheels := 0
var _normal_prev := Vector3.UP
var _normal := Vector3.UP
var _offset_prev := 0.0
var _offset := 0.0
var _ground := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ground_shown := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _shape := PackedVector4Array()
var _look := PackedVector4Array()
var _footprint := AABB()


## Opacity scale for this session: STRENGTH times the page's ?CONTACT_SHADOW.
static func strength() -> float:
	if _strength < 0.0:
		var v := Graphics.env("CONTACT_SHADOW")
		_strength = STRENGTH * (clampf(v.to_float(), 0.0, 4.0) if v.is_valid_float() else 1.0)
	return _strength


## True on the web build only; the native renderers' sun shadows already ground the car.
static func wanted() -> bool:
	return force or Graphics.web() and strength() > 0.0


func _init(for_car: Car = null) -> void:
	car = for_car
	name = "ContactShadow"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3(-4.0, -1.0, -5.0), Vector3(8.0, 2.0, 10.0))
	if _shader == null:
		_shader = load("res://scripts/car/car_contact_shadow.gdshader")
	_material.shader = _shader
	# Before the car's glass and the tyre marks, which may then draw over it.
	_material.render_priority = -10
	material_override = _material
	mesh = _quads()
	_shape.resize(5)
	_look.resize(5)
	_ray.collision_mask = Car.GROUND_LAYER
	visible = false


func _ready() -> void:
	if car == null:
		return
	_footprint = _measure()
	snap()


## Starts over from where the car is now, after a reset, rewind or teleport.
## fresh_contacts says the wheels' contacts already describe the new place, as after
## a rewind restores them; after reset_to they still describe the old one.
func snap(fresh_contacts := false) -> void:
	if car == null or not car.is_inside_tree():
		return
	_have = false
	_snapped = true
	_ground.fill(0.0)
	# Stale contacts describe where the car was until its next tick, so the tyres start
	# level with the ground plane and the first fresh tick sets them.
	_stale_wheels = 0 if fresh_contacts else 1
	_sample(0.0)
	if fresh_contacts and _have:
		_read_wheels()
	_ground_shown = _ground.duplicate()
	_place(0.0)


func _physics_process(delta: float) -> void:
	_snapped = false
	_sample(delta)


func _process(delta: float) -> void:
	_place(delta)


# Once per physics tick: the ground plane under the car, and each tyre's ground height on it.
func _sample(delta: float) -> void:
	var origin := car.global_position
	_ray.from = origin + Vector3.UP * RAY_UP
	_ray.to = origin - Vector3.UP * RAY_DOWN
	var hit := car.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty() and not _have:
		return
	var n := _normal
	var offset := _offset
	if not hit.is_empty():
		n = hit.normal if hit.normal.y >= 0.0 else -hit.normal
		# Triangle edges step the normal; settle it so the shadow doesn't twitch.
		if _have and delta > 0.0:
			n = _normal.slerp(n, 1.0 - exp(-delta / NORMAL_TIME)).normalized()
		offset = n.dot(hit.position)
	_normal_prev = _normal if _have else n
	_offset_prev = _offset if _have else offset
	_normal = n
	_offset = offset
	_have = true
	# snap() samples with no delta and reads the wheels itself when they are fresh.
	if delta <= 0.0:
		return
	if _stale_wheels > 0:
		_stale_wheels -= 1
		return
	_read_wheels()


func _read_wheels() -> void:
	var xf := car.global_transform
	for i in 4:
		var w: Car.Wheel = car.wheels[i]
		# A tyre in the air keeps the last ground it touched and fades out by height. A
		# contact far from the tyre is left over from before a teleport.
		if w.grounded and (w.contact - xf * w.pivot.position).length_squared() < 1.0:
			_ground[i] = _normal.dot(w.contact) - _offset


# Every rendered frame: the quads under the car's interpolated position.
func _place(delta: float) -> void:
	if not _have:
		visible = false
		return
	var f := Engine.get_physics_interpolation_fraction() if delta > 0.0 and not _snapped else 1.0
	var n := _normal_prev.lerp(_normal, f).normalized()
	var offset := lerpf(_offset_prev, _offset, f)
	var xf := car.global_transform if _snapped else car.get_global_transform_interpolated()
	var back := xf.basis.z - n * xf.basis.z.dot(n)
	if back.length_squared() < 1e-6:
		return
	back = back.normalized()
	var origin := xf.origin - n * (n.dot(xf.origin) - offset)
	var plane := Transform3D(Basis(n.cross(back), n, back), origin + n * LIFT)
	global_transform = plane
	var to_plane := plane.affine_inverse() * xf
	var s := strength()
	var t := car.tuning
	var rise := to_plane.origin.y + LIFT + t.ground_offset()
	var lift01 := clampf(rise / BODY_FADE.y, 0.0, 1.0)
	var spread := BODY_SOFT * (1.0 + lift01)
	var fp := _footprint
	var c := to_plane * fp.get_center()
	_shape[0] = Vector4(c.x, c.z, fp.size.x * 0.5 + spread, fp.size.z * 0.5 + spread)
	_look[0] = Vector4(0.0, BODY_ALPHA * s * (1.0 - smoothstep(BODY_FADE.x, BODY_FADE.y, rise)), 0.0, spread)
	var settle := 1.0 - exp(-delta / TYRE_TIME) if delta > 0.0 else 1.0
	for i in 4:
		var w: Car.Wheel = car.wheels[i]
		_ground_shown[i] = lerpf(_ground_shown[i], _ground[i], settle)
		# to_plane measures from LIFT above the ground plane; _ground_shown from the plane.
		var hub := to_plane * w.pivot.position
		var air := hub.y + LIFT - w.radius - _ground_shown[i]
		var soft := TYRE_SOFT * (1.0 + clampf(air / TYRE_FADE.y, 0.0, 1.0))
		var yaw := w.steered.rotation.y
		var out := -TYRE_OUT if w.left else TYRE_OUT
		_shape[i + 1] = Vector4(hub.x + out, hub.z, w.width * 0.42 + soft, w.radius * 0.38 + soft)
		_look[i + 1] = Vector4(_ground_shown[i], TYRE_ALPHA * s * (1.0 - smoothstep(TYRE_FADE.x, TYRE_FADE.y, air)), yaw, soft)
	_material.set_shader_parameter("shape", _shape)
	_material.set_shader_parameter("look", _look)
	visible = true


# The car's outline on the ground, in its own space, from the body's meshes.
func _measure() -> AABB:
	var t := car.tuning
	var fallback := AABB(Vector3(-t.body_width * 0.5, 0.0, -t.body_length * 0.5), Vector3(t.body_width, 1.0, t.body_length))
	var model := car.model()
	if model == null:
		return fallback
	var box := AABB()
	var first := true
	var inv := car.global_transform.affine_inverse()
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		# Hidden meshes count too: a car built while hidden still needs its outline.
		if mi.mesh == null:
			continue
		var b := (inv * mi.global_transform) * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first or box.size.x < 1.0 or box.size.z < 2.0:
		return fallback
	# Mirrors and spoiler tips stick out past the body; keep to the body's sides.
	var inset := box.size.x * 0.04
	box.position.x += inset
	box.size.x -= inset * 2.0
	return box


static func _quads() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var index := PackedInt32Array()
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for q in 5:
		var base := verts.size()
		for c: Vector2 in corners:
			verts.append(Vector3(c.x, 0.0, c.y))
			uv.append(c)
			uv2.append(Vector2(q, 0.0))
		index.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = index
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
