extends RefCounted

# Window depth on all renderers and the web version's car paint and glass.
#
# WebGL 2 runs Godot's Compatibility renderer, whose clearcoat only catches
# direct light: the sky never reaches the coat, so the paint shows nothing but
# its rough base layer and reads as flat white. Here the coat is a second pass
# instead (car_coat.gdshader): a glossy dielectric drawn over the paint, which
# adds the sky's reflection and the sun's highlight, covers the paint by its
# Fresnel, and shades the flanks with the road they would reflect. It uses the
# renderer's own sky radiance, so it costs one extra draw per painted part and
# no textures. Only the car the camera follows gets it. Under the night preset
# CarModel puts back the paint's own clearcoat and the model's glass.
#
# A reflection probe that follows the car would show the real scene, but
# Compatibility draws all six faces in one frame, which costs the web version
# whole frames each time it updates.
#
# The values are matched to the desktop's Forward+ paint on white, red and
# black under the sunny and golden skies.
#
# The desktop and iOS apps keep the asset's paint and window tint.

const COAT := 1.0
const COAT_ROUGHNESS := 0.05
# The coat's sky reflection as a fraction of a plain 4% dielectric's: low,
# because Compatibility blends each pass in sRGB (see car_coat.gdshader).
const SKY_GAIN := 0.25
# The reflection's height (sine of its elevation) from all road to all sky.
const HORIZON := Vector2(-0.1, 0.8)
# How far the paint gives way to the road where its reflection looks down.
const GROUND := 0.25
# Dark, glossy glass in place of the model's bronze-tinted mirror glass. Its
# reflection is weak for the same reason as the coat's.
const GLASS_TINT := Color(0.018, 0.02, 0.024)
const GLASS_ALPHA := 0.92
const WINDSCREEN_ALPHA := 0.85
const GLASS_ROUGHNESS := 0.03
const GLASS_SPECULAR := 0.3

static var _coat: ShaderMaterial
static var _glass := {}


static func active() -> bool:
	return Graphics.web()


## Turns a car's paint into the web paint, with the coat pass on or off.
static func paint(m: BaseMaterial3D, coated := true) -> void:
	if not m.has_meta("finish_clearcoat"):
		m.set_meta("finish_clearcoat", m.clearcoat_enabled)
	set_coat(m, coated)


## Puts the coat pass on a paint material, or takes it off. The coat takes over
## from the material's own clearcoat, which would add a second sun highlight;
## without the coat the clearcoat comes back.
static func set_coat(m: BaseMaterial3D, on: bool) -> void:
	m.next_pass = coat() if on else null
	m.clearcoat_enabled = false if on else bool(m.get_meta("finish_clearcoat", m.clearcoat_enabled))


static func coat() -> ShaderMaterial:
	if _coat == null:
		_coat = ShaderMaterial.new()
		_coat.resource_name = "paint_coat"
		_coat.shader = load("res://scripts/car/car_coat.gdshader")
		_coat.set_shader_parameter("coat", COAT)
		_coat.set_shader_parameter("coat_roughness", COAT_ROUGHNESS)
		_coat.set_shader_parameter("sky_gain", SKY_GAIN)
		_coat.set_shader_parameter("horizon", HORIZON)
		_coat.set_shader_parameter("ground", GROUND)
	return _coat


## The exterior panes blend with the cabin, then occlude later transparent
## draws. Otherwise the racing line and inner sunshade can draw over the roof.
static func glass(base: StandardMaterial3D, roof: bool, web_day := false) -> StandardMaterial3D:
	var key := "%d|%s|%s" % [base.get_instance_id(), roof, web_day]
	if not _glass.has(key):
		var m := base.duplicate() as StandardMaterial3D
		# The mirrored roof is already 94% opaque. Draw its exterior with
		# the body so the fine panel seams get the same antialiasing.
		if roof:
			m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		else:
			m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		if web_day:
			var windscreen := base.resource_name.to_lower() == "glass_ws"
			m.albedo_color = Color(GLASS_TINT, WINDSCREEN_ALPHA if windscreen else GLASS_ALPHA)
			m.metallic = 0.0
			m.metallic_specular = GLASS_SPECULAR
			m.roughness = GLASS_ROUGHNESS
			m.clearcoat_enabled = false
		_glass[key] = m
	return _glass[key]
