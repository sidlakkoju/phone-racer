class_name TyreMarks
extends MultiMeshInstance3D

const CAPACITY := 16384
const FADE_SECONDS := 90.0
const MIN_STEP := 0.3
const MAX_STEP := 3.0
const LIFT := 0.02
const SLIP_START := 1.2
const LOCK_START := 1.4
## Sand takes a rut from any tyre that rolls over it, drawn in longer pieces.
const RUT_STEP := 0.45
const RUT_WIDTH := 1.35

var cars: Callable

var _next := 0
var _filled := 0
var _last := {}
var _clock := 0.0
var _material := ShaderMaterial.new()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y
	var path := "res://scripts/world/tyre_marks.gdshader"
	_material.shader = Graphics.ground_shader(path) if Graphics.ground_aa() else load(path)
	_material.set_shader_parameter("fade_seconds", FADE_SECONDS)
	quad.material = _material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = CAPACITY
	mm.visible_instance_count = 0
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 2e3, 2e5))


func _process(delta: float) -> void:
	_clock += delta
	_material.set_shader_parameter("now", _clock)
	if not cars.is_valid():
		return
	for car: Car in cars.call():
		if not is_instance_valid(car) or not car.visible:
			continue
		_track_car(car)


func _track_car(car: Car) -> void:
	var t := car.tuning
	var id := car.get_instance_id()
	var prev: Array = _last.get(id, [])
	if prev.size() != car.wheels.size():
		prev.resize(car.wheels.size())
	for i in car.wheels.size():
		var w: Car.Wheel = car.wheels[i]
		var strength := 0.0
		if w.grounded and w.load > 200.0 and (w.surface_kind == RaceTrack.Surface.ROAD or w.surface_kind == RaceTrack.Surface.CURB):
			var ratio := absf(w.slip_ratio) / maxf(t.peak_slip_ratio, 0.01)
			var lateral := absf(tan(w.slip_angle)) / maxf(tan(deg_to_rad(t.peak_slip_angle_deg)), 0.01)
			strength = maxf(clampf((ratio - LOCK_START) / 2.5, 0.0, 1.0), clampf((lateral - SLIP_START) / 1.2, 0.0, 1.0))
			strength = maxf(strength, clampf((w.grip_usage - 1.15) / 0.8, 0.0, 1.0) * 0.6)
		var rut := w.grounded and w.sand > 0.25 and w.depth <= 0.0 and w.load > 200.0
		if rut:
			strength = clampf(0.35 + w.sunk * 9.0, 0.0, 1.0) * smoothstep(0.25, 0.6, w.sand)
		if strength <= 0.02:
			prev[i] = null
			continue
		var p := w.contact + w.normal * LIFT
		if prev[i] == null:
			prev[i] = [p, strength]
			continue
		var a: Vector3 = prev[i][0]
		var seg := p - a
		var len := seg.length()
		if len < (RUT_STEP if rut else MIN_STEP):
			continue
		if len > MAX_STEP:
			prev[i] = [p, strength]
			continue
		var width := w.width if w.width > 0.0 else 0.26
		_emit(a, p, w.normal, (strength + float(prev[i][1])) * 0.5, width * RUT_WIDTH if rut else width, 1.0 + w.damp if rut else 0.0)
		prev[i] = [p, strength]
	_last[id] = prev


func _emit(a: Vector3, b: Vector3, n: Vector3, strength: float, width: float, sand := 0.0) -> void:
	var along := b - a
	var len := along.length()
	var z := along / len
	var x := n.cross(z).normalized()
	var y := z.cross(x).normalized()
	var basis := Basis(x * width, y, z * (len + 0.04))
	var mm := multimesh
	mm.set_instance_transform(_next, Transform3D(basis, (a + b) * 0.5))
	mm.set_instance_custom_data(_next, Color(_clock, strength, randf(), sand))
	_next = (_next + 1) % CAPACITY
	_filled = mini(_filled + 1, CAPACITY)
	mm.visible_instance_count = _filled
