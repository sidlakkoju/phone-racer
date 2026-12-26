shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"

// Scanned rock on the shore and in the sea (see FrontierShore). INSTANCE_CUSTOM is a random
// number and the rock's scale. The scans come from several places, so they are drawn
// towards the grey-brown of the cliffs in frontier_land.gdshader.
global uniform float world_time;
uniform sampler2D rock_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform float haze = 0.4;
#ifdef FRONTIER_HD
uniform sampler2D rock_nr : filter_linear_mipmap_anisotropic, repeat_enable;
#endif

const float WATER = -10.0;

varying vec3 world_pos;
varying vec3 facing;
varying flat vec2 traits;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	traits = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec4 photo = lin4(texture(rock_ar, UV));
	vec2 p = world_pos.xz;
	vec4 big = texture(noise_map, p * 0.013 + traits.x);
	vec4 fine = texture(noise_map, p * 0.09 + world_pos.y * vec2(0.06, 0.09));
	float above = world_pos.y - WATER;
	float sea = 1.0 - smoothstep(-650.0, -500.0, p.y);
	float large = smoothstep(3.0, 9.0, traits.y);
	float grey = dot(photo.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 c = mix(vec3(grey) * vec3(1.06, 1.0, 0.92), photo.rgb, 0.38) * mix(0.45, 1.0, photo.a) * (0.82 + 0.4 * traits.x);
	float rough = 0.9;
#ifdef FRONTIER_HD
	vec4 nr = texture(rock_nr, UV);
	NORMAL_MAP = vec3(nr.xy, 1.0);
	NORMAL_MAP_DEPTH = 1.15;
	rough = nr.z;
#endif
	// Lichen and bird lime above the spray, and turf on the ledges of the big ones.
	float dry = smoothstep(2.0, 6.0, above);
	float top = smoothstep(0.55, 0.85, facing.y + (fine.g - 0.5) * 0.35);
	c = mix(c, vec3(0.26, 0.255, 0.235), large * dry * smoothstep(0.55, 0.72, fine.r * 0.6 + big.g * 0.4) * 0.45);
	c = mix(c, vec3(0.062, 0.066, 0.026) * (0.6 + 0.8 * fine.a), large * smoothstep(5.0, 10.0, above) * top * smoothstep(0.42, 0.56, big.a * 0.5 + fine.b * 0.5));

	// Weed grows as high as the tide, and the spray keeps the stone above it dark.
	float splash = mix(0.9, 2.6, large) * mix(0.35, 1.0, sea);
	float line = above + (fine.r - 0.5) * splash * 0.9 + (big.g - 0.5) * splash * 0.6;
	float wet = 1.0 - smoothstep(splash * 0.55, splash * 1.25, line);
	float weed = (1.0 - smoothstep(splash * 0.2, splash * 0.55, line)) * smoothstep(0.3, 0.6, fine.g + 0.25 * facing.y);
	c *= mix(1.0, 0.42, wet);
	c = mix(c, vec3(0.017, 0.019, 0.009) * (0.6 + 0.9 * fine.a), weed * mix(0.35, 0.8, sea));
	rough = mix(rough, 0.38, wet);
	// The last wave is still running off.
	float swash = sea * (0.35 + 0.3 * sin(world_time * 0.42 + big.r * 9.0)) * mix(0.6, 1.5, large);
	float froth = smoothstep(0.28, 0.0, above - swash - (fine.a - 0.4) * 0.5) * smoothstep(0.5, 0.72, fine.g) * sea;
	c = mix(c, vec3(0.55, 0.58, 0.58), froth * 0.5);

	ALBEDO = thin_haze(c, length(VERTEX), haze);
	ROUGHNESS = rough;
	SPECULAR = mix(0.25, 0.5, wet);
	AO = photo.a;
	COMPAT_ENCODE_OUTPUT
}
