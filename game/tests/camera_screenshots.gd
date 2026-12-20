extends SceneTree

const RACE_WAIT := 17.0

var drive: DriveScene
var out_dir := ""
var udp := PacketPeerUDP.new()
var seq := 0
var buttons := 0
var yaw := 0.0
var pitch := 0.0
var zoom := 1.0
var t := 0.0
var phase := "settle"
var steps: Array = []
var step_i := 0
var step_t := 0.0
var failures := 0
var prev_rel := Quaternion.IDENTITY
var prev_head := Vector3.ZERO
var prev_xf := Transform3D()
var head_samples := 0
var head_rot_max := 0.0
var head_rot_sum := 0.0
var head_move_max := 0.0


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/camera_v2")
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	var port := OS.get_environment("PHONE_RACER_PORT")
	udp.set_dest_address("127.0.0.1", port.to_int() if port.is_valid_int() else 47800)
	_plan()


func _plan() -> void:
	steps = [
		{"name": "race_chase", "mode": ChaseCamera.CHASE, "expect": "Chase"},
		{"name": "race_far_chase", "mode": ChaseCamera.FAR_CHASE, "expect": "Far chase"},
		{"name": "race_hood", "mode": ChaseCamera.HOOD, "expect": "Hood"},
		{"name": "race_cockpit", "mode": ChaseCamera.COCKPIT, "expect": "Cockpit"},
		{"name": "race_cockpit_2", "wait": 2.5, "expect": "Cockpit"},
		{"name": "race_bumper", "mode": ChaseCamera.BUMPER, "expect": "Bumper"},
		{"name": "phone_rear_from_cockpit", "mode": ChaseCamera.COCKPIT, "tap": ChaseCamera.BUTTON_REAR_VIEW, "expect": "Chase"},
		{"name": "phone_rear_again_returns", "tap": ChaseCamera.BUTTON_REAR_VIEW, "expect": "Cockpit"},
		{"name": "cockpit_look_left", "orbit": [-85.0, 0.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_look_right", "orbit": [85.0, 0.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_look_behind_right", "orbit": [175.0, 0.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_look_behind_left", "orbit": [-175.0, 0.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_look_up", "orbit": [0.0, -45.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_look_down", "orbit": [0.0, 60.0], "expect": "Cockpit", "looking": true},
		{"name": "cockpit_zoom_in", "orbit": [-25.0, 3.0], "zoom": 2.5, "expect": "Cockpit", "looking": true},
		{"name": "cockpit_released_stays", "release": true, "wait": 1.0, "expect": "Cockpit", "looking": true},
		{"name": "cockpit_reset", "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Cockpit", "looking": false},
		{"name": "chase_orbit_090", "mode": ChaseCamera.CHASE, "orbit": [90.0, 0.0], "expect": "Orbit"},
		{"name": "chase_orbit_180", "orbit": [180.0, 0.0], "expect": "Orbit"},
		{"name": "chase_zoom_in", "orbit": [215.0, 8.0], "zoom": 3.0, "expect": "Orbit"},
		{"name": "chase_zoom_out", "zoom": 0.3, "expect": "Orbit"},
		{"name": "chase_orbit_300_high", "orbit": [300.0, 35.0], "zoom": 0.6, "expect": "Orbit"},
		{"name": "chase_released_stays", "release": true, "wait": 1.5, "expect": "Orbit"},
		{"name": "chase_reset", "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Chase"},
		{"name": "far_chase_orbit", "mode": ChaseCamera.FAR_CHASE, "orbit": [120.0, 15.0], "zoom": 1.5, "expect": "Orbit"},
		{"name": "far_chase_reset", "release": true, "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Far chase"},
		{"name": "overhead_orbit", "mode": ChaseCamera.OVERHEAD, "orbit": [100.0, 10.0], "expect": "Orbit"},
		{"name": "overhead_zoom_in", "zoom": 3.0, "expect": "Orbit"},
		{"name": "overhead_reset", "release": true, "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Overhead"},
		{"name": "hood_look_left", "mode": ChaseCamera.HOOD, "orbit": [-90.0, 0.0], "expect": "Hood", "looking": true},
		{"name": "hood_look_behind", "orbit": [180.0, 10.0], "expect": "Hood", "looking": true},
		{"name": "hood_zoom_in", "orbit": [0.0, 0.0], "zoom": 2.0, "expect": "Hood", "looking": true},
		{"name": "hood_reset", "release": true, "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Hood", "looking": false},
		{"name": "bumper_look_right", "mode": ChaseCamera.BUMPER, "orbit": [70.0, 15.0], "expect": "Bumper", "looking": true},
		{"name": "bumper_reset", "release": true, "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Bumper", "looking": false},
		{"name": "glance_held", "mode": ChaseCamera.COCKPIT, "orbit": [120.0, 10.0], "glance": true, "expect": "Cockpit", "looking": true},
		{"name": "glance_released_springs_back", "release": true, "wait": 1.0, "expect": "Cockpit", "looking": false},
		{"name": "reset_again_to_chase", "tap": ChaseCamera.BUTTON_CAMERA_RESET, "expect": "Dynamic Chase"},
		{"name": "track_cockpit", "track": true, "mode": ChaseCamera.COCKPIT, "wait": 2.0, "expect": "Cockpit"},
		{"name": "track_bumper", "mode": ChaseCamera.BUMPER, "expect": "Bumper"},
		{"name": "track_hood", "mode": ChaseCamera.HOOD, "expect": "Hood"},
		{"name": "track_chase", "mode": ChaseCamera.CHASE, "expect": "Chase"},
	]


func _physics_process(_delta: float) -> bool:
	if drive == null or drive.line_view == null or drive.line_view._pos.is_empty():
		return false
	drive.set_physics_process(false)
	var lv := drive.line_view
	var car := drive.car
	var n: int = lv._pos.size()
	var idx: int = maxi(lv._idx, 0)
	var aim: Vector3 = lv._pos[(idx + 14) % n]
	var to := aim - car.global_position
	var fwd := -car.global_transform.basis.z
	var err := atan2(fwd.cross(to).y, fwd.dot(to))
	car.input_steer = clampf(-err * 2.0, -1.0, 1.0)
	var shown: Color = lv.blended(0)
	var braking := shown.r > 0.9 and shown.g < 0.62
	car.input_throttle = 0.0 if braking else 0.8
	car.input_brake = 0.8 if braking else 0.0
	return false


func _process(delta: float) -> bool:
	t += delta
	_send()
	match phase:
		"settle":
			if t > 3.0:
				drive.race.settings.opponents = 11.0
				drive.race.settings.laps = 5.0
				drive.race.settings.ai_level = 3.0
				drive.goto("race")
				phase = "race"
				t = 0.0
		"race", "track":
			if phase == "race" and t < RACE_WAIT:
				return false
			_run_steps(delta)
	return false


func _run_steps(delta: float) -> void:
	_measure_head()
	if step_i >= steps.size():
		print("HEAD cockpit frames %d  rotation vs body: max %.3f deg/frame  mean %.3f deg/frame  head travel max %.2f mm/frame" % [head_samples, head_rot_max, head_rot_sum / maxf(head_samples, 1), head_move_max * 1000.0])
		print("CAMERA_TEST %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
		quit(1 if failures > 0 else 0)
		return
	var s: Dictionary = steps[step_i]
	var wait: float = s.get("wait", 1.2)
	if step_t == 0.0:
		_begin(s)
	step_t += delta
	var k := clampf(step_t / 0.6, 0.0, 1.0)
	if s.has("orbit"):
		var o: Array = s["orbit"]
		yaw = lerpf(s["yaw_from"], deg_to_rad(o[0]), k)
		pitch = lerpf(s["pitch_from"], deg_to_rad(o[1]), k)
	if s.has("zoom"):
		zoom = exp(lerpf(log(s["zoom_from"]), log(float(s["zoom"])), k))
	if s.has("tap") and step_t > 0.25:
		buttons &= ~int(s["tap"])
	if step_t >= wait:
		_capture(s)
		step_i += 1
		step_t = 0.0


func _begin(s: Dictionary) -> void:
	var cam := drive.camera
	if s.get("track", false):
		phase = "track"
		drive.goto("track")
	if s.has("mode"):
		cam.set_mode(s["mode"])
	if s.has("tap"):
		buttons |= int(s["tap"])
	if s.has("orbit") or s.has("zoom"):
		if (buttons & ChaseCamera.BUTTON_ORBIT) == 0:
			yaw = 0.0
			pitch = 0.0
			zoom = 1.0
		buttons |= ChaseCamera.BUTTON_ORBIT
		if s.get("glance", false):
			buttons |= ChaseCamera.BUTTON_GLANCE
		else:
			buttons &= ~ChaseCamera.BUTTON_GLANCE
		s["yaw_from"] = yaw
		s["pitch_from"] = pitch
		s["zoom_from"] = zoom
	if s.get("release", false):
		buttons &= ~(ChaseCamera.BUTTON_ORBIT | ChaseCamera.BUTTON_GLANCE)


func _send() -> void:
	seq += 1
	var p := PackedByteArray()
	p.resize(44)
	p.encode_u16(0, PhoneReceiver.MAGIC)
	p[2] = PhoneReceiver.VERSION
	p[3] = PhoneReceiver.TYPE_INPUT
	p.encode_u32(4, seq)
	p.encode_u64(8, Time.get_ticks_usec())
	p.encode_float(16, 0.0)
	p.encode_float(20, 0.0)
	p.encode_float(24, 0.0)
	p.encode_u32(28, buttons)
	p.encode_float(32, yaw)
	p.encode_float(36, pitch)
	p.encode_float(40, zoom)
	udp.put_packet(p)
	while udp.get_available_packet_count() > 0:
		udp.get_packet()


func _capture(s: Dictionary) -> void:
	var cam := drive.camera
	var got := cam.mode_name()
	var ok: bool = got == s["expect"] and (not s.has("looking") or cam.looking == s["looking"])
	if not ok:
		failures += 1
	var rel := drive.car.global_transform.affine_inverse() * cam.global_position
	var aim := drive.car.global_transform.basis.inverse() * -cam.global_transform.basis.z
	print("SHOT %-30s view %-10s expect %-10s %s  orbit %.0f/%.0f deg  look %s %.0f/%.0f deg  zoom %.2f  fov %.1f  dist %.1f m  aim yaw %.0f pitch %.0f  inside %s  cam(car) %s" % [s["name"], got, s["expect"], "ok" if ok else "MISMATCH", rad_to_deg(cam.orbit_yaw), rad_to_deg(cam.orbit_pitch), cam.looking, rad_to_deg(cam.head_yaw), rad_to_deg(cam.head_pitch), cam.zoom, cam.fov, rel.length(), rad_to_deg(atan2(aim.x, -aim.z)), rad_to_deg(asin(clampf(aim.y, -1.0, 1.0))), cam.is_inside(), rel.snapped(Vector3.ONE * 0.01)])
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, s["name"]])


func _measure_head() -> void:
	var cam := drive.camera
	var xf := prev_xf
	prev_xf = drive.car.get_global_transform_interpolated()
	var rel := (xf.basis.orthonormalized().inverse() * cam.global_transform.basis.orthonormalized()).get_rotation_quaternion()
	var head := xf.affine_inverse() * cam.global_position
	if step_i < steps.size() and String(steps[step_i]["name"]).begins_with("race_cockpit") and step_t > 0.3:
		var rot := rad_to_deg(prev_rel.angle_to(rel))
		head_samples += 1
		head_rot_sum += rot
		head_rot_max = maxf(head_rot_max, rot)
		head_move_max = maxf(head_move_max, head.distance_to(prev_head))
	prev_rel = rel
	prev_head = head
