class_name PlannerView
extends Node3D

const SHADER := preload("res://scripts/drive/planner_view.gdshader")
const STATION_STRIDE := 4
const NODE_STRIDE := 6
const SAMPLE_STRIDE := 7
const NODE_REACHED := 2.0
const ACCEL_GREEN := 1.2

const LIFT_EDGE := 0.09
const LIFT_NODE := 0.11
const LIFT_PLAN := 0.13
const LIFT_CHOSEN := 0.16
const LIFT_TICK := 0.07
const PLAN_WIDTH := 0.5
const CHOSEN_WIDTH := 0.16
const NODE_CHEAP := 0.55
const NODE_DEAR := 0.18
const COST_SCALE := 0.03
const COST_TOP := 6.0
const TICK := 0.5
const LABEL_EVERY := 2
const MAX_TICKS := 10
const MAX_NODES := 320
const BACK := 50.0

const EDGE_COLOR := Color(0.75, 0.85, 1.0, 0.13)
const TICK_COLOR := Color(1.0, 1.0, 1.0, 0.35)
const CHEAP := Color(0.62, 0.97, 1.0)
const MID := Color(0.42, 0.45, 1.0)
const DEAR := Color(0.95, 0.25, 0.85)
const CHOSEN_RING := Color(1.0, 1.0, 1.0, 0.95)

var race: RaceDirector
var competitor: Competitor
var stamp := -9
var build_usec := 0
var build_max_usec := 0
var build_total_usec := 0
var builds := 0
var data := PackedFloat32Array()

var _lines := ArrayMesh.new()
var _ribbons := ArrayMesh.new()
var _nodes := MultiMesh.new()
var _line_inst := MeshInstance3D.new()
var _ribbon_inst := MeshInstance3D.new()
var _node_inst := MultiMeshInstance3D.new()
var _materials: Array[ShaderMaterial] = []
var _labels: Array[Label3D] = []
var _label_at := PackedFloat32Array()
var _line_v := PackedVector3Array()
var _line_c := PackedColorArray()
var _line_u := PackedVector2Array()
var _rib_v := PackedVector3Array()
var _rib_c := PackedColorArray()
var _rib_u := PackedVector2Array()
var _node_buf := PackedFloat32Array()
var _s_ref := 0.0
var _length := 1.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_line_inst.mesh = _lines
	_ribbon_inst.mesh = _ribbons
	_line_inst.material_override = _material(2, false)
	_ribbon_inst.material_override = _material(3, false)
	_nodes.transform_format = MultiMesh.TRANSFORM_3D
	_nodes.use_colors = true
	_nodes.use_custom_data = true
	_nodes.instance_count = MAX_NODES
	_nodes.visible_instance_count = 0
	_nodes.mesh = _disc()
	_node_inst.multimesh = _nodes
	_node_inst.material_override = _material(2, true)
	_node_buf.resize(MAX_NODES * 20)
	for inst: GeometryInstance3D in [_line_inst, _ribbon_inst, _node_inst]:
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)
	_label_at.resize(MAX_TICKS)
	for i in MAX_TICKS:
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.fixed_size = true
		l.pixel_size = 0.0009
		l.font = Graphite.mono(700)
		l.font_size = 22
		l.outline_size = 6
		l.no_depth_test = true
		l.modulate = Color(1, 1, 1, 0.85)
		l.visible = false
		add_child(l)
		_labels.append(l)


