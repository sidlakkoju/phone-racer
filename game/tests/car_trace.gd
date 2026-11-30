extends SceneTree

const RATE := 120.0
const RIDE_HEIGHT := 0.42
const OPEN_START := Vector3(-400.0, 0.42, 900.0)
const PROBE_START := Vector3(0.0, 0.42, 1500.0)
const ALL := ["launch", "step_steer", "sine_steer", "trail_brake", "lift_oversteer", "grass"]
const DURATION := {
	"launch": 11.0,
	"step_steer": 3.5,
	"sine_steer": 6.0,
	"trail_brake": 3.0,
	"lift_oversteer": 3.5,
	"grass": 3.0,
}
const SPEED := {
	"launch": 0.0,
	"step_steer": 25.0,
	"sine_steer": 30.0,
	"trail_brake": 40.0,
	"lift_oversteer": 30.0,
	"grass": 20.0,
}
const GEAR := {
	"launch": 1,
	"step_steer": 3,
	"sine_steer": 4,
	"trail_brake": 5,
	"lift_oversteer": 4,
	"grass": 2,
}

var world: Node3D
var track: RaceTrack
var car: Car
var probe: Node
var probe_car: Car
var out_dir := ""
var queue: Array = []
var scenario := ""
var phase := "probe"
var tick := 0
var ticks := 0
var start_xform := Transform3D()
var start_note := ""
var rows := PackedStringArray()
var order: Array = []
var order_note := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("res://").path_join("../logs/parity").simplify_path()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var which := OS.get_environment("SCENARIO")
	if which == "" or which == "all":
		queue = ALL.duplicate()
	elif which in ALL:
		queue = [which]
	else:
		push_error("unknown SCENARIO %s" % which)
		quit(1)
		return
	world = Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	track = RaceTrack.new()
	world.add_child(track)
	get_root().add_child(world)


func _physics_process(_delta: float) -> bool:
	match phase:
		"probe":
			_probe_tick()
		"spawn":
			_spawn()
		"run":
			_run_tick()
	return false


func _probe_tick() -> void:
	if tick == 0:
		var s := GDScript.new()
		s.source_code = "extends Node\nvar sink: Array\nfunc _physics_process(_d):\n\tsink.append([\"node\", Engine.get_physics_frames()])\n"
		s.reload()
		probe = Node.new()
		probe.set_script(s)
		probe.set("sink", order)
		world.add_child(probe)
		probe_car = _make_car()
		probe_car.set_physics_process(false)
		probe_car.reset_to(Transform3D(Basis(), PROBE_START))
	else:
		order.append(["tree", Engine.get_physics_frames()])
	if tick == 2:
		_write_body()
	if tick == 5:
		order_note = _order_conclusion()
		print(order_note)
		probe.queue_free()
		probe_car.queue_free()
		_write_track()
		phase = "spawn"
	tick += 1


func _order_conclusion() -> String:
	var tree_first := 0
	var node_first := 0
	var frames := {}
	for e in order:
		if not frames.has(e[1]):
			frames[e[1]] = e[0]
	for f in frames:
		var seen := []
		for e in order:
			if e[1] == f:
				seen.append(e[0])
		if seen.size() < 2:
			continue
		if seen[0] == "tree":
			tree_first += 1
		else:
			node_first += 1
	if tree_first > 0 and node_first == 0:
		return "SceneTree._physics_process runs BEFORE node _physics_process in every physics frame (measured %d frames), and the physics step runs after both; so each row is the state the car sees at the start of that tick plus the inputs it uses in that same tick" % tree_first
	return "tick order measurement inconclusive: tree_first=%d node_first=%d" % [tree_first, node_first]


func _make_car() -> Car:
	var c := Car.new()
	c.tuning = CarTuning.new()
	c.track = track
	world.add_child(c)
	return c


func _spawn() -> void:
	if queue.is_empty():
		quit()
		return
	scenario = queue.pop_front()
	start_xform = _start_for(scenario)
	car = _make_car()
	car.set_physics_process(false)
	car.reset_to(start_xform)
	ticks = int(round(DURATION[scenario] * RATE))
	tick = 0
	rows = PackedStringArray()
	phase = "run"


func _start_for(s: String) -> Transform3D:
	if s == "launch":
		return track.start_transform()
	if s == "grass":
		return _grass_start()
	return Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), OPEN_START)


func _grass_start() -> Transform3D:
	var n := track.points.size()
	for i in n:
		if track.curbed[i] == 0 or absf(track.curvature[i]) <= RaceTrack.CURB_CURVATURE:
			continue
		var s := wrapi(i - 10, 0, n)
		for yaw: float in [deg_to_rad(10.0), deg_to_rad(-10.0)]:
			var dir := track.tangents[s].rotated(Vector3.UP, yaw)
			dir.y = 0.0
			dir = dir.normalized()
			if _crosses(track.points[s], dir, s):
				start_note = "grass start track_index=%d yaw_from_tangent_deg=%s" % [s, _f(rad_to_deg(yaw))]
				return Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3(track.points[s].x, RIDE_HEIGHT, track.points[s].z))
	push_error("no grass start found")
	return track.start_transform()


