// The flat meadow, including where the playground pad and runway blend into it, and
// the vertex stage all three share.
#include "res://scripts/world/grass.gdshaderinc"
#include "res://scripts/world/wild.gdshaderinc"

uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 meadow_tint : source_color = vec3(0.6, 0.66, 0.83);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float stripe(float d, float width) {
	return 1.0 - smoothstep(width, width + fwidth(d) * 1.5, abs(d));
}

// `field` and `clumps` are the noise map at p * 0.0021 and p * 0.05.
vec3 meadow_tone(vec2 p, vec4 field, vec4 clumps) {
	vec3 ma = lin4(texture(meadow_ar, p / 3.1)).rgb;
	vec3 la = lin4(texture(lawn_ar, p / 2.4 + 0.37)).rgb;
	return mix(ma, la, 0.2) * lin3(meadow_tint) * grass_tone(field, clumps, 1.0)
			* (0.95 + 0.19 * (clumps.r - 0.5) - 0.12 * sward_height(clumps));
}

vec3 open_ground(vec2 p, vec4 field, vec4 clumps) {
	float wild = wild_share(p, field, clumps);
	vec3 c = vec3(0.0);
	if (wild < 1.0) {
		c = meadow_tone(p, field, clumps) * (1.0 - wild);
	}
	if (wild > 0.0) {
		vec3 photo = lin4(texture(meadow_ar, p / 3.1)).rgb;
		c += wild_ground(photo, field, texture(noise_map, wild_drift(p)), clumps) * wild;
	}
	return c;
}

vec3 meadow_color(vec2 p) {
	return open_ground(p, texture(noise_map, p * 0.0021), texture(noise_map, p * 0.05));
}
