extends MultiMeshInstance3D
## A camera-sized volume of falling water. Each drop stays fixed in the world
## while the lens moves. The same weather switch owns the other cars' wakes.

const Spray := preload("res://scripts/rain/spray.gd")

var rain := ShaderMaterial.new()
var time := 0.0
var last := Vector3.INF
var drive: DriveScene
var wakes: Array[Spray] = []
var portable := false


func _ready() -> void:
	name = "Drizzle"
	process_priority = 96
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	layers = Graphics.WEATHER_LAYER
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3.ONE * -24.0, Vector3.ONE * 48.0)
	rain.shader = preload("drizzle.gdshader")
	var count := 51000 if Graphics.tier == "max" else 27000
	if portable:
		var small := Graphics.mobile() or WebPage.touch()
		count = 4096 if small else 9216
		rain.set_shader_parameter("volume", 0.56 if small else 0.74)
	var quad := QuadMesh.new()
	quad.material = rain
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	# The shader derives positions from INSTANCE_ID. A custom AABB keeps
	# culling independent of the instance transforms.
	multimesh.instance_count = count
	if drive != null:
		drive.race.race_started.connect(refresh_grid)
		refresh_grid()


func refresh_grid() -> void:
	wakes.clear()
	for c: Competitor in drive.race.competitors:
		if c.car == null or c.car == drive.car:
			continue
		var wake := c.car.get_node_or_null("TireSpray") as Spray
		if wake == null:
			wake = Spray.new()
			wake.name = "TireSpray"
			wake.portable = portable
			c.car.add_child(wake)
		wakes.append(wake)


func stop() -> void:
	for wake in wakes:
		if is_instance_valid(wake):
			wake.free()


func _process(delta: float) -> void:
	var lens := get_viewport().get_camera_3d()
	if lens == null:
		return
	# The camera can orbit or move during rewind. Follow it for culling
	# and the next velocity sample, but hold each drop and its streak.
	global_position = lens.global_position
	if not get_tree().paused:
		time += delta
		var velocity := (global_position - last) / maxf(0.001, delta)
		if velocity.length() > 110.0:
			velocity = Vector3.ZERO
		rain.set_shader_parameter("eye_speed", velocity)
	last = global_position
	# The audio listener already tracks the correct road at a crossing.
	var cover := drive.audio.enclosure if drive != null else 0.0
	visible = cover < 0.9
	rain.set_shader_parameter("exposure", 1.0 - smoothstep(0.2, 0.9, cover))
	rain.set_shader_parameter("age", time)
	# Desktop puddles already follow the pausable tire tracks.
	if portable and drive != null and drive.track.surfaces != null:
		drive.track.surfaces.set_wet_time(time)
