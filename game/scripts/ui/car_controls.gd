class_name CarControls
extends MenuDraw

# Click a part of the car to work it, after Tesla's parked view: each part that
# moves gets a thin leader line up (or down) to a two-line label, a grey state
# or verb over the white part name, and the model moving is the feedback. The
# doors and trunk act on one click; the aero parts, fans and headlights open a
# small chooser of their settings. Clicking the part itself does the same as
# its label, and the part glows while the cursor is on it.
#
# On the menu's car step the labels stay up around the turntable car; while
# driving they show only while the cursor is on your car or a label, so they
# don't sit over the race.

const LEADER := Color(1, 1, 1, 0.32)
const VERB := Color(0.733, 0.737, 0.745)
const NAME_SIZE := 19
const VERB_SIZE := 15
const ROW := 46.0
const GAP := 26.0
const CLICK_SLOP := 6.0
const LINGER := 0.8
const NAMES := {
	"wing": "Rear wing",
	"bargeboards": "Bargeboards",
	"flap": "Front flap",
	"fans": "Ground-effect fans",
	"headlights": "Headlights",
	"door_l": "Left door",
	"door_r": "Right door",
	"trunk": "Trunk",
}
const OPTION_NAMES := {
	"auto": "Auto",
	"stowed": "Stowed",
	"high": "High downforce",
	"low": "Low drag",
	"brake": "Air brake",
	"in": "In",
	"out": "Out",
	"closed": "Closed",
	"open": "Open",
	"off": "Off",
	"on": "On",
}
const OPTION_NOTES := {
	"wing:auto": "Follows speed, corners and braking",
	"bargeboards:auto": "Out whenever the wing is up",
	"flap:auto": "Open for downforce",
	"fans:auto": "Run from a standstill",
	"fans:off": "No fan suction",
	"fans:on": "Skirts down, full suction",
	"headlights:auto": "With the lighting",
}
# Labels for parts low on the car hang below it rather than above.
const BELOW := ["fans", "flap", "bargeboards"]
const BINARY := ["door_l", "door_r", "trunk"]
const HIGHLIGHT := preload("res://scripts/ui/car_highlight.gdshader")

# The player's settings, carried from the menu's car to the one they drive and
# on to the next car; the doors and trunk are left to each car.
static var saved := {}
static var _highlight: ShaderMaterial

var drive: DriveScene
var car: Car
var picker: CarPicker
var open_id := ""
var hover_id := ""
var _act: CarActuators
var _press_at := Vector2(-1, -1)
var _press_id: Variant = null
var _reveal_t := 0.0
var _glowing := {}
var _label_rects := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _highlight == null:
		_highlight = ShaderMaterial.new()
		_highlight.shader = HIGHLIGHT


## The car whose parts can be worked now, or null: the turntable car on the
## menu's car step, else the car being driven, while no panel is in the way.
func target() -> Car:
	if drive == null:
		return null
	if drive.settings_panel.visible or drive.tuning_panel.visible or drive.pause_menu.visible:
		return null
	if drive.menu.active:
		var ui := drive.menu_ui
		if drive.menu.screen != "car" or not ui.dialog.is_empty() or ui.pair_open or drive.menu.rebuilding():
			return null
		return drive.showroom.display
	if not drive.car.visible or drive.watched_car() != drive.car:
		return null
	return drive.car


func in_menu() -> bool:
	return drive != null and drive.menu.active


func _update(delta: float) -> void:
	var c := target()
	if c != car:
		_set_glow("")
		car = c
		picker = null
		open_id = ""
		hover_id = ""
	if car != null and car.model() != null:
		var act := car.model().actuators
		if act != _act:
			_act = act
			_set_glow("")
			picker = null
			open_id = ""
			for id: String in saved:
				act.set_control(id, saved[id])
		if picker == null and not act.controls().is_empty():
			picker = CarPicker.for_car(car)
	else:
		picker = null
	if picker == null:
		visible = false
		return
	visible = true
	if open_id != "" and not open_id in picker.controls():
		open_id = ""
	_reveal_t = LINGER if open_id != "" or hover_id != "" else _reveal_t - delta
	if in_menu():
		drive.showroom.hold_spin = hover_id != "" or open_id != ""
	var want := hover_id if hover_id != "" else open_id
	_set_glow(want, 1.0 if hover_id != "" else 0.55)


