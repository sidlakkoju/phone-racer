class_name FrontEnd
extends Node

const AI_LEVELS := AiSkill.LEVEL_NAMES
const SCREENS := ["car", "track", "mode"]
const MODE_NAMES := {"race": "Race", "free": "Free drive", "hotlap": "Hot lap", "topspeed": "Top speed"}
const MODE_DETAILS := {
	"race": "Grid start and lights against AI opponents",
	"free": "Drive freely with timed laps",
	"hotlap": "Alone on track: timed laps, live delta to your best",
	"topspeed": "Standing start at the end of a 4-mile runway",
}
const TYPE_MENU := 7
const BEAT := 1.0
const SAVE_DELAY := 0.6
const MAX_OPPONENTS := 11
const MAX_LAPS := 20

signal changed

var drive: DriveScene
var screen := ""
var rev := 0
var active := false

var _beat := 0.0
var _save_in := -1.0
var _sender_ip := ""
var _sender_port := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func settings() -> RaceSettings:
	return drive.race.settings


func open(to := "car") -> void:
	var entering := not active
	active = true
	screen = to if to in SCREENS else "car"
	if entering:
		drive.enter_menu()
		_fix_choices()
	_bump()


func close() -> void:
	if not active:
		return
	active = false
	screen = ""
	drive.exit_menu()
	_bump()


func set_screen(to: String) -> void:
	if active and to in SCREENS and to != screen:
		screen = to
		_bump()


func next() -> void:
	var i := SCREENS.find(screen)
	if i < SCREENS.size() - 1:
		set_screen(SCREENS[i + 1])
	else:
		start()


func back() -> void:
	var i := SCREENS.find(screen)
	if i > 0:
		set_screen(SCREENS[i - 1])


func start() -> void:
	if not active:
		return
	_flush_save()
	drive.start_mode(mode(), track_id())


func car_index() -> int:
	return clampi(roundi(settings().car), 0, CarCatalog.count() - 1)


func car_def() -> CarDefinition:
	return CarCatalog.get_car(car_index())


func paint_index() -> int:
	return roundi(settings().paint)


func track_id() -> String:
	return settings().track if TrackCatalog.index_of(settings().track) >= 0 else TrackCatalog.id_at(0)


func modes() -> Array:
	return TrackCatalog.modes(track_id())


func mode() -> String:
	var m := settings().mode
	return m if m in modes() else String(modes()[0])


func lighting_index() -> int:
	return clampi(roundi(settings().lighting), 0, Lighting.count() - 1)


func graphics_index() -> int:
	return clampi(roundi(settings().graphics), 0, Graphics.TIERS.size() - 1)


func set_value(key: String, value: Variant) -> bool:
	var s := settings()
	match key:
		"car":
			var i := CarCatalog.index_of(value) if value is String else int(value)
			if i < 0 or i >= CarCatalog.count() or not CarCatalog.available(i):
				return false
			if i == car_index():
				return true
			s.car = float(i)
			s.paint = float(clampi(paint_index(), 0, maxi(CarCatalog.get_car(i).paints.size() - 1, 0)))
		"paint":
			var n := maxi(car_def().paints.size(), 1)
			s.paint = float(clampi(int(value), 0, n - 1))
		"track":
			var id := String(value) if value is String else TrackCatalog.id_at(int(value))
			if TrackCatalog.index_of(id) < 0:
				return false
			s.track = id
			if not s.mode in modes():
				s.mode = modes()[0]
		"lighting":
			drive.set_lighting(clampi(int(value), 0, Lighting.count() - 1))
		"mode":
			if not String(value) in modes():
				return false
			s.mode = String(value)
		"ai_level":
			s.ai_level = clampf(float(value), 1.0, float(AI_LEVELS.size()))
		"opponents":
			s.opponents = float(clampi(int(value), 0, MAX_OPPONENTS))
		"laps":
			s.laps = float(clampi(int(value), 1, MAX_LAPS))
		"graphics":
			drive.set_graphics(clampi(int(value), 0, Graphics.TIERS.size() - 1))
		_:
			return false
	_save_in = SAVE_DELAY
	_bump()
	return true


