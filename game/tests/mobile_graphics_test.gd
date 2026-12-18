extends SceneTree

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_check(Graphics.class_for_model("iPhone19,2") == "high", "an iPhone 18 Pro class model is high")
	_check(Graphics.class_for_model("iPhone18,1") == "high", "an iPhone 17 Pro class model is high")
	_check(Graphics.class_for_model("iPhone16,1") == "mid", "an iPhone 15 Pro class model is mid")
	_check(Graphics.class_for_model("iPhone14,2") == "low", "an iPhone 13 Pro class model is low")
	_check(Graphics.class_for_model("iPad16,3") == "high", "an M4 iPad is high")
	_check(Graphics.class_for_model("iPad13,16") == "low", "an M1 iPad is low")
	_check(Graphics.class_for_model("arm64") == "mid", "an unknown model is mid")
	_check(Graphics.mobile_default_tier("high") == "low" and Graphics.mobile_default_tier("mid") == "low", "phones default to the low tier")
	OS.set_environment("GFX_MOBILE", "1")
	_check(Graphics.tier_count() == Graphics.TIERS.size() - 1, "phones don't offer the max tier")
	OS.set_environment("GFX_MOBILE", "")
	_check(Graphics.tier_count() == Graphics.TIERS.size(), "the Mac offers every tier")
	var boot: Node = load(ProjectSettings.get_setting("application/run/main_scene.ios_metal")).instantiate()
	var world: SubViewport = boot.get_node("World")
	_check(world.msaa_3d == Viewport.MSAA_2X and world.msaa_3d == ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d.ios_metal"), "Metal compiles for the same MSAA as the iOS viewport")
	_check(world.scaling_3d_scale < 1.0 and world.render_target_update_mode == SubViewport.UPDATE_ONCE and world.has_node("Camera3D"), "the iOS splash renders one scaled 3D frame")
	boot.free()
	for t: String in Graphics.TIERS:
		var other := Graphics.table(t).duplicate()
		Graphics._mobile(other, t, false)
		_check(other.aa == "metalfx", "%s keeps the temporal upscaler outside iOS" % t)
		var s := Graphics.table(t).duplicate()
		Graphics._mobile(s, t, true)
		var internal: float = s.scale * s.output
		_check(s.aa == "msaa2" and s.scale < 1.0 and s.scale_mode == "metalfx_spatial" and not s.ssao, "%s on iOS uses 2x MSAA and spatial MetalFX without SSAO" % t)
		_check(internal >= 0.49 and internal <= 0.76, "%s on mobile renders at %.2f of the panel" % [t, internal])
		_check(s.output < 1.0 and s.output >= 0.6, "%s on mobile outputs 3D at %.2f of the panel" % [t, s.output])
		_check(s.shadow_atlas <= 4096 and s.positional_atlas <= 2048 and not s.ssr and not s.ssil and not s.sdfgi, "%s on mobile caps shadows and drops SSR, SSIL and SDFGI" % t)
	var desktop := Graphics.table("default").duplicate()
	_check(desktop.aa == "metalfx" and desktop.scale == 0.72, "desktop tiers are unchanged")
	print("mobile_graphics_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
