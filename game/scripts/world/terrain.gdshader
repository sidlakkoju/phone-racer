shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/env_common.gdshaderinc"

uniform sampler2D patch_ar : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D dry_ar : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_ar : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_ar : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D turf_ar : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_nh : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D field : filter_linear, repeat_disable;
uniform sampler2D track_data : filter_linear, repeat_enable;
uniform vec2 field_origin = vec2(0.0);
uniform vec2 field_size = vec2(1.0);
uniform vec2 field_texel = vec2(1.0);
uniform float point_count = 1.0;
uniform float track_length = 1.0;
uniform float half_width = 6.5;
uniform float curb_width = 1.4;
uniform float gravel_gap = 1.5;
uniform float lawn_size = 2.4;
uniform float meadow_size = 3.1;
uniform float detail_near = 25.0;
uniform float detail_far = 40.0;
uniform vec3 lawn_tint : source_color = vec3(0.56, 0.62, 0.46);
uniform vec3 meadow_tint : source_color = vec3(0.57, 0.62, 0.45);
uniform vec3 turf_color : source_color = vec3(0.15, 0.25, 0.15);
uniform vec3 turf_dirt : source_color = vec3(0.2, 0.19, 0.16);
uniform float turf_size = 2.4;
uniform float turf_contrast = 1.0;
uniform vec3 runoff_a : source_color = vec3(0.56, 0.56, 0.54);
uniform vec3 runoff_b : source_color = vec3(0.4, 0.2, 0.18);
uniform float mow_width = 5.0;
uniform float mow_contrast = 0.08;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec4 layer(sampler2D ar_tex, sampler2D nh_tex, vec2 uv, vec2 dx, vec2 dy, float detail, out vec4 nh) {
	if (detail > 0.001) {
		Tiling t = tiling(noise_map, uv, dx, dy);
		vec4 a0 = textureGrad(ar_tex, t.uv_a, t.dx, t.dy);
		vec4 a1 = textureGrad(ar_tex, t.uv_b, t.dx, t.dy);
		float w = tiling_weight(t, a0, a1);
		nh = tiled(nh_tex, t, w);
		return mix(a0, a1, w);
	}
	nh = vec4(0.5, 0.5, 0.9, 0.5);
	float k = textureGrad(noise_map, uv * 0.013, dx * 0.013, dy * 0.013).g;
	return textureGrad(ar_tex, uv + sin(vec2(3.0, 7.0) * floor(k * 8.0)), dx, dy);
}

