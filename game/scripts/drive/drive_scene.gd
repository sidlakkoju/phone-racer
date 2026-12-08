class_name DriveScene
extends Node3D

const PAIRING_DELAY_USEC := 2000000
# Where the player's car waits, hidden, while the menu or an AI hot lap runs.
const PARK_SPAWN := Transform3D(Basis(), Vector3(0, 0.7, 0))
const HOT_LAP_LEVEL := 5.0
const SOLO_RUN_UP := 60

@onready var car: Car = $Car
@onready var track: RaceTrack = $RaceTrack
@onready var receiver: PhoneReceiver = $PhoneReceiver
@onready var camera: ChaseCamera = $ChaseCamera
@onready var hud: DriveHud = $UI/Hud
@onready var pairing: PairingPanel = $UI/Pairing
@onready var tuning_panel: TuningPanel = $UI/TuningPanel

var shaper: SteeringShaper
var schema: TuningSchema
var remote: TuningRemote
var feedback: CarFeedback
var audio: CarAudio
var haptics: HapticsLink
var race: RaceDirector
var recorder: LapRecorder
var time: TimeControl
var line_view: RacingLineView
var planner_view: PlannerView
var ai_tuner: AiTuner
var playground: Playground
var watched: Competitor
var rig: GraphicsRig
var menu: FrontEnd
var showroom: Showroom
var menu_ui: MenuUi
var pause_menu: PauseMenu
var settings_panel: SettingsPanel
var open_menu := -1
var place := "track"
var solo_hot_lap := false

# Fastest speed (m/s) since the car last started or reset, and the best of the
# session, shown on the playground.
var run_top := 0.0
var best_top := 0.0
var lap_time := -1.0
var last_lap := -1.0
var best_lap := -1.0

var _keyboard_steer := 0.0
var _last_buttons := 0
var _clock := 0.0
var _lap_start := -1.0
var _track_index := -1
var _grip_seen := -1.0
var _grip_steady := 0.0
var _car_index := -1
var _paint_index := -1
var _lighting_index := -1
var _graphics_index := -1
var _line_was := false
var _trace := PackedFloat32Array()
var _best_trace := PackedFloat32Array()


func _ready() -> void:
	shaper = load(TuningSchema.SHAPER_PATH) if ResourceLoader.exists(TuningSchema.SHAPER_PATH) else SteeringShaper.new()
	receiver.process_physics_priority = -20
	process_physics_priority = -10
	process_mode = Node.PROCESS_MODE_ALWAYS
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	car.track = track
	feedback = CarFeedback.new()
	feedback.name = "CarFeedback"
	feedback.car = car
	feedback.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(feedback)
	audio = CarAudio.new()
	audio.name = "CarAudio"
	audio.car = car
	audio.feedback = feedback
	audio.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(audio)
	haptics = HapticsLink.new()
	haptics.name = "HapticsLink"
	haptics.receiver = receiver
	haptics.feedback = feedback
	haptics.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(haptics)
	race = RaceDirector.new()
	race.name = "RaceDirector"
	race.track = track
	race.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(race)
	playground = Playground.new()
	playground.name = "Playground"
	add_child(playground)
	audio.race = race
	_apply_car_choice()
	race.build_line(car.tuning)
	recorder = LapRecorder.new()
	recorder.name = "LapRecorder"
	recorder.car = car
	recorder.line = race.line
	recorder.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(recorder)
	line_view = RacingLineView.new()
	line_view.name = "RacingLineView"
	line_view.car = car
	line_view.race = race
	line_view.track = track
	add_child(line_view)
	race.line_built.connect(line_view.refresh, CONNECT_DEFERRED)
	race.line_built.connect(_on_line_built, CONNECT_DEFERRED)
	_on_line_built()
	if track.surfaces != null and track.surfaces.marks != null:
		track.surfaces.marks.cars = _marking_cars
	if track.furniture != null:
		track.furniture.race = race
		track.furniture.cars_source = _marking_cars
		if track.furniture.garages != null:
			track.furniture.garages.drive = self
	planner_view = PlannerView.new()
	planner_view.name = "PlannerView"
	planner_view.race = race
	planner_view.visible = false
	add_child(planner_view)
	ai_tuner = AiTuner.new()
	ai_tuner.name = "AiTuner"
	ai_tuner.car = car
	ai_tuner.race = race
	add_child(ai_tuner)
	time = TimeControl.new()
	time.name = "TimeControl"
	time.drive = self
	add_child(time)
	schema = TuningSchema.new(car, shaper)
	schema.register("race", race.settings, RaceDirector.SETTINGS_PATH, RaceDirector.ROWS)
	schema.register("haptics", haptics.tuning, HapticsLink.TUNING_PATH, HapticsLink.ROWS)
	if audio.get("tuning") != null:
		schema.register("audio", audio.tuning, audio.TUNING_PATH, audio.ROWS)
		schema.register("engine", _engine_sound(), car.definition.engine_sound_path(), audio.ENGINE_ROWS)
	remote = TuningRemote.new(receiver, schema, goto)
	remote.on_racing_line = toggle_racing_line
	remote.on_watch = watch
	remote.on_overlay = toggle_planner
	remote.on_garage_close = close_garage_panel
	camera.target = car
	camera.receiver = receiver
	hud.car = car
	hud.receiver = receiver
	hud.camera = camera
	hud.drive = self
	tuning_panel.schema = schema
	rig = GraphicsRig.new()
	rig.cars_source = _marking_cars
	rig.furniture = track.furniture
	add_child(rig)
	if Graphics.env_tier_set():
		race.settings.graphics = float(Graphics.tier_index())
	_apply_lighting()
	_apply_graphics()
	_build_menu()
	if _wants_menu():
		menu.open("car")
	else:
		goto("track")