func revealed() -> float:
	if picker == null:
		return 0.0
	return spring("reveal", 1.0 if in_menu() or _reveal_t > 0.0 else 0.0, 9.0, 1.0)


func _set_glow(id: String, level := 1.0) -> void:
	for k: String in _glowing.keys():
		if k != id:
			_glow_meshes(k, 0.0)
			_glowing.erase(k)
	if id == "" or picker == null:
		return
	_glowing[id] = true
	_glow_meshes(id, spring("glow:" + id, level, 16.0, 1.0))


func _glow_meshes(id: String, g: float) -> void:
	if picker == null:
		return
	for mi: MeshInstance3D in picker.meshes.get(id, []):
		if not is_instance_valid(mi):
			continue
		if g > 0.005:
			mi.material_overlay = _highlight
			mi.set_instance_shader_parameter("pick_glow", g)
		else:
			mi.material_overlay = null
	if g <= 0.005:
		springs.snap("glow:" + id, 0.0)


func camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func set_control(id: String, value: String) -> void:
	if _act == null:
		return
	_act.set_control(id, value)
	if not id in BINARY:
		saved[id] = value


func activate(id: String) -> void:
	if _act == null or id == "":
		return
	if id in BINARY:
		set_control(id, "closed" if _act.get_control(id) == "open" else "open")
		open_id = ""
	else:
		open_id = "" if open_id == id else id


func _input(event: InputEvent) -> void:
	if not visible or picker == null:
		return
	var key := event as InputEventKey
	if key != null:
		if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE and open_id != "":
			open_id = ""
			get_viewport().set_input_as_handled()
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		_update_hover(mm.position)
		return
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	hover = mb.position
	if mb.pressed:
		_press_at = mb.position
		_press_id = null
		if revealed() > 0.3 and click_at(mb.position):
			get_viewport().set_input_as_handled()
			return
		open_id = ""
		_press_id = _pick(mb.position)
		return
	var picked: Variant = _pick(mb.position) if mb.position.distance_to(_press_at) < CLICK_SLOP else null
	if picked != null and picked == _press_id:
		activate(String(picked))
	_press_id = null


func _update_hover(at: Vector2) -> void:
	hover_id = ""
	for id: String in _label_rects:
		if (_label_rects[id] as Rect2).has_point(at) and revealed() > 0.3:
			hover_id = id
			return
	if open_id != "" and over_hit(at):
		return
	var picked: Variant = _pick(at)
	if picked != null:
		hover_id = String(picked)
		_reveal_t = LINGER