func _crosses(p0: Vector3, dir: Vector3, hint: int) -> bool:
	var saw_curb := false
	for step in 90:
		var p := p0 + dir * (step * 0.5)
		hint = track.nearest(p, hint)
		var kind := track.surface_kind(p, hint)
		if step == 0 and kind != RaceTrack.Surface.ROAD:
			return false
		if kind == RaceTrack.Surface.CURB:
			saw_curb = true
		if kind == RaceTrack.Surface.GRASS:
			return saw_curb
	return false


func _inputs(s: String, k: int) -> Vector3:
	var t := float(k) / RATE
	match s:
		"launch":
			return Vector3(1.0, 0.0, 0.0) if t < 8.0 else Vector3(0.0, 1.0, 0.0)
		"step_steer":
			return Vector3(0.3, 0.0, 0.5 if t >= 0.5 else 0.0)
		"sine_steer":
			return Vector3(0.4, 0.0, 0.6 * sin(TAU * 0.5 * t))
		"trail_brake":
			return Vector3(0.0, 1.0, 0.0) if t < 1.0 else Vector3(0.0, 0.5, 0.4)
		"lift_oversteer":
			return Vector3(1.0, 0.0, 0.8) if t < 1.5 else Vector3(0.0, 0.0, 0.8)
		"grass":
			return Vector3(0.5, 0.0, 0.0)
	return Vector3.ZERO


func _run_tick() -> void:
	if tick == 0:
		var v0: float = SPEED[scenario]
		car.reset_to(start_xform)
		car.linear_velocity = -start_xform.basis.z * v0
		car.angular_velocity = Vector3.ZERO
		for w in car.wheels:
			w.spin = v0 / Car.WHEEL_RADIUS
		car.gear = GEAR[scenario]
		car.set_physics_process(true)
		_begin_rows(v0)
	var inp := _inputs(scenario, tick)
	car.input_throttle = inp.x
	car.input_brake = inp.y
	car.input_steer = inp.z
	rows.append(_row(inp))
	if tick >= ticks:
		_finish()
		return
	tick += 1


func _begin_rows(v0: float) -> void:
	var b := start_xform.basis
	var o := start_xform.origin
	rows.append("# scenario=%s godot=%s physics_engine=%s ticks_per_second=%d rows=%d" % [scenario, Engine.get_version_info().string, ProjectSettings.get_setting("physics/3d/physics_engine"), Engine.physics_ticks_per_second, ticks + 1])
	rows.append("# " + order_note)
	rows.append("# row k: body and car internal state at the start of tick k (after the physics step of tick k-1 and the car update of tick k-1), plus the inputs set for tick k; t = k / 120 exactly")
	rows.append("# values are String.num_scientific (shortest round-trip of the double value), at least as precise as %.9g")
	rows.append("# start origin=%s,%s,%s basis_x=%s,%s,%s basis_y=%s,%s,%s basis_z=%s,%s,%s" % [_f(o.x), _f(o.y), _f(o.z), _f(b.x.x), _f(b.x.y), _f(b.x.z), _f(b.y.x), _f(b.y.y), _f(b.y.z), _f(b.z.x), _f(b.z.y), _f(b.z.z)])
	rows.append("# start linear_velocity=-basis_z*%s angular_velocity=0 wheel_spin=%s gear=%d all other car state fresh (Car.new + reset_to); car.track=RaceTrack; tuning=CarTuning.new()" % [_f(v0), _f(v0 / Car.WHEEL_RADIUS), GEAR[scenario]])
	if scenario == "grass":
		rows.append("# " + start_note)
	elif scenario != "launch":
		rows.append("# open flat ground outside RaceTrack.bounds, so surface grip is 1.0 (kind ROAD) everywhere")
	else:
		rows.append("# RaceTrack.start_transform() (origin y=0.7, car drops onto its wheels)")
	var cols := PackedStringArray(["tick", "t", "throttle", "brake", "steer", "px", "py", "pz", "qx", "qy", "qz", "qw", "vx", "vy", "vz", "wx", "wy", "wz", "gear", "engine_rpm", "steer_angle", "shifting"])
	for i in 4:
		for c in ["spin", "compression", "load", "fx", "fy", "slip_ratio", "slip_angle", "surface", "tc_cut", "abs_cut"]:
			cols.append("w%d_%s" % [i, c])
	cols.append_array(["speed", "body_slip", "since_shift", "reverse_timer", "limiter", "tc_active", "abs_active"])
	for i in 4:
		for c in ["grounded", "surface_kind", "grip_usage", "prev_compression", "drive_torque", "brake_torque", "track_hint"]:
			cols.append("w%d_%s" % [i, c])
	rows.append(",".join(cols))


