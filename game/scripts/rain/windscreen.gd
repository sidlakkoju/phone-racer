extends Node3D
## The blade and the water use the same coordinate system in metres on the
## sloped screen. The original exterior glass is hidden by the cockpit camera.

const PIVOT := Vector2(-0.395, -1.51)
const ARC := Vector2(0.104, 1.805)
const REACH := Vector2(0.206, 1.049)
const STROKE := 0.445

var portable := false
var car: Car
var arc := ARC
var blade := ShaderMaterial.new()
var outside: ShaderMaterial
var runoff: Array[ShaderMaterial] = []
var panes: Array[ShaderMaterial] = []
var glass: Array[MeshInstance3D] = []
var age := 1.4
var previous := 3.0
var rain_time := 0.0
var flow := 0.0


func fit(target: Car) -> void:
	car = target
	var body := car.model().scene
	name = "Windscreen"
	body.add_child(self)
	process_priority = 80
	var drops := preload("droplets.gdshader")
	if portable:
		drops = Graphics.shader("res://scripts/rain/droplets.gdshader", false, "PORTABLE_RAIN")
	for part in ["glass", "glass_door_l", "glass_door_r"]:
		var source := body.find_child(part, true, false) as MeshInstance3D
		if source == null:
			continue
		if part == "glass":
			for i in source.mesh.get_surface_count():
				var layer := source.get_active_material(i)
				if layer is ShaderMaterial and layer.resource_name == "LaminatedScreen":
					outside = layer
		# Use the authored pane contours. No overlay on pillars or the dash.
		var pane := ShaderMaterial.new()
		pane.shader = drops
		_configure(pane)
		pane.set_shader_parameter("side", part != "glass")
		pane.render_priority = 4
		var node := _mount(_pane_mesh(source), pane)
		node.reparent(source.get_parent(), false)
		node.transform = source.transform
		node.visible = car.model().interior_view
		panes.append(pane)
		glass.append(node)
	_fit_blades()
	blade.set_shader_parameter("angle", arc.x)


func _pane_mesh(source: MeshInstance3D) -> Mesh:
	return source.mesh


func _configure(pane: ShaderMaterial) -> void:
	pane.set_shader_parameter("pivot", PIVOT)
	pane.set_shader_parameter("arc", arc)
	pane.set_shader_parameter("reach", REACH)
	pane.set_shader_parameter("stroke", STROKE)


func _fit_blades() -> void:
	blade.shader = preload("blade.gdshader")
	blade.set_shader_parameter("pivot", PIVOT)
	# Each cross section follows the camber of the curved windshield.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_strip(st, REACH.x, REACH.y, 0.003, 0.015, 0.007, 0.004)
	_strip(st, REACH.x, REACH.y, 0.014, 0.023, 0.011, 0.005)
	_strip(st, -0.012, 0.628, 0.025, 0.037, 0.013, 0.008)
	_strip(st, 0.552, 0.667, 0.015, 0.041, 0.016, 0.013)
	var arm := _mount(st.commit(), blade)
	arm.custom_aabb = AABB(Vector3(-0.7, 0.7, -1.57), Vector3(1.5, 0.52, 1.16))
	arm.visibility_range_end = 40.0


func _mount(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.layers = Graphics.WATCHED_LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _strip(st: SurfaceTool, start: float, end: float, low: float, high: float, foot: float, top: float) -> void:
	var section := [Vector2(-foot, low), Vector2(-top, high), Vector2(top, high), Vector2(foot, low)]
	var steps := ceili((end - start) / 0.035)
	for i in steps:
		var x := lerpf(start, end, float(i) / steps)
		var y := lerpf(start, end, float(i + 1) / steps)
		for k in 4:
			var a: Vector2 = section[k]
			var b: Vector2 = section[(k + 1) % 4]
			var p := Vector3(x, a.y, a.x)
			var q := Vector3(x, b.y, b.x)
			var d := Vector3(y - x, 0, 0)
			for v: Vector3 in [p, q, q + d, q + d, p + d, p]:
				st.add_vertex(v)


func _process(delta: float) -> void:
	var air := smoothstep(0.0, 50.0, car.speed)
	var rest := lerpf(3.4, 1.25, air) if portable else lerpf(1.32, 0.26, air)
	var was := age
	age += delta
	if age >= 2.0 * STROKE + rest:
		previous = age
		age = 0.0
	if age == 0.0 or (was < STROKE and age >= STROKE):
		get_tree().call_group(&"rain_audio", &"wipe", STROKE)
	if age < 2.0 * STROKE or was < 2.0 * STROKE:
		var angle := lerpf(arc.x, arc.y, 0.5 - 0.5 * cos(PI * minf(2.0, age / STROKE)))
		blade.set_shader_parameter("angle", angle)
	rain_time += delta
	flow += delta * (air * 0.091 - 0.005)
	var cycle := Vector4(age, previous, rain_time, flow)
	var inside := car.model().interior_view
	if not inside:
		if outside != null:
			outside.set_shader_parameter("cycle", cycle)
			outside.set_shader_parameter("air", air)
		for material in runoff:
			material.set_shader_parameter("cycle", cycle)
			material.set_shader_parameter("air", air)
	for i in panes.size():
		if glass[i].visible != inside:
			glass[i].visible = inside
		if inside:
			panes[i].set_shader_parameter("cycle", cycle)
			panes[i].set_shader_parameter("air", air)
