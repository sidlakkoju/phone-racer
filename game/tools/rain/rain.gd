extends Node
## Opt-in desktop experiment. Also works as a PHONE_RACER_BENCH scene hook.

const WHEEL_COLORS := {
	"rim_disc": Color("#56524e"), "rim": Color("#453933"),
	"wheel_frame": Color("#f7c079"), "wheel_hub": Color("#8d5935"),
	"caliper_bronze": Color("#f36922")
}

var drive: DriveScene
var racing := OS.get_environment("RAIN_PAINT") != "red"


func _ready() -> void:
	drive = DriveScene.current
	# A saved Rain selection may already have installed the portable cabin,
	# spray and sound. Remove them before fitting the desktop versions.
	if drive.lighting().preset.key == "rain":
		drive.set_lighting(0)
	var choice := OS.get_environment("RAIN_CAR")
	if choice.is_empty():
		choice = "roadster"
	_select(choice)
	drive.line_view.hide()
	_overcast(drive.lighting())
	var s := drive.track.surfaces
	s.road_material.shader = Graphics.ground_shader("res://scripts/world/road.gdshader", true, "WET_ROAD")
	s.road_far_material.shader = Graphics.ground_shader("res://scripts/world/road.gdshader", true, "NO_PIT WET_ROAD")
	s.curb_material.shader = Graphics.ground_shader("res://scripts/world/curb.gdshader", true, "WET_ROAD")
	if drive.track.furniture != null:
		preload("forest.gd").new().build(drive.track.furniture)
	CarLights.set_on(true)
	CarLights.set_beam(0.14)
	CarLights.set_floodlit(false)
	preload("grip.gd").new().start(drive)
	_fit_player()
	drive.car.add_child(preload("water.gd").new())
	_spray(drive.car)
	drive.car.child_entered_tree.connect(_part_added)
	preload("audio.gd").new().start(drive)
	drive.add_child(preload("drizzle.gd").new())
	preload("ride.gd").new().start(drive)
	preload("reflection.gd").new().start(drive)
	if OS.get_environment("RAIN_ONBOARD") == "1":
		drive.camera.set_mode(ChaseCamera.COCKPIT)
		drive.hud.hide()
	drive.race.race_started.connect(_grid)
	if drive.race.in_race():
		_grid()
	if OS.get_environment("RAIN_FILM") == "1":
		preload("film.gd").new().start(drive)


func _select(choice: String) -> void:
	drive.race.settings.car = CarCatalog.index_of(choice)
	match choice:
		"roadster": drive.race.settings.paint = 4 if racing else 1
		"gt3rs": drive.race.settings.paint = 5
		"classic": drive.race.settings.paint = 0
	drive._refresh_car()


# Use the normal garage path to change tuning, engine, HUD and racing line.
# A fresh start also clears the rewind history from the previous vehicle.
func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or drive.place != "track" or drive.race.in_race():
		return
	if drive.menu.active or drive.settings_panel.visible or drive.tuning_panel.visible or drive.time.paused or drive.time.rewinding:
		return
	var key := event as InputEventKey
	if key.physical_keycode < KEY_1 or key.physical_keycode > KEY_3:
		return
	var id := CarCatalog.get_car(CarCatalog.LINEUP[key.physical_keycode - KEY_1]).id
	if id == drive.car.definition.id:
		return
	get_viewport().set_input_as_handled()
	_select(id)
	_fit_player()
	drive.goto("track")
	CarLights.set_floodlit(false)


# The garage rebuilds the visual model and lights on the same Car. Wait
# until CarLights.setup has finished before fitting the new body.
func _part_added(part: Node) -> void:
	if part is CarLights:
		_fit_player.call_deferred()


