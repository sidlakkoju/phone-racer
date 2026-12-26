class_name CarControls
extends MenuDraw

# Click a part of the car to work it, after Tesla's parked view. Nothing shows
# at rest: a part glows while the cursor is on it, and clicking it reveals one
# card on a thin leader line, its state in grey over the part's white name, with
# what it can do underneath. A second click there works the part: Open or Close
# for the doors and trunk, a row of settings for the wing, bargeboards, front
# flap, fans and headlights (each pair of bargeboards and headlights moves as
# one). The model moving is the feedback. It works the same on the menu's
# turntable car and on any car in view during a drive.

const LEADER := Color(1, 1, 1, 0.4)
const VERB := Color(0.733, 0.737, 0.745)
const NAME_SIZE := 18
const VERB_SIZE := 14
const PILL_H := 40.0
const PILL_GAP := 8.0
const MAX_W := 560.0
const GAP := 34.0
const CLICK_SLOP := 6.0
const TOUCH_SLOP := 16.0
const TOUCH_ZOOM := 1.3
# An open card closes once the driver has been on the throttle or brake for
# this long, so it doesn't sit over the road.
const DRIVE_CLOSE_S := 1.0
const PEDAL_ON := 0.1
const NAMES := {
	"display": "Roadster display",
	"aero": "Active aero",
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
const BINARY := ["door_l", "door_r", "trunk"]
const HIGHLIGHT := preload("res://scripts/ui/car_highlight.gdshader")
const RoadsterDisplay := preload("res://scripts/car/roadster_display.gd")

# The player's settings, carried from the menu's car to the one they drive and
# on to the next car; the doors and trunk are left to each car.
static var saved := {}
static var _highlight: ShaderMaterial
static var _part_highlights := {}

var drive: DriveScene
var car: Car
var picker: CarPicker
## The part whose card is showing, "" for none.
var open_id := ""
var hover_id := ""
## Where the card is drawn, and each of its buttons by setting.
var card_rect := Rect2()
var buttons := {}
var _act: CarActuators
var _press_at := Vector2(-1, -1)
var _press_hit := {}
var _hover_picker: CarPicker
var _glow_picker: CarPicker
# The camera stays with this car even when another car's card is open.
var _view: Car
# Where the card's leader lands: the point clicked, on the part that was clicked.
var _spot: Node3D
var _spot_local := Vector3.ZERO
var _glow_id := ""
var _cursor := false
var _driven := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _highlight == null:
		_highlight = ShaderMaterial.new()
		_highlight.shader = HIGHLIGHT


## The car whose parts can be worked now, or null: the turntable car on the
## menu's car step, else the watched car, while no panel is in the way.
func target() -> Car:
	if drive.roadster_console != null or drive.settings_panel.visible or drive.tuning_panel.visible or drive.pause_menu.visible or drive.hud_layout.visible:
		return null
	if drive.touch != null and drive.touch.active() and not drive.touch.inspecting():
		return null
	if drive.menu.active:
		var ui := drive.menu_ui
		if drive.showroom.lineup or drive.showroom.rims_open or drive.menu.screen != "car" or not ui.dialog.is_empty() or ui.pair_open or ui.phone_open or drive.menu.rebuilding():
			return null
		return drive.showroom.display
	var watched := drive.watched_car()
	return watched if is_instance_valid(watched) and watched.is_visible_in_tree() else null


func in_menu() -> bool:
	return drive.menu.active


func _select(c: Car) -> void:
	car = c
	picker = null
	_act = null
	open_id = ""
	if car == null or car.model() == null:
		return
	_act = car.model().actuators
	if car == drive.car or car == drive.showroom.display:
		for id: String in saved:
			_act.set_control(id, saved[id])
	if not _act.controls().is_empty() or (not in_menu() and drive.in_playground()):
		picker = CarPicker.for_car(car)
		for id: String in picker.meshes:
			_refresh_part(picker, id)


func _selection_lost() -> bool:
	if not is_instance_valid(car):
		return _act != null
	if car.is_queued_for_deletion() or not car.is_visible_in_tree():
		return true
	var model := car.model()
	return _act != (model.actuators if model != null else null)


func _update(delta: float) -> void:
	var c := target()
	if c != _view or _selection_lost():
		_set_glow("")
		_view = c
		_hover_picker = null
		hover_id = ""
		_press_hit = {}
		_select(c)
	elif car != _view and open_id == "":
		_select(_view)
	# A phone can show the display card while driving without a parts picker.
	if open_id == "display" and (_display() == null or _spot != drive.car.model()._screen):
		open_id = ""
	if picker == null and open_id != "display":
		hover_id = ""
		_set_cursor(false)
		visible = false
		return
	visible = true
	if open_id != "" and open_id != "display" and not open_id in picker.controls():
		open_id = ""
	var paused := get_tree().paused
	if car != null and not in_menu() and (paused or car.freeze):
		car.animate_parked(delta, paused)
	if not paused and open_id != "" and _view == drive.car and car == drive.car \
			and maxf(drive.car.input_throttle, drive.car.input_brake) > PEDAL_ON:
		_driven += delta
		if _driven >= DRIVE_CLOSE_S:
			open_id = ""
	if open_id == "":
		_driven = 0.0
	if in_menu():
		drive.showroom.hold_spin = hover_id != "" or open_id != ""
	var over_card := open_id != "" and over_hit(hover) and (open_id == "display" or not card_rect.has_point(hover))
	_set_cursor(hover_id != "" or over_card or _over_button(hover))
	if hover_id != "":
		_set_glow(hover_id, 1.0, _hover_picker)
	else:
		_set_glow(open_id, 0.6, picker)


func _set_cursor(on: bool) -> void:
	if on != _cursor:
		_cursor = on
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if on else Input.CURSOR_ARROW)


