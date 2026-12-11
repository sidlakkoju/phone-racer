extends SceneTree
## The ground's pattern filtering (the GROUND_AA define) is for the web build only:
## natively, with no override, the road, kerb, terrain and tyre-mark shaders must be
## exactly what they were, and GFX_GROUND_AA=1 must turn it on.

const GROUND := ["road", "curb", "terrain"]

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _codes(surfaces: TrackSurfaces) -> Array[String]:
	var out: Array[String] = []
	for m: ShaderMaterial in [surfaces.road_material, surfaces.road_far_material, surfaces.curb_material, surfaces.terrain_material]:
		out.append(m.shader.code)
	return out


func _marks_code() -> String:
	var marks := TyreMarks.new()
	marks._ready()
	var code: String = ((marks.multimesh.mesh as PrimitiveMesh).material as ShaderMaterial).shader.code
	marks.free()
	return code


func _initialize() -> void:
	OS.set_environment("GFX_GROUND_AA", "")
	_check(not Graphics.web() and not Graphics.ground_aa(), "ground AA is off natively with no override")
	var native := TrackSurfaces.new()
	var codes := _codes(native)
	_check(codes.all(func(c: String) -> bool: return not c.contains("#define GROUND_AA")), "native track surface shaders don't get GROUND_AA")
	for name: String in GROUND:
		var plain: Shader = load("res://scripts/world/%s.gdshader" % name)
		var used := Graphics.ground_shader(plain.resource_path, not Graphics.flood)
		_check(used == Graphics.shader(plain.resource_path, not Graphics.flood), "native %s shader is the one it always was" % name)
	_check(_marks_code() == (load("res://scripts/world/tyre_marks.gdshader") as Shader).code, "native tyre marks use the plain shader")
	native.free()

	OS.set_environment("GFX_GROUND_AA", "1")
	_check(Graphics.ground_aa(), "GFX_GROUND_AA=1 turns ground AA on")
	var on := TrackSurfaces.new()
	codes = _codes(on)
	_check(codes.all(func(c: String) -> bool: return c.contains("#define GROUND_AA\n")), "with it on, every track surface shader gets GROUND_AA")
	_check(codes[1].contains("#define NO_PIT\n"), "the far road keeps NO_PIT alongside GROUND_AA")
	_check(_marks_code().contains("#define GROUND_AA\n"), "with it on, the tyre marks get GROUND_AA")
	on.free()

	OS.set_environment("GFX_GROUND_AA", "0")
	_check(not Graphics.ground_aa(), "GFX_GROUND_AA=0 turns it off")
	OS.set_environment("GFX_GROUND_AA", "")
	print("ground_aa_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
