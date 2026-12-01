shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/env_common.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D track_data : filter_linear, repeat_enable;
uniform float point_count = 1.0;
uniform float block_length = 1.0;
uniform vec3 red_paint = vec3(0.42, 0.028, 0.022);
uniform vec3 white_paint = vec3(0.72, 0.72, 0.69);
uniform vec3 concrete = vec3(0.22, 0.215, 0.2);
uniform vec3 rubber_color = vec3(0.03, 0.03, 0.032);
uniform float ridge_spacing = 0.5;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float s = UV.x;
	float a = UV.y;
	float side = UV2.y;
	vec4 meta = texture(track_data, vec2((UV2.x + 0.5) / point_count, 0.75));
	vec2 wp = world_pos.xz;
	float stripe = mod(floor(s / block_length), 2.0);
	float edge = smoothstep(0.0, 0.08, fract(s / block_length)) * (1.0 - smoothstep(0.92, 1.0, fract(s / block_length)));
	vec3 paint = mix(white_paint, red_paint, stripe);
	vec4 grain = texture(asphalt_ar, wp / 1.6);
	vec4 gnh = texture(asphalt_nh, wp / 1.6);
	float phase = 0.5 + 0.5 * cos(6.2831853 * s / ridge_spacing);
	float wear_n = texture(noise_map, wp * 0.6).a * 0.65 + texture(noise_map, wp * 0.07).g * 0.45;
	float wear = smoothstep(0.55, 0.85, wear_n + phase * 0.25 * smoothstep(0.2, 0.5, a) + (1.0 - a) * 0.1);
	vec3 base = mix(paint * (0.9 + 0.2 * grain.r), concrete * (0.6 + 0.8 * grain.rgb), wear * 0.85);
	float inside = clamp(-side * sign(meta.a), 0.0, 1.0);
	float use = abs(meta.a) * (0.45 + 0.55 * inside);
	float rub = (1.0 - smoothstep(0.15, 0.75, a)) * use;
	rub *= 0.55 + 0.45 * texture(noise_map, vec2(s * 0.05, a * 2.0)).a;
	rub += (1.0 - phase) * 0.25 * smoothstep(0.2, 0.5, a) * (1.0 - smoothstep(0.85, 1.0, a));
	base = mix(base, rubber_color, clamp(rub, 0.0, 0.85));
	base *= mix(0.8, 1.0, edge);
	float lip = smoothstep(0.97, 1.0, a);
	base = mix(base, concrete * 0.7, lip);
	ALBEDO = base;
	ROUGHNESS = mix(mix(0.42, mix(0.78, gnh.b, 0.5), wear), 0.62, clamp(rub, 0.0, 1.0));
	SPECULAR = 0.5;
	vec3 n = world_normal(normalize(world_nrm), gnh.rg, 0.35 + 0.4 * wear);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