func _build_menu() -> void:
	menu = FrontEnd.new()
	menu.name = "FrontEnd"
	menu.drive = self
	add_child(menu)
	remote.on_menu = menu.handle_command
	showroom = Showroom.new()
	showroom.drive = self
	add_child(showroom)
	var ui := $UI
	menu_ui = MenuUi.new()
	menu_ui.name = "Menu"
	menu_ui.drive = self
	ui.add_child(menu_ui)
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	pause_menu.drive = self
	ui.add_child(pause_menu)
	settings_panel = SettingsPanel.new()
	settings_panel.name = "Settings"
	settings_panel.drive = self
	ui.add_child(settings_panel)
	ui.move_child(tuning_panel, -1)


func _wants_menu() -> bool:
	var forced := OS.get_environment("PHONE_RACER_MENU")
	if forced != "":
		return forced == "1"
	if open_menu >= 0:
		return open_menu == 1
	return get_tree().current_scene == self


func start_mode(mode: String, track_id: String) -> void:
	last_lap = -1.0
	best_lap = -1.0
	_best_trace = PackedFloat32Array()
	if track_id == "playground":
		goto("runway" if mode == "topspeed" else "playground")
		return
	match mode:
		"race":
			goto("race")
		"hotlap":
			goto("solo")
		_:
			goto("track")


func enter_menu() -> void:
	time.clear()
	_watch(null)
	race.end_race()
	solo_hot_lap = false
	show_planner(false)
	_line_was = line_view.visible
	line_view.visible = false
	tuning_panel.visible = false
	settings_panel.close()
	car.reset_to(PARK_SPAWN)
	car.hold = true
	car.visible = false
	car.freeze = true
	car.process_mode = Node.PROCESS_MODE_DISABLED
	haptics.process_mode = Node.PROCESS_MODE_DISABLED
	hud.visible = false
	AudioServer.set_bus_mute(0, true)
	showroom.activate()


func exit_menu() -> void:
	showroom.deactivate()
	camera.make_current()
	car.freeze = false
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	car.visible = true
	car.hold = false
	haptics.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.visible = true
	line_view.visible = _line_was
	settings_panel.close()
	tuning_panel.visible = false
	AudioServer.set_bus_mute(0, false)
	_refresh_car()


func _refresh_car() -> bool:
	if not _apply_car_choice():
		return false
	schema.register("car", car.tuning, car.definition.tuning_path())
	schema.register("engine", _engine_sound(), car.definition.engine_sound_path())
	race.build_line(car.tuning)
	return true