func _fit_player() -> void:
	var car := drive.car
	var visuals := car.get_node("Visuals")
	if visuals.has_meta("wet_trim"):
		return
	visuals.set_meta("wet_trim", true)
	_lighting(car)
	match car.definition.id:
		"classic":
			preload("res://scripts/rain/classic.gd").new().fit(car)
		"roadster":
			_roadster(car)
			preload("res://scripts/rain/windscreen.gd").new().fit(car)
			preload("cabin.gd").new().fit(car)
		"gt3rs":
			preload("gt3.gd").new().fit(car)
	var suited := car.definition.id == "gt3rs" or (car.definition.id == "roadster" and racing)
	if suited and OS.get_environment("RAIN_DRIVER") != "0":
		preload("res://scripts/rain/driver.gd").new().fit(car)
	Graphics.apply_car(car, true)


func _grid() -> void:
	CarLights.set_floodlit(false)
	for competitor: Competitor in drive.race.competitors:
		var car := competitor.car
		if car == drive.car or car.has_node("TireSpray"):
			continue
		_lighting(car)
		match car.definition.id:
			"classic":
				preload("res://scripts/rain/classic.gd").new().fit(car, false)
			"roadster":
				_roadster(car)
			"gt3rs":
				preload("gt3.gd").coat(car.model().paint_material)
		_spray(car)


func _roadster(car: Car) -> void:
	var paint := car.model().paint_material
	paint.metallic = 0.44
	paint.roughness = 0.19
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.05
	if car == drive.car:
		var enamel := ShaderMaterial.new()
		enamel.shader = preload("enamel.gdshader")
		enamel.set_shader_parameter("racing", racing)
		enamel.set_shader_parameter("grain", preload("res://env/surfaces/noise.webp"))
		if not racing:
			enamel.set_shader_parameter("base", Color("#ad1021"))
		for part: MeshInstance3D in car.model().find_children("*", "MeshInstance3D", true, false):
			if part.mesh == null:
				continue
			for i in part.mesh.get_surface_count():
				if part.get_active_material(i) == paint:
					car.model()._set_surface(part, i, enamel)
		var beads := ShaderMaterial.new()
		beads.shader = preload("beads.gdshader")
		enamel.next_pass = beads
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		if racing and car == drive.car and mesh.name.begins_with("wheel_"):
			_open_wheel(mesh)
		for i in mesh.mesh.get_surface_count():
			var base := mesh.get_active_material(i) as StandardMaterial3D
			if base == null:
				continue
			var key := base.resource_name.to_lower()
			if key in WHEEL_COLORS and (key == "rim_disc" or (racing and car == drive.car)):
				var rim := base.duplicate() as StandardMaterial3D
				rim.albedo_color = WHEEL_COLORS[key]
				rim.metallic = 0.82
				rim.roughness = 0.26
				car.model()._set_surface(mesh, i, rim)
			if key not in ["glass", "glass_ws"]:
				continue
			var glass := base.duplicate() as StandardMaterial3D
			glass.metallic = 0.24
			glass.albedo_color = Color(0.025, 0.045, 0.052, 0.85)
			glass.roughness = 0.015
			glass.clearcoat_enabled = false
			car.model()._set_surface(mesh, i, glass)
	if car == drive.car:
		preload("detail.gd").new().apply(car, racing)


func _lighting(car: Car) -> void:
	# The low-beam projector compensates for grazing incidence on the road.
	# Applying that gain to a vertical bumper blows it out in close traffic.
	var lights := car.get_node("Lights") as CarLights
	# Additive halos represent scattering at the lens. Fogging their quads
	# adds a rectangle of extra light around each emitter.
	for flare: MeshInstance3D in lights._head_glare + lights._tail_glare:
		var material := (flare.mesh as QuadMesh).material as ShaderMaterial
		material.shader = Graphics.shader("res://scripts/car/car_glare.gdshader", false, "WET_ROAD")
	for beam in lights.beams:
		beam.light_specular = 0.012
		beam.light_volumetric_fog_energy = 0.0
		beam.light_cull_mask = Graphics.ALL_LAYERS & ~Graphics.CAR_LAYER & ~Graphics.WATCHED_LAYER
	if car.definition.id == "classic":
		# Small sealed beams on the original box car.
		for material in lights.head:
			material.emission = Color("#ae9d85")
		for halo: MeshInstance3D in lights._head_glare:
			halo.scale *= 0.48
	var rear := lights.rear
	rear.light_volumetric_fog_energy = 0.3
	rear.omni_range = 2.0
	rear.light_specular = 0.12


