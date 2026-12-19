shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/env_common.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D track_data : filter_linear, repeat_enable;
uniform float point_count = 1.0;
uniform float data_rows = 4.0;
uniform float block_length = 1.0;
uniform vec3 red_paint = vec3(0.313, 0.009, 0.016);
uniform vec3 white_paint = vec3(0.705, 0.70, 0.67);
uniform vec3 rubber_color = vec3(0.035, 0.035, 0.037);
uniform float ribs_per_block = 5.0;
uniform float rib_height = 0.012;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float square_cum(float x) {
	float f = floor(x * 0.5);
	return f + clamp(x - 2.0 * f - 1.0, 0.0, 1.0);
}

#if defined(GROUND_AA) || defined(PAVEMENT_DETAIL)
// How much of a dark edge strip lies on the kerb (in units of the kerb's width), when
// it fades out with a smoothstep centred c from the edge and h either side: c while
// the ramp stays clear of the edge, more once it is widened past it.
float edge_share(float c, float h) {
	float t = max(h - c, 0.0) / (2.0 * h);
	return max(c - h, 0.0) + 2.0 * h * (0.5 - t + t * t * t - 0.5 * t * t * t * t);
}

#endif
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
	float grit = (1.0 - smoothstep(0.004, 0.02, g)) * (1.0 - smoothstep(0.05, 0.2, uw * bl));
	float block_tone = 0.93 + 0.14 * hash12(vec2(floor(u), side * 7.0 + floor(UV2.x * 0.01)));
#if defined(GROUND_AA) || defined(PAVEMENT_DETAIL)
	// Blocks a pixel or more across are one tone each; smaller, they'd be noise.
	block_tone = mix(block_tone, 1.0, smoothstep(0.3, 1.0, uw));
#endif
	vec3 base = paint * (0.83 + 0.27 * clamp(g * 35.0, 0.0, 1.0)) * block_tone;
	base = mix(base, base * 0.45, grit * 0.7);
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
#if defined(GROUND_AA) || defined(PAVEMENT_DETAIL)
	// The rubber at each block's leading edge starts with a jump: ramp it in over a
	// pixel, and use its average once blocks get small.
	float fu = fract(u);
	float saw = (1.0 - smoothstep(0.0, 0.14, fu)) * clamp(fu / max(uw, 1e-4), 0.0, 1.0);
	float lead = mix(saw, 0.07, smoothstep(0.1, 0.3, uw)) * (1.0 - smoothstep(0.25, 0.6, a)) * (0.4 + 0.6 * use);
#else
	float lead = (1.0 - smoothstep(0.0, 0.14, fract(u))) * (1.0 - smoothstep(0.25, 0.6, a)) * (0.4 + 0.6 * use);
#endif
	base = mix(base, rubber_color, lead * 0.4);
	float apex = clamp(abs(meta.a) * 1.4, 0.0, 1.0) * (0.35 + 0.65 * inside);
	float wear_n = 0.75 + 0.5 * texture(noise_map, vec2(s * 0.08 + side, a * 0.6)).g;
	base *= 1.0 - (1.0 - smoothstep(0.26, 0.36, a)) * (0.09 + 0.08 * apex) * mix(1.0, wear_n, 0.4);
#if defined(GROUND_AA) || defined(PAVEMENT_DETAIL)
	// The dark strips along both edges are 2-4 cm. Once that is under a pixel they
	// are spread over the pixel, at a strength that keeps their total darkness,
	// rather than broken into dashes in the distance.
	float aw = fwidth(a);
	float hi = max(0.013, 0.5 * aw);
	float ki = min(0.017 / edge_share(0.017, hi), 1.0);
	base *= 1.0 - 0.58 * ki * (1.0 - smoothstep(0.017 - hi, 0.017 + hi, a));
	float hl = max(0.0075, 0.5 * aw);
	float lip = smoothstep(0.9925 - hl, 0.9925 + hl, a) * min(0.0075 / edge_share(0.0075, hl), 1.0);
#else
	base *= mix(0.42, 1.0, smoothstep(0.004, 0.03, a));
	float lip = smoothstep(0.985, 1.0, a);
