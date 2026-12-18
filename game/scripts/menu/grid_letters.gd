extends MeshInstance3D

## Trackside type uses the selected car's livery and follows the showroom shot.
var _type := TextMesh.new()
var _ink := ShaderMaterial.new()
var _car := ""
var _rise := 0.0
var _shot := ""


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
	var drive := room.drive
	var menu := drive.menu
	var id := menu.car_def().id
	visible = not drive.tuning_panel.visible and not room.lineup and shot in FrontEnd.SCREENS
	if not visible:
		_rise = 0.0
		return
	var side := target.basis.x
	var back := target.basis.z.slide(Vector3.UP).normalized()
	var anchor := room.display.global_position + Vector3.UP * room.display.visual_ground_offset()
	var title: String
	var stretch: Vector3
	var angle: float
	match shot:
		"car":
			title = {"gt3rs": "911", "roadster": "RDSTR"}.get(id, "01")
			anchor += -back * 3.7 - side * 3.95
			stretch = Vector3(2.3, 1.96, 1.4)
			angle = -0.145
			if id == "roadster":
				# Fit the five-letter plate beside the car without covering the rear wheel.
				anchor -= side * 0.85
				stretch = Vector3(1.28, 1.61, 1.25)
		"track":
			var playground := menu.track_id() == "playground"
			title = "4 MI" if playground else "%.1f" % (drive.track.length / 1000.0)
			var scale_factor := 0.46 if playground else 1.0
			anchor = target.origin - (target.basis.z * 430.0 + side * 116.0) * scale_factor
			anchor.y = drive.track.surface_height(anchor.x, anchor.z)
			stretch = Vector3(47, 47, 24) * scale_factor
			angle = 0.025
		_:
			title = {"race": "RACE", "free": "FREE", "hotlap": "LAP", "topspeed": "RUN"}.get(menu.mode(), "GO")
			anchor -= back * 8.0 + side * 6.32
			stretch = Vector3(2.13, 2.98, 1.7)
			angle = 0.32
	if _car != id:
		_car = id
		var colors := Graphite.stripes(id)
		_ink.set_shader_parameter("bands", float(colors.size()))
		_ink.set_shader_parameter("top_color", colors[0])
		_ink.set_shader_parameter("middle_color", colors[colors.size() / 2])
		_ink.set_shader_parameter("base_color", colors[-1])
	if _type.text != title or shot != _shot:
		_shot = shot
		_type.text = title
		_ink.set_shader_parameter("bottom", _type.get_aabb().position.y)
		_ink.set_shader_parameter("height", _type.get_aabb().size.y)
		_rise = 0.0
	_rise = minf(1.0, _rise + dt * 1.8)
	stretch.y *= maxf(0.001, smoothstep(0.12, 1.0, _rise))
	anchor.y -= _type.get_aabb().position.y * stretch.y
	var basis3 := Basis(side, Vector3.UP, back).rotated(Vector3.UP, angle)
	global_transform = Transform3D(basis3 * Basis.from_scale(stretch), anchor)
