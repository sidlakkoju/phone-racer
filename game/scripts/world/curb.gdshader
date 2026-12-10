shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/env_common.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D track_data : filter_linear, repeat_enable;
uniform float point_count = 1.0;
uniform float data_rows = 4.0;
uniform float block_length = 1.0;
uniform vec3 red_paint = vec3(0.34, 0.006, 0.018);
uniform vec3 white_paint = vec3(0.86, 0.86, 0.84);
uniform vec3 rubber_color = vec3(0.035, 0.035, 0.037);
uniform float ribs_per_block = 5.0;
uniform float rib_height = 0.012;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float s = UV.x;
	float a = UV.y;
	float side = sign(UV2.y);
	float run_len = abs(UV2.y);
	vec4 meta = texture(track_data, vec2((UV2.x + 0.5) / point_count, 1.5 / data_rows));
	vec2 wp = world_pos.xz;
	vec3 nrm = normalize(world_nrm);
	float blocks = max(floor(run_len / block_length + 0.5), 1.0);
	float bl = run_len / blocks;
	float u = s / bl;
	float uw = max(fwidth(u), 1e-4) * 1.2;
	float red = clamp((square_cum(u + 0.5 * uw) - square_cum(u - 0.5 * uw)) / uw, 0.0, 1.0);
	vec3 paint = mix(white_paint, red_paint, red);
	vec4 grain = lin4(texture(asphalt_ar, wp / 0.9));
	vec4 gnh = texture(asphalt_nh, wp / 0.9);
	float g = dot(grain.rgb, vec3(0.333));
	float grit = smoothstep(0.14, 0.05, g) * (1.0 - smoothstep(0.05, 0.2, uw * bl));
	float block_tone = 0.93 + 0.14 * hash12(vec2(floor(u), side * 7.0 + floor(UV2.x * 0.01)));
	float aw = fwidth(a);
	if (gfx_ground_aa > 0.5) {
		// Blocks a pixel or more across are one tone each; smaller, they'd be noise.
		block_tone = mix(block_tone, 1.0, smoothstep(0.3, 1.0, uw));
	}
	vec3 base = paint * (0.94 + 0.12 * clamp(g * 2.5, 0.0, 1.0)) * block_tone;
	base = mix(base, base * 0.45, grit * 0.5);
	float joint_w = max(fwidth(u), 1e-4);
	float fj = abs(fract(u + 0.5) - 0.5);
	float joint = (1.0 - smoothstep(0.018, 0.018 + joint_w, fj)) * (1.0 - smoothstep(0.08, 0.3, joint_w * bl)) * step(0.3, s) * step(0.3, run_len - s);
	base = mix(base, base * vec3(0.42, 0.4, 0.38), joint * 0.8);
	float inside = clamp(-side * sign(meta.a), 0.0, 1.0);
	float use = abs(meta.a) * (0.3 + 0.7 * inside);
	vec2 sp = vec2(s * 0.05, a * 2.6);
	float fine = textureGrad(noise_map, sp, dFdx(sp), dFdy(sp)).g;
	vec2 sp2 = vec2(s * 0.015 + 0.3, a * 1.2 + 0.5);
	float coarse = textureGrad(noise_map, sp2, dFdx(sp2), dFdy(sp2)).b;
	float dens = 1.0 - smoothstep(0.12, 0.38, a);
	float rub = smoothstep(0.44, 0.68, fine * 0.7 + coarse * 0.3) * dens * (0.45 + 0.55 * use) * 0.9;
	base = mix(base, rubber_color, clamp(rub, 0.0, 0.75));
	float dn = textureGrad(noise_map, vec2(s * 0.11 + 0.2, a * 1.3), dFdx(vec2(s * 0.11, a * 1.3)), dFdy(vec2(s * 0.11, a * 1.3))).g;
	base = mix(base, base * vec3(0.9, 0.86, 0.78), (1.0 - red) * smoothstep(0.4, 0.75, dn) * (0.3 + 0.5 * a));
	float lead = (1.0 - smoothstep(0.0, 0.14, fract(u))) * (1.0 - smoothstep(0.25, 0.6, a)) * (0.4 + 0.6 * use);
	if (gfx_ground_aa > 0.5) {
		// The rubber at each block's leading edge starts with a jump: ramp it in over
		// a pixel, and use its average once blocks get small.
		float fu = fract(u);
		float saw = (1.0 - smoothstep(0.0, 0.14, fu)) * clamp(fu / max(uw, 1e-4), 0.0, 1.0);
		lead = mix(saw, 0.07, smoothstep(0.1, 0.3, uw)) * (1.0 - smoothstep(0.25, 0.6, a)) * (0.4 + 0.6 * use);
	}
	base = mix(base, rubber_color, lead * 0.4);
	float apex = clamp(abs(meta.a) * 1.4, 0.0, 1.0) * (0.35 + 0.65 * inside);
	float wear_n = 0.75 + 0.5 * texture(noise_map, vec2(s * 0.08 + side, a * 0.6)).g;
	base *= 1.0 - (1.0 - smoothstep(0.26, 0.36, a)) * (0.09 + 0.08 * apex) * mix(1.0, wear_n, 0.4);
	float inner_dark = smoothstep(0.004, 0.03, a);
	float lip = smoothstep(0.985, 1.0, a);
	if (gfx_ground_aa > 0.5) {
		// The dark strips along both edges are 2-4 cm: at least a pixel wide, so
		// they don't break up into dashes in the distance.
		float hi = max(0.013, 0.5 * aw);
		inner_dark = smoothstep(0.017 - hi, 0.017 + hi, a);
		float hl = max(0.0075, 0.5 * aw);
		lip = smoothstep(0.9925 - hl, 0.9925 + hl, a);
	}
	base *= mix(0.42, 1.0, inner_dark);
	base = mix(base, base * 0.5, lip);
	float period = bl / ribs_per_block;
	float p = fract(s / period);
	float pw = max(fwidth(s) / period, 1e-4);
	float top = clamp((p - 0.28) / 0.03 + 0.5, 0.0, 1.0) * clamp((0.97 - p) / 0.03 + 0.5, 0.0, 1.0);
	float slope_h = ((p > 0.265 && p < 0.295 ? 1.0 : 0.0) - (p > 0.955 && p < 0.985 ? 1.0 : 0.0)) / (0.03 * period);
	if (gfx_ground_aa > 0.5) {
		// The rib's bevels are 3% of a rib: once a pixel is wider, widen them to the
		// pixel and filter their edges, keeping the same rise, so the bevel's light
		// and shade average out instead of flashing on and off.
		float ew = max(0.03, pw);
		top = clamp((p - 0.28) / ew + 0.5, 0.0, 1.0) * clamp((0.97 - p) / ew + 0.5, 0.0, 1.0);
		slope_h = (aa_band_w(p, 0.28 - 0.5 * ew, 0.28 + 0.5 * ew, pw) - aa_band_w(p, 0.97 - 0.5 * ew, 0.97 + 0.5 * ew, pw)) / (ew * period);
	}
	vec3 dpdx = dFdx(world_pos);
	vec3 dpdy = dFdy(world_pos);
	float dsdx = dFdx(s);
	float dsdy = dFdy(s);
	vec3 r1 = cross(dpdy, nrm);
	vec3 r2 = cross(nrm, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad_s = abs(det) > 1e-10 ? (r1 * dsdx + r2 * dsdy) / det : vec3(0.0);
	float end_fade = smoothstep(0.1, 0.8 * bl, min(s, run_len - s));
	float band = smoothstep(0.02, 0.06, a) * (1.0 - smoothstep(0.95, 0.99, a)) * end_fade;
	float rib_vis = (1.0 - smoothstep(0.12, 0.35, pw)) * band;
	vec3 n = normalize(nrm - rib_height * slope_h * grad_s * rib_vis);
	float groove = (1.0 - top) * band;
	float far_groove = (1.0 - rib_vis) * band * 0.3;
	base *= 1.0 - 0.35 * groove * rib_vis - 0.12 * far_groove;
	ALBEDO = base;
	ROUGHNESS = mix(mix(0.62, 0.66, red), 0.7, clamp(rub * 1.5 + grit * 0.5, 0.0, 1.0));
	SPECULAR = 0.1;
	AO = 1.0 - 0.5 * groove * rib_vis;
	n = world_normal(n, gnh.rg, 0.3 + 0.2 * rub);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION += flood_light(world_pos, n, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	COMPAT_ENCODE_OUTPUT
}