func _over_button(at: Vector2) -> bool:
	for r: Rect2 in buttons.values():
		if r.has_point(at):
			return true
	return false


func _set_glow(id: String, level := 1.0, source: CarPicker = null) -> void:
	if _glow_id != "" and (_glow_id != id or source != _glow_picker):
		_glow_meshes(_glow_id, 0.0)
		_glow_id = ""
	if id == "" or id == "display" or source == null:
		return
	_glow_picker = source
	_glow_id = id
	_glow_meshes(id, spring("glow:" + id, level, 16.0, 1.0))


func _glow_meshes(id: String, g: float) -> void:
	_refresh_part(_glow_picker, id)
	for mi: MeshInstance3D in _glow_picker.meshes.get(id, []):
		if g > 0.005:
			if InstanceParam.compat():
				# One overlay per part, holding its glow (see InstanceParam).
				if not _part_highlights.has(id):
					_part_highlights[id] = _highlight.duplicate()
				mi.material_overlay = _part_highlights[id]
				(_part_highlights[id] as ShaderMaterial).set_shader_parameter("pick_glow", g)
			else:
				mi.material_overlay = _highlight
				mi.set_instance_shader_parameter("pick_glow", g)
		else:
			mi.material_overlay = null
	if g <= 0.005:
		springs.snap("glow:" + id, 0.0)


## Selecting a car again fits new door seals and frees the ones the picker knew.
## Using a freed mesh crashes a release build and stops a debug build's loop, so
## drop those and let the new seals glow and take clicks with their door.
static func _refresh_part(source: CarPicker, id: String) -> void:
	if not source.meshes.has(id):
		return
	var meshes: Array = source.meshes[id].filter(is_instance_valid)
	for mi: MeshInstance3D in meshes.duplicate():
		var seals := mi.get_node_or_null("DoorSeals") as MeshInstance3D
		if seals == null or seals in meshes:
			continue
		meshes.append(seals)
		var pick := mi.get_node("Pick").duplicate()
		if not seals.mesh.has_meta("pick_shape"):
			seals.mesh.set_meta("pick_shape", seals.mesh.create_trimesh_shape())
		(pick.get_child(0) as CollisionShape3D).shape = seals.mesh.get_meta("pick_shape")
		seals.add_child(pick)
	source.meshes[id] = meshes


func camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func set_control(id: String, value: String) -> void:
	if _act == null:
		return
	if touch_ui():
		HapticsLink.tap()
	if car == drive.car or car == drive.showroom.display:
		apply_control(_act, id, value)
	else:
		_act.set_control(id, value)


static func apply_control(act: CarActuators, id: String, value: String) -> void:
	act.set_control(id, value)
	if not id in BINARY:
		saved[id] = value


## Shows a part's card. The leader points at the given spot on the part (a mesh
## and a point in its frame).
func reveal(id: String, spot: Node3D, local: Vector3) -> void:
	springs.snap("card", 0.0)
	_driven = 0.0
	if touch_ui():
		HapticsLink.tap()
	open_id = id
	_spot = spot
	_spot_local = local


## Opens a door or the trunk that is shut or closing, and closes one that is
## open or opening.
func toggle(id: String) -> void:
	if _act != null:
		set_control(id, "closed" if _act.get_control(id) == "open" else "open")


func touch_driving() -> bool:
	return drive.touch != null and drive.touch.visible


