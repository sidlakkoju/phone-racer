class_name RacingLineView
extends MeshInstance3D

const AHEAD := 260.0
const BEHIND := 4.0
const STEP := 1.0
const SPACING := 2.0
const SMOOTH := 3
const LIFT := 0.03
const ARM_WIDTH := 0.55
const ARM_DEPTH := 0.8
const THICKNESS := 0.34
const HEIGHT := 0.06
const GROW_FROM := 15.0
const GROW_RATE := 1.0 / 70.0
const GROW_MAX := 3.2
const TARGET_GRIP := 0.96
const TARGET_BRAKE := 0.92
const ACCEL_MAX := 9.0
const ACCEL_FALL := 0.11
const ACCEL_MIN := 1.2
const RISE := 0.02
const MAX_BRAKE := 10.0
const HORIZON := 160
const BLEND_RATE := 8.0
const GO := Color(0.25, 0.85, 0.4)
const EASE := Color(1.0, 0.82, 0.2)
const SLOW := Color(1.0, 0.5, 0.12)
const BRAKE := Color(0.95, 0.18, 0.14)

var car: Car
var race: RaceDirector
var track: RaceTrack

var _pos := PackedVector3Array()
var _tan := PackedVector3Array()
var _side := PackedVector3Array()
var _slope := PackedFloat32Array()
var _speed := PackedFloat32Array()
var _idx := -1
var _chevrons := MultiMeshInstance3D.new()
var _scan := NativeLineScan.new()
var _colors := PackedColorArray()
var _refresh_frame := -1
var _shown := PackedColorArray()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chevrons.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _chevron_mesh()
	mm.instance_count = int(AHEAD / SPACING) + int(BEHIND / SPACING) + 4
	mm.visible_instance_count = 0
	_chevrons.multimesh = mm
	_chevrons.custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 2e3, 2e5))
	add_child(_chevrons)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 1
	_chevrons.material_override = mat
	_rebuild()


func refresh() -> void:
	_refresh_frame = Engine.get_process_frames() + 1


func _rebuild() -> void:
	if race == null or race.native == null:
		return
	var raw := race.native.line_positions()
	var speeds := race.native.line_speeds(TARGET_GRIP, TARGET_BRAKE)
	var n := raw.size()
	if n < 8:
		return
	var smooth := PackedVector2Array()
	smooth.resize(n)
	for i in n:
		var acc := Vector2.ZERO
		var wsum := 0.0
		for k in range(-SMOOTH * 2, SMOOTH * 2 + 1):
			var w := exp(-float(k * k) / float(2 * SMOOTH * SMOOTH))
			var p := raw[posmod(i + k, n)]
			acc += Vector2(p.x, p.z) * w
			wsum += w
		smooth[i] = acc / wsum
	var cum := PackedFloat32Array()
	cum.resize(n + 1)
	for i in n:
		cum[i + 1] = cum[i] + smooth[i].distance_to(smooth[(i + 1) % n])
	var total := cum[n]
	var count := int(total / STEP)
	_pos.resize(count)
	_tan.resize(count)
	_side.resize(count)
	_slope.resize(count)
	_speed.resize(count)
	var j := 0
	for m in count:
		var s := m * total / count
		while cum[j + 1] < s:
			j += 1
		var u := (s - cum[j]) / maxf(cum[j + 1] - cum[j], 1e-4)
		var p := _catmull(smooth[posmod(j - 1, n)], smooth[j], smooth[(j + 1) % n], smooth[(j + 2) % n], u)
		_pos[m] = Vector3(p.x, raw[j].y, p.y)
		_speed[m] = lerpf(speeds[j], speeds[(j + 1) % n], u)
	var probes := PackedVector2Array()
	probes.resize(count * 3)
	for m in count:
		var a := _pos[posmod(m - 1, count)]
		var b := _pos[(m + 1) % count]
		var t := (b - a).normalized()
		_tan[m] = t
		var side := Vector3(-t.z, 0, t.x).normalized()
		_side[m] = side
		probes[m * 3] = Vector2(_pos[m].x, _pos[m].z)
		probes[m * 3 + 1] = Vector2(_pos[m].x + side.x, _pos[m].z + side.z)
		probes[m * 3 + 2] = Vector2(_pos[m].x - side.x, _pos[m].z - side.z)
	if track != null and track.native != null:
		var h := track.native.heights_at(probes)
		for m in count:
			_pos[m].y = h[m * 3]
			_slope[m] = (h[m * 3 + 1] - h[m * 3 + 2]) * 0.5
	_shown.resize(count)
	_shown.fill(GO)
	_idx = -1
	_scan.configure(_speed, HORIZON, STEP, MAX_BRAKE, ACCEL_MAX, ACCEL_FALL, ACCEL_MIN, RISE)


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


