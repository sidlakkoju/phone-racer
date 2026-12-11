extends Node
## The web build's main scene (application/run/main_scene.web). The web build has no
## threads, so the drive scene, added straight away, would build its track inside its
## own tree entry and hold the page for seconds with nothing on screen. This builds the
## track first, a few milliseconds a frame (see BuildPacer), with the progress on the
## page's loading card, and then adds the scene with the track already built. Only the
## scene's tree entry is left as one block; the card shows "Finishing up" through it.

const DRIVE := "res://scenes/drive.tscn"

var _drive: DriveScene
var _track: RaceTrack
var _line: RacingLine
var _phase := 0
var _shown := ""


func _ready() -> void:
	_boot()


func _process(_delta: float) -> void:
	if _track == null or _phase > 2:
		return
	var stage := DriveScene.paced_stage(_track, _phase)
	var fraction := DriveScene.paced_progress(_track, _line, _phase) * 0.95
	var shown := "%s|%.2f" % [stage, fraction]
	if shown != _shown:
		_shown = shown
		WebPage.loading(stage, fraction)


func _boot() -> void:
	var pacer := BuildPacer.new()
	await pacer.frame()
	await _fetch_saved()
	_drive = load(DRIVE).instantiate()
	_drive.open_menu = 1
	_drive.resolve_track()
	_track = _drive.get_node("RaceTrack")
	await pacer.frame()
	await _track.prepare(pacer)
	_line = RacingLine.new(_track, CarLimits.new(_saved_car_tuning()))
	_phase = 1
	await _line.build(true, false, pacer)
	_phase = 2
	await pacer.frame()
	await _track.finish(pacer)
	_phase = 3
	_drive.prebuilt_line = _line
	# The tree entry (terrain collision, the scene's own setup) is one block: let the
	# card say so, and draw it, before it starts.
	WebPage.loading("Finishing up", -1.0)
	await pacer.frame()
	await pacer.frame()
	var tree := get_tree()
	tree.root.add_child(_drive)
	tree.current_scene = _drive
	queue_free()


## The game starts with the core pack and the rest follows (WebContent). Everything the
## first visit shows is in the core, but a later one may have picked the GT3 RS or the
## night sky: wait for those here, with the progress on the loading card. The service
## worker keeps the packs, so this mostly reads them from the device. When their
## download makes no progress for a while, the menu opens with a car and sky from the
## core instead (DriveScene). A saved drawn track waits for its parts in its build
## (RaceTrack.fetch).
func _fetch_saved() -> void:
	var s := _saved_settings()
	var paths := CarCatalog.get_car(int(roundf(s.car))).model_paths()
	paths.append_array(Lighting.content_paths(int(roundf(s.lighting))))
	var report := func(status: String, fraction: float) -> void:
		WebPage.loading(status.replace("Downloading", "Downloading your car and sky").replace("download,", "download your car and sky,"), fraction)
	if not await WebContent.need(paths, WebContent.PATIENCE, report):
		push_warning("BootWeb: the saved car or sky didn't download; starting with the core's")


static func _saved_settings() -> RaceSettings:
	var saved := SavePath.read(RaceDirector.SETTINGS_PATH)
	return load(saved) if ResourceLoader.exists(saved) else RaceSettings.new()


## The tuning of the car the saved settings pick, for the racing line's speed limits.
## The line is cached for the built-in circuit and for every track built before, so
## this only matters for a drawn track whose line was never solved.
static func _saved_car_tuning() -> CarTuning:
	return CarCatalog.get_car(int(roundf(_saved_settings().car))).load_tuning()
