extends Node
## Opt-in desktop experiment. Also works as a PHONE_RACER_BENCH scene hook.

var drive: DriveScene


func _ready() -> void:
	drive = DriveScene.current
	var roadster := CarCatalog.index_of("roadster")
	drive.race.settings.car = roadster
	drive.race.settings.paint = 1
	drive._refresh_car()
	drive.line_view.hide()
	_overcast(drive.lighting())
	var s := drive.track.surfaces
	s.road_material.shader = Graphics.ground_shader("res://scripts/world/road.gdshader", true, "WET_ROAD")
	s.road_far_material.shader = Graphics.ground_shader("res://scripts/world/road.gdshader", true, "NO_PIT WET_ROAD")
	s.curb_material.shader = Graphics.ground_shader("res://scripts/world/curb.gdshader", true, "WET_ROAD")
	if drive.track.furniture != null:
		preload("forest.gd").new().build(drive.track.furniture)
	CarLights.set_on(true)
	CarLights.set_beam(0.32)
	CarLights.set_floodlit(false)
	_prepare(drive.car)
	drive.race.race_started.connect(_grid)
	if OS.get_environment("RAIN_FILM") == "1":
		preload("film.gd").new().start(drive)


func _grid() -> void:
	CarLights.set_floodlit(false)
	for competitor: Competitor in drive.race.competitors:
		if competitor.car != drive.car:
			_prepare(competitor.car)


func _prepare(car: Car) -> void:
	if car.model() == null or car.definition.id != "roadster":
		return
	var paint := car.model().paint_material
	paint.metallic = 0.44
	paint.roughness = 0.19
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.05
	if car == drive.car:
		var beads := ShaderMaterial.new()
		beads.shader = preload("beads.gdshader")
		paint.next_pass = beads
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for i in mesh.mesh.get_surface_count():
			var base := mesh.get_active_material(i) as StandardMaterial3D
			if base == null:
				continue
			var key := base.resource_name.to_lower()
			if key == "rim_disc":
				var rim := base.duplicate() as StandardMaterial3D
				rim.albedo_color = Color("#56524e")
				rim.metallic = 0.84
				rim.roughness = 0.29
				mesh.set_surface_override_material(i, rim)
			if key not in ["glass", "glass_ws"]:
				continue
			var glass := base.duplicate() as StandardMaterial3D
			glass.metallic = 0.05
			glass.albedo_color = Color(0.045, 0.071, 0.09, 0.92)
			glass.roughness = 0.043
			glass.clearcoat_enabled = false
			mesh.set_surface_override_material(i, glass)
	# The low-beam projector compensates for grazing incidence on the road.
	# Applying that gain to a vertical bumper blows it out in close traffic.
	var lights := car.get_node("Lights") as CarLights
	for beam in lights.beams:
		beam.light_cull_mask = Graphics.ALL_LAYERS & ~Graphics.CAR_LAYER & ~Graphics.WATCHED_LAYER
	var rear := lights.rear
	rear.omni_range = 2.0
	rear.light_specular = 0.12
	car.add_child(preload("spray.gd").new())


func _overcast(lighting: Lighting) -> void:
	var sky := ShaderMaterial.new()
	sky.shader = preload("overcast.gdshader")
	sky.set_shader_parameter("forest", preload("res://tools/rain/assets/misty_pines.hdr"))
	sky.set_shader_parameter("clouds", preload("res://env/surfaces/noise.webp"))
	var env := lighting.env
	env.sky.sky_material = sky
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.0
	env.background_energy_multiplier = 1.0
	env.tonemap_exposure = 1.0
	env.tonemap_agx_contrast = 1.30
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.94
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_intensity = 0.32
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.25
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.6
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color("#adbac1")
	env.fog_light_energy = 0.54
	env.fog_height_density = 0.0
	env.fog_density = 0.0041
	env.fog_sun_scatter = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.3
	lighting.sun.basis = Basis.looking_at(Vector3(-0.38, -1.0, -0.32))
	lighting.sun.light_color = Color("#e3efff")
	lighting.sun.light_energy = 0.54
	lighting.sun.light_angular_distance = 12.0
	lighting.sun.light_specular = 0.0
