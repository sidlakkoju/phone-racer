extends SceneTree
## Exercise both capability branches without touching the player's settings or a GPU.

var failures := 0


class Device extends DriveScene:
	var supported := false

	func metal_rays_available() -> bool:
		return supported

	func set_metal_rays(enabled: bool) -> void:
		race.settings.metal_rays = enabled


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	OS.set_environment("GFX_MOBILE", "1")
	var drive := Device.new()
	drive.receiver = PhoneReceiver.new()
	drive.receiver.local = true
	drive.race = RaceDirector.new()
	drive.race.settings = RaceSettings.new()
	drive.menu = FrontEnd.new()
	drive.menu.drive = drive
	var panel := SettingsPanel.new()
	panel.drive = drive
	_check(drive.menu.settings().metal_rays, "Ray tracing is requested by default")
	drive.menu.set_metal_rays(false)
	_check("metal_rays" not in panel.rows() and drive.menu.settings().metal_rays, "Unavailable devices hide and ignore the choice")
	drive.supported = true
	var row := panel.rows().find("metal_rays")
	_check(row >= 0 and panel.rows().count("metal_rays") == 1, "Supported devices offer one ray tracing switch")
	_check(row == panel.rows().find("frame_rate") + 1 and "flight" in panel.rows(), "The touch menu keeps frame rate and flight controls")
	_check(not drive.menu.set_value("metal_rays", false), "The controller cannot change the local preference")
	panel._set_metal_rays(0, row)
	_check(panel.focus == row and not drive.menu.settings().metal_rays and drive.menu._save_in > 0.0, "Off selects the row and queues a save")
	var file := "user://metal_settings_test_%d.tres" % OS.get_process_id()
	var saved := ResourceSaver.save(drive.menu.settings(), file)
	if saved == OK:
		var restored := ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE) as RaceSettings
		_check(restored != null and not restored.metal_rays, "The race settings retain an explicit off choice")
		DirAccess.remove_absolute(file)
	else:
		_check(false, "Save temporary race settings")
	OS.unset_environment("GFX_MOBILE")
	drive.receiver.local = false
	panel.graphics_panel = MenuDraw.new()
	_check(panel.rows().slice(0, 3) == ["display", "metal_rays", "lighting"], "Mac keeps both the Graphics panel and the Metal switch")
	panel._act("metal_rays", 1)
	_check(drive.menu.settings().metal_rays, "Keyboard navigation turns ray tracing back on")
	drive.supported = false
	_check("metal_rays" not in panel.rows() and "display" in panel.rows(), "Other desktop renderers keep the regular Graphics panel")
	panel.graphics_panel.free()
	panel.graphics_panel = null
	var rays := preload("res://scripts/rain/metal_rays.gd").new()
	drive._metal_rays = rays
	rays.drive = drive
	rays.suspended = true
	_check(panel._metal_label().contains("paused"), "Power suspension is visible")
	rays.failed = true
	rays.active = true
	rays._release()
	rays._release()
	_check(panel._metal_label().contains("failed") and not rays.active and rays.worker == null and rays.geometry == null,
			"Failed tracing releases resources and reports the failure")
	rays.free()
	panel.free()
	drive.menu.free()
	drive.race.free()
	drive.receiver.free()
	drive.free()
	print("metal_settings_test: %d failures" % failures)
	quit(1 if failures else 0)