func goto(to: String) -> void:
	if menu != null and menu.active:
		menu.close()
	time.clear()
	_watch(null)
	car.visible = true
	# The test ground is gone, but an older phone app can still ask for it.
	if to == "ground":
		to = "track"
	place = to
	CarLights.set_floodlit(not in_playground())
	solo_hot_lap = false
	if to == "hotlap" or to == "hotlap_level":
		var lvl := HOT_LAP_LEVEL if to == "hotlap" else clampf(race.settings.ai_level, 1.0, 5.0)
		start_hot_lap(lvl)
		return
	if to == "solo":
		race.end_race()
		car.reset_to(_solo_start())
		camera.snap()
		_lap_start = -1.0
		_track_index = -1
		_trace = PackedFloat32Array()
		solo_hot_lap = true
		return
	run_top = 0.0
	if to == "playground" or to == "runway":
		race.end_race()
		car.reset_to(Playground.runway_start() if to == "runway" else Playground.spawn_transform())
		playground.reset_lineup()
		camera.snap()
		_lap_start = -1.0
		_track_index = -1
		return
	if to == "race":
		race.start_race(car)
		camera.snap()
		_lap_start = -1.0
		_track_index = -1
		return
	race.end_race()
	car.reset_to(track.start_transform())
	camera.snap()
	_lap_start = -1.0
	_track_index = -1


# Where free driving restarts: the playground while the car is there,
# otherwise the circuit's start line.
func home() -> String:
	return place if in_playground() else "track"


func in_playground() -> bool:
	return place == "playground" or place == "runway"


func in_garage_panel() -> bool:
	var f := track.furniture
	return f != null and f.garages != null and f.garages.opened_panel and tuning_panel.visible


func close_garage_panel() -> void:
	if in_garage_panel():
		tuning_panel.visible = false


func _solo_start() -> Transform3D:
	var i := track.points.size() - SOLO_RUN_UP
	var basis := Basis.looking_at(track.tangents[i], Vector3.UP)
	return Transform3D(basis, track.points[i] + Vector3(0, 0.7, 0))


func hot_lap_delta() -> float:
	if not solo_hot_lap or _lap_start < 0.0 or _track_index < 0 or _best_trace.size() != track.points.size():
		return NAN
	var ref := _best_trace[_track_index]
	return lap_time - ref if ref >= 0.0 else NAN


func _record_trace(idx: int) -> void:
	var n := track.points.size()
	if _trace.size() != n:
		_trace.resize(n)
		_trace.fill(-1.0)
	if _lap_start >= 0.0 and _trace[idx] < 0.0:
		_trace[idx] = _clock - _lap_start


func start_hot_lap(lvl: float) -> void:
	time.clear()
	_watch(null)
	race.end_race()
	car.reset_to(PARK_SPAWN)
	car.hold = true
	car.visible = false
	var ghost := race.start_hot_lap(car.tuning, lvl)
	_lap_start = -1.0
	_track_index = -1
	if ghost == null:
		car.visible = true
		car.hold = false
		return
	show_planner(true)
	_watch(ghost)


func next_hot_lap() -> void:
	var lvl := race.level - 1.0 if race.hot_lap else HOT_LAP_LEVEL
	start_hot_lap(HOT_LAP_LEVEL if lvl < 1.0 else roundf(lvl))


func watch(dir: int) -> void:
	if dir == 0 or not race.in_race() or race.competitors.is_empty():
		watch_own()
		return
	var order := race.standings()
	var current := watched if watched != null else race.player
	var at := order.find(current)
	if at < 0:
		at = 0 if dir > 0 else order.size() - 1
	else:
		at = posmod(at + dir, order.size())
	_watch(order[at])


func watch_own() -> void:
	if race.hot_lap and not race.competitors.is_empty():
		_watch(race.competitors[0])
		return
	_watch(null)


func watched_car() -> Car:
	return watched.car if watched != null else car


func _watch(c: Competitor) -> void:
	if c != null and c.is_player and c.car == car:
		c = null
	watched = c
	var target := watched_car()
	camera.set_target(target)
	hud.watched = watched
	line_view.car = target
	planner_view.follow(watched if watched != null else race.player)


func toggle_planner() -> void:
	show_planner(not planner_view.visible)


func show_planner(on: bool) -> void:
	planner_view.visible = on
	camera.overhead_allowed = on
	if not on and camera.mode == ChaseCamera.OVERHEAD:
		camera.set_mode(ChaseCamera.CHASE)