func _material(priority: int, instanced: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.render_priority = priority
	mat.set_shader_parameter("use_custom", instanced)
	_materials.append(mat)
	return mat


func _disc() -> ArrayMesh:
	var v := PackedVector3Array()
	var segments := 10
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		v.append(Vector3.ZERO)
		v.append(Vector3(cos(a0), 0, sin(a0)))
		v.append(Vector3(cos(a1), 0, sin(a1)))
	var c := PackedColorArray()
	c.resize(v.size())
	c.fill(Color.WHITE)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


func follow(c: Competitor) -> void:
	if c == competitor:
		return
	competitor = c
	stamp = -9
	clear()


func clear() -> void:
	_lines.clear_surfaces()
	_ribbons.clear_surfaces()
	_nodes.visible_instance_count = 0
	for l in _labels:
		l.visible = false
	data = PackedFloat32Array()


func available() -> bool:
	return competitor != null and competitor.driver != null and race != null and race.in_race()


func _process(_delta: float) -> void:
	if not visible or not available():
		if not data.is_empty():
			clear()
			stamp = -9
		return
	var fresh := race.native.planner_view(competitor.id, stamp)
	if not fresh.is_empty():
		var t0 := Time.get_ticks_usec()
		data = fresh
		stamp = int(fresh[0])
		_build()
		build_usec = Time.get_ticks_usec() - t0
		build_max_usec = maxi(build_max_usec, build_usec)
		build_total_usec += build_usec
		builds += 1
	elif not data.is_empty() and race.native.planner_stamp(competitor.id) < 0:
		clear()
		stamp = -9
	if data.is_empty():
		return
	var cut := _along(competitor.s) - 1.5
	for m in _materials:
		m.set_shader_parameter("cut", cut)
	for i in MAX_TICKS:
		if _labels[i].visible and _label_at[i] < cut:
			_labels[i].visible = false


static func accel_colour(a: float) -> Color:
	if a < 0.0:
		return RacingLineView.colour(-a / RacingLineView.MAX_BRAKE, true)
	return RacingLineView.GO.lerp(RacingLineView.EASE, clampf(1.0 - a / ACCEL_GREEN, 0.0, 1.0))


func _along(s: float) -> float:
	return fposmod(s - _s_ref + BACK, _length) - BACK


func _node(k: int, j: int, lanes: int, node_at: int) -> int:
	return node_at + (k * lanes + j) * NODE_STRIDE


func _pos(b: int, lift: float) -> Vector3:
	return Vector3(data[b], data[b + 1] + lift, data[b + 2])


func _line(at: int, a: Vector3, b: Vector3, ua: float, ub: float, col: Color) -> int:
	_line_v[at] = a
	_line_v[at + 1] = b
	_line_c[at] = col
	_line_c[at + 1] = col
	_line_u[at] = Vector2(ua, 0)
	_line_u[at + 1] = Vector2(ub, 0)
	return at + 2


func _build() -> void:
	var lanes := int(data[1])
	var stations := int(data[2])
	var chosen := int(data[3])
	var samples := int(data[4])
	var st_at := int(data[12])
	var node_at := int(data[13])
	var sample_at := int(data[14])
	_length = race.line.length if race.line != null else 1e6
	_s_ref = data[sample_at + 6] if samples > 0 else data[st_at + 3]
	var horizon := maxf(data[st_at + (stations - 1) * STATION_STRIDE], 0.5)
	var start := Vector3(data[7], data[8] + LIFT_EDGE, data[9])
	var st_along := PackedFloat32Array()
	st_along.resize(stations)
	for k in stations:
		st_along[k] = _along(data[st_at + k * STATION_STRIDE + 3])

	var n := 0
	var size := stations * lanes * lanes * 2 + MAX_TICKS * 2
	_line_v.resize(size)
	_line_c.resize(size)
	_line_u.resize(size)
	for k in stations:
		for j in lanes:
			var b := _node(k, j, lanes, node_at)
			var mask := int(data[b + 5])
			if mask == 0:
				continue
			var to := _pos(b, LIFT_EDGE)
			if k == 0:
				n = _line(n, start, to, 0.0, st_along[0], EDGE_COLOR)
				continue
			var i := 0
			while mask != 0:
				if mask & 1:
					n = _line(n, _pos(_node(k - 1, i, lanes, node_at), LIFT_EDGE), to, st_along[k - 1], st_along[k], EDGE_COLOR)
				mask >>= 1
				i += 1

	var ticks := 0
	var next_tick := TICK
	var tick_index := 1
	for k in range(1, stations):
		var t0 := data[st_at + (k - 1) * STATION_STRIDE]
		var t1 := data[st_at + k * STATION_STRIDE]
		while next_tick <= t1 and ticks < MAX_TICKS:
			if next_tick >= t0 and t1 > t0:
				var u := (next_tick - t0) / (t1 - t0)
				var first := -1
				var last := -1
				for j in lanes:
					if data[_node(k - 1, j, lanes, node_at) + 4] > 0.0 and data[_node(k, j, lanes, node_at) + 4] > 0.0:
						if first < 0:
							first = j
						last = j
				if first >= 0 and last > first:
					var pa := _pos(_node(k - 1, first, lanes, node_at), LIFT_TICK).lerp(_pos(_node(k, first, lanes, node_at), LIFT_TICK), u)
					var pb := _pos(_node(k - 1, last, lanes, node_at), LIFT_TICK).lerp(_pos(_node(k, last, lanes, node_at), LIFT_TICK), u)
					var at := lerpf(st_along[k - 1], st_along[k], u)
					n = _line(n, pa, pb, at, at, TICK_COLOR)
					if tick_index % LABEL_EVERY == 0:
						var label := _labels[ticks]
						label.text = "+%.0f s" % next_tick
						label.position = pb + (pb - pa).normalized() * 0.8 + Vector3(0, 0.4, 0)
						label.visible = true
						_label_at[ticks] = at
						ticks += 1
			next_tick += TICK
			tick_index += 1
	for i in range(ticks, MAX_TICKS):
		_labels[i].visible = false

	_lines.clear_surfaces()
	if n > 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _line_v.slice(0, n)
		arrays[Mesh.ARRAY_COLOR] = _line_c.slice(0, n)
		arrays[Mesh.ARRAY_TEX_UV] = _line_u.slice(0, n)
		_lines.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)

	var instances := 0
	for k in stations:
		var lo := INF
		for j in lanes:
			var b := _node(k, j, lanes, node_at)
			if data[b + 4] > 0.0:
				lo = minf(lo, data[b + 3])
		var fade := lerpf(1.0, 0.5, data[st_at + k * STATION_STRIDE] / horizon)
		for j in lanes:
			var b := _node(k, j, lanes, node_at)
			var state := data[b + 4]
			if state <= 0.0 or instances >= MAX_NODES:
				continue
			var t := clampf(log(1.0 + maxf(data[b + 3] - lo, 0.0) / COST_SCALE) / log(1.0 + COST_TOP / COST_SCALE), 0.0, 1.0)
			var col := CHEAP.lerp(MID, t * 2.0) if t < 0.5 else MID.lerp(DEAR, t * 2.0 - 1.0)
			col.a = (0.9 if state >= NODE_REACHED else 0.3) * fade
			_put_node(instances, _pos(b, LIFT_NODE), lerpf(NODE_CHEAP, NODE_DEAR, t), col, st_along[k])
			instances += 1
	for k in chosen:
		var j := int(data[st_at + k * STATION_STRIDE + 2])
		if j < 0 or instances >= MAX_NODES:
			continue
		_put_node(instances, _pos(_node(k, j, lanes, node_at), LIFT_NODE - 0.01), NODE_CHEAP + 0.14, CHOSEN_RING, st_along[k])
		instances += 1
	_nodes.buffer = _node_buf
	_nodes.visible_instance_count = instances

	var r := 0
	var rsize := samples * 6 + chosen * 6
	_rib_v.resize(rsize)
	_rib_c.resize(rsize)
	_rib_u.resize(rsize)
	var prev := Vector3.ZERO
	var prev_side := Vector3.ZERO
	var prev_col := Color()
	var prev_at := 0.0
	for k in samples:
		var b := sample_at + k * SAMPLE_STRIDE
		var p := _pos(b, LIFT_PLAN)
		var ahead := _pos(sample_at + mini(k + 1, samples - 1) * SAMPLE_STRIDE, LIFT_PLAN)
		var behind := _pos(sample_at + maxi(k - 1, 0) * SAMPLE_STRIDE, LIFT_PLAN)
		var dir := Vector3(ahead.x - behind.x, 0, ahead.z - behind.z)
		var side := Vector3(-dir.z, 0, dir.x).normalized() * (PLAN_WIDTH * 0.5)
		var col := accel_colour(data[b + 5])
		col.a = 0.95 * clampf(float(samples - 1 - k) / 12.0, 0.0, 1.0)
		var at := _along(data[b + 6])
		if k > 0:
			r = _quad(r, prev - prev_side, prev + prev_side, p + side, p - side, prev_col, col, prev_at, at)
		prev = p
		prev_side = side
		prev_col = col
		prev_at = at
	for k in range(1, chosen):
		var ja := int(data[st_at + (k - 1) * STATION_STRIDE + 2])
		var jb := int(data[st_at + k * STATION_STRIDE + 2])
		if ja < 0 or jb < 0:
			continue
		var a := _pos(_node(k - 1, ja, lanes, node_at), LIFT_CHOSEN)
		var c := _pos(_node(k, jb, lanes, node_at), LIFT_CHOSEN)
		var dir := Vector3(c.x - a.x, 0, c.z - a.z)
		var side := Vector3(-dir.z, 0, dir.x).normalized() * (CHOSEN_WIDTH * 0.5)
		var col_a := accel_colour(_accel_along(st_along[k - 1], sample_at, samples))
		var col_c := accel_colour(_accel_along(st_along[k], sample_at, samples))
		r = _quad(r, a - side, a + side, c + side, c - side, col_a, col_c, st_along[k - 1], st_along[k])
	_ribbons.clear_surfaces()
	if r > 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _rib_v.slice(0, r)
		arrays[Mesh.ARRAY_COLOR] = _rib_c.slice(0, r)
		arrays[Mesh.ARRAY_TEX_UV] = _rib_u.slice(0, r)
		_ribbons.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func _accel_along(at: float, sample_at: int, samples: int) -> float:
	var lo := 0
	var hi := samples - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _along(data[sample_at + mid * SAMPLE_STRIDE + 6]) <= at:
			lo = mid
		else:
			hi = mid
	return data[sample_at + lo * SAMPLE_STRIDE + 5]


