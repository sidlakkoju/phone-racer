extends SceneTree

var drive: DriveScene
var t := 0.0
var next_print := 0.0
var seconds := 8.0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	var s := OS.get_environment("SECONDS")
	if s.is_valid_float():
		seconds = s.to_float()


func _process(delta: float) -> bool:
	t += delta
	var cam := drive.camera
	if cam == null or cam.target == null:
		return false
	var mode := OS.get_environment("CAMERA")
	if t < 0.5 and mode.is_valid_int() and cam.mode != mode.to_int():
		cam.set_mode(mode.to_int())
	if t >= next_print:
		next_print += 0.5
		var rel := cam.target.global_transform.affine_inverse() * cam.global_position
		var aim := cam.target.global_transform.basis.inverse() * -cam.global_transform.basis.z
		print("CAM t %4.1f  phone %s buttons %3d  thr %.2f  view %-9s orbiting %-5s looking %-5s orbit %4.0f/%3.0f  look %4.0f/%3.0f  zoom %.2f  fov %.1f  dist %.1f  aim %4.0f/%3.0f" % [t, cam.receiver.connected if cam.receiver else false, cam.receiver.buttons if cam.receiver else -1, cam.receiver.throttle if cam.receiver else 0.0, cam.mode_name(), cam.orbiting, cam.looking, rad_to_deg(cam.orbit_yaw), rad_to_deg(cam.orbit_pitch), rad_to_deg(cam.head_yaw), rad_to_deg(cam.head_pitch), cam.zoom, cam.fov, rel.length(), rad_to_deg(atan2(aim.x, -aim.z)), rad_to_deg(asin(clampf(aim.y, -1.0, 1.0)))])
	if t >= seconds:
		quit(0)
	return false
