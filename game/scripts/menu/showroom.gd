class_name Showroom
extends Node3D

const AUTO_SPIN := 0.22
const SPIN_DECAY := 2.5
const SPOT_INDEX := 22
const CAMERA_EASE := 3.2
const FLY_SPEED := 0.05
const FLY_RADIUS := 340.0
const FLY_HEIGHT := 210.0
const GRID_FIRST := 8.0
const GRID_STEP := 7.5
const GRID_SIDE := 2.8
const GRID_NOSE := 0.4

var drive: DriveScene
var camera: Camera3D
var display: Car
var grid_cars: Array[Car] = []
var key_light: SpotLight3D
var active := false
var yaw := 0.0
var spin := AUTO_SPIN
var zoom := 1.0
# Set while the car controls are in use, so the part being worked holds still.
var hold_spin := false

var _car_index := -1
## The models of the cars loaded a piece at a time (see _load_car), kept so they load once.
var _models := {}
var _paint_index := -1
var _grid_def: CarDefinition
var _grid_paint := -1
var _t := 0.0
var _snap := true


func _ready() -> void:
	name = "Showroom"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera = Camera3D.new()
	camera.name = "MenuCamera"
	camera.fov = 42.0
	camera.far = 6000.0
	add_child(camera)
	key_light = SpotLight3D.new()
	key_light.name = "KeyLight"
	key_light.spot_range = 14.0
	key_light.spot_angle = 38.0
	key_light.shadow_enabled = true
	# A shadowed light: the web draws it too bright without the gain (Graphics.WEB.sun_gain).
	key_light.light_energy = 1.6 * Graphics.shadowed_light_gain()
	key_light.visible = false
	add_child(key_light)
	visible = false


func activate() -> void:
	active = true
	visible = true
	_snap = true
	_t = 0.0
	camera.make_current()


func deactivate() -> void:
	active = false
	visible = false
	key_light.visible = false


func spin_by(dx: float) -> void:
	spin = clampf(dx * 0.35, -8.0, 8.0)
	yaw += dx * 0.006


func zoom_by(k: float) -> void:
	zoom = clampf(zoom * k, 0.7, 1.6)


func cars() -> Array:
	var out := []
	if display != null and display.visible:
		out.append(display)
	for c in grid_cars:
		if c.visible:
			out.append(c)
	return out


func _make_car(def: CarDefinition, paint: Color) -> Car:
	var c := Car.new()
	c.definition = def
	c.tuning = def.load_tuning()
	c.body_color = paint
	c.contact_shadow = false
	c.process_mode = Node.PROCESS_MODE_DISABLED
	c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	c.freeze = true
	c.collision_layer = 0
	c.collision_mask = 0
	add_child(c)
	_settle(c)
	return c


func _settle(c: Car) -> void:
	if c.model() != null:
		c.set_parked_suspension(c.tuning)
		return
	for w in c.wheels:
		w.compression = c.tuning.static_compression(w.front)
		w.pivot.position = w.mount - Vector3(0, c.tuning.rest_length - w.compression, 0)


func _sync_display() -> void:
	var menu := drive.menu
	var ci := menu.car_index()
	var pi := menu.paint_index()
	var def := menu.car_def()
	if display == null:
		# On the web the saved car's model may still be on its way (WebContent): one in
		# meanwhile, swapped for it once it's in.
		var shown := DriveScene.present_car(ci)
		if shown != ci:
			ci = shown
			def = CarCatalog.get_car(ci)
			pi = 0
		display = _make_car(def, def.paint(pi))
		display.name = "DisplayCar"
		_car_index = ci
		_paint_index = pi
		Graphics.apply_car(display, true)
		return
	# On the web its model may still be on its way (WebContent): keep the car shown until
	# it's in, behind the busy card.
	if ci != _car_index and WebContent.ready_for(def.model_paths(), def.name_shown()):
		_car_index = ci
		_paint_index = -1
		if ShaderWarmup.car_warm(def):
			_show_car(def)
		else:
			# The web warms only the cars in the scene up at the start: one shown for
			# the first time is loaded and swapped in behind the busy card, a piece a
			# frame, and warmed up there.
			drive.warm_up_change(_load_car.bind(def))
	if pi != _paint_index and ci == _car_index:
		_paint_index = pi
		display.set_paint(def.paint(pi))


