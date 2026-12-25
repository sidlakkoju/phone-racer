// The flat meadow, including where the playground pad and runway blend into it, and
// the vertex stage all three share.
#include "res://scripts/world/grass.gdshaderinc"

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

vec3 meadow_color(vec2 p) {
	vec3 ma = lin4(texture(meadow_ar, p / 3.1)).rgb;
	vec3 la = lin4(texture(lawn_ar, p / 2.4 + 0.37)).rgb;
	vec3 tone = grass_tone(texture(noise_map, p * 0.0021), texture(noise_map, p * 0.05), 1.0);
	return mix(ma, la, 0.2) * lin3(meadow_tint) * tone;
}