void fragment() {
	vec2 wp = world_pos.xz;
	vec2 wx = dFdx(wp);
	vec2 wy = dFdy(wp);
	vec3 nrm = normalize(world_nrm);
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(detail_near, detail_far, dist);
	vec2 fuv = ((wp - field_origin) / field_size * (1.0 / field_texel - 1.0) + 0.5) * field_texel;
	vec4 f = texture(field, clamp(fuv, vec2(0.0), vec2(1.0)));
	if (any(lessThan(fuv, vec2(0.0))) || any(greaterThan(fuv, vec2(1.0)))) {
		f = vec4(1000.0, 0.0, 0.0, 0.0);
	}
	float ad = abs(f.r);
	vec4 meta = texture(track_data, vec2((f.g + 0.5) / point_count, 0.75));

	vec4 n_big = texture(noise_map, wp * 0.0021);
	float n_lo = n_big.r;
	float n_mid = n_big.g;
	float n_cell = n_big.b;
	float n_hi = texture(noise_map, wp * 0.05).a;

	float near = 1.0 - smoothstep(26.0 + 10.0 * n_mid, 34.0 + 12.0 * n_mid, ad);
	vec3 albedo = vec3(0.0);
	vec4 nh = vec4(0.5, 0.5, 0.9, 0.5);
	float ao = 1.0;

	if (near > 0.001) {
		vec4 ln;
		vec4 la = layer(lawn_ar, lawn_nh, wp / lawn_size, wx / lawn_size, wy / lawn_size, detail, ln);
		vec2 mow_dir = vec2(0.8, 0.6);
		float band = fract(dot(wp, mow_dir) / (2.0 * mow_width));
		float stripe_sign = band < 0.5 ? 1.0 : -1.0;
		float soft = smoothstep(0.0, 0.04, band) * (1.0 - smoothstep(0.46, 0.5, band)) + smoothstep(0.5, 0.54, band) * (1.0 - smoothstep(0.96, 1.0, band));
		vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		float facing = dot(normalize(-view_w.xz + vec2(1e-4)), mow_dir);
		float mow = 1.0 + mow_contrast * stripe_sign * (0.35 + 0.65 * facing) * mix(0.5, 1.0, soft);
		vec3 hue = mix(vec3(0.92, 1.0, 0.9), vec3(1.08, 1.02, 0.82), n_lo) * (0.86 + 0.26 * n_mid);
		albedo += la.rgb * lawn_tint * mow * hue * near;
		nh += (ln - vec4(0.5, 0.5, 0.9, 0.5)) * near;
		ao *= mix(1.0, la.a, 0.5 * near * detail);
	}
	if (near < 0.999) {
		vec4 mn;
		vec4 ma = layer(meadow_ar, meadow_nh, wp / meadow_size, wx / meadow_size, wy / meadow_size, detail, mn);
		vec3 meadow = ma.rgb * meadow_tint * (0.72 + 0.45 * n_mid) * mix(vec3(0.9, 1.0, 0.92), vec3(1.12, 1.03, 0.8), n_lo) * (0.9 + 0.2 * n_hi);
		float far = 1.0 - near;
		albedo += meadow * far;
		nh += (mn - vec4(0.5, 0.5, 0.9, 0.5)) * far;
		ao *= mix(1.0, ma.a, 0.5 * far * detail);
	}

	float dry = smoothstep(0.66, 0.9, n_lo * 0.7 + n_mid * 0.45) * (1.0 - 0.75 * near) * 0.45;
	if (dry > 0.001) {
		vec4 da = textureGrad(dry_ar, wp / 3.3, wx / 3.3, wy / 3.3);
		albedo = mix(albedo, da.rgb * vec3(0.85, 0.82, 0.7), dry);
	}

	float slope = 1.0 - nrm.y;
	float rock = smoothstep(0.2, 0.34, slope + (n_mid - 0.5) * 0.18);
	float corner = abs(meta.a);
	float inside = clamp(-sign(meta.a) * sign(f.r), 0.0, 1.0);
	float verge = (1.0 - smoothstep(half_width + curb_width + 0.5, half_width + curb_width + 4.0 + 2.0 * n_hi, ad)) * step(half_width, ad);
	float cut = verge * corner * (0.35 + 0.65 * inside) * smoothstep(0.35, 0.65, n_hi + n_mid * 0.3);
	float dirt = smoothstep(0.8, 0.9, n_lo * 0.5 + n_cell * 0.15 + n_mid * 0.45) * (1.0 - near) * 0.45 + smoothstep(0.16, 0.26, slope + (n_hi - 0.5) * 0.1) * (1.0 - rock) * 0.6 + cut * 0.9;
	dirt = clamp(dirt, 0.0, 1.0);
	if (dirt > 0.001) {
		vec4 da = textureGrad(dirt_ar, wp / 3.0, wx / 3.0, wy / 3.0);
		vec4 dn = textureGrad(dirt_nh, wp / 3.0, wx / 3.0, wy / 3.0);
		float hb = clamp(dirt * 1.6 - 0.3 + (dn.a - 0.5) * 0.8, 0.0, 1.0);
		albedo = mix(albedo, da.rgb, hb);
		nh = mix(nh, dn, hb);
	}
	if (rock > 0.001) {
		vec3 bw = pow(abs(nrm), vec3(4.0));
		bw /= bw.x + bw.y + bw.z;
		vec3 px = dFdx(world_pos) / 6.0;
		vec3 py = dFdy(world_pos) / 6.0;
		vec4 ra = textureGrad(rock_ar, world_pos.zy / 6.0, px.zy, py.zy) * bw.x + textureGrad(rock_ar, wp / 6.0, px.xz, py.xz) * bw.y + textureGrad(rock_ar, world_pos.xy / 6.0, px.xy, py.xy) * bw.z;
		vec4 rn = textureGrad(rock_nh, wp / 6.0, px.xz, py.xz);
		float hb = clamp(rock * 1.5 - 0.25 + (rn.a - 0.5) * 0.9, 0.0, 1.0);
		albedo = mix(albedo, ra.rgb * vec3(0.95, 0.93, 0.9), hb);
		nh = mix(nh, rn, hb);
	}

	float turf_edge = half_width + curb_width + gravel_gap;
	float turf = step(0.5, meta.r) * aa_band(ad, half_width + curb_width - 0.05, turf_edge) * (1.0 - step(0.5, f.a));
	float turf_rough = 1.0;
	if (turf > 0.001) {
		float across = ad - half_width - curb_width;
		vec2 tuv = vec2(wp.x + wp.y, wp.x - wp.y) * (0.7071 / turf_size);
		vec2 tdx = vec2(wx.x + wx.y, wx.x - wx.y) * (0.7071 / turf_size);
		vec2 tdy = vec2(wy.x + wy.y, wy.x - wy.y) * (0.7071 / turf_size);
		vec4 ta = textureGrad(turf_ar, tuv, tdx, tdy);
		vec4 tn = textureGrad(turf_nh, tuv, tdx, tdy);
		float fib = 1.0 + (ta.r - 0.5) * 2.0 * turf_contrast;
		float near_curb = 1.0 - smoothstep(0.0, 0.7, across);
		float corner_k = clamp(abs(meta.a) * 1.5, 0.0, 1.0);
		float n_scuff = textureGrad(noise_map, wp * 0.09, wx * 0.09, wy * 0.09).a;
		float wear = clamp(smoothstep(0.45, 0.8, n_scuff * 0.7 + n_mid * 0.4) * (0.35 + 0.65 * near_curb) * (0.4 + 0.6 * corner_k), 0.0, 1.0);
		float scuff = smoothstep(0.66, 0.82, textureGrad(noise_map, wp * 0.21 + vec2(0.0, across * 0.6), wx * 0.21, wy * 0.21).b) * (0.3 + 0.7 * corner_k);
		float pellet = step(0.9, hash12(floor(wp * 70.0))) * detail * (0.4 + 0.6 * wear);
		vec3 tc = turf_color * fib * (0.9 + 0.2 * n_mid);
		tc = mix(tc, mix(tc, vec3(dot(tc, vec3(0.33))), 0.45) * 1.25, wear * 0.7);
		tc = mix(tc, vec3(0.035, 0.035, 0.033), max(scuff * 0.55, pellet * 0.6));
		tc = mix(tc, turf_dirt * fib, near_curb * near_curb * 0.75);
		float seam = aa_band(across, gravel_gap - 0.035, gravel_gap) * 0.35;
		tc *= 1.0 - seam;
		albedo = mix(albedo, tc, turf);
		nh = mix(nh, vec4(tn.rg, tn.b, tn.a), turf * mix(1.0, 0.55, wear));
		ao = mix(ao, ao * mix(1.0, ta.a, 0.6 * detail), turf);
		turf_rough = mix(1.0, mix(0.9, 0.74, wear), turf);
	}

	float gravel = smoothstep(0.3, 0.7, f.b + (n_hi - 0.5) * 0.45);
	if (gravel > 0.001) {
		vec4 gn;
		vec4 ga = layer(gravel_ar, gravel_nh, wp / 2.0, wx / 2.0, wy / 2.0, detail, gn);
		float hb = clamp(gravel * 1.4 - 0.2 + (gn.a - 0.5) * 0.6, 0.0, 1.0);
		float rake = 0.9 + 0.1 * sin(f.r * 31.0 + n_hi * 3.0);
		albedo = mix(albedo, ga.rgb * (0.4 + 0.14 * n_mid) * vec3(1.0, 0.94, 0.86) * rake, hb);
		nh = mix(nh, vec4(gn.rg, max(gn.b, 0.8), gn.a), hb);
		ao = mix(ao, ga.a, hb * 0.7 * detail);
	}

	float runoff = aa_band(f.a, 0.5, 2.0);
	float uw = fwidth(dot(wp, vec2(0.6, 0.8)) / 1.4);
	if (runoff > 0.001) {
		vec4 pa = textureGrad(patch_ar, wp / 2.7, wx / 2.7, wy / 2.7);
		vec4 pn = textureGrad(patch_nh, wp / 2.7, wx / 2.7, wy / 2.7);
		float u = dot(wp, vec2(0.6, 0.8)) / 1.4;
		float band = mod(floor(u), 2.0);
		float edge = aa_band_w(fract(u), 0.03, 0.97, uw);
		vec3 paint = mix(runoff_a, runoff_b, band);
		float wear = smoothstep(0.5, 0.8, n_hi * 0.6 + textureGrad(noise_map, wp * 0.4, wx * 0.4, wy * 0.4).a * 0.5 + n_mid * 0.15);
		vec3 tarmac = pa.rgb * 0.9;
		vec3 faded = mix(paint, tarmac * 1.4, 0.3) * (0.72 + 0.4 * pa.r);
		vec3 painted = mix(tarmac, mix(faded, tarmac, wear * 0.8), edge * 0.9);
		albedo = mix(albedo, painted, runoff);
		nh = mix(nh, vec4(pn.rg, mix(0.6, pn.b, wear), pn.a), runoff);
	}

	float grassy = (1.0 - max(max(gravel, runoff), rock)) * (1.0 - turf);
	ALBEDO = albedo;
	ROUGHNESS = clamp(max(nh.b, 0.86 * grassy) * mix(1.0, turf_rough, turf), 0.3, 1.0);
	SPECULAR = mix(mix(0.4, 0.22, grassy), 0.32, turf);
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	vec3 n = detail > 0.001 ? world_normal(nrm, nh.rg, detail) : nrm;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