## Loads `def`'s model a file a frame (see PacedLoad), then shows it: its scene is set
## up on one frame and its graphics on the next. The model is kept for the session.
func _load_car(def: CarDefinition) -> void:
	_models[def.id] = await PacedLoad.model(def.model_path())
	# Picked away from while it loaded: what is picked now is shown already.
	if not is_inside_tree() or display == null or drive.menu.car_def() != def:
		return
	await display.set_definition_paced(def)
	if not is_inside_tree() or display == null or drive.menu.car_def() != def:
		return
	_settle(display)
	await get_tree().process_frame
	if is_inside_tree() and display != null:
		Graphics.apply_car(display, true)


func _show_car(def: CarDefinition) -> void:
	display.set_definition(def)
	_settle(display)
	Graphics.apply_car(display, true)


func _place(c: Car, ground: Vector3, forward: Vector3) -> void:
	var basis := Basis.looking_at(forward, Vector3.UP)
	c.global_transform = Transform3D(basis, ground - Vector3(0, c.visual_ground_offset(), 0))


func _track_frame(s: float) -> Array:
	return track_frame(drive.track, s)


static func track_frame(track: RaceTrack, s: float) -> Array:
	var n := track.points.size()
	var s_at := track.surfaces.s_at
	var t := fposmod(s, s_at[n])
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if s_at[mid] <= t:
			lo = mid
		else:
			hi = mid
	var f := clampf((t - s_at[lo]) / maxf(s_at[lo + 1] - s_at[lo], 0.001), 0.0, 1.0)
	var p := track.points[lo].lerp(track.points[(lo + 1) % n], f)
	var tan := track.tangents[lo].lerp(track.tangents[(lo + 1) % n], f).normalized()
	return [p, tan, tan.cross(Vector3.UP).normalized()]


func _surface(p: Vector3) -> Vector3:
	return surface_point(drive.track, p)


static func surface_point(track: RaceTrack, p: Vector3) -> Vector3:
	return Vector3(p.x, track.surface_height(p.x, p.z) + TrackSurfaces.ROAD_LIFT, p.z)


static func grid_view(track: RaceTrack, drift := 0.0) -> Array:
	var length := track.surfaces.s_at[track.points.size()]
	var fr := track_frame(track, length + 2.0)
	var eye: Vector3 = surface_point(track, fr[0]) - fr[2] * (6.5 + drift) + Vector3(0, 2.6, 0)
	var look: Vector3 = surface_point(track, track_frame(track, length - GRID_FIRST - GRID_STEP * 2.0)[0]) + Vector3(0, 0.2, 0)
	return [eye, look]


static func grid_slot(track: RaceTrack, k: int) -> Array:
	var length := track.surfaces.s_at[track.points.size()]
	var c := GRID_FIRST + k * GRID_STEP
	var fr := track_frame(track, length - c + GRID_NOSE)
	var lat := -GRID_SIDE if k % 2 == 0 else GRID_SIDE
	return [surface_point(track, fr[0] + fr[2] * lat), fr[1]]


func _process(delta: float) -> void:
	if not active:
		return
	_t += delta
	_sync_display()
	if display != null and display.visible:
		display.animate_parked(delta)
	var screen := drive.menu.screen
	var target := camera.global_transform
	key_light.visible = screen == "car"
	match screen:
		"car":
			target = _turntable(delta)
		"track":
			display.visible = false
			camera.h_offset = lerpf(camera.h_offset, 0.0, 1.0 - exp(-delta * CAMERA_EASE))
			target = _flyover()
		"mode":
			target = _grid()
	if screen != "mode":
		_show_grid(0)
	if _snap:
		_snap = false
		camera.global_transform = target
	else:
		camera.global_transform = camera.global_transform.interpolate_with(target, 1.0 - exp(-delta * CAMERA_EASE))


