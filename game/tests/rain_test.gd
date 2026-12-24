extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/rain_test.gd

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	preload("res://scripts/rain/driver.gd").prewarm()
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _samples(stream: AudioStreamWAV) -> PackedFloat32Array:
	var pcm := stream.data
	var data := PackedFloat32Array()
	data.resize(pcm.size() >> 1)
	for i in data.size():
		data[i] = pcm.decode_s16(i * 2) / 32768.0
	return data


func _check_parked_audio(roof: AudioStreamWAV, blade: AudioStreamWAV) -> void:
	# The old roof clip had the right overall level but long quiet gaps and
	# isolated clicks. Check 20 ms windows in the actual decoded rain bank.
	var bed := _samples(roof)
	var rms := AudioDsp.rms(bed)
	var window := roundi(roof.mix_rate * 0.02)
	var lowest := INF
	for i in range(0, bed.size() - window + 1, window):
		lowest = minf(lowest, AudioDsp.rms(bed.slice(i, i + window)))
	_check(roof.loop_mode == AudioStreamWAV.LOOP_FORWARD and lowest > 0.5 * rms and rms > 0.045, "Parked rain has a continuous bed")
	_check(AudioDsp.peak(bed) < 6.0 * rms, "Individual drops stay below six times the roof RMS")
	var sweep := _samples(blade)
	var reversal := sweep.slice(-roundi(blade.mix_rate * 0.045))
	_check(AudioDsp.peak(reversal) < 0.18 and AudioDsp.rms(reversal) < AudioDsp.rms(sweep), "Wiper settles quietly at the end of each stroke")


func _check_rain_mix(audio: Node) -> void:
	# Let the gain envelopes settle without advancing the real car's physics.
	var probe := Car.new()
	var tire := Car.Wheel.new()
	tire.grounded = true
	tire.load = Car.NOMINAL_LOAD
	tire.left = true
	probe.wheels.append(tire)
	var left: AudioStreamPlayer = audio.spray[0]
	var right: AudioStreamPlayer = audio.spray[1]
	audio._mix(probe, 0.0, 0.0, 2.0)
	_check(audio.roof.volume_linear > 0.10 and left.volume_linear < 0.001, "Parked chase hears rain without tire spray")
	tire.spin = 25.0 / tire.radius
	tire.slip_ratio = 1.0
	audio._mix(probe, 0.0, 0.0, 2.0)
	_check(left.volume_linear < 0.001, "Unpowered wheel slip cannot trigger a launch splash")
	tire.driven = true
	audio._mix(probe, 0.0, 0.0, 2.0)
	_check(left.volume_linear > 0.05 and right.volume_linear < 0.001, "Driven wheelspin throws water on its own side")
	tire.grounded = false
	audio._mix(probe, 0.0, 0.0, 2.0)
	_check(left.volume_linear < 0.001, "An airborne spinning tire throws no water")
	tire.grounded = true
	tire.spin = 0.0
	probe.linear_velocity = Vector3.FORWARD * 30.0
	audio._mix(probe, 1.0, 0.0, 2.0)
	var open: float = audio.roof.volume_linear
	var spray := left.volume_linear
	_check(spray > 0.05, "A locked tire still displaces water at speed")
	audio._mix(probe, 1.0, 0.55, 2.0)
	_check(audio.roof.volume_linear > 0.0 and audio.roof.volume_linear < open, "A bridge partially shelters the roof")
	audio._mix(probe, 1.0, 1.0, 2.0)
	_check(audio.roof.volume_linear < 0.001 and is_equal_approx(left.volume_linear, spray), "Tunnel stops roof impacts but keeps wet-road spray")
	probe.free()


func _check_front_spray(portable: bool) -> void:
	var probe := Car.new()
	probe.freeze = true
	probe.position = drive.car.global_position
	root.add_child(probe)
	var spray := preload("res://scripts/rain/spray.gd").new()
	spray.portable = portable
	probe.add_child(spray)
	probe.linear_velocity = Vector3.FORWARD * 36.0
	var left := probe.wheels[0]
	var right := probe.wheels[1]
	left.grounded = true
	left.surface_kind = RaceTrack.Surface.ROAD
	right.grounded = true
	right.surface_kind = RaceTrack.Surface.GRASS
	for tick in spray.samples + 2:
		spray._process(spray.step)
	_check(spray.multimesh.visible_instance_count == spray.multimesh.instance_count, "Front contact alone sustains the wet tire batch")
	_check(spray.history[-2].w > 0.0 and spray.history[-1].w == 0.0, "Only the front tire on pavement throws water")
	left.grounded = false
	right.surface_kind = RaceTrack.Surface.CURB
	spray._process(spray.step)
	_check(spray.history[-2].w == 0.0 and spray.history[-1].w > 0.0, "A raised tire stops spraying while a wet curb still sprays")
	probe.linear_velocity = Vector3.ZERO
	spray._process(spray.step)
	_check(spray.history[-1].w == 0.0, "Front spray stops at rest")
	probe.free()


