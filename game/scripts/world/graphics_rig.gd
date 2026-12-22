class_name GraphicsRig
extends Node3D

const PROBE_HEIGHT := 1.0

var cars_source := Callable()
var watched: Node3D
var furniture: TrackFurniture
var world_time := 0.0

var _car_probe: ReflectionProbe
var _static: Array[ReflectionProbe] = []
var _cars: Array = []
var _marked: Node3D
var _probe_wait := 0


func _init() -> void:
	name = "GraphicsRig"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func apply_graphics() -> void:
	var s := Graphics.settings
	if s.car_probe and _car_probe == null:
		_car_probe = ReflectionProbe.new()
		_car_probe.name = "CarProbe"
		_car_probe.box_projection = false
		_car_probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		_car_probe.cull_mask = Graphics.ALL_LAYERS & ~Graphics.WATCHED_LAYER & ~Graphics.WEATHER_LAYER
		_car_probe.reflection_mask = Graphics.CAR_LAYER | Graphics.WATCHED_LAYER
		add_child(_car_probe)
	elif not s.car_probe and _car_probe != null:
		_car_probe.queue_free()
		_car_probe = null
	if _car_probe != null:
		_car_probe.size = Vector3.ONE * float(s.car_probe_size)
		_car_probe.max_distance = s.car_probe_distance
		_car_probe.enable_shadows = s.car_probe_shadows
		_car_probe.update_mode = ReflectionProbe.UPDATE_ONCE if int(s.car_probe_interval) > 0 else ReflectionProbe.UPDATE_ALWAYS
	relight()
	_marked = null


func relight() -> void:
	_cars.clear()
	for p in _static:
		p.queue_free()
	_static.clear()
	if not Graphics.settings.static_probes or furniture == null:
		return
	for box: Array in furniture.probe_boxes:
		var p := ReflectionProbe.new()
		p.name = "StaticProbe%d" % _static.size()
		p.update_mode = ReflectionProbe.UPDATE_ONCE
		p.box_projection = true
		p.enable_shadows = true
		p.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		p.blend_distance = 2.0
		p.cull_mask = Graphics.ALL_LAYERS & ~Graphics.CAR_LAYER & ~Graphics.WATCHED_LAYER & ~Graphics.WEATHER_LAYER
		p.size = box[1]
		p.transform = box[0]
		add_child(p)
		_static.append(p)


func _process(delta: float) -> void:
	# Shader TIME runs during pause. Only advance the world while driving
	# or in the menu, but keep updating reflections for the orbit camera.
	if not get_tree().paused:
		world_time = fmod(world_time + delta, 3600.0)
		RenderingServer.global_shader_parameter_set("world_time", world_time)
	var cars: Array = cars_source.call() if cars_source.is_valid() else []
	if cars != _cars or watched != _marked:
		_cars = cars.duplicate()
		_marked = watched
		for c: Node in _cars:
			if is_instance_valid(c):
				Graphics.apply_car(c, c == watched)
	if _car_probe != null and is_instance_valid(watched):
		_probe_wait -= 1
		if _probe_wait > 0:
			return
		_probe_wait = int(Graphics.settings.car_probe_interval)
		_car_probe.global_position = watched.get_global_transform_interpolated().origin + Vector3.UP * PROBE_HEIGHT
