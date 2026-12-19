extends SceneTree
## Exercise the native phone path, including a change of mind while the flood
## grid and (when installed) the HD sky textures are still being prepared.

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	OS.set_environment("GFX_MOBILE", "1")
	OS.set_environment("GFX_SKY_DECODE", "1")
	Graphics.use_flood(false)
	_run.call_deferred()


func _grid() -> void:
	# Ten overlapping lamps: keep the eight strongest, in descending
	# order across the two RGBA maps. The second cell is out of range.
	var lamps := PackedFloat64Array()
	var aims := PackedVector3Array()
	for power in [2, 6, 8, 1, 7, 10, 4, 9, 5, 3]:
		lamps.append_array(PackedFloat64Array([0.5, 0.5, 10, 3, power, 0.3]))
		aims.append(Vector3.DOWN)
	var maps := NativeFloodMap.build(Vector2i(2, 1), 4, lamps, aims, 0.03)
	_check(maps[0] == PackedByteArray([6, 8, 3, 5, 0, 0, 0, 0]) and maps[1] == PackedByteArray([2, 9, 7, 10, 0, 0, 0, 0]), "flood maps rank the brightest eight lamps and leave empty cells unlit")
	maps = NativeFloodMap.build(Vector2i.ONE, 4, lamps, aims, 0.75)
	_check(maps[0] == PackedByteArray([6, 8, 3, 0]) and maps[1] == PackedByteArray([0, 0, 0, 0]), "lamps below the relative cutoff are omitted")


func _run() -> void:
	_grid()
	var img: Image = load("res://env/sky/night_fallback.res").duplicate()
	var size := img.get_size()
	SkyPreset.decode_band(img)
	_check(img.get_size() == size / 2 and img.has_mipmaps() and img.get_format() == Image.FORMAT_RGBE9995, "mobile sky is half size with a complete HDR mip chain")

	var track := RaceTrack.new()
	track.track_id = "circuit"
	root.add_child(track)
	var rig := Lighting.new()
	root.add_child(rig)
	var f := track.furniture
	# The headless renderer omits furniture visuals, including the lights.
	var lights := TrackLights.new()
	f.add_child(lights)
	f._lights = lights
	lights.build(f)
	var shader := track.surfaces.road_material.shader
	for i in [2, 0, 2, 1]:
		rig.apply(i)
		f.set_lighting(rig.preset)
	_check(lights._map_task >= 0 and not lights._mapped, "a lighting switch doesn't wait for the map worker")
	var timeout := Time.get_ticks_msec() + 10000
	while (lights._map_task >= 0 or rig._hd_thread.is_started()) and Time.get_ticks_msec() < timeout:
		await process_frame
	_check(lights._mapped and lights._grid_tex != null and lights._origin.w == 0.0, "a late flood map leaves a daylight preset unlit")
	_check(not rig._hd_thread.is_started() and (not rig.preset.has_hd() or rig._hd_key == rig.preset.texture_key()), "the latest sky wins after rapid toggles")
	var golden := rig.sky_material.get_shader_parameter("band_0") as Texture2D
	rig.apply(3)
	_check(rig.preset.key == "rain" and rig._previews.size() == 4, "Rain keeps one small storm preview")
	_check(rig.sky_material.get_shader_parameter("band_0") != golden and not rig._hd_thread.is_started(), "Rain has its own panorama without a large background upload")
	var preview := rig._previews["night"]
	var grid := lights._grid_tex
	rig.apply(2)
	f.set_lighting(rig.preset)
	_check(rig.sky_material.get_shader_parameter("band_0") == preview, "a repeat visit reuses the sky texture")
	_check(lights._origin.w > 0.0 and grid == lights._grid_tex, "night reuses the completed light maps")
	_check(shader == track.surfaces.road_material.shader and not shader.code.contains("#define NO_FLOOD"), "day and night share a flood-capable phone ground shader")
	if rig.preset.has_hd():
		while rig._hd_thread.is_started() and Time.get_ticks_msec() < timeout:
			await process_frame
		_check(rig.sky_material.get_shader_parameter("tiles") == rig.preset.tiles, "returning to night restores the HD panorama")
	track.free()
	rig.free()
	print("night_switch_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