func _spray(car: Car) -> void:
	var spray := preload("res://scripts/rain/spray.gd").new()
	spray.name = "TireSpray"
	if car == drive.car:
		spray.wheel_water = drive.get_node("WetGrip").wheel_water
	car.add_child(spray)


# Remove only the aero inserts, retaining the split spokes, hubs,
# ventilated brake rotors and stationary calipers of the Roadster.
func _open_wheel(wheel: MeshInstance3D) -> void:
	for i in wheel.mesh.get_surface_count():
		if wheel.mesh.surface_get_material(i).resource_name == "rim_disc":
			var open := wheel.mesh.duplicate() as ArrayMesh
			# The imported shadow mesh still includes the disc. Its surface
			# and LOD indices no longer match the open rim.
			open.shadow_mesh = null
			open.surface_remove(i)
			wheel.mesh = open
			return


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
	env.tonemap_exposure = 0.85
	env.tonemap_agx_contrast = 1.30
	env.adjustment_contrast = 1.145
	env.adjustment_saturation = 0.94
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_intensity = 0.43
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.25
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.95
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color("#adbac1")
	env.fog_light_energy = 0.54
	env.fog_height_density = 0.0
	env.fog_density = 0.00245
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.00056
	env.volumetric_fog_length = 175.0
	env.volumetric_fog_albedo = Color("#a7b0ab")
	env.volumetric_fog_ambient_inject = 0.12
	env.volumetric_fog_temporal_reprojection_amount = 0.55
	env.volumetric_fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.3
	lighting.sun.basis = Basis.looking_at(Vector3(-0.82, -0.82, 0.41))
	lighting.sun.light_color = Color("#f3f5ff")
	lighting.sun.light_energy = 0.78
	lighting.sun.light_angular_distance = 12.0
	lighting.sun.light_specular = 0.0
	if OS.get_environment("RAIN_SKY") != "overcast":
		_sunbreak(lighting, sky)


# Light through the thinning cloud in the direction of the pit straight.
func _sunbreak(lighting: Lighting, sky: ShaderMaterial) -> void:
	var to_sun := Vector3(1.0, 0.178, 0.078).normalized()
	sky.set_shader_parameter("sunbreak", true)
	sky.set_shader_parameter("horizon", preload("res://tools/rain/assets/kloppenheim_01_puresky.hdr"))
	sky.set_shader_parameter("to_sun", to_sun)
	var env := lighting.env
	env.tonemap_exposure = 0.91
	env.tonemap_agx_contrast = 1.39
	env.adjustment_contrast = 1.105
	env.adjustment_saturation = 1.04
	env.fog_density = 0.00195
	env.fog_light_color = Color("#97abc5")
	env.fog_sun_scatter = 0.12
	env.fog_aerial_perspective = 0.14
	env.volumetric_fog_density = 0.00071
	env.volumetric_fog_albedo = Color("#e1e7f0")
	env.volumetric_fog_anisotropy = 0.53
	env.volumetric_fog_temporal_reprojection_amount = 0.71
	env.glow_intensity = 0.36
	env.glow_hdr_threshold = 1.6
	var sun := lighting.sun
	sun.basis = Basis.looking_at(-to_sun)
	sun.light_color = Color("#ffca8f")
	sun.light_energy = 2.68
	sun.light_angular_distance = 1.6
	sun.light_specular = 0.093
