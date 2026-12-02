shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/env_common.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D patch_ar : source_color, DETAIL_FILTER, repeat_enable;
uniform sampler2D patch_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D track_data : filter_linear, repeat_enable;
global uniform vec4 gfx_detail;
uniform float point_count = 1.0;
uniform float track_length = 1.0;
uniform float half_width = 6.5;
uniform float curb_width = 1.4;
uniform float grid_first = 8.0;
uniform float grid_step = 7.5;
uniform float grid_side = 2.8;
uniform float grid_slots = 12.0;
uniform float asphalt_size = 3.2;
uniform vec3 asphalt_tint : source_color = vec3(0.86, 0.86, 0.9);
uniform float asphalt_gain = 1.25;
uniform vec3 paint_white : source_color = vec3(0.86, 0.86, 0.84);
uniform vec3 rubber_color : source_color = vec3(0.035, 0.035, 0.038);
uniform float pit_side = 0.0;
uniform vec4 pit_lane = vec4(11.5, 25.0, -90.0, 50.0);

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float paint_wear(vec2 p, float rubber) {
	float n = texture(noise_map, p * 0.9).a;
	float m = texture(noise_map, p * 0.11).g;
	return clamp(1.0 - smoothstep(0.62, 0.8, n * 0.6 + m * 0.5 + rubber * 0.55), 0.0, 1.0);
}

float grid_paint(float s, float d, vec2 w) {
	float behind = track_length - s;
	float k = clamp(floor((behind - grid_first + 3.75) / grid_step + 0.5), 0.0, grid_slots - 1.0);
	float c = grid_first + k * grid_step;
	float lat = mod(k, 2.0) < 0.5 ? -grid_side : grid_side;
	vec2 p = vec2(behind - c, d - lat);
	float paint = aa_box_w(p, vec2(-2.75, -1.25), vec2(-2.6, 1.25), w);
	paint = max(paint, aa_box_w(p, vec2(-2.75, -1.25), vec2(-1.6, -1.1), w));
	paint = max(paint, aa_box_w(p, vec2(-2.75, 1.1), vec2(-1.6, 1.25), w));
	return paint;
}