func _display() -> RoadsterDisplay:
	if drive.roadster_console != null or drive.time.paused:
		return null
	if not drive.camera.is_inside() or not drive.can_open_roadster():
		return null
	var vp := drive.car.model()._instruments
	return vp.get_child(0) as RoadsterDisplay if vp != null else null


func display_hit(at: Vector2) -> Dictionary:
	var display := _display()
	if display == null:
		return {}
	var local: Variant = display.pick_glass(drive.camera, at)
	if local == null:
		return {}
	return {"control": "display", "mesh": drive.car.model()._screen, "local": local}


func _open_display() -> void:
	var display := _display()
	if open_id == "display" and display != null:
		drive.open_roadster(display.docked.page if is_instance_valid(display.docked) else "Home")


func press_card(at: Vector2) -> bool:
	if not visible or open_id == "" or not card_rect.has_point(at):
		return false
	click_at(at)
	return true


func tap(at: Vector2) -> bool:
	if not visible and not touch_driving():
		return false
	var hit := display_hit(at) if picker == null else _pick_hit(at)
	if _activate(hit):
		return true
	if open_id != "":
		open_id = ""
		return true
	return false


func _activate(hit: Dictionary) -> bool:
	var id: String = hit.get("control", "")
	if id == "":
		return false
	var source: CarPicker = hit.get("picker", picker)
	if source != picker:
		_select(source.car)
	if open_id == id:
		open_id = ""
	else:
		reveal(id, hit["mesh"], hit["local"])
	return true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if touch_driving() and (event is InputEventMouse):
		return
	var key := event as InputEventKey
	if key != null:
		if key.pressed and not key.echo and key.physical_keycode == KEY_ESCAPE and open_id != "":
			open_id = ""
			get_viewport().set_input_as_handled()
		return
	if picker == null:
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		if touch_ui():
			if mm.position.distance_to(_press_at) >= TOUCH_SLOP:
				hover_id = ""
			return
		hover_id = ""
		if not (open_id != "" and card_rect.has_point(mm.position)):
			var hit := _pick_hit(mm.position)
			_hover_picker = hit.get("picker")
			hover_id = hit.get("control", "")
		return
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	hover = mb.position
	if mb.pressed:
		_press_at = mb.position
		_press_hit = {}
		if open_id != "" and click_at(mb.position):
			get_viewport().set_input_as_handled()
			return
		_press_hit = _pick_hit(mb.position)
		if touch_ui():
			_hover_picker = _press_hit.get("picker")
			hover_id = _press_hit.get("control", "")
		return
	if touch_ui():
		hover_id = ""
		hover = Vector2(-1, -1)
	# A click, not a drag to turn the car or the camera: on a part it shows that
	# part's card, anywhere else it puts the card away.
	if not mb.canceled and mb.position.distance_to(_press_at) < (TOUCH_SLOP if touch_ui() else CLICK_SLOP) and not (in_menu() and drive.menu_ui.over_hit(mb.position)):
		var hit := _pick_hit(mb.position)
		var same: bool = hit.get("picker") == _press_hit.get("picker") and hit.get("control") == _press_hit.get("control")
		if same and not hit.get("control", "").is_empty():
			_activate(hit)
		elif not (open_id != "" and card_rect.has_point(mb.position)):
			open_id = ""
	_press_hit = {}