func _row(inp: Vector3) -> String:
	var xf := car.global_transform
	var q := xf.basis.get_rotation_quaternion()
	var v := car.linear_velocity
	var av := car.angular_velocity
	var r := PackedStringArray([str(tick), _f(float(tick) / RATE), _f(inp.x), _f(inp.y), _f(inp.z)])
	for x in [xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w, v.x, v.y, v.z, av.x, av.y, av.z]:
		r.append(_f(x))
	r.append(str(car.gear))
	r.append_array([_f(car.engine_rpm), _f(car.steer_angle), _f(car.shifting)])
	for w in car.wheels:
		for x in [w.spin, w.compression, w.load, w.fx, w.fy, w.slip_ratio, w.slip_angle, w.surface, w.tc_cut, w.abs_cut]:
			r.append(_f(x))
	r.append_array([_f(car.speed), _f(car.body_slip), _f(car._since_shift), _f(car._reverse_timer), str(int(car.limiter)), str(int(car.tc_active)), str(int(car.abs_active))])
	for w in car.wheels:
		r.append_array([str(int(w.grounded)), str(w.surface_kind), _f(w.grip_usage), _f(w.prev_compression), _f(w.drive_torque), _f(w.brake_torque), str(w.track_hint)])
	return ",".join(r)


func _finish() -> void:
	var path := out_dir.path_join("%s.csv" % scenario)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("\n".join(rows) + "\n")
	f.close()
	print("wrote %s (%d ticks)" % [path, ticks + 1])
	car.queue_free()
	car = null
	phase = "spawn"


func _f(x: float) -> String:
	return String.num_scientific(x)


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _b(b: Basis) -> Dictionary:
	return {"x": _v(b.x), "y": _v(b.y), "z": _v(b.z)}


func _jsonable(x: Variant) -> Variant:
	if x is Vector3:
		return _v(x)
	if x is Vector2:
		return [x.x, x.y]
	if x is Basis:
		return _b(x)
	if typeof(x) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_NIL]:
		return x
	return str(x)


func _write_body() -> void:
	var st := PhysicsServer3D.body_get_direct_state(probe_car.get_rid())
	var physics := {}
	for p in ProjectSettings.get_property_list():
		var key: String = p.name
		if key.begins_with("physics/"):
			physics[key] = _jsonable(ProjectSettings.get_setting(key))
	var data := {
		"note": "read from PhysicsServer3D.body_get_direct_state on a fresh Car (CarTuning.new()) with identity basis; Basis values given as columns x, y, z",
		"mass": probe_car.mass,
		"inverse_mass": st.inverse_mass,
		"node_center_of_mass": _v(probe_car.center_of_mass),
		"center_of_mass_local": _v(st.center_of_mass_local),
		"center_of_mass_global_offset": _v(st.center_of_mass),
		"inverse_inertia": _v(st.inverse_inertia),
		"inverse_inertia_tensor": _b(st.inverse_inertia_tensor),
		"principal_inertia_axes": _b(st.principal_inertia_axes),
		"node_inertia": _v(probe_car.inertia),
		"body_basis_at_read": _b(st.transform.basis),
		"total_gravity": _v(st.total_gravity),
		"total_linear_damp": st.total_linear_damp,
		"total_angular_damp": st.total_angular_damp,
		"step": st.step,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"default_gravity": ProjectSettings.get_setting("physics/3d/default_gravity"),
		"default_gravity_vector": _v(ProjectSettings.get_setting("physics/3d/default_gravity_vector")),
		"default_linear_damp": ProjectSettings.get_setting("physics/3d/default_linear_damp"),
		"default_angular_damp": ProjectSettings.get_setting("physics/3d/default_angular_damp"),
		"car_linear_damp_mode_replace": probe_car.linear_damp_mode == RigidBody3D.DAMP_MODE_REPLACE,
		"car_linear_damp": probe_car.linear_damp,
		"car_angular_damp_mode_replace": probe_car.angular_damp_mode == RigidBody3D.DAMP_MODE_REPLACE,
		"car_angular_damp": probe_car.angular_damp,
		"body_size": _v(Car.BODY_SIZE),
		"friction": probe_car.physics_material_override.friction,
		"continuous_cd": probe_car.continuous_cd,
		"physics_settings": physics,
	}
	var f := FileAccess.open(out_dir.path_join("body.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  ", true, true) + "\n")
	f.close()


func _write_track() -> void:
	var pts := []
	var tans := []
	for p in track.points:
		pts.append(_v(p))
	for t in track.tangents:
		tans.append(_v(t))
	var data := {
		"n": track.points.size(),
		"length": track.length,
		"points": pts,
		"tangents": tans,
		"curvature": Array(track.curvature),
		"curbed": Array(track.curbed),
		"bounds": {"x": track.bounds.position.x, "y": track.bounds.position.y, "w": track.bounds.size.x, "h": track.bounds.size.y},
		"half_width": RaceTrack.HALF_WIDTH,
		"curb_width": RaceTrack.CURB_WIDTH,
		"road_grip": RaceTrack.ROAD_GRIP,
		"curb_grip": RaceTrack.CURB_GRIP,
		"grass_grip": RaceTrack.GRASS_GRIP,
	}
	var f := FileAccess.open(out_dir.path_join("track.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "", false, true) + "\n")
	f.close()
