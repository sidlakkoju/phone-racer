shader_type spatial;
// Compatibility adds fog colour even where the additive glare is zero,
// revealing the square around each lamp, especially in rain.
#if defined(WET_ROAD) || CURRENT_RENDERER == RENDERER_COMPATIBILITY
render_mode fog_disabled;
#endif
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

PER_OBJECT vec4 glare_color : source_color = vec4(1.0);
PER_OBJECT float glare_energy = 0.0;
PER_OBJECT vec3 glare_axis = vec3(0.0, 0.0, -1.0);
uniform float core = 0.12;
uniform float streak = 0.0;
uniform float sharpness = 7.0;

varying vec3 centre;
varying vec3 axis;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
	axis = normalize((MODEL_MATRIX * vec4(glare_axis, 0.0)).xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r2 = dot(c, c);
	float facing = clamp(dot(normalize(CAMERA_POSITION_WORLD - centre), axis), 0.0, 1.0);
	float f = pow(facing, sharpness);
	float glow = exp(-r2 * 7.0) * 0.35 + exp(-r2 / (core * core)) * 1.5 + streak * exp(-c.y * c.y * 900.0) * exp(-abs(c.x) * 4.0);
#ifdef WET_ROAD
	// The puddle camera composites over transparency. An additive sprite
	// with zero radiance can otherwise leave a solid rectangle in its alpha.
	float power = glare_energy * glow * f * (1.0 - smoothstep(0.6, 1.0, r2));
	if (power < 0.0001) discard;
	ALBEDO = lin4(glare_color).rgb * max(1.0, power);
	ALPHA = min(1.0, power);
#else
	ALBEDO = srgb_out(lin4(glare_color).rgb * glare_energy * glow * f * (1.0 - smoothstep(0.6, 1.0, r2)));
#endif
}
