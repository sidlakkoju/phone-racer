shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

#include "res://tools/rain/surface_water.gdshaderinc"
uniform vec4 cycle;
uniform float air;
varying vec3 local;
varying vec3 axis;
varying vec3 down;

void vertex() {
	local = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	axis = NORMAL;
	down = normalize(vec3(0.0, -1.0, 0.0) * mat3(MODEL_MATRIX));
}

void fragment() {
	vec4 lens = surface_water(local, axis, down, cycle, air, 5.0);
	if (lens.w < 0.015) discard;
	vec3 panel = NORMAL;
	NORMAL = water_normal(NORMAL, lens.xyz, mat3(VIEW_MATRIX * MODEL_MATRIX));
	// A water/air interface reflects about 2% at normal incidence. Use
	// the environment and scene lights, leaving the paint visible below.
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = water_light(panel, NORMAL, VIEW, VIEW_MATRIX[1].xyz);
	ALBEDO = vec3(0.008);
	ROUGHNESS = mix(0.16, 0.053, lens.w);
	SPECULAR = 0.35;
	ALPHA = lens.w * (0.65 + 0.24 * grazing * grazing);
}