void fragment() {
	float s = UV.x;
	float d = UV.y;
	vec2 sdw = vec2(fwidth(s), fwidth(d));
	float fi = UV2.x;
	vec2 tu = vec2((fi + 0.5) / point_count, 0.25);
	vec4 line = texture(track_data, tu);
	vec4 meta = texture(track_data, vec2(tu.x, 0.75));
	vec2 wp = world_pos.xz;
	vec2 wx = dFdx(wp);
	vec2 wy = dFdy(wp);

	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(gfx_detail.x, gfx_detail.y, dist);
	Tiling t = tiling(noise_map, wp / asphalt_size, wx / asphalt_size, wy / asphalt_size);
	vec4 ar;
	vec4 nh;
	if (detail > 0.001) {
		vec4 nh_a = textureGrad(asphalt_nh, t.uv_a, t.dx, t.dy);
		vec4 nh_b = textureGrad(asphalt_nh, t.uv_b, t.dx, t.dy);
		float tw = tiling_weight(t, nh_a, nh_b);
		nh = mix(nh_a, nh_b, tw);
		ar = tiled(asphalt_ar, t, tw);
	} else {
		nh = vec4(0.5, 0.5, textureGrad(asphalt_nh, t.uv_a, t.dx, t.dy).b, 0.5);
		ar = textureGrad(asphalt_ar, t.uv_a, t.dx, t.dy);
	}

	vec4 n_big = texture(noise_map, wp * 0.0045);
	float macro = n_big.r;
	float meso = n_big.g;
	vec3 albedo = ar.rgb * asphalt_tint * asphalt_gain * (0.86 + 0.26 * macro) * (0.93 + 0.14 * meso);
	float rough = clamp(nh.b * 1.05 + 0.05, 0.0, 1.0);
	float nstr = detail;
	float ao = mix(1.0, ar.a, 0.6 * detail);

	float cell = floor(s / 31.0);
	vec4 h = hash42(vec2(cell, 7.0));
	float patch_mask = 0.0;
	float seam = 0.0;
	if (h.x < 0.42) {
		vec4 h2 = hash42(vec2(cell, 13.0));
		float ps = cell * 31.0 + h.y * 14.0;
		float pl = 3.0 + h.z * 13.0;
		float pw = 2.2 + h2.x * 4.5;
		float pd = mix(-half_width + 0.4, half_width - 0.4 - pw, h.w);
		vec2 q = vec2(s - ps, d - pd);
		float wob = (textureGrad(noise_map, wp * 0.35, wx * 0.35, wy * 0.35).a - 0.5) * 0.25;
		patch_mask = aa_box_w(q + wob, vec2(0.0, 0.0), vec2(pl, pw), sdw);
		float border = aa_box_w(q + wob, vec2(-0.04, -0.04), vec2(pl + 0.04, pw + 0.04), sdw) - aa_box_w(q + wob, vec2(0.03, 0.03), vec2(pl - 0.03, pw - 0.03), sdw);
		seam = max(seam, border);
		if (patch_mask > 0.001) {
			vec2 puv = wp / 2.7 + h2.yz * 7.0;
			vec4 par = textureGrad(patch_ar, puv, wx / 2.7, wy / 2.7);
			vec4 pnh = textureGrad(patch_nh, puv, wx / 2.7, wy / 2.7);
			vec3 palb = albedo * mix(0.62, 0.85, h2.w) * (0.75 + 0.5 * par.r / max(dot(par.rgb, vec3(0.333)), 0.02));
			albedo = mix(albedo, palb, patch_mask);
			rough = mix(rough, clamp(pnh.b + 0.02, 0.0, 1.0), patch_mask);
			nh = mix(nh, pnh, patch_mask);
		}
	}
	float joint = aa_band_w(d, -0.54, -0.515, sdw.y) * (0.4 + 0.4 * meso);
	seam = max(seam, joint * 0.5);
	float crack_n = texture(noise_map, wp * vec2(0.07, 0.07)).b;
	float crack = aa_band(fract(crack_n * 23.0), 0.49, 0.5) * step(0.86, hash12(floor(wp / 9.0))) * 0.45;
	seam = max(seam, crack);
	albedo = mix(albedo, vec3(0.02, 0.02, 0.022), seam);
	rough = mix(rough, 0.82, seam);

	float dl = d - line.r;
	float wide = exp(-dl * dl / (2.0 * 1.25 * 1.25));
	float tracks = exp(-pow(abs(dl) - 0.78, 2.0) / (2.0 * 0.32 * 0.32));
	float streaky = 0.75 + 0.5 * texture(noise_map, vec2(s * 0.01, d * 0.35)).a;
	float rubber = clamp((0.45 * wide + 0.55 * tracks) * (0.7 + 0.35 * abs(meta.a) + 0.4 * line.b + 0.35 * line.a) * streaky, 0.0, 1.0);
	albedo = mix(albedo, rubber_color, rubber * 0.7);
	rough = mix(rough, 0.6, rubber * 0.75);
	nstr *= 1.0 - 0.45 * rubber;

	float corner = abs(meta.a);
	float outside = clamp(dl * sign(meta.a), 0.0, 10.0);
	float marble_zone = smoothstep(1.7, 2.6, abs(dl)) * corner * (0.35 + 0.65 * smoothstep(0.0, 2.0, outside));
	marble_zone *= 1.0 - smoothstep(half_width - 0.6, half_width - 0.1, abs(d));
	if (marble_zone > 0.01) {
		vec2 g = wp * 34.0;
		float dots = step(0.86 - 0.12 * marble_zone, hash12(floor(g))) * marble_zone;
		float cluster = smoothstep(0.35, 0.7, textureGrad(noise_map, wp * 0.18, wx * 0.18, wy * 0.18).a);
		dots *= 0.4 + 0.6 * cluster;
		albedo = mix(albedo, vec3(0.02), dots * 0.85);
		rough = mix(rough, 0.95, dots);
		albedo = mix(albedo, albedo * 0.82, marble_zone * cluster * 0.5);
	}

	float brake = line.b;
	if (brake > 0.01) {
		float skid = 0.0;
		for (int k = 0; k < 3; k++) {
			float len = 9.0 + float(k) * 4.0;
			float u = s / len + float(k) * 0.37;
			float c = floor(u);
			vec4 r = hash42(vec2(c, float(k) * 5.1 + 1.0));
			if (r.x > brake * 1.2) {
				continue;
			}
			float fu = fract(u);
			float env = smoothstep(0.0, 0.08, fu) * (1.0 - smoothstep(0.55 + 0.4 * r.w, 1.0, fu));
			float lane = (r.y - 0.5) * 2.2 + (fu - 0.5) * (r.z - 0.5) * 0.8;
			float x = dl - lane;
			float tyre = 0.12;
			float m = max(aa_band_w(x, -0.8 - tyre, -0.8 + tyre, sdw.y), aa_band_w(x, 0.8 - tyre, 0.8 + tyre, sdw.y));
			skid = max(skid, m * env * (0.45 + 0.5 * r.z));
		}
		skid *= 0.7 + 0.3 * textureLod(noise_map, vec2(s * 0.3, d * 3.0), 2.0).a;
		albedo = mix(albedo, rubber_color, skid * 0.75);
		rough = mix(rough, 0.55, skid);
	}

	float ad = abs(d);
	float edge = aa_band(ad, half_width - 0.3, half_width - 0.05);
	float finish = aa_band(s < track_length * 0.5 ? s : s - track_length, -0.5, 0.5);
	float checker = mod(floor((s < track_length * 0.5 ? s : s - track_length) / 0.5 + 10.0) + floor(d / 0.5 + 40.0), 2.0);
	float finish_white = finish * checker * aa_band(ad, 0.0, half_width - 0.05);
	float finish_black = finish * (1.0 - checker) * aa_band(ad, 0.0, half_width - 0.05);
	float grid = 0.0;
	if (s > track_length - grid_first - grid_step * grid_slots - 5.0) {
		grid = grid_paint(s, d, sdw);
	}
	float pit_paint = 0.0;
	if (pit_side != 0.0 && d * pit_side > half_width) {
		float pd = d * pit_side;
		float sr = s < track_length * 0.5 ? s : s - track_length;
		pit_paint = aa_band_w(pd, pit_lane.x + 6.0, pit_lane.x + 6.15, sdw.y) * step(pit_lane.z, sr) * step(sr, pit_lane.w);
		float box = mod(sr - pit_lane.z, 8.0);
		pit_paint = max(pit_paint, aa_band_w(box, 0.0, 0.12, sdw.x) * aa_band_w(pd, pit_lane.x + 6.3, pit_lane.y - 0.4, sdw.y) * step(pit_lane.z + 10.0, sr) * step(sr, pit_lane.w - 10.0));
	}
	float paint = max(max(max(edge, grid), finish_white), pit_paint) * paint_wear(wp, rubber);
	albedo = mix(albedo, paint_white * (0.92 + 0.08 * meso), paint);
	albedo = mix(albedo, vec3(0.012), finish_black);
	rough = mix(rough, 0.58, max(paint, finish_black));
	nstr *= 1.0 - 0.7 * max(paint, finish_black);

	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = 0.45;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	vec3 n = nstr > 0.001 ? world_normal(normalize(world_nrm), nh.rg, nstr) : normalize(world_nrm);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