func _physics_process(delta: float) -> void:
	if get_tree().paused or menu.active:
		_last_buttons = receiver.buttons
		return
	_clock += delta
	var arrows := not tuning_panel.visible
	var left := Input.is_physical_key_pressed(KEY_A) or (arrows and Input.is_physical_key_pressed(KEY_LEFT))
	var right := Input.is_physical_key_pressed(KEY_D) or (arrows and Input.is_physical_key_pressed(KEY_RIGHT))
	var up := Input.is_physical_key_pressed(KEY_W) or (arrows and Input.is_physical_key_pressed(KEY_UP))
	var down := Input.is_physical_key_pressed(KEY_S) or (arrows and Input.is_physical_key_pressed(KEY_DOWN))
	var key_target := float(right) - float(left)
	var rate := car.tuning.keyboard_steer_rate * (2.0 if signf(key_target) != signf(_keyboard_steer) else 1.0)
	_keyboard_steer = move_toward(_keyboard_steer, key_target, rate * delta)
	var keyboard_active := left or right or up or down

	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	if receiver.connected and not keyboard_active:
		steer = shaper.shape(receiver.steer_rad)
		throttle = receiver.throttle
		brake = receiver.brake
		hud.input_source = "Phone"
	else:
		steer = _keyboard_steer
		throttle = 1.0 if up else 0.0
		brake = 1.0 if down else 0.0
		hud.input_source = "Keyboard"
	car.input_steer = steer
	car.input_throttle = throttle
	car.input_brake = brake
	hud.steer_input = steer

	var pressed := receiver.buttons & ~_last_buttons
	_last_buttons = receiver.buttons
	if pressed & 1:
		_reset_car()
	if in_playground():
		run_top = maxf(run_top, car.linear_velocity.length())
		best_top = maxf(best_top, run_top)
		return
	_update_lap()


func _update_lap() -> void:
	var idx := track.nearest(car.global_position, _track_index)
	var n := track.points.size()
	var near_track := absf(track.lateral_offset(car.global_position, idx)) < RaceTrack.HALF_WIDTH + 20.0
	if _track_index >= 0 and near_track:
		if _track_index > n * 0.9 and idx < n * 0.1:
			if _lap_start >= 0.0:
				last_lap = _clock - _lap_start
				var record := best_lap < 0.0 or last_lap < best_lap
				best_lap = last_lap if best_lap < 0.0 else minf(best_lap, last_lap)
				if solo_hot_lap and record and _trace.count(-1.0) < n * 0.1:
					_best_trace = _trace.duplicate()
			_lap_start = _clock
			_trace = PackedFloat32Array()
		elif _track_index < n * 0.1 and idx > n * 0.9:
			_lap_start = -1.0
			_trace = PackedFloat32Array()
	_track_index = idx
	if solo_hot_lap:
		_record_trace(idx)
	lap_time = _clock - _lap_start if _lap_start >= 0.0 else -1.0


func toggle_racing_line() -> void:
	line_view.visible = not line_view.visible


func _engine_sound() -> EngineSound:
	audio._resolve_engine()
	return audio.engine


func _apply_car_choice() -> bool:
	var ci := clampi(int(roundf(race.settings.car)), 0, CarCatalog.count() - 1)
	var pi := int(roundf(race.settings.paint))
	var changed := false
	if ci != _car_index:
		_car_index = ci
		var def := CarCatalog.get_car(ci)
		if car.definition != def:
			car.set_definition(def)
			changed = true
	if changed or pi != _paint_index:
		_paint_index = pi
		car.set_paint(car.definition.paint(pi))
	return changed


func _on_line_built() -> void:
	if track.surfaces != null:
		track.surfaces.set_line(race.line)
	if track.furniture != null:
		track.furniture.set_line(race.line)


func _marking_cars() -> Array:
	if menu != null and menu.active:
		return showroom.cars()
	var out := [car]
	for c: Competitor in race.competitors:
		if c.car != null and c.car != car:
			out.append(c.car)
	return out


func lighting() -> Lighting:
	return ($ProvingGround as ProvingGround).lighting


func set_lighting(i: int) -> void:
	race.settings.lighting = float(i)
	_apply_lighting()


func _apply_lighting() -> void:
	var i := clampi(int(roundf(race.settings.lighting)), 0, Lighting.count() - 1)
	if i != _lighting_index:
		_lighting_index = i
		lighting().apply(i)
		if track.furniture != null:
			track.furniture.set_lighting(lighting().preset)
		if playground != null:
			playground.set_lighting(lighting().preset)
		if rig != null:
			rig.relight()