#endif
	base = mix(base, base * 0.5, lip);
	float period = bl / ribs_per_block;
	float p = fract(s / period);
	float pw = max(fwidth(s) / period, 1e-4);
#if defined(GROUND_AA) || defined(PAVEMENT_DETAIL)
	// Each rib rises at 0.28 and drops at 0.97, with bevels 3% of a rib wide. Once a
	// pixel is wider, the bevels widen to the pixel, keeping the same rise, and their
	// edges are filtered, so their light and shade average out instead of flashing.
	// Each is measured from its own middle, wrapped to the nearest rib, so a wide
	// bevel isn't cut where one rib ends and the next begins.
	float ew = max(0.03, pw);
	float gq = fract(p - 0.125 + 0.5) - 0.5;
	float top = 1.0 - clamp((0.155 - abs(gq)) / ew + 0.5, 0.0, 1.0);
	float xu = fract(p - 0.28 + 0.5) - 0.5;
	float xd = fract(p - 0.97 + 0.5) - 0.5;
	float slope_h = (aa_band_w(xu, -0.5 * ew, 0.5 * ew, pw) - aa_band_w(xd, -0.5 * ew, 0.5 * ew, pw)) / (ew * period);
#else
	float top = clamp((p - 0.28) / 0.03 + 0.5, 0.0, 1.0) * clamp((0.97 - p) / 0.03 + 0.5, 0.0, 1.0);
	float slope_h = ((p > 0.265 && p < 0.295 ? 1.0 : 0.0) - (p > 0.955 && p < 0.985 ? 1.0 : 0.0)) / (0.03 * period);
#endif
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
#ifdef PAVEMENT_DETAIL
	// Rubbing strips are cast concrete under a thin paint layer. The rib
	// crowns polish first. Chips at the leading edges expose pale stone.
	vec4 damage = texture(noise_map, wp * 0.48);
	float contact = (1.0 - smoothstep(0.13, 0.55, a)) * (0.3 + 0.7 * apex);
	float pressure = clamp(0.6 * contact + 0.44 * rub + 0.85 * lead, 0.0, 1.0);
	float chipped = smoothstep(0.63, 0.74, 0.49 * damage.g + 0.34 * damage.a + 0.17 * dn + 0.19 * pressure + 0.08 * joint);
	chipped *= 1.0 - smoothstep(0.045, 0.25, uw);
	vec3 stone = vec3(0.185, 0.166, 0.144) * clamp(g * 65.0, 0.45, 1.32);
	base = mix(base, stone, chipped);
	base *= 0.79 + 0.33 * damage.r - 0.26 * pressure - 0.22 * joint;
	float damp = clamp(0.25 + 0.46 * damage.r + 0.28 * damage.g + 0.3 * joint + 0.18 * far_groove - 0.14 * pressure, 0.0, 1.0);
#endif
	ALBEDO = base;
	ROUGHNESS = mix(mix(0.62, 0.66, red), 0.7, clamp(rub * 1.5 + grit * 0.7, 0.0, 1.0));
	SPECULAR = 0.1;
#if defined(WET_ROAD) || defined(AFTER_RAIN)
#ifdef PAVEMENT_DETAIL
	ALBEDO *= 0.74 - damp * 0.33;
	ROUGHNESS = 0.39 - 0.25 * damp + 0.21 * chipped + 0.075 * grit;
#else
	ALBEDO *= 0.56;
#ifdef AFTER_RAIN
	// Match the rib shading once several grooves share a pixel.
	groove = groove * rib_vis + far_groove;
#endif
	ROUGHNESS = 0.24 + 0.12 * groove + 0.06 * grit;
#endif
	SPECULAR = 0.38;
#endif
	AO = 1.0 - 0.5 * groove * rib_vis;
#ifdef PAVEMENT_DETAIL
	float relief = 0.48 - 0.24 * pressure + 0.57 * chipped;
#ifdef WET_ROAD
	relief *= 1.0 - 0.62 * damp;
#endif
	n = world_normal(n, gnh.rg, relief);
#else
	n = world_normal(n, gnh.rg, 0.3 + 0.2 * rub);
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION += flood_light(world_pos, n, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	FAR_SHADOW_APPLY(world_pos, n)
	COMPAT_ENCODE_OUTPUT
}
