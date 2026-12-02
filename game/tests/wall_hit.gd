extends SceneTree

const CASES := [
	["armco", 160, -1, 120.0, 20.0],
	["armco", 160, -1, 200.0, 40.0],
	["tyres", 140, 1, 160.0, 30.0],
	["concrete", 20, 1, 250.0, 10.0],
	["concrete", 20, 1, 180.0, 45.0],
	["pit edge", 690, -1, 200.0, 20.0],
]

var track: RaceTrack
var car: Car


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	track = RaceTrack.new()
	world.add_child(track)
	car = Car.new()
	car.definition = CarCatalog.get_car(0)
	car.track = track
	world.add_child(car)
	get_root().add_child(world)
	await physics_frame
	var f := track.furniture
	for c: Array in CASES:
		var i: int = c[1]
		var sd: int = c[2]
		var v: float = c[3] / 3.6
		var angle := deg_to_rad(c[4])
		var wall: float = (f.line_d[sd] as PackedFloat32Array)[i]
		var side := track.tangents[i].cross(Vector3.UP).normalized()
		var dir := (track.tangents[i] * cos(angle) + side * float(sd) * sin(angle)).normalized()
		var start := track.points[i] + side * float(sd) * (wall - 4.0) - dir * 2.0
		start.y = track.surface_height(start.x, start.z) + 0.6
		car.reset_to(Transform3D(Basis.looking_at(dir, Vector3.UP), start))
		car.linear_velocity = dir * v
		for w in car.wheels:
			w.spin = v / w.radius
		car.input_throttle = 0.0
		car.input_brake = 0.0
		car.wall_hits = 0
		car.wall_speed = 0.0
		var max_rise := 0.0
		var max_lat := 0.0
		var max_spin := 0.0
		var base_y := start.y
		for k in 360:
			await physics_frame
			var p := car.global_position
			var j := track.nearest(p, i)
			max_lat = maxf(max_lat, track.lateral_offset(p, j) * sd)
			max_rise = maxf(max_rise, p.y - track.surface_height(p.x, p.z))
			max_spin = maxf(max_spin, car.angular_velocity.length())
		print("%-9s %3.0f km/h at %2.0f deg: wall at %.1f m, hits %d, deepest %.2f m, highest %.2f m above ground, peak yaw %.1f rad/s, %.0f km/h after 3 s, upright %s" % [c[0], v * 3.6, c[4], wall, car.wall_hits, max_lat, max_rise, max_spin, car.linear_velocity.length() * 3.6, str(car.global_transform.basis.y.y > 0.7)])
	quit()
