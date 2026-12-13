class_name GarageSetup
extends RefCounted

## A view of the live schema. Field names, not positions or phone categories,
## connect the car's parts to the same rows used by the slider and keyboard.
const REAR := ["rear_steer_low", "rear_steer_high", "torque_vectoring", "rear_grip_scale"]
const SECTIONS := ["Aero", "Rear wheels", "Steering", "Tyres & brakes", "Suspension & body", "Powertrain", "Phone & assists", "Feedback", "Race"]
const FEEDBACK := {"Haptics": "Haptics", "Sound": "Mix", "Engine sound": "Engine", "Electric sound": "EV"}

var room: Showroom
var groups := {}


func _init(showroom: Showroom, schema: TuningSchema) -> void:
	room = showroom
	for section: String in SECTIONS:
		groups[section] = []
	for i in schema.rows.size():
		var name := schema.category(i)
		if schema.field(i) in REAR:
			name = "Rear wheels"
		elif name == "Controls":
			name = "Steering" if schema.group(i) == "Steering" else "Phone & assists"
		elif name == "Engine & drivetrain":
			name = "Powertrain"
		if not groups.has(name):
			groups[name] = []
		if schema.field(i) == "downforce_rear":
			groups[name].push_front(i)
		else:
			groups[name].append(i)
	for section: String in groups.keys():
		if groups[section].is_empty():
			groups.erase(section)


func section_of(row: int) -> int:
	var keys := groups.keys()
	for i in keys.size():
		if row in groups[keys[i]]:
			return i
	return -1


## Project the actual wheel pivots and two body anchors into the safe menu area.
## The camera keeps moving after the user opens the menu or resizes the window.
func parts(panel: TuningPanel) -> void:
	var car := room.display
	var cam := room.camera
	if car == null or car.definition != panel.schema.car.definition or cam.is_position_behind(car.global_position):
		return
	var t := car.tuning
	var wing := car.definition.id == "gt3rs"
	var rear := Vector3(0, t.body_center_y + t.body_height * (0.42 if wing else 0.12), t.body_length * 0.44)
	_pin(panel, car.to_global(rear), "Rear wing" if wing else "Rear aero", "downforce_rear", Vector2(0.44, 0.247), 0.164)
	_pin(panel, car.to_global(Vector3(0, t.body_center_y + t.body_height * 0.42, 0)), "Suspension", "spring_front", Vector2(0.657, 0.205), 0.1)
	for w in car.wheels:
		if w.left:
			continue
		if not w.front:
			_pin(panel, w.pivot.global_position, "Rear wheels", "rear_steer_low", Vector2(0.46, 0.66), 0.094)
		elif panel._category_name() == "Tyres & brakes":
			_pin(panel, w.pivot.global_position, "Tyres & brakes", "tire_grip", Vector2(0.87, 0.29), 0.084)
		else:
			_pin(panel, w.pivot.global_position, "Steering", "max_steer_deg", Vector2(0.87, 0.29), 0.084)


func _pin(panel: TuningPanel, world: Vector3, title: String, field: String, fraction: Vector2, width: float) -> void:
	var i := panel.schema.find_row(field)
	if i < 0:
		return
	var p := room.camera.unproject_position(world) - panel.position
	var size := panel.size
	if p.x < size.x * 0.34 or p.x > size.x or p.y < 110 or p.y > size.y * 0.775:
		return
	var label := fraction * size
	var fs := clampi(roundi(size.x * 0.016), 20, 28)
	var box := Vector2(Graphite.width(Graphite.title(900), title, fs) + 34.0, 48.0)
	var r := Rect2(label - box * 0.5, box)
	var area := Vector2(size.x * width, minf(size.y * 0.16, 148.0))
	var pick := panel.select_field.bind(field)
	var on := section_of(i) == panel.category
	var over := panel.hit(Rect2(p - area * 0.5, area), pick, "part:" + field)
	if panel.hit(r, pick, "label:" + field):
		over = true
	var col := panel.TEXT if on or over else Color.WHITE
	var radius := 21.0 if on or over else 15.0
	panel.draw_line(label, p, panel.a(Graphite.BLACK, 0.6), 5, true)
	panel.draw_line(label, p, panel.a(col), 2.5, true)
	panel.draw_circle(p, radius, panel.a(Graphite.BLACK), true, -1, true)
	panel.draw_arc(p, radius - 2, 0, TAU, 40, panel.a(col), 4, true)
	panel.draw_circle(p, radius * 0.3, panel.a(col), true, -1, true)
	panel.stamp(r, title, fs, col if on or over else Graphite.BLACK, Graphite.BLACK if on or over else col)
