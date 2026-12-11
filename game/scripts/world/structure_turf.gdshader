shader_type spatial;
render_mode cull_disabled;

// Ground laid over a tunnel roof and behind retaining walls. It samples the terrain's
// lawn texture in world space, so it reads as the same grass.
#include "res://scripts/world/flood.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 lawn_tint : source_color = vec3(0.62, 0.74, 0.8);
uniform float lawn_size = 2.4;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Lit from above whichever way the triangle winds.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec2 wp = world_pos.xz;
	float n = texture(noise_map, wp * 0.013).g;
	vec3 a = mix(lin4(texture(lawn_ar, wp / lawn_size)).rgb, lin4(texture(lawn_ar, wp / (lawn_size * 3.3) + 0.37)).rgb, 0.35);
	a *= lin3(lawn_tint) * (0.94 + 0.12 * n);
	ALBEDO = a;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	EMISSION = flood_light(world_pos, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz), a, 0.9, CAMERA_POSITION_WORLD);
	FAR_SHADOW_APPLY(world_pos, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz))
	COMPAT_ENCODE_OUTPUT
}
