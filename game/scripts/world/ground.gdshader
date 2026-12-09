shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec3 line_color : source_color = vec3(0.86, 0.87, 0.89);
uniform vec3 paint_color : source_color = vec3(0.95, 0.78, 0.22);
uniform vec2 skidpad_center = vec2(-120.0, -100.0);
uniform float skidpad_radius = 40.0;
uniform vec4 pad_rect = vec4(-185.0, -2020.0, 300.0, 2045.0);
uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt_tint : source_color = vec3(0.8, 0.85, 0.95);
uniform float asphalt_gain = 4.4;
uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 meadow_tint : source_color = vec3(0.72, 0.84, 0.6);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_lines(vec2 p, float spacing, float width) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 fw = fwidth(p);
	vec2 l = 1.0 - smoothstep(vec2(width), vec2(width) + fw * 1.5, g);
	return max(l.x, l.y);
}

void fragment() {
	vec2 p = world_pos.xz;
	float fw = length(fwidth(p));
	float minor = grid_lines(p, 2.0, 0.025) * 0.18 * (1.0 - smoothstep(0.02, 0.08, fw));
	float major = grid_lines(p, 20.0, 0.09) * 0.55 * (1.0 - smoothstep(0.15, 0.6, fw));
	float lines = max(minor, major);
	float ring_d = abs(length(p - skidpad_center) - skidpad_radius);
	float ring = 1.0 - smoothstep(0.18, 0.18 + fwidth(ring_d) * 1.5, ring_d);
	float lane_d = abs(abs(p.x) - 12.0);
	float lane = (1.0 - smoothstep(0.12, 0.12 + fwidth(lane_d) * 1.5, lane_d)) * step(p.y, 0.0) * step(-2000.0, p.y);
	vec3 tar = mix(lin4(texture(asphalt_ar, p / 3.2)).rgb, lin4(texture(asphalt_ar, p / 11.3 + 0.37)).rgb, 0.5) * lin3(asphalt_tint) * asphalt_gain;
	tar *= (0.9 + 0.2 * texture(noise_map, p * 0.0093 + 0.5).g) * (0.95 + 0.1 * texture(noise_map, p * 0.04 + 0.2).r);
	vec3 col = mix(tar, lin3(line_color), lines);
	col = mix(col, lin3(paint_color), max(ring, lane));
	float speckle = fract(sin(dot(floor(p * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.96 + speckle * 0.06;
	vec2 lo = pad_rect.xy;
	vec2 hi = pad_rect.xy + pad_rect.zw;
	vec2 out_d = max(max(lo - p, p - hi), vec2(0.0));
	float grass = smoothstep(0.0, 3.0, length(out_d) + (texture(noise_map, p * 0.05).a - 0.5) * 4.0);
	if (grass > 0.001) {
		vec4 ma = lin4(texture(meadow_ar, p / 3.1));
		vec4 la = lin4(texture(lawn_ar, p / 2.4 + 0.37));
		float n_lo = texture(noise_map, p * 0.0021).r;
		float n_mid = texture(noise_map, p * 0.0093).g;
		vec3 g = mix(ma.rgb, la.rgb, 0.35) * lin3(meadow_tint) * (0.8 + 0.35 * n_mid) * mix(vec3(1.0), vec3(1.08, 1.02, 0.86), n_lo);
		col = mix(col, g, grass);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.95, grass);
	COMPAT_ENCODE_OUTPUT
}
