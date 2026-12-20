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
	pacer.minimum_usec = BuildPacer.MAX_SLICE_USEC
	await pacer.frame()
	var settings := RaceDirector.load_settings(true)
	var car := CarCatalog.get_car(roundi(settings.car))
	# Fetch a saved sky alongside the build. DriveScene uses daylight
	# until it arrives and fetch_first still waits for it before driving.
	var sky := Lighting.content_paths(roundi(settings.lighting))
	WebContent.want(sky)
	_drive = load(DRIVE).instantiate()
	_drive.open_menu = 1
	_drive.resolve_track()
	_track = _drive.get_node("RaceTrack")
	await pacer.frame()
	# Show the interactive garage while the far shadow, collision body
	# and driving programs finish. warm_up_first gates an immediate start.
	_track.defer_terrain_collision = _track.elevated
	await _track.prepare(pacer)
	_line = RacingLine.new(_track, CarLimits.new(car.load_tuning()))
	_phase = 1
	await _line.build(true, false, pacer)
	_phase = 2
	await pacer.frame()
	await _track.finish(pacer)
	_phase = 3
	_drive.prebuilt_line = _line
	# Draw the card before the scene enters the tree and draws the garage.
	WebPage.loading("Finishing up", -1.0)
	await pacer.frame()
	await pacer.frame()
	var tree := get_tree()
	# A downloaded sky is delivered between browser frames. Let it mount
	# before compiling a whole set of daylight programs for a single frame.
	# Always fall back to daylight promptly if the connection is slow.
	var until := Time.get_ticks_msec() + 250
	while not WebContent.has_all(sky) and Time.get_ticks_msec() < until:
		await tree.process_frame
	tree.root.add_child(_drive)
	tree.current_scene = _drive
	queue_free()
