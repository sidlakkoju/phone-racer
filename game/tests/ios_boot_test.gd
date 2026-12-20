extends SceneTree
## Exercise the splash scene that ships on the device. The simulator and
## ordinary scene tests normally go straight to drive.tscn.

var failures := 0
var frames := 0
var prepared_on_entry := false
var initial_grip := 0.0
var previous := 0
var longest := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	OS.set_environment("GFX_MOBILE", "1")
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1


func _added(node: Node) -> void:
	if node is DriveScene:
		# child_entered_tree fires before child _ready callbacks. Checking after
		# the first draw would miss a synchronous track build on entry.
		var track := node.get_node("RaceTrack") as RaceTrack
		prepared_on_entry = track.prepared and track.finished and node.prebuilt_line != null
		if prepared_on_entry:
			initial_grip = node.prebuilt_line.limits.mu_lat


func _run() -> void:
	var splash := load("res://scenes/boot_ios.tscn").instantiate() as CanvasLayer
	root.child_entered_tree.connect(_added)
	previous = Time.get_ticks_msec()
	var start := previous
	root.add_child(splash)
	current_scene = splash
	while is_instance_valid(splash) and frames < 1200:
		await process_frame
		var now := Time.get_ticks_msec()
		longest = maxi(longest, now - previous)
		previous = now
		frames += 1
	root.child_entered_tree.disconnect(_added)
	print("iOS splash took %d ms over %d frames, longest interval %d ms" % [previous - start, frames, longest])
	var drive := current_scene as DriveScene
	if is_instance_valid(splash) or drive == null:
		push_error("The splash never handed off to the garage")
		quit(1)
		return
	_check(prepared_on_entry, "Track, scenery and racing line ready before the game enters the tree")
	_check(drive.menu.active and drive.touch != null and drive.showroom.display != null, "Garage opens with touch controls")
	_check(drive.car.definition.id == "roadster", "Roadster selected on launch")
	_check(drive.track.has_node("TerrainBody") and not drive.track.defer_terrain_collision, "Terrain collision ready for immediate play")
	_check(drive.race.line.track == drive.track and drive.race.line.line_v.size() == drive.track.points.size(), "Racing line matches the active circuit")
	_check(drive.track.wet == (drive.lighting().preset.key == "rain"), "Surface matches the launch weather")
	if OS.get_environment("RAIN") == "1":
		_check(drive.track.wet, "Rain requested at launch reduces grip")
	_check(is_equal_approx(initial_grip, drive.race.line.limits.mu_lat), "Initial solve uses the driving grip")
	drive.goto("track")
	for i in 12:
		await physics_frame
	_check(not drive.menu.active and drive.car.visible and drive.car.global_position.is_finite(), "Free Drive starts")
	drive.queue_free()
	await process_frame
	await process_frame
	print("ios_boot_test: %d failures" % failures)
	quit(1 if failures else 0)
