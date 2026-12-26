extends SceneTree
## Headless has no draw loop. Exercise the same pre-draw check there, after
## camera and touch processing. Also runs under capture.sh --rendering-method mobile.

var drive: DriveScene
var view: View3D
var failed := false


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TOUCH", "1")
	OS.set_environment("GFX_MOBILE", "1")
	OS.set_environment("GFX_AA", "msaa2")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.graphics = 0.0
	drive.carried_settings.metal_rays = false
	drive.carried_settings.car = CarCatalog.index_of("gt3rs")
	root.add_child(drive)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		if DisplayServer.get_name() == "headless":
			await process_frame
			view._pause_frame()
		else:
			await RenderingServer.frame_post_draw


func _check(held: bool, what: String) -> void:
	var mode := SubViewport.UPDATE_DISABLED if held else SubViewport.UPDATE_ALWAYS
	var ok := view.viewport.render_target_update_mode == mode
	print(("PASS " if ok else "FAIL ") + what)
	failed = failed or not ok


func _settle() -> void:
	await _frames(View3D.SETTLE_DRAWS + 3)
	_check(true, "A steady view under the pause sheet rests")


func _run() -> void:
	view = drive.view
	drive.goto("race")
	await _frames(20)
	drive.time.pause()
	await _frames(1)
	_check(false, "The first paused frame draws")
	await _settle()
	drive.toggle_racing_line()
	await _frames(1)
	_check(false, "The racing line changes on the next draw")
	await _settle()
	drive.touch.look_around()
	await _frames(1)
	_check(false, "Look Around wakes the view before moving")
	drive.camera.orbit_by(0.5, 0.1)
	await _frames(40)
	_check(false, "Orbit and parts inspection stay live")
	drive.touch.end_look_around()
	drive.camera.set_mode(ChaseCamera.DYNAMIC_CHASE)
	await _settle()
	drive.receiver.feed(0, 0, 0, ChaseCamera.BUTTON_NEXT_VIEW)
	await _frames(1)
	_check(false, "Controller camera changes draw immediately")
	drive.camera.set_mode(ChaseCamera.DYNAMIC_CHASE)
	await _settle()
	drive.camera.h_offset += 0.01
	await _frames(1)
	_check(false, "A change to the copied camera wakes the view")
	await _settle()
	drive.settings_panel.open()
	await _frames(1)
	_check(false, "Settings are live")
	drive.settings_panel.close()
	await _settle()
	drive.show_planner(true)
	await _frames(1)
	_check(false, "The planner wakes the view")
	drive.show_planner(false)
	await _settle()
	drive.hud_layout.open()
	await _frames(1)
	_check(false, "Layout editing wakes the view")
	drive.hud_layout.navigate("back")
	await _settle()
	drive.set_lighting(3)
	await _frames(40)
	_check(false, "Rain remains live")
	drive.set_lighting(0)
	await _settle()
	drive.set_graphics(1)
	await _frames(40)
	_check(false, "Other graphics presets keep rendering")
	drive.set_graphics(0)
	await _settle()
	view.set_output(0.5)
	_check(false, "Resize wakes before drawing the new target")
	await _settle()
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(false, "Returning from the background redraws")
	await _settle()
	drive.time.hold_rewind = true
	await _frames(3)
	_check(false, "Rewinding draws")
	drive.time.hold_rewind = false
	await _frames(40)
	_check(false, "The freeze after rewind draws")
	drive.time.resume()
	await _frames(10)
	drive.time.pause()
	await _settle()
	# Move the pad into the lens without changing the camera. Its two shaders
	# still animate in a paused tree and must prevent the next hold as well.
	var pad := drive.refill_pad
	pad.global_position = view.camera.global_transform * Vector3(0, 0, -10) - pad.place.origin
	pad.show()
	await _frames(1)
	_check(false, "The refill glow wakes the view")
	await _frames(40)
	_check(false, "The animated pad stays live")
	pad.hide()
	await _settle()
	drive.time.resume()
	await _frames(1)
	_check(false, "Resume draws immediately")
	drive.time.pause()
	await _settle()
	drive.goto("track")
	await _frames(1)
	_check(false, "Leaving the race draws the new scene")
	drive.time.pause()
	await _frames(40)
	_check(false, "Free driving stays live under the pause sheet")
	drive.time.resume()
	await process_frame
	quit(int(failed))
