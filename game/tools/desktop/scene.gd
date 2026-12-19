extends Node
## The normal race, with the native camera and water passes. Unlike the
## standalone film this never writes a car choice, tuning, line or mode.

const Ride := preload("../rain/ride.gd")
const Reflection := preload("../rain/reflection.gd")
const Trails := preload("../rain/water.gd")
const Rain := preload("../rain/drizzle.gd")
const Spray := preload("res://scripts/rain/spray.gd")

var drive: DriveScene
var ride: Ride
var reflection: Reflection
var trails: Trails
var drops: Rain
var previous := {}
var wakes: Array[Node] = []
var rays: Node


func start(scene: DriveScene) -> void:
	name = "Desktop"
	drive = scene
	var camera := drive.camera
	for key in [&"distance", &"height", &"base_fov", &"max_fov", &"follow_rate", &"compositor"]:
		previous[key] = camera.get(key)
	ride = Ride.new()
	ride.start(drive)
	if not ride.steady:
		camera.height = 1.49
		camera.distance = 5.13
		camera.base_fov = 50.0
		camera.max_fov = 62.0
		camera.snap()
	drive.race.race_started.connect(_grid)
	if Graphics.ray_traced():
		rays = load("res://tools/desktop/rt/world.gd").new()
		rays.start(drive)
		add_child(rays)


func weather(wet: bool) -> void:
	if wet and trails == null and drive.track.surfaces != null:
		trails = Trails.new()
		trails.name = "TireTracks"
		drive.car.add_child(trails)
		if not Graphics.path_traced():
			reflection = Reflection.new()
			reflection.start(drive)
		drops = Rain.new()
		drops.name = "Drizzle"
		add_child(drops)
		_grid()
	elif not wet and trails != null:
		for asphalt in [drive.track.surfaces.road_material, drive.track.surfaces.road_far_material]:
			asphalt.set_shader_parameter("reflection", null)
			asphalt.set_shader_parameter("reflected_eye", null)
			asphalt.set_shader_parameter("wheel_paths", null)
		if reflection != null:
			reflection.free()
		trails.free()
		drops.free()
		trails = null
		reflection = null
		drops = null
		for wake in wakes:
			if is_instance_valid(wake):
				wake.free()
		wakes.clear()


func _grid() -> void:
	if trails == null:
		return
	wakes.clear()
	for c: Competitor in drive.race.competitors:
		if c.car == null or c.car == drive.car:
			continue
		var wake := c.car.get_node_or_null("TireSpray")
		if wake == null:
			wake = Spray.new()
			wake.name = "TireSpray"
			c.car.add_child(wake)
		wakes.append(wake)


func restore() -> void:
	if rays != null:
		rays.free()
		rays = null
	weather(false)
	for key in previous:
		drive.camera.set(key, previous[key])
	drive.camera.snap()
	if is_instance_valid(ride.fill):
		ride.fill.free()
	ride.free()