func _pick_hit(at: Vector2) -> Dictionary:
	var cam := camera()
	if cam == null or picker == null or (drive.split_debug != null and drive.split_debug.over(at)):
		return {}
	if in_menu():
		return {} if drive.menu_ui.over_hit(at) else picker.pick_hit(cam, at)
	var watched := CarPicker.for_car(_view)
	if watched == null:
		return {}
	if cam == drive.camera and drive.camera.is_inside():
		var hit := display_hit(at)
		if not hit.is_empty() and watched.clear_view(cam, "display", hit.mesh.to_global(hit.local)):
			return hit
	var others := [drive.car]
	others.append_array(drive.race.ai_cars())
	if drive.in_playground():
		others.append_array(drive.playground.lineup)
	return watched.pick_hit(cam, at, others)


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	_begin()
	buttons.clear()
	var cam := camera()
	var ready_to_draw := is_instance_valid(_spot) if open_id == "display" else picker != null and _act != null
	if cam == null or open_id == "" or not ready_to_draw:
		card_rect = Rect2()
		return
	var id := open_id
	var p3 := _spot.get_global_transform_interpolated() * _spot_local if is_instance_valid(_spot) else picker.anchor(id, cam)
	if cam.is_position_behind(p3):
		card_rect = Rect2()
		return
	var p := cam.unproject_position(p3)
	if (id == "display" or car != _view) and not Rect2(Vector2.ZERO, size).has_point(p):
		card_rect = Rect2()
		return
	var actions := _actions(id)
	var z := TOUCH_ZOOM if touch_ui() else 1.0
	var pad := PAD * z
	var name_size := roundi(NAME_SIZE * z)
	var verb_size := roundi(VERB_SIZE * z)
	var pill_size := roundi(15 * z)
	var pill_h := PILL_H * z
	var pill_gap := PILL_GAP * z
	var right_edge := _right_edge()
	# Lay the buttons out in rows to find the card's size.
	var inner := minf(MAX_W * z, right_edge - _left_edge()) - pad * 2.0
	var rows: Array = [[]]
	var row_w := 0.0
	var widest := 0.0
	for act: Array in actions:
		var w := Graphite.width(Graphite.caps(), String(act[1]).to_upper(), pill_size) + 34.0 * z
		if row_w > 0.0 and row_w + pill_gap + w > inner:
			rows.append([])
			row_w = 0.0
		row_w += (pill_gap if row_w > 0.0 else 0.0) + w
		widest = maxf(widest, row_w)
		rows[-1].append([act, w])
	var head_w := maxf(Graphite.width(Graphite.display(), NAMES[id].to_upper(), name_size), Graphite.width(Graphite.title(500), _verb(id), verb_size))
	var w := maxf(widest, head_w) + pad * 2.0
	var h := pad + verb_size + 6.0 * z + name_size + 14.0 * z + rows.size() * (pill_h + pill_gap) - pill_gap + pad
	var inside := cam is ChaseCamera and (cam as ChaseCamera).is_inside()
	if picker != null:
		_refresh_part(picker, id)
	# The car at rest and the part as it is now, so a raised door or lid stays clear.
	var outline := Rect2() if inside or picker == null else picker.screen_rect(cam).merge(picker.part_rect(id, cam))
	var floor_y := 112.0 if in_menu() or touch_driving() else 20.0
	# Above the car where there is room; else beside it, on whichever side has
	# room; else below. The leader runs from the card's near edge to the part.
	# Centre an opponent's card clear of the spectator telemetry on the right.
	var offset := w * 0.5 if not in_menu() and car != drive.car else 26.0
	var x := clampf(p.x - offset, _left_edge(), right_edge - w)
	var bottom := size.y - (140.0 if in_menu() else 16.0)
	var y := (p.y - 90.0 if inside else minf(outline.position.y, p.y) - GAP) - h
	if id == "display":
		# Keep the card above the tilted top edge even when the tap was low
		# on the glass. Fall back to the usual layout when zoomed in.
		var bounds := (_spot as MeshInstance3D).get_aabb()
		var top := Vector3(_spot_local.x, bounds.end.y, bounds.position.z)
		var above := cam.unproject_position(_spot.get_global_transform_interpolated() * top).y - GAP - h
		if above >= floor_y:
			y = above
	var side := "above"
	# Leave the centre of the starting grid clear for the countdown.
	var grid := not in_menu() and car != drive.car and drive.race.in_race() and not drive.race.hot_lap and drive.race.race_clock < 1.2
	var left := minf(outline.position.x, p.x) - GAP - w
	var prefer_left := grid and not inside and left >= _left_edge()
	if y < floor_y or prefer_left:
		var right := maxf(outline.end.x, p.x) + GAP
		y = clampf(p.y - h * 0.5, floor_y, bottom - h)
		if not inside and right + w <= right_edge and not prefer_left:
			side = "right"
			x = right
		elif not inside and left >= _left_edge():
			side = "left"
			x = left
		else:
			side = "below"
			y = clampf((p.y + 90.0 if inside else maxf(outline.end.y, p.y) + GAP), floor_y, bottom - h)
	var r := Rect2(Vector2(x, y), Vector2(w, h))
	card_rect = r
	var k := spring("card", 1.0, 20.0, 0.85)
	var edge: Vector2
	match side:
		"above":
			edge = Vector2(clampf(p.x, r.position.x + 18.0, r.end.x - 18.0), r.end.y)
		"below":
			edge = Vector2(clampf(p.x, r.position.x + 18.0, r.end.x - 18.0), r.position.y)
		"right":
			edge = Vector2(r.position.x, clampf(p.y, r.position.y + 18.0, r.end.y - 18.0))
		_:
			edge = Vector2(r.end.x, clampf(p.y, r.position.y + 18.0, r.end.y - 18.0))
	var leader := Color(LEADER.r, LEADER.g, LEADER.b, LEADER.a * k)
	draw_line(edge, edge.lerp(p, smoothstep(0.0, 1.0, k)), leader, 1.0, true)
	draw_circle(p, 3.0, Color(1, 1, 1, 0.8 * k), true, -1.0, true)
	var drift := (edge - p).normalized() * (1.0 - k) * -8.0
	layer(smoothstep(0.0, 1.0, k), drift, 0.97 + 0.03 * k, edge)
	var background := _open_display if id == "display" else func() -> void: pass
	hit(r, background, "card")
	panel(r)
	var tx := r.position.x + pad
	var ty := r.position.y + pad + verb_size
	Graphite.text(self, Vector2(tx, ty), _verb(id), Graphite.title(500), verb_size, a(VERB))
	if _moving(id):
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		draw_circle(Vector2(tx + Graphite.width(Graphite.title(500), _verb(id), verb_size) + 9.0 * z, ty - verb_size * 0.35), 3.0 * z, a(Graphite.AMBER, 0.4 + 0.6 * pulse), true, -1.0, true)
	ty += 6.0 * z + name_size
	Graphite.text(self, Vector2(tx, ty), NAMES[id].to_upper(), Graphite.display(), name_size, a(TEXT))
	var by := ty + 14.0 * z
	for row: Array in rows:
		var bx := tx
		for item: Array in row:
			var act: Array = item[0]
			var bw: float = item[1]
			var br := Rect2(Vector2(bx, by), Vector2(bw, pill_h))
			buttons[String(act[0])] = Rect2(_xf * br.position, br.size * _xf.get_scale())
			_pill_button(br, String(act[1]).to_upper(), act[2], bool(act[3]), "car:%s:%s" % [id, act[0]], pill_size)
			bx += bw + pill_gap
		by += pill_h + pill_gap
	end_layer()