func step(key: String, dir: int) -> void:
	match key:
		"car":
			var i := car_index()
			for k in CarCatalog.count():
				i = posmod(i + dir, CarCatalog.count())
				if CarCatalog.available(i):
					break
			set_value("car", i)
		"paint":
			set_value("paint", posmod(paint_index() + dir, maxi(car_def().paints.size(), 1)))
		"track":
			set_value("track", TrackCatalog.id_at(posmod(TrackCatalog.index_of(track_id()) + dir, TrackCatalog.count())))
		"lighting":
			set_value("lighting", posmod(lighting_index() + dir, Lighting.count()))
		"mode":
			var list := modes()
			set_value("mode", list[posmod(list.find(mode()) + dir, list.size())])
		"ai_level":
			set_value("ai_level", clampf(roundf(settings().ai_level) + dir, 1.0, float(AI_LEVELS.size())))
		"opponents":
			set_value("opponents", int(settings().opponents) + dir)
		"laps":
			set_value("laps", int(settings().laps) + dir)
		"graphics":
			set_value("graphics", clampi(graphics_index() + dir, 0, Graphics.TIERS.size() - 1))


func state() -> Dictionary:
	var s := settings()
	return {
		"screen": screen,
		"car": car_def().id,
		"paint": paint_index(),
		"track": track_id(),
		"lighting": lighting_index(),
		"mode": mode(),
		"ai_level": snappedf(s.ai_level, 0.01),
		"opponents": int(s.opponents),
		"laps": int(s.laps),
		"graphics": graphics_index(),
		"rev": rev,
	}


func handle_command(msg: Dictionary, ip: String, port: int) -> void:
	_sender_ip = ip
	_sender_port = port
	match String(msg.get("op", "")):
		"menu_set":
			if active:
				set_value(String(msg.get("key", "")), msg.get("value"))
		"menu_screen":
			set_screen(String(msg.get("to", "")))
		"menu_start":
			start()
		"menu_open":
			open(String(msg.get("to", "car")))
	_send_to(ip, port)


func _fix_choices() -> void:
	if not CarCatalog.available(car_index()):
		for i in CarCatalog.count():
			if CarCatalog.available(i):
				settings().car = float(i)
				break
	settings().paint = float(clampi(paint_index(), 0, maxi(car_def().paints.size() - 1, 0)))
	settings().track = track_id()
	settings().mode = mode()


func _bump() -> void:
	rev += 1
	_beat = BEAT
	_broadcast()
	changed.emit()


func _broadcast() -> void:
	var r := drive.receiver
	var sent := false
	if r.connected and r.peer_ip != "":
		_send_to(r.peer_ip, r.peer_port)
		sent = r.peer_ip == _sender_ip and r.peer_port == _sender_port
	if not sent and _sender_ip != "":
		_send_to(_sender_ip, _sender_port)


func _send_to(ip: String, port: int) -> void:
	drive.receiver.send_message(ip, port, TYPE_MENU, JSON.stringify(state()).to_utf8_buffer())


func _process(delta: float) -> void:
	if _save_in > 0.0:
		_save_in -= delta
		if _save_in <= 0.0:
			_flush_save()
	if not active:
		return
	_beat -= delta
	if _beat <= 0.0:
		_beat = BEAT
		_broadcast()


func _flush_save() -> void:
	if _save_in < 0.0:
		return
	_save_in = -1.0
	if OS.get_environment("PHONE_RACER_NO_SAVE") == "1":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RaceDirector.SETTINGS_PATH.get_base_dir()))
	ResourceSaver.save(settings(), RaceDirector.SETTINGS_PATH)
