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
	_check(Graphics.mobile_default_tier("high") == "default", "high-end phones default to the default tier")
	_check(Graphics.mobile_default_tier("mid") == "medium", "mid phones default to medium")
	_check(Graphics.mobile_default_tier("low") == "low", "older phones default to low")
	for t: String in Graphics.TIERS:
		var s := Graphics.table(t).duplicate()
		Graphics._mobile(s, t)
		var internal: float = s.scale * s.output
		_check(s.aa == "metalfx" and internal >= 0.49 and internal <= 0.76, "%s on mobile uses MetalFX from %.2f of the panel" % [t, internal])
		_check(s.output < 1.0 and s.output >= 0.6, "%s on mobile outputs 3D at %.2f of the panel" % [t, s.output])
		_check(s.shadow_atlas <= 4096 and s.positional_atlas <= 2048 and not s.ssr and not s.ssil and not s.sdfgi, "%s on mobile caps shadows and drops SSR, SSIL and SDFGI" % t)
	var desktop := Graphics.table("default").duplicate()
	_check(desktop.aa == "metalfx" and desktop.scale == 0.72, "desktop tiers are unchanged")
	print("mobile_graphics_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
