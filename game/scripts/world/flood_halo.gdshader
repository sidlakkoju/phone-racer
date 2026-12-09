shader_type spatial;
// fog_disabled: the engine fog adds the fog colour to every pixel it draws,
// which on an additive quad lifts the whole square around each lamp at a
// distance. The fog's dimming of the glow is applied below instead, from the
// preset's fog settings.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform float energy = 0.0;
uniform vec3 tint = vec3(1.0);
uniform float core_weight = 1.0;
uniform float veil_weight = 0.08;
uniform float veil_falloff = 5.0;
uniform float lift = 0.0;
uniform float facing_power = 5.0;
// x: density, y: depth fog begin (negative for exponential fog), z: depth fog end.
uniform vec3 fog = vec3(0.0, -1.0, 1.0);

varying vec4 aim;
varying vec3 centre;

void vertex() {
	aim = INSTANCE_CUSTOM;
	centre = MODEL_MATRIX[3].xyz;
	vec3 pos = centre + normalize(CAMERA_POSITION_WORLD - centre) * lift;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(pos, 1.0));
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r2 = dot(c, c);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - centre);
	float facing = clamp(dot(to_cam, aim.xyz * 2.0 - 1.0), 0.0, 1.0);
	float core = exp(-r2 * 30.0) * core_weight;
	float veil = exp(-r2 * veil_falloff) * veil_weight;
	float a = (core + veil) * (1.0 - smoothstep(0.7, 1.0, r2));
	float fog_amount = fog.y < 0.0
		? 1.0 - exp(-length(VERTEX) * fog.x)
		: clamp((-VERTEX.z - fog.y) / max(fog.z - fog.y, 1.0), 0.0, 1.0) * fog.x;
	vec3 glow = tint * energy * a * (0.005 + pow(facing, facing_power)) * aim.w * (1.0 - clamp(fog_amount, 0.0, 1.0));
	// blend_add adds ALPHA * ALPHA to the colour buffer's alpha, which the
	// FSR2 upscaler reads as its reactive mask. Left at 1,
	// the whole quad drops its history and resolves differently from the sky
	// around it, a visible square. Scale the alpha with the glow instead, so
	// it is zero wherever the halo adds nothing, and divide it back out.
	float w = clamp(max(glow.r, max(glow.g, glow.b)), 0.0, 1.0);
	ALPHA = w;
	ALBEDO = srgb_out(glow / max(w, 1e-6));
}