# A setting or action: white when it is the one in use (or the only action),
# glass otherwise, both in the same capitals.
func _pill_button(r: Rect2, text: String, action: Callable, on: bool, key: String, text_size := 15) -> void:
	var over := hit(r, action, key)
	var rr := _scaled(r, press(key))
	var lit := spring(key + ":on", 1.0 if on else 0.0, 20.0, 0.85)
	var base := Color("#383940") if over else Color("#24252a")
	pill(rr, base.lerp(TEXT, clampf(lit, 0.0, 1.0)))
	Graphite.text_c(self, Vector2(rr.get_center().x, rr.get_center().y + text_size * 0.36), text, Graphite.caps(), text_size, a(TEXT.lerp(Graphite.INK, lit)))


# What a part's card offers, as [key, text, action, highlighted]: one button for
# a door or the trunk, a button per setting for the rest, the current one lit.
func _actions(id: String) -> Array:
	if id == "display":
		return [["open", "Open", _open_display, true]]
	if id in BINARY:
		var open := _act.get_control(id) == "open"
		return [["toggle", "Close" if open else "Open", func() -> void: toggle(id), true]]
	var out := []
	var current := _act.get_control(id)
	for o: String in CarActuators.CONTROLS[id]["options"]:
		out.append([o, OPTION_NAMES[o], func() -> void: set_control(id, o), o == current])
	return out


# Cards keep clear of the menu's car panel on the left.
func _left_edge() -> float:
	if in_menu():
		return drive.menu_ui.offset_left + MARGIN + MenuUi.LEFT_W + 16.0
	return _bounds().position.x + 16.0


func _right_edge() -> float:
	if in_menu():
		return drive.menu_ui.offset_left + drive.menu_ui.size.x - MARGIN
	return _bounds().end.x - 16.0


func _bounds() -> Rect2:
	if drive.touch != null:
		return drive.touch.safe_rect()
	return Rect2(Vector2.ZERO, size)


# --- state text --------------------------------------------------------------

func _moving(id: String) -> bool:
	if not id in BINARY:
		return false
	var s := _act.state(id)
	return s > 0.0 and s < 1.0


func _verb(id: String) -> String:
	if id == "display":
		return "Cockpit"
	var c := _act.get_control(id)
	if id in BINARY:
		if _moving(id):
			return "Opening" if c == "open" else "Closing"
		return "Open" if c == "open" else "Closed"
	if c == "auto":
		return "Auto · " + _auto_state(id)
	return OPTION_NAMES[c]


# What a part on automatic is doing right now.
func _auto_state(id: String) -> String:
	match id:
		"aero":
			return OPTION_NAMES[_act.mode]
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
