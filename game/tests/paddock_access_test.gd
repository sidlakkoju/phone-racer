extends SceneTree

## Sweep a car-sized box along the centre line of the pit-to-paddock loop,
## including both quarter turns. Include the bumpers in the turn clearance.
const RADIUS := 8.0
const REAR := 12.5
var drive: DriveScene
var failures := 0
var samples := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _run() -> void:
	await physics_frame
	await physics_frame
	var furniture := drive.track.furniture
	if not furniture.items.any(func(it: Array) -> bool: return FurnitureCatalog.kind(it[3]) == "paddock"):
		push_error("Rear paddock and its walls are missing")
		quit(1)
		return
	var building := furniture.garages.building
	var length := 2.0 * furniture.pit_half
	var space := drive.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = Car.WALL_LAYER
	var box := BoxShape3D.new()
	box.size = Vector3(2.4, 1.6, 5.4)
	query.shape = box
	var path := PackedVector3Array()
	for i in range(-5, 13):
		path.append(Vector3(-RADIUS, 0, -i))
	for i in range(25):
		var a := PI * 0.5 * i / 24.0
		path.append(Vector3(-RADIUS * cos(a), 0, -REAR - RADIUS * sin(a)))
	for i in range(1, int(length)):
		path.append(Vector3(i, 0, -REAR - RADIUS))
	for i in range(25):
		var a := PI * 0.5 * i / 24.0
		path.append(Vector3(length + RADIUS * sin(a), 0, -REAR - RADIUS * cos(a)))
	for i in range(12, -6, -1):
		path.append(Vector3(length + RADIUS, 0, -i))
	for i in path.size():
		var p := building * path[i]
		var facing := building.basis * (path[mini(i + 1, path.size() - 1)] - path[maxi(0, i - 1)])
		var ground := drive.track.surface_height(p.x, p.z)
		query.transform = Transform3D(Basis.looking_at(facing), Vector3(p.x, ground + 0.82, p.z))
		if not space.intersect_shape(query, 1).is_empty() or absf(ground - p.y) > 0.12:
			push_error("Obstruction or uneven ground on the service lane at %s" % path[i])
			failures += 1
		samples += 1
	# The paddock starts at the back wall of the garages, 12.5 m behind their doors.
	var paddock := building * Transform3D(Basis.IDENTITY, Vector3(0, 0, -REAR))
	# Both rows of paddock lamp posts stop a car (street_light in build_buildings.py).
	var posts: Array[Vector3] = []
	for x in range(2, int(length) - 10, 18):
		posts.append(Vector3(x, 1, -3.0))
	for x in range(6, int(length) - 10, 30):
		posts.append(Vector3(x, 1, -36.2))
	var point := PhysicsPointQueryParameters3D.new()
	point.collision_mask = Car.WALL_LAYER
	for post in posts:
		point.position = paddock * post
		if space.intersect_point(point, 1).is_empty():
			push_error("No collision on the lamp post at %s" % post)
			failures += 1
		samples += 1
	print("RESULT paddock access, %d samples, %d failures" % [samples, failures])
	quit(int(failures != 0))
