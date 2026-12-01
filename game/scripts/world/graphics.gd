class_name Graphics
extends RefCounted


static func apply(viewport: Viewport) -> void:
	var mode := OS.get_environment("GFX_AA")
	match mode:
		"none":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			viewport.scaling_3d_scale = 1.0
			viewport.use_taa = false
		"taa":
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			viewport.scaling_3d_scale = 1.0
			viewport.use_taa = true
		"msaa":
			viewport.msaa_3d = Viewport.MSAA_4X
		_:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
			viewport.scaling_3d_scale = float(OS.get_environment("GFX_SCALE")) if OS.get_environment("GFX_SCALE") != "" else 1.0
