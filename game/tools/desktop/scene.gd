extends Node
## The normal race, with the native camera and water passes. Unlike the
## standalone film this never writes a car choice, tuning, line or mode.

const Ride := preload("../rain/ride.gd")
const Reflection := preload("../rain/reflection.gd")
const Trails := preload("../rain/water.gd")

var drive: DriveScene
var ride: Ride
var reflection: Reflection
var trails: Trails
var previous := {}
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
	elif not wet and trails != null:
		for asphalt in [drive.track.surfaces.road_material, drive.track.surfaces.road_far_material]:
			asphalt.set_shader_parameter("reflection", null)
			asphalt.set_shader_parameter("reflected_eye", null)
			asphalt.set_shader_parameter("wheel_paths", null)
		if reflection != null:
			reflection.free()
		trails.free()
		trails = null
		reflection = null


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
