extends CanvasLayer

var _pending: DriveScene
var _pacer := BuildPacer.new()


## Godot Mobile learns that scaled 3D needs a separate post pass on the first
## render. Draw a tiny empty world behind the splash first, so loading the
## course doesn't compile pipelines for an unscaled pass we never use.
func _ready() -> void:
	var tree := get_tree()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	await _pacer.frame()
	preload("res://scripts/rain/driver.gd").prewarm()
	await _pacer.frame()

	# Do not enter the tree with an unbuilt circuit. The venue loaders,
	# collision and scenery would all block the same iOS run-loop turn as
	# the first Metal draw. Keep collision enabled before the first tick.
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	_pending = drive
	drive.open_menu = 1
	drive.resolve_track()
	var track := drive.get_node("RaceTrack") as RaceTrack
	_pacer.minimum_usec = BuildPacer.MAX_SLICE_USEC
	await track.prepare(_pacer)
	# Cook the circuit while loading the cars, line and scenery. Paced
	# preparation already cooked each Frontier piece. finish() waits for Jolt.
	track.prepare_terrain_space(false)
	await _pacer.frame()
	# The garage grid and playground instantiate the whole lineup. Keep
	# the imported models and baked shapes out of that first draw too.
	for index in CarCatalog.LINEUP:
		var def := CarCatalog.get_car(index)
		if _pacer.due():
			await _pacer.frame()
		def.model_scene()
		if _pacer.due():
			await _pacer.frame()
		def.baked_geometry()
		if _pacer.due():
			await _pacer.frame()
	# An uncached custom circuit needs the same grip here as in build_line().
	var settings := RaceDirector.load_settings(true)
	var car := CarCatalog.get_car(roundi(settings.car))
	var wet := drive._wet_pavement(roundi(settings.lighting))
	var plan := RaceDirector.planning_tuning(car.load_tuning(), wet)
	var line := RacingLine.new(track, CarLimits.new(plan))
	await line.build(_pacer)
	drive.prebuilt_line = line
	await track.finish(_pacer)
	await _pacer.frame()

	# Enter before this frame's process tick. Keep the logo over the
	# first garage draw and warm the optional rain shaders separately.
	_pending = null
	tree.root.add_child(drive)
	tree.current_scene = drive
	await tree.process_frame
	if not Graphics.software_gl():
		prewarm_rain()
	queue_free()


func _exit_tree() -> void:
	_pacer.cancelled = true
	if _pending != null:
		# Shutdown can precede the worker's deferred cleanup.
		(_pending.get_node("RaceTrack") as RaceTrack).end_cook()
		_pending.free()
		_pending = null


## Dynamically defined variants aren't in the export's Metal shader cache.
## Request their renderer handles before the first tap on Lighting.
static func prewarm_rain() -> void:
	for shader in TrackSurfaces.pavement_shaders(true, Graphics.far_shadow_define(not Graphics.flood)):
		shader.get_rid()
	Graphics.shader("res://scripts/rain/spray.gdshader", false, "PORTABLE_RAIN").get_rid()
	Graphics.shader("res://scripts/rain/droplets.gdshader", false, "PORTABLE_RAIN").get_rid()
	preload("res://scripts/rain/helmet.gdshader").get_rid()
	preload("res://scripts/rain/blade.gdshader").get_rid()
	preload("res://scripts/rain/gt3_blades.gdshader").get_rid()