func _put_node(i: int, p: Vector3, radius: float, col: Color, at: float) -> void:
	var o := i * 20
	_node_buf[o] = radius
	_node_buf[o + 1] = 0.0
	_node_buf[o + 2] = 0.0
	_node_buf[o + 3] = p.x
	_node_buf[o + 4] = 0.0
	_node_buf[o + 5] = 1.0
	_node_buf[o + 6] = 0.0
	_node_buf[o + 7] = p.y
	_node_buf[o + 8] = 0.0
	_node_buf[o + 9] = 0.0
	_node_buf[o + 10] = radius
	_node_buf[o + 11] = p.z
	_node_buf[o + 12] = col.r
	_node_buf[o + 13] = col.g
	_node_buf[o + 14] = col.b
	_node_buf[o + 15] = col.a
	_node_buf[o + 16] = at
	_node_buf[o + 17] = 0.0
	_node_buf[o + 18] = 0.0
	_node_buf[o + 19] = 0.0


func _quad(at: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cc: Color, ua: float, uc: float) -> int:
	_rib_v[at] = a
	_rib_v[at + 1] = b
	_rib_v[at + 2] = c
	_rib_v[at + 3] = a
	_rib_v[at + 4] = c
	_rib_v[at + 5] = d
	_rib_c[at] = ca
	_rib_c[at + 1] = ca
	_rib_c[at + 2] = cc
	_rib_c[at + 3] = ca
	_rib_c[at + 4] = cc
	_rib_c[at + 5] = cc
	_rib_u[at] = Vector2(ua, 0)
	_rib_u[at + 1] = Vector2(ua, 0)
	_rib_u[at + 2] = Vector2(uc, 0)
	_rib_u[at + 3] = Vector2(ua, 0)
	_rib_u[at + 4] = Vector2(uc, 0)
	_rib_u[at + 5] = Vector2(uc, 0)
	return at + 6


func accel_at_sample(k: int) -> float:
	var samples := int(data[4]) if data.size() > 4 else 0
	if k < 0 or k >= samples:
		return NAN
	return data[int(data[14]) + k * SAMPLE_STRIDE + 5]


func colour_at_sample(k: int) -> Color:
	return accel_colour(accel_at_sample(k))
