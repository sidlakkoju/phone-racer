extends Node
## Reflections in the thin sheet of water under the car. The normal
## screen-space pass misses the sill, diffuser and the underside of the tires.

var car: Car
var asphalt: Array[ShaderMaterial]
var mirror: SubViewport
var lens: Camera3D
var chase: ChaseCamera


func start(drive: DriveScene) -> void:
	car = drive.car
	asphalt = [drive.track.surfaces.road_material, drive.track.surfaces.road_far_material]
	chase = drive.camera
	name = "PuddleReflection"
	process_priority = 95
	drive.add_child(self)
	mirror = SubViewport.new()
	mirror.transparent_bg = true
	# Keep the reflected wheels on the same geometry as the primary view.
	mirror.mesh_lod_threshold = 0.0
	mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	mirror.positional_shadow_atlas_size = 0
	add_child(mirror)
	lens = Camera3D.new()
	lens.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	lens.cull_mask = Graphics.WATCHED_LAYER
	lens.near = 0.12
	# Draw only the car. Trees, barriers and other cars stay in SSR.
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Sharing the main camera's sky between differently sized viewports
	# makes Godot rebuild its high-resolution radiance map every frame.
	env.sky = drive.lighting().world_env.environment.sky.duplicate()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ambient_light_energy = 0.78
	lens.environment = env
	mirror.add_child(lens)
	for road in asphalt:
		road.set_shader_parameter("reflection", mirror.get_texture())


func _process(_delta: float) -> void:
	# Metal traces all visible cars. Keep this single-car mirror idle until
	# the regular road shader returns, including during power suspension.
	if car.track.surfaces._metal_rays:
		return
	var eye := get_viewport().get_camera_3d()
	for road in asphalt:
		road.set_shader_parameter("reflected_eye", Vector4.ZERO)
	if not car.visible or eye == null or (car.model() != null and car.model().interior_view):
		return
	if eye == chase and (chase.target != car or chase.mode not in [ChaseCamera.CHASE, ChaseCamera.DYNAMIC_CHASE]):
		return
	var center := Vector3.ZERO
	var normal := Vector3.ZERO
	var count := 0
	for w in car.wheels:
		if w.grounded and w.surface_kind in [RaceTrack.Surface.ROAD, RaceTrack.Surface.CURB]:
			center += w.contact
			normal += w.normal
			count += 1
	if count < 2:
		return
	center /= count
	normal = normal.normalized()
	var xf := eye.get_camera_transform()
	var height := normal.dot(xf.origin - center)
	var distance := center.distance_to(xf.origin)
	if height < 0.05 or distance > 48.0:
		return
	# Reflect the lens in the local road plane. Reverse the vertical axis
	# to keep the camera right-handed, then flip the lookup in the shader.
	var b := xf.basis
	lens.global_transform = Transform3D(Basis(b.x.bounce(normal), -b.y.bounce(normal),
			b.z.bounce(normal)), xf.origin - 2.0 * height * normal)
	lens.fov = eye.fov
	lens.keep_aspect = eye.keep_aspect
	lens.far = distance + 4.0
	var window := get_viewport().get_visible_rect().size
	var rows := 432 if Graphics.tier == "max" else 288
	mirror.size = Vector2i(roundi(rows * window.aspect()), rows)
	mirror.render_target_update_mode = SubViewport.UPDATE_ONCE
	for road in asphalt:
		road.set_shader_parameter("reflected_eye", Vector4(xf.origin.x, xf.origin.y, xf.origin.z, 1.0))