func _check_pause() -> void:
	drive.goto("track")
	drive.camera.set_mode(ChaseCamera.CHASE)
	drive.camera.orbit_by(0.0, 0.0)
	drive.camera.snap()
	drive.camera.orbit_by(0.1, 0.0)
	for i in 3:
		await process_frame
	var drops := drive.drizzle
	var road := drive.track.surfaces
	var glass := drive.car.model().scene.get_node("Windscreen")
	var glass_time: float = glass.rain_time
	var age: float = drops.rain.get_shader_parameter("age")
	var velocity: Vector3 = drops.rain.get_shader_parameter("eye_speed")
	var eye := drops.last
	drive.time.pause()
	drive.camera.orbit_by(0.3, 0.05)
	for i in 8:
		await process_frame
	_check(drops.visible and age > 0.0 and drops.rain.get_shader_parameter("age") == age, "Pause suspends visible drops in midair")
	_check(not velocity.is_zero_approx() and drops.rain.get_shader_parameter("eye_speed") == velocity, "Orbiting keeps the frozen streaks")
	_check(drops.last != eye and drops.last == drive.camera.global_position, "The paused camera still moves through the rain")
	_check(glass.rain_time == glass_time, "Windscreen rain stays paused")
	for material in [road.road_material, road.road_far_material]:
		_check(material.get_shader_parameter("wet_time") == age, "Ripples stop with the drops")
	drive.time.resume()
	var step := drive.get_process_delta_time()
	await process_frame
	_check(is_equal_approx(drops.time - age, step) and glass.rain_time > glass_time, "Rain resumes one frame later without catching up")
	for material in [road.road_material, road.road_far_material]:
		_check(material.get_shader_parameter("wet_time") == drops.time, "Ripples resume with the drops")


func _run() -> void:
	for i in 5:
		await physics_frame
	var car := drive.car
	_check(Lighting.content_paths(3).has("res://env/sky/rain_fallback.res"), "Rain can request its storm panorama separately")
	preload("res://scripts/drive/boot_ios.gd").prewarm_rain()
	var prepared := Graphics._variants.size()
	drive.set_lighting(3)
	_check(drive.drizzle.portable and drive.drizzle.multimesh.instance_count <= 9216, "One bounded rain batch on portable renderers")
	_check(drive.drizzle.layers == Graphics.WEATHER_LAYER, "Raindrops stay out of reflection probes")
	_check(Graphics._variants.size() == prepared, "First Rain switch reuses the shaders prepared at startup")
	# Headless runs may finish before CarAudio is ready. Exercise the real bank
	# and decoder directly so an empty platform decoder can't silently pass.
	var audio := drive.audio.get_node("RainAudio")
	for i in 3:
		audio._prepare()
	_check(audio.spray.size() == 2 and audio.spray[0].stream.get_length() > 0.0, "Spray decodes for both sides")
	_check(audio.roof != null and audio.roof.stream.get_length() > 0.0, "Roof rain decodes")
	_check(audio.blade != null and audio.blade.stream.get_length() > 0.0, "Wiper decodes")
	_check_parked_audio(audio.roof.stream, audio.blade.stream)
	_check_rain_mix(audio)
	_check_front_spray(true)
	_check_front_spray(false)
	var helmet: Mesh
	for id: String in ["gt3rs", "classic", "roadster"]:
		drive.race.settings.car = CarCatalog.index_of(id)
		drive._refresh_car()
		await process_frame
		var def := CarCatalog.find(id)
		var tuning := car.tuning
		var original := car.model()
		var wheels := car.wheels[0].spinner.get_child_count()
		_check(car.definition == def and drive.camera.has_cockpit(), id + " keeps the catalog definition")
		_check(drive.lighting().preset.key == "rain" and drive.track.wet and not drive.has_node("WetGrip"), "Rain uses the shared wet track")
		var spray := car.get_node("TireSpray") as MultiMeshInstance3D
		_check(drive.audio.has_node("RainAudio"), "Wet audio follows the lighting")
		_check(spray.multimesh.instance_count == 24, "Portable tire spray stays in one small batch")
		if id == "classic":
			_check(def.driver_eye == Vector3.ZERO and car.has_node("Visuals/Classic"), "Classic private cabin")
		else:
			var shell := original.scene
			_check(shell.has_node("Pilot") and shell.has_node("Windscreen") and not shell.has_node("RearMonitor"), id + " single-view cabin")
			var pilot := shell.get_node("Pilot")
			if helmet == null:
				helmet = pilot.helmet.mesh
			else:
				_check(helmet == pilot.helmet.mesh, "Both drivers share helmet geometry")
			if id == "gt3rs" and shell.has_node("glass_headlights"):
				_check(car._lights._drl == [shell.get_node("light_head")], "GT3 uses the model's projectors")
		drive.camera.set_mode(ChaseCamera.COCKPIT)
		await process_frame
		drive.set_lighting(0)
		await process_frame
		_check(car.tuning == tuning and car.model() == original, "Dry switch preserves tuning and model")
		_check(not car.has_node("TireSpray") and not drive.audio.has_node("RainAudio") and drive.drizzle == null, "Dry switch clears rain, wake and audio")
		if id == "classic":
			_check(not drive.camera.has_cockpit() and not car.has_node("Visuals/Classic"), "Classic restores original body")
		else:
			_check(not original.scene.has_node("Pilot") and not original.scene.has_node("Windscreen"), "Dry cabin restored")
		drive.set_lighting(3)
		_check(wheels == car.wheels[0].spinner.get_child_count(), "No duplicated wheel trim")
	await _check_pause()
	drive.start_hot_lap(5.0)
	var pilot := drive.watched_car()
	_check(pilot != drive.car and pilot.has_node("TireSpray"), "A hot lap started in rain gets tire spray")
	drive.set_lighting(0)
	_check(not pilot.has_node("TireSpray"), "Dry weather clears the hot-lap car's wake")
	drive.queue_free()
	await process_frame
	quit(1 if failures else 0)
