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
	var settings := RaceDirector.load_settings(true)
	var car := CarCatalog.get_car(roundi(settings.car))
	await _fetch_saved(settings, car)
	_drive = load(DRIVE).instantiate()
	_drive.open_menu = 1
	_drive.resolve_track()
	_track = _drive.get_node("RaceTrack")
	await pacer.frame()
	await _track.prepare(pacer)
	_line = RacingLine.new(_track, CarLimits.new(car.load_tuning()))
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


## The Roadster is in the core pack. Wait for the chosen sky here without
## fetching a previous session's car. A saved drawing waits in RaceTrack.fetch.
func _fetch_saved(s: RaceSettings, car: CarDefinition) -> void:
	var paths := car.model_paths()
	paths.append_array(Lighting.content_paths(int(roundf(s.lighting))))
	var report := func(status: String, fraction: float) -> void:
		WebPage.loading(status.replace("Downloading", "Downloading your car and sky").replace("download,", "download your car and sky,"), fraction)
	if not await WebContent.need(paths, WebContent.PATIENCE, report):
		push_warning("BootWeb: starting with the sky from the core pack")
