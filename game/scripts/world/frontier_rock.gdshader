shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"

// Boulders. The instance gives the colour.
uniform sampler2D rock_ar : source_color, filter_linear_mipmap, repeat_enable;
#ifdef FRONTIER_HD
uniform sampler2D rock_nh : filter_linear_mipmap, repeat_enable;
#endif

varying vec3 tint;
varying float buried;

void vertex() {
	tint = INSTANCE_CUSTOM.rgb;
	buried = VERTEX.y;
}

void fragment() {
	vec3 photo = lin4(texture(rock_ar, UV)).rgb;
#ifdef FRONTIER_HD
	float g = dot(photo, vec3(0.2126, 0.7152, 0.0722)) * 3.0;
	vec4 nh = texture(rock_nh, UV);
	NORMAL_MAP = vec3(nh.rg, 1.0);
	NORMAL_MAP_DEPTH = 1.4;
#else
	float g = dot(photo, vec3(2.9, 3.6, 1.0));
#endif
	ALBEDO = tint * clamp(g, 0.35, 1.8) * mix(0.5, 1.0, smoothstep(-0.2, 0.45, buried));
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	COMPAT_ENCODE_OUTPUT
}