func _turntable(delta: float) -> Transform3D:
	spin = lerpf(spin, 0.0 if hold_spin else AUTO_SPIN, 1.0 - exp(-delta * (SPIN_DECAY * 3.0 if hold_spin else SPIN_DECAY)))
	yaw = wrapf(yaw + spin * delta, -PI, PI)
	var fr := _track_frame(drive.track.surfaces.s_at[SPOT_INDEX])
	var spot: Vector3 = _surface(fr[0])
	var fwd: Vector3 = fr[1]
	var side: Vector3 = fr[2]
	display.visible = true
	_place(display, spot, fwd.rotated(Vector3.UP, yaw))
	key_light.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, fwd), spot + Vector3(0, 9.0, 0) - side * 2.0)
	camera.h_offset = lerpf(camera.h_offset, -1.25 * zoom, 1.0 - exp(-delta * CAMERA_EASE))
	var dist := 7.0 * zoom
	var eye := spot - side * dist * 0.94 + fwd * dist * 0.34 + Vector3(0, 1.35 + 0.25 * zoom, 0)
	return Transform3D(Basis.looking_at(spot + Vector3(0, 0.55, 0) - eye, Vector3.UP), eye)


func _flyover() -> Transform3D:
	if drive.menu.track_id() == "playground":
		var a := _t * FLY_SPEED * 2.0 + 0.8
		var eye := Playground.CENTER + Vector3(cos(a) * 150.0, 70.0, sin(a) * 150.0)
		var look := Playground.CENTER + Vector3(0, 6.0, 20.0)
		return Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
	var c2 := drive.track.bounds.get_center()
	var centre := Vector3(c2.x, drive.track.surface_height(c2.x, c2.y), c2.y)
	var a := _t * FLY_SPEED + 2.2
	var eye := centre + Vector3(cos(a) * FLY_RADIUS, FLY_HEIGHT, sin(a) * FLY_RADIUS)
	return Transform3D(Basis.looking_at(centre - eye, Vector3.UP), eye)


func _grid() -> Transform3D:
	display.visible = true
	camera.h_offset = lerpf(camera.h_offset, -1.2, 1.0 - exp(-get_process_delta_time() * CAMERA_EASE))
	if drive.menu.track_id() == "playground":
		return _playground_start()
	var length := drive.track.surfaces.s_at[drive.track.points.size()]
	var slots := 1 + (int(drive.menu.settings().opponents) if drive.menu.mode() == "race" else 0)
	var pole := _slot(length, 0)
	_place(display, pole[0], pole[1])
	_show_grid(slots - 1)
	for k in mini(slots - 1, grid_cars.size()):
		var slot := _slot(length, k + 1)
		_place(grid_cars[k], slot[0], slot[1])
	var view := grid_view(drive.track, sin(_t * 0.15) * 0.8)
	return Transform3D(Basis.looking_at(view[1] - view[0], Vector3.UP), view[0])


# The car on the playground's run-up, seen from behind and to the side with
# the ramp ahead of it.
func _playground_start() -> Transform3D:
	_show_grid(0)
	var start := Playground.runway_start() if drive.menu.mode() == "topspeed" else Playground.spawn_transform()
	var ground := Vector3(start.origin.x, 0.0, start.origin.z)
	_place(display, ground, -start.basis.z)
	var eye := ground + start.basis.z * 9.0 + start.basis.x * (5.0 + sin(_t * 0.15) * 0.8) + Vector3(0, 2.4, 0)
	var look := ground - start.basis.z * 40.0 + Vector3(0, 6.0, 0)
	return Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)


func _slot(_length: float, k: int) -> Array:
	return grid_slot(drive.track, k)


func _show_grid(count: int) -> void:
	# The display car's: the menu's choice can be waiting on its warm-up.
	var def := display.definition if display != null else drive.menu.car_def()
	var paint := drive.menu.paint_index()
	if count > 0 and (def != _grid_def or paint != _grid_paint):
		_grid_def = def
		_grid_paint = paint
		for k in grid_cars.size():
			grid_cars[k].set_definition(def)
			_settle(grid_cars[k])
			grid_cars[k].set_paint(def.paint(paint + 1 + k))
			Graphics.apply_car(grid_cars[k], false)
	if grid_cars.size() < count:
		var k := grid_cars.size()
		var c := _make_car(def, def.paint(paint + 1 + k))
		c.name = "GridCar%d" % k
		Graphics.apply_car(c, false)
		grid_cars.append(c)
	for k in grid_cars.size():
		grid_cars[k].visible = k < count
