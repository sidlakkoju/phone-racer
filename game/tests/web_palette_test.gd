extends SceneTree
## The web's calmer daylight palette (TrackSurfaces.WEB_DAY) is for the web build
## only: natively, with no override, a sky preset leaves the ground materials on
## their shaders' own values. With GFX_WEB_PALETTE=1 the day presets set WEB_DAY and
## the night hands every value back to the shader; the turf on bridge decks
## (TrackStructures) follows the lawn's tint through both.

const PRESETS := ["res://env/sky/sunny.tres", "res://env/sky/golden.tres", "res://env/sky/night.tres"]

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _materials(s: TrackSurfaces) -> Dictionary:
	return {"terrain": s.terrain_material, "curb": s.curb_material, "road": s.road_material}


## True when every parameter WEB_DAY names is unset on the materials, so the
## shaders draw their own values.
func _untouched(s: TrackSurfaces) -> bool:
	var m := _materials(s)
	for part: String in TrackSurfaces.WEB_DAY:
		for key: String in TrackSurfaces.WEB_DAY[part]:
			if (m[part] as ShaderMaterial).get_shader_parameter(key) != null:
				return false
	return true


func _is_web_day(s: TrackSurfaces) -> bool:
	var m := _materials(s)
	for part: String in TrackSurfaces.WEB_DAY:
		for key: String in TrackSurfaces.WEB_DAY[part]:
			if (m[part] as ShaderMaterial).get_shader_parameter(key) != TrackSurfaces.WEB_DAY[part][key]:
				return false
	return true


## A TrackStructures wired to `surfaces` as TrackStructures.build would leave its
## turf material, without building a track.
func _structures(surfaces: TrackSurfaces) -> TrackStructures:
	var track := RaceTrack.new()
	track.surfaces = surfaces
	var st := TrackStructures.new()
	st.track = track
	st._turf_material = ShaderMaterial.new()
	return st


func _free_structures(st: TrackStructures) -> void:
	st.track.free()
	st.free()


func _initialize() -> void:
	for part: String in TrackSurfaces.WEB_DAY:
		var shader: Shader = load("res://scripts/world/%s.gdshader" % part)
		var names: Array = shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
		for key: String in TrackSurfaces.WEB_DAY[part]:
			_check(names.has(key), "%s.gdshader has the uniform %s" % [part, key])

	OS.set_environment("GFX_WEB_PALETTE", "")
	_check(not Graphics.web() and not Graphics.web_palette(), "the web palette is off natively with no override")
	var native := TrackSurfaces.new()
	var native_st := _structures(native)
	for path: String in PRESETS:
		native.set_lighting(load(path))
		native_st.set_lighting(load(path))
		_check(_untouched(native), "natively %s leaves the ground's colours alone" % path.get_file())
		_check(native_st._turf_material.get_shader_parameter("lawn_tint") == null, "natively %s leaves the deck turf alone" % path.get_file())
	_free_structures(native_st)
	native.free()

	OS.set_environment("GFX_WEB_PALETTE", "1")
	_check(Graphics.web_palette(), "GFX_WEB_PALETTE=1 turns it on")
	var on := TrackSurfaces.new()
	var st := _structures(on)
	var lawn: Color = TrackSurfaces.WEB_DAY.terrain.lawn_tint
	on.set_lighting(load(PRESETS[0]))
	st.set_lighting(load(PRESETS[0]))
	_check(_is_web_day(on), "sunny takes the web's daylight colours")
	_check(on.road_far_material.get_shader_parameter("paint_white") == TrackSurfaces.WEB_DAY.road.paint_white, "the far road gets them too")
	_check(st._turf_material.get_shader_parameter("lawn_tint") == lawn, "the deck turf takes the lawn's daylight tint")
	on.set_lighting(load(PRESETS[2]))
	st.set_lighting(load(PRESETS[2]))
	_check(_untouched(on), "night hands every colour back to the shaders")
	_check(st._turf_material.get_shader_parameter("lawn_tint") == null, "night hands the deck turf's tint back to its shader")
	on.set_lighting(load(PRESETS[1]))
	st.set_lighting(load(PRESETS[1]))
	_check(_is_web_day(on), "golden takes the web's daylight colours")
	_check(st._turf_material.get_shader_parameter("lawn_tint") == lawn, "golden gives the deck turf the lawn's daylight tint")
	_free_structures(st)
	on.free()

	OS.set_environment("GFX_WEB_PALETTE", "0")
	_check(not Graphics.web_palette(), "GFX_WEB_PALETTE=0 turns it off")
	OS.set_environment("GFX_WEB_PALETTE", "")
	print("web_palette_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