static func colour(r: float, at_limit: bool) -> Color:
	if r >= 0.9:
		return BRAKE
	if r >= 0.6:
		return SLOW.lerp(BRAKE, (r - 0.6) / 0.3)
	if r >= 0.3:
		return EASE.lerp(SLOW, (r - 0.3) / 0.3)
	if at_limit:
		return EASE
	return GO.lerp(EASE, clampf((r - 0.15) / 0.15, 0.0, 1.0))


func project(start: int, speed: float, count: int) -> PackedColorArray:
	_colors.resize(count)
	var scan := _scan.project(start, speed, count)
	for k in count:
		_colors[k] = colour(scan[k * 2], scan[k * 2 + 1] > 0.5)
	return _colors


func _locate(p: Vector3) -> int:
	var n := _pos.size()
	var best := _idx if _idx >= 0 else 0
	var best_d := Vector2(p.x, p.z).distance_squared_to(Vector2(_pos[best].x, _pos[best].z))
	if _idx < 0 or best_d > 900.0:
		for i in range(0, n, 5):
			var d := Vector2(p.x, p.z).distance_squared_to(Vector2(_pos[i].x, _pos[i].z))
			if d < best_d:
				best_d = d
				best = i
	var improved := true
	while improved:
		improved = false
		for step in [-1, 1]:
			var k := posmod(best + step, n)
			var d := Vector2(p.x, p.z).distance_squared_to(Vector2(_pos[k].x, _pos[k].z))
			if d < best_d:
				best_d = d
				best = k
				improved = true
	return best


func _chevron_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var top := Color(1, 1, 1, 1)
	var face := Color(0.75, 0.75, 0.75, 1)
	var lift := Vector3(0, HEIGHT, 0)
	for sgn in [-1.0, 1.0]:
		var tip_back := Vector3(sgn * ARM_WIDTH, 0.0, -ARM_DEPTH)
		var apex_back := Vector3.ZERO
		var tip_front := Vector3(sgn * ARM_WIDTH, 0.0, -ARM_DEPTH + THICKNESS)
		var apex_front := Vector3(0.0, 0.0, THICKNESS)
		for q in [[apex_back + lift, apex_front + lift, tip_front + lift, tip_back + lift, top], [apex_back, tip_back, tip_back + lift, apex_back + lift, face]]:
			for v in [q[0], q[1], q[2], q[0], q[2], q[3]]:
				verts.append(v)
				cols.append(q[4])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func blended(k: int) -> Color:
	return _shown[posmod(_idx + maxi(k, 0), _pos.size())]


func _process(delta: float) -> void:
	if _refresh_frame >= 0 and Engine.get_process_frames() >= _refresh_frame:
		_refresh_frame = -1
		_rebuild()
		return
	var mm := _chevrons.multimesh
	if not visible or car == null or _pos.is_empty():
		mm.visible_instance_count = 0
		return
	var n := _pos.size()
	# Hold a mid-blend colour, but allow rewind and enabling the line while paused.
	var next := _locate(car.global_position)
	if get_tree().paused and next == _idx and mm.visible_instance_count > 0:
		return
	_idx = next
	var steps := int(AHEAD / STEP) + 2
	var colors := project(_idx, maxf(car.speed, 0.0), steps)
	var blend := 1.0 if get_tree().paused else 1.0 - exp(-delta * BLEND_RATE)
	for k in steps:
		var m := (_idx + k) % n
		_shown[m] = _shown[m].lerp(colors[k], blend)
	var phase := fmod(float(_idx) * STEP, SPACING)
	var back := int((BEHIND + phase) / STEP)
	var dist := -float(back) * STEP
	var stride := int(round(SPACING / STEP))
	var k := -back
	var count := 0
	var capacity := mm.instance_count
	while dist < AHEAD and count < capacity:
		var m := posmod(_idx + k, n)
		var c: Color = _shown[posmod(_idx + maxi(k, 0), n)]
		var fade_in := clampf((dist + BEHIND) / BEHIND, 0.0, 1.0)
		var fade_out := clampf((AHEAD - dist) / 60.0, 0.0, 1.0)
		c.a = 0.9 * minf(fade_in, fade_out)
		var scale := clampf(1.0 + (dist - GROW_FROM) * GROW_RATE, 1.0, GROW_MAX)
		var basis := Basis((_side[m] + Vector3(0, _slope[m], 0)) * scale, Vector3.UP * scale, _tan[m] * scale)
		mm.set_instance_transform(count, Transform3D(basis, _pos[m] + Vector3(0, LIFT, 0)))
		mm.set_instance_color(count, c)
		count += 1
		dist += stride * STEP
		k += stride
	mm.visible_instance_count = count
