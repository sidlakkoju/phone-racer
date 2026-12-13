extends SceneTree

const BAY := 4
const APPROACH := 12.0
## A bay whose door stays open at rest (PitGarages.REST), races included.
const OPEN_AT_REST := 9

var drive: DriveScene
var garages: PitGarages
var t := 0.0
var stage := 0
var mark := 0.0
var failed := false
var entered_bay := -1
var reopen_checked := false


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed = true


func _local() -> Vector3:
	return garages.building.affine_inverse() * drive.car.global_position


func _next() -> void:
	stage += 1
	mark = t


func _physics_process(delta: float) -> bool:
	t += delta
	match stage:
		0:
			if t > 0.5:
				garages = drive.track.furniture.garages
				_check(garages != null and garages.drive == drive, "pit garages exist and know the drive scene")
				if garages == null:
					quit(1)
					return true
				garages.entered.connect(func(i: int) -> void: entered_bay = i)
				if DisplayServer.get_name() != "headless":
					_check(garages.doors.size() == garages.count and garages.bays.size() == garages.count, "every bay has a shutter and interior")
				elif garages.doors.is_empty():
					# Headless builds no furniture visuals; the probe follows the doors.
					var root := Node3D.new()
					garages.add_child(root)
					garages.add_visuals(root, func() -> MeshInstance3D: return _stand_in(root), func() -> MeshInstance3D: return null)
				var far := garages.bay(BAY, 15.0)
				far.origin.y = drive.track.surface_height(far.origin.x, far.origin.z) + 0.7
				drive.car.reset_to(far)
				_next()
		1:
			if t - mark > 1.0:
				_check(garages.open[BAY] < 0.01, "door shut with the car behind the building (open %.2f)" % garages.open[BAY])
				var xf := garages.bay(BAY, -APPROACH)
				xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
				drive.car.reset_to(xf)
				_next()
		2:
			if t - mark > PitGarages.OPEN_TIME + 0.6:
				_check(garages.open[BAY] > 0.99, "door opened as the car came within %.0f m (open %.2f)" % [APPROACH, garages.open[BAY]])
				_check(garages.open[0] < 0.01, "a door 24 m along stayed shut (open %.2f)" % garages.open[0])
				_check(not drive.tuning_panel.visible, "tuning panel still closed outside the garage")
				_check_probe_in(BAY)
				_key(KEY_W, true)
				_next()
		3:
			var z := _local().z
			if z < -2.0:
				_key(KEY_W, false)
				_key(KEY_S, drive.car.linear_velocity.length() > 1.0 and z < -3.0)
			if drive.tuning_panel.visible or t - mark > 20.0:
				_key(KEY_W, false)
				_key(KEY_S, false)
				var p := _local()
				_check(drive.tuning_panel.visible, "tuning panel opened once the car stopped inside (after %.1f s)" % (t - mark))
				_check(entered_bay == BAY and garages.inside == BAY, "car is inside bay %d (reported %d, local %.2f, %.2f)" % [BAY, entered_bay, p.x - (BAY + 0.5) * garages.pitch, p.z])
				_check(p.z < -(drive.car.tuning.body_length * 0.5 + 0.3), "whole car is behind the door line (centre %.2f m in)" % -p.z)
				var ground := drive.track.surface_height(drive.car.global_position.x, drive.car.global_position.z)
				_check(absf(drive.car.global_position.y - ground) < 0.8, "car is standing on the garage floor (%.2f m above ground)" % (drive.car.global_position.y - ground))
				drive.tuning_panel.visible = false
				_next()
		4:
			if t - mark > 1.5:
				_check(not drive.tuning_panel.visible, "panel stays closed after the player closes it")
				_check(garages.inside == BAY, "car still parked in the bay")
				_key(KEY_S, true)
				_next()
		5:
			if _local().z > 9.0 or t - mark > 25.0:
				_key(KEY_S, false)
				_check(_local().z > 9.0, "car reversed out under its own power (%.1f m outside after %.1f s)" % [_local().z, t - mark])
				_check(not drive.tuning_panel.visible and garages.armed, "panel closed and garage re-armed outside")
				if drive.race.in_race():
					_check(drive.race.player_car == drive.car, "player can continue racing after tuning")
					drive.goto("track")
					stage = 8
					mark = t
				else:
					drive.car.reset_to(drive.track.start_transform())
					_next()
		6:
			if t - mark > 0.3 and not reopen_checked:
				reopen_checked = true
				var xf := garages.bay(BAY + 1, 5.0)
				xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
				drive.car.reset_to(xf)
			if reopen_checked and (drive.tuning_panel.visible or t - mark > 6.0):
				_check(drive.tuning_panel.visible and entered_bay == BAY + 1, "panel opens again after re-entering another bay (bay %d)" % entered_bay)
				drive.tuning_panel.visible = false
				drive.goto("race")
				_next()
		7:
			if t - mark > PitGarages.OPEN_TIME + 1.0:
				_check(garages.open[BAY + 1] < 0.01 and garages.inside == -1, "garage idle while player is on the starting grid (open %.2f)" % garages.open[BAY + 1])
				# Repeat the same drive in, tune and reverse out with a race running.
				var xf := garages.bay(BAY, -APPROACH)
				xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
				drive.car.reset_to(xf)
				entered_bay = -1
				stage = 2
				mark = t
		8:
			if t - mark > 0.5:
				# The web build has no garage probe (Graphics.WEB).
				Graphics.settings = Graphics.settings.merged(Graphics.WEB, true)
				var xf := garages.bay(OPEN_AT_REST, -8.0)
				xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
				drive.car.reset_to(xf)
				_next()
		9:
			if t - mark > 0.5:
				var probes := garages.find_children("*", "ReflectionProbe", true, false)
				_check(garages._probe == null and probes.is_empty(), "no garage probe with the web's settings, beside open bay %d (open %.2f, %d probes)" % [OPEN_AT_REST, garages.open[OPEN_AT_REST], probes.size()])
				Graphics.settings = Graphics._load(Graphics.tier)
				print("RESULT garage test %s" % ("FAILED" if failed else "passed"))
				quit(1 if failed else 0)
				return true
	return false


func _check_probe_in(i: int) -> void:
	var probe := garages._probe
	if probe == null:
		_check(false, "reflection probe placed in the open bay %d" % i)
		return
	var p := garages.building.affine_inverse() * probe.global_position
	var inside := p.x > i * garages.pitch and p.x < (i + 1) * garages.pitch and p.z < 0.0
	_check(garages._probe_bay == i and inside, "reflection probe placed in the open bay %d (bay %d, local %.1f, %.1f)" % [i, garages._probe_bay, p.x - (i + 0.5) * garages.pitch, p.z])


func _stand_in(root: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	root.add_child(mi)
	return mi