func set_graphics(i: int) -> void:
	race.settings.graphics = float(i)
	_apply_graphics()


func _apply_graphics() -> void:
	var i := clampi(int(roundf(race.settings.graphics)), 0, Graphics.TIERS.size() - 1)
	if i == _graphics_index:
		return
	_graphics_index = i
	Graphics.use_tier(Graphics.TIERS[i])
	Graphics.apply(get_viewport())
	lighting().refresh_graphics()
	if track.surfaces != null:
		track.surfaces.apply_graphics()
	if track.furniture != null:
		track.furniture.apply_graphics()
	rig.apply_graphics()


func _watch_grip(delta: float) -> void:
	var grip := car.tuning.tire_grip
	if absf(grip - _grip_seen) > 0.0001:
		_grip_seen = grip
		_grip_steady = 0.0
		return
	_grip_steady += delta
	if _grip_steady > 0.5 and not race.in_race() and absf(grip - race.built_grip) > 0.001:
		race.build_line(car.tuning)


func capture_state() -> Array:
	return [_clock, _lap_start, _track_index, lap_time, last_lap]


func restore_state(s: Array) -> void:
	_clock = s[0]
	_lap_start = s[1]
	_track_index = s[2]
	lap_time = s[3]
	last_lap = s[4]
	if _trace.size() == track.points.size():
		for i in range(maxi(_track_index + 1, 0), _trace.size()):
			_trace[i] = -1.0


func _process(delta: float) -> void:
	remote.process()
	if watched != null and (not race.in_race() or not race.competitors.has(watched) or not is_instance_valid(watched.car)):
		watch_own()
	elif watched == null and planner_view.competitor != race.player:
		planner_view.follow(race.player)
	if not race.in_race() and not menu.active and _refresh_car():
		goto(home())
	_apply_lighting()
	_apply_graphics()
	rig.watched = showroom.display if menu.active else watched_car()
	if not menu.active:
		_watch_grip(delta)
	var age := receiver.last_packet_age_usec
	pairing.visible = (age < 0 or age > PAIRING_DELAY_USEC) and not tuning_panel.visible and not settings_panel.visible and not pause_menu.visible
	pairing.position = Vector2(get_viewport().get_visible_rect().size.x - pairing.size.x - 24, 100 if menu.active else 24)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or menu.active or settings_panel.visible:
		return
	var key := event as InputEventKey
	match key.physical_keycode:
		KEY_R:
			if key.shift_pressed:
				goto(home())
			else:
				_reset_car()
		KEY_T:
			goto("track")
		KEY_L:
			goto("race")
		KEY_H:
			if key.shift_pressed:
				goto("hotlap_level")
			else:
				next_hot_lap()
		KEY_BRACKETRIGHT:
			watch(1)
		KEY_BRACKETLEFT:
			watch(-1)
		KEY_BACKSLASH:
			watch_own()
		KEY_O:
			toggle_planner()
		KEY_P:
			time.toggle_pause()
		KEY_V:
			toggle_racing_line()
		KEY_ESCAPE:
			if time.paused and not time.rewinding:
				time.resume()
			elif race.in_race():
				goto("track")
			elif not time.paused:
				time.pause()
		KEY_C:
			camera.cycle_mode()
		KEY_TAB:
			tuning_panel.visible = not tuning_panel.visible
		KEY_F1:
			hud.show_details = not hud.show_details
		KEY_M:
			hud.minimap_overview = not hud.minimap_overview
		_:
			return
	get_viewport().set_input_as_handled()


func _reset_car() -> void:
	var held := car.hold
	if race.in_race() and race.player != null and not held:
		race.rescue(race.player)
		camera.snap()
		return
	var xf := car.global_transform
	var heading := Vector3(-xf.basis.z.x, 0, -xf.basis.z.z)
	var basis := Basis.looking_at(heading.normalized(), Vector3.UP) if heading.length() > 0.1 else Basis()
	var ground := track.surface_height(xf.origin.x, xf.origin.z)
	if Playground.contains(xf.origin, 20.0):
		ground = playground.ground_height(xf.origin.x, xf.origin.z, xf.origin.y + 1.5)
	car.reset_to(Transform3D(basis, Vector3(xf.origin.x, ground + 0.7, xf.origin.z)))
	run_top = 0.0
	car.hold = held
	camera.snap()
	_lap_start = -1.0
