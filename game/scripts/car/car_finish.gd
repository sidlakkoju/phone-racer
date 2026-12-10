extends RefCounted

# The web version's car paint and glass.
#
# WebGL 2 runs Godot's Compatibility renderer, whose clearcoat only catches
# direct light: the sky never reaches the coat, so the paint shows nothing but
# its rough base layer and reads as flat white. Here the coat is a second pass
# instead (car_coat.gdshader): a black, glossy dielectric drawn over the paint,
# which adds the sky's sharp reflection and the sun's highlight and covers the
# paint by its Fresnel. It uses the renderer's own sky radiance, so it costs one
# extra draw per painted part and no textures. Only the car the camera follows
# gets it. A reflection probe that follows the car would show the real scene,
# but Compatibility draws all six faces in one frame, which costs the web
# version whole frames each time it updates.
#
# The desktop and iOS apps keep the materials CarModel sets: nothing here runs
# off the web.

const COAT := 1.0
const COAT_ROUGHNESS := 0.05
# How far the paint gives way to the road where its reflection looks down.
const GROUND := 0.4
# Dark, glossy glass in place of the model's bronze-tinted mirror glass. The
# windscreen stays a little clearer so the cabin shows through from the chase
# camera.
const GLASS_TINT := Color(0.018, 0.02, 0.024)
const GLASS_ALPHA := 0.86
const WINDSCREEN_ALPHA := 0.74
const GLASS_ROUGHNESS := 0.03
const GLASS_SPECULAR := 0.75

static var _coat: ShaderMaterial
static var _glass := {}


static func active() -> bool:
	return Graphics.web()


## Turns a car's paint into the web paint: the coat pass takes over from the
## material's own clearcoat, which would add a second sun highlight.
static func paint(m: BaseMaterial3D, coated := true) -> void:
	m.clearcoat_enabled = false
	set_coat(m, coated)


## Puts the coat pass on a paint material, or takes it off.
static func set_coat(m: Material, on: bool) -> void:
	m.next_pass = coat() if on else null


static func coat() -> ShaderMaterial:
	if _coat == null:
		_coat = ShaderMaterial.new()
		_coat.resource_name = "paint_coat"
		_coat.shader = load("res://scripts/car/car_coat.gdshader")
		_coat.set_shader_parameter("coat", COAT)
		_coat.set_shader_parameter("coat_roughness", COAT_ROUGHNESS)
		_coat.set_shader_parameter("ground", GROUND)
	return _coat


## The web glass for a car glass material, or null to keep it as it is.
static func glass(base: BaseMaterial3D, windscreen: bool) -> StandardMaterial3D:
	if base == null or base.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return null
	var key := "%d|%s" % [base.get_instance_id(), windscreen]
	if not _glass.has(key):
		var m := base.duplicate() as StandardMaterial3D
		m.albedo_color = Color(GLASS_TINT, WINDSCREEN_ALPHA if windscreen else GLASS_ALPHA)
		m.metallic = 0.0
		m.metallic_specular = GLASS_SPECULAR
		m.roughness = GLASS_ROUGHNESS
		m.clearcoat_enabled = false
		_glass[key] = m
	return _glass[key]