func _pick(at: Vector2) -> Variant:
	var cam := camera()
	if cam == null or picker == null:
		return null
	if in_menu() and drive.menu_ui.over_hit(at):
		return null
	return picker.pick(cam, at)


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	_begin()
	_label_rects.clear()
	var cam := camera()
	var k := revealed()
	if cam == null or picker == null or k < 0.01:
		return
	var inside := cam is ChaseCamera and (cam as ChaseCamera).is_inside()
	var outline := picker.screen_rect(cam)
	var labels := []
	for id: String in picker.controls():
		if inside and id != hover_id and id != open_id:
			continue
		var p3 := picker.anchor(id, cam)
		if cam.is_position_behind(p3):
			continue
		var p := cam.unproject_position(p3)
		var clear := picker.clear_view(cam, id, p3)
		var shown := spring("seen:" + id, 1.0 if clear or id == hover_id or id == open_id else 0.32, 8.0, 1.0)
		var w := maxf(Graphite.width(Graphite.title(600), NAMES[id], NAME_SIZE), Graphite.width(Graphite.title(500), _verb(id), VERB_SIZE)) + 18.0
		labels.append({"id": id, "at": p, "w": w, "below": id in BELOW, "alpha": shown, "row": 0})
	_stack(labels, false)
	_stack(labels, true)
	var open_label := {}
	for l: Dictionary in labels:
		var below: bool = l["below"]
		var p: Vector2 = l["at"]
		var row: int = l["row"]
		var y: float
		if inside:
			y = p.y - 70.0
			below = false
		elif below:
			y = maxf(outline.end.y, p.y) + GAP + 22.0 + row * ROW
		else:
			y = minf(outline.position.y, p.y) - GAP - row * ROW
		_label(l, y, below, k)
		if l["id"] == open_id:
			open_label = l
	if not open_label.is_empty():
		_chooser(open_label, k)


# Spreads one band of labels over rows so none overlap, nearest the car first.
func _stack(labels: Array, below: bool) -> void:
	var band := labels.filter(func(l: Dictionary) -> bool: return l["below"] == below)
	band.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["at"].x < b["at"].x)
	var ends := []
	for l: Dictionary in band:
		var x: float = l["at"].x
		var row := 0
		while row < ends.size() and x < float(ends[row]) + 16.0:
			row += 1
		if row == ends.size():
			ends.append(0.0)
		ends[row] = x + float(l["w"])
		l["row"] = row


func _label(l: Dictionary, y: float, below: bool, k: float) -> void:
	var id: String = l["id"]
	var p: Vector2 = l["at"]
	var alpha: float = l["alpha"] * k
	var x := clampf(p.x, 12.0, size.x - float(l["w"]) - 12.0)
	var top := y - VERB_SIZE - 10.0 if not below else y - VERB_SIZE - 10.0
	var r := Rect2(Vector2(x - 10.0, top - 8.0), Vector2(float(l["w"]) + 14.0, NAME_SIZE + VERB_SIZE + 28.0))
	_label_rects[id] = r
	var on := id == hover_id or id == open_id
	var lift := spring("lbl:" + id, 1.0 if on else 0.0, 18.0, 0.8)
	hit(r, func() -> void: activate(id), "lbl:" + id)
	if lift > 0.01:
		glass.panel(r, 14.0, Graphite.GLASS_SOFT, alpha * lift, Transform2D.IDENTITY)
		pill(r, Color(1, 1, 1, 0.06 * lift * alpha), 14.0)
	var line_x := x if absf(x - p.x) < 1.0 else x
	var end_y := y + 8.0 if not below else top - 6.0
	var leader := Color(LEADER.r, LEADER.g, LEADER.b, LEADER.a * alpha * (1.0 + 0.8 * lift))
	if absf(x - p.x) < 1.0:
		draw_line(Vector2(p.x, p.y), Vector2(p.x, end_y), leader, 1.0, true)
	else:
		# Pushed in from the screen edge: the leader bends to reach the label.
		var mid := Vector2(p.x, end_y)
		draw_line(p, mid, leader, 1.0, true)
		draw_line(mid, Vector2(line_x, end_y), leader, 1.0, true)
	draw_circle(p, 2.0 + 1.0 * lift, Color(1, 1, 1, 0.55 * alpha), true, -1.0, true)
	var moving := _moving(id)
	var verb_col := VERB.lerp(Graphite.TEXT, lift)
	Graphite.text(self, Vector2(x + 4.0, top + VERB_SIZE), _verb(id), Graphite.title(500), VERB_SIZE, Color(verb_col.r, verb_col.g, verb_col.b, alpha))
	if moving:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		draw_circle(Vector2(x - 3.0, top + VERB_SIZE * 0.6), 2.5, Color(Graphite.AMBER.r, Graphite.AMBER.g, Graphite.AMBER.b, alpha * (0.4 + 0.6 * pulse)), true, -1.0, true)
	Graphite.text(self, Vector2(x + 4.0, top + VERB_SIZE + 6.0 + NAME_SIZE), NAMES[id], Graphite.title(600), NAME_SIZE, Color(1, 1, 1, alpha))


