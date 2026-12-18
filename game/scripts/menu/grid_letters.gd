extends MeshInstance3D

## World-space signs. Only change the mesh or its footprint while invisible.
var _type := TextMesh.new()
var _ink := ShaderMaterial.new()
var _car := ""
var _opacity := 0.0
var _selection := ""


func _init() -> void:
	_type.font = Graphite.display()
	_type.font_size = 260
	_type.pixel_size = 0.016
	_type.depth = 0.56
	_ink.shader = preload("res://scripts/menu/grid_letters.gdshader")
	mesh = _type
	material_override = _ink
	visible = false


func compose(room: Showroom, shot: String, target: Transform3D, dt: float) -> void:
	var menu := room.drive.menu
	var enabled := not room.drive.tuning_panel.visible and not room.lineup and shot in FrontEnd.SCREENS
	var id := menu.car_def().id
	var key := shot + "|" + id + "|" + menu.track_id()
	if shot == "mode":
		key += "|" + menu.mode()
	if not enabled or key != _selection:
		_opacity = move_toward(_opacity, 0.0, dt / 0.10)
		if _opacity == 0.0:
			visible = false
			if not enabled:
				_selection = ""
				return
			_selection = key
			_place(room, shot, id)
	else:
		# Let the camera travel between grid boxes before revealing the next sign.
		var distance := room.camera.global_position.distance_to(target.origin)
		if _opacity >= 1.0:
			return
		if _opacity > 0.0 or distance < (65.0 if shot == "track" else 1.6):
			_opacity = move_toward(_opacity, 1.0, dt / 0.24)
	visible = _opacity > 0.0
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _opacity))


func _place(room: Showroom, shot: String, id: String) -> void:
	var drive := room.drive
	var menu := drive.menu
	var playground := menu.track_id() == "playground"
	var anchor: Vector3
	var back: Vector3
	var title: String
	var stretch: Vector3
	var angle: float
	match shot:
		"car":
			var index := CarCatalog.LINEUP.find(menu.car_index())
			var slot := Showroom.grid_slot(drive.track, index)
			back = (slot[1] as Vector3).rotated(Vector3.UP, -Showroom.car_angle(index))
			var side := Vector3.UP.cross(back)
			title = {"gt3rs": "911", "roadster": "RDSTR"}.get(id, "01")
			anchor = slot[0] - back * 3.7 - side * (4.8 if id == "roadster" else 3.95)
			stretch = Vector3(1.28, 1.61, 1.25) if id == "roadster" else Vector3(2.3, 1.96, 1.4)
			angle = -0.145
		"track":
			# Survey from the middle of the flyover once, independently of camera time.
			var reference := room.flyover_pose(0.0)
			back = reference.basis.z.slide(Vector3.UP).normalized()
			title = "4 MI" if playground else "%.1f" % (drive.track.length / 1000.0)
			var scale_factor := 0.46 if playground else 1.0
			anchor = reference.origin - (reference.basis.z * 454.0 + reference.basis.x * 105.0) * scale_factor
			stretch = Vector3(44, 44, 24) * scale_factor
			angle = 0.025
		_:
			if playground:
				var start := Playground.runway_start() if menu.mode() == "topspeed" else Playground.spawn_transform()
				back = (start.basis.z * 13.5 + start.basis.x * 5).normalized()
				anchor = start.origin
			else:
				var view := Showroom.grid_view(drive.track)
				back = (view[0] - view[1] as Vector3).slide(Vector3.UP).normalized()
				anchor = Showroom.grid_slot(drive.track, 0)[0]
			title = {"race": "RACE", "free": "FREE", "hotlap": "LAP", "topspeed": "RUN"}.get(menu.mode(), "GO")
			anchor -= back * 8.0 + Vector3.UP.cross(back) * 6.32
			stretch = Vector3(2.13, 2.98, 1.7)
			angle = 0.32
	if _car != id:
		_car = id
		var colors := Graphite.stripes(id)
		_ink.set_shader_parameter("bands", float(colors.size()))
		_ink.set_shader_parameter("top_color", colors[0])
		_ink.set_shader_parameter("middle_color", colors[colors.size() / 2])
		_ink.set_shader_parameter("base_color", colors[-1])
	_type.text = title
	var bounds := _type.get_aabb()
	_ink.set_shader_parameter("bottom", bounds.position.y)
	_ink.set_shader_parameter("height", bounds.size.y)
	var basis3 := Basis.looking_at(-back, Vector3.UP).rotated(Vector3.UP, angle) * Basis.from_scale(stretch)
	# Sink the bottom edge into the lowest point along the footprint so the
	# outer letters also meet the road on cambered and uneven surfaces.
	anchor.y = 0.0
	if not playground or shot == "car":
		var lowest := INF
		for i in 25:
			var x := lerpf(bounds.position.x, bounds.end.x, i / 24.0)
			var point := anchor + basis3.x * x
			lowest = minf(lowest, drive.track.surface_height(point.x, point.z))
		anchor.y = lowest
	anchor.y -= bounds.position.y * stretch.y
	global_transform = Transform3D(basis3, anchor)