# The settings of one part, in a small glass card by its label.
func _chooser(l: Dictionary, k: float) -> void:
	var id: String = l["id"]
	var options: Array = CarActuators.CONTROLS[id]["options"]
	var w := 300.0
	var row_h := 50.0
	var h := 62.0 + options.size() * row_h + 12.0
	var lr: Rect2 = _label_rects[id]
	var x := clampf(lr.position.x, 12.0, size.x - w - 12.0)
	var y := lr.end.y + 10.0
	if y + h > size.y - 12.0:
		y = lr.position.y - h - 10.0
	y = clampf(y, 12.0, size.y - h - 12.0)
	var open := spring("chooser:" + id, 1.0, 20.0, 0.82)
	layer(k * smoothstep(0.0, 1.0, open), Vector2(0, (1.0 - open) * 8.0), 0.97 + 0.03 * open, Vector2(x, y))
	var r := Rect2(Vector2(x, y), Vector2(w, h))
	hit(r, func() -> void: pass, "chooser")
	panel(r, Graphite.GLASS, 22.0)
	caps(Vector2(x + 22.0, y + 32.0), NAMES[id], DIM, 14)
	var current := _act.get_control(id)
	var cy := y + 50.0
	for o: String in options:
		var rr := Rect2(Vector2(x + 10.0, cy), Vector2(w - 20.0, row_h - 6.0))
		var over := hit(rr, func() -> void: set_control(id, o), "opt:%s:%s" % [id, o])
		var on := o == current
		var sel := spring("opt:%s:%s" % [id, o], 1.0 if on else (0.35 if over else 0.0), 20.0, 0.85)
		if sel > 0.01:
			pill(_scaled(rr, press("opt:%s:%s" % [id, o])), Color(1, 1, 1, 0.13 * sel), 14.0)
		heading(Vector2(rr.position.x + 16.0, rr.position.y + 21.0), OPTION_NAMES[o], 17, TEXT if on else Graphite.SOFT)
		var note: String = OPTION_NOTES.get(id + ":" + o, "")
		if on and o == "auto":
			note = "Now " + _auto_state(id).to_lower()
		if note != "":
			label(Vector2(rr.position.x + 16.0, rr.position.y + 38.0), note, 11, DIM)
		if on:
			draw_circle(Vector2(rr.end.x - 20.0, rr.get_center().y), 4.5, a(Graphite.TEXT), true, -1.0, true)
		cy += row_h
	end_layer()


# --- state text --------------------------------------------------------------

func _moving(id: String) -> bool:
	if _act == null:
		return false
	var s := _act.state(id)
	return id in BINARY and s > 0.0 and s < 1.0


func _verb(id: String) -> String:
	if _act == null:
		return ""
	var c := _act.get_control(id)
	if id in BINARY:
		if _moving(id):
			return "Opening" if c == "open" else "Closing"
		return "Close" if c == "open" else "Open"
	if c == "auto":
		return "Auto · " + _auto_state(id)
	return OPTION_NAMES[c]


# What a part on automatic is doing right now.
func _auto_state(id: String) -> String:
	match id:
		"wing":
			if _act.state("wing") < 0.5:
				return "Stowed"
			return OPTION_NAMES[_act.mode]
		"bargeboards":
			return "Out" if _act.state("bargeboard") > 0.5 else "In"
		"flap":
			return "Open" if _act.state("flap") > 0.5 else "Closed"
		"fans":
			return "Running"
		"headlights":
			return "On" if _act.state("headlight") > 0.5 else "Off"
	return ""
