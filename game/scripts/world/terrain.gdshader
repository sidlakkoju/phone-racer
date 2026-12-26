shader_type spatial;
render_mode cull_disabled;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
// WebGL allows 16 textures per draw (Safari, Chrome on Macs and phones) and the
// renderer takes up to three of them, more than this shader's 23 at night. The
// web version goes without the detail normal maps and the floodlight car shadows
// on the grass: NH() stands in for a normal map read, and NHT() passes the
// colour map in place of a normal map. The normal maps aren't even declared
// there, since a declared sampler takes a unit whether it is read or not.
#define NH(tex, uv, dx, dy) NH_FLAT
#define NHT(nh, ar) ar
#define NO_FLOOD_CARS
#else
#define NH(tex, uv, dx, dy) textureGrad(tex, uv, dx, dy)
#define NHT(nh, ar) nh
#endif
#define NH_FLAT vec4(0.5, 0.5, 0.9, 0.5)

#include "res://scripts/world/env_common.gdshaderinc"
#include "res://scripts/world/grass.gdshaderinc"
#include "res://scripts/world/wild.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D asphalt_nh : DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D lawn_nh : DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D meadow_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D dry_ar : source_color, DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D dirt_ar : source_color, DETAIL_FILTER, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D dirt_nh : DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D rock_ar : source_color, DETAIL_FILTER, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D rock_nh : DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D turf_ar : filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D turf_nh : filter_linear_mipmap_anisotropic, repeat_enable;
#endif
uniform sampler2D gravel_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D gravel_nh : DETAIL_FILTER, repeat_enable;
#endif
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D field : filter_linear, repeat_disable;
uniform float data_rows = 4.0;
uniform sampler2D track_data : filter_linear, repeat_enable;
uniform vec2 field_origin = vec2(0.0);
uniform vec2 field_size = vec2(1.0);
uniform vec2 field_texel = vec2(1.0);
uniform float point_count = 1.0;
uniform float half_width = 6.5;
uniform float curb_width = 1.4;
uniform float gravel_gap = 1.5;
uniform float lawn_size = 2.4;
uniform float meadow_size = 3.1;
global uniform vec4 gfx_detail;
uniform vec3 lawn_tint : source_color = vec3(0.57, 0.645, 0.775);
uniform vec3 meadow_tint : source_color = vec3(0.65, 0.67, 0.83);
uniform vec3 turf_color : source_color = vec3(0.16, 0.27, 0.15);
uniform float turf_size = 1.6;
uniform float turf_contrast = 1.5;
uniform vec3 runoff_a = vec3(0.72, 0.72, 0.7);
uniform vec3 runoff_b = vec3(0.34, 0.006, 0.018);
uniform float runoff_paint = 3.0;
uniform vec3 asphalt_tint : source_color = vec3(0.84, 0.86, 0.92);
uniform float stripe_width = 1.6;
uniform float stripe_slant = 0.9;
uniform vec3 gravel_tint : source_color = vec3(1.0, 0.91, 0.79);
uniform float gravel_gain = 0.3;
uniform float gravel_size = 0.75;
uniform float gravel_sat = 0.7;
uniform float gravel_contrast = 1.7;
uniform float mow_width = 1.8;
uniform float mow_contrast = 0.045;

// Baked contact underneath the distant trees. This is a vertex lookup
// so it doesn't take a fragment sampler from the WebGL surface layers.
uniform sampler2D canopy_shade : filter_linear, repeat_disable, hint_default_white;
uniform vec4 woodland_rect = vec4(0.0, 0.0, 1.0, 1.0);
varying float shade;
uniform bool has_footings = false;
varying float bank_soil;
varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 cover = textureLod(canopy_shade, (world_pos.xz - woodland_rect.xy) / woodland_rect.zw, 0.0).rg;
	shade = cover.r;
	bank_soil = has_footings ? cover.g : 0.0;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec4 layer(sampler2D ar_tex, sampler2D nh_tex, vec2 uv, vec2 dx, vec2 dy, float detail, out vec4 nh) {
	Tiling t = tiling(noise_map, uv, dx, dy);
	vec4 a0 = lin4(textureGrad(ar_tex, t.uv_a, t.dx, t.dy));
	vec4 a1 = lin4(textureGrad(ar_tex, t.uv_b, t.dx, t.dy));
	if (detail > 0.001) {
		float w = tiling_weight(t, a0, a1);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		nh = NH_FLAT;
#else
		nh = tiled(nh_tex, t, w);
#endif
		return mix(a0, a1, w);
	}
	nh = NH_FLAT;
	return mix(a0, a1, smoothstep(0.0, 1.0, t.f));
}

vec4 stochastic(sampler2D ar_tex, sampler2D nh_tex, vec2 uv, vec2 dx, vec2 dy, out vec4 nh) {
	vec2 c = uv / 2.3 - 0.5;
	vec2 ic = floor(c);
	vec2 fc = fract(c);
	vec2 wv = fc * fc * (3.0 - 2.0 * fc);
	vec4 sa[4];
	vec4 sn[4];
	float score[4];
	float top = -10.0;
	for (int k = 0; k < 4; k++) {
		vec2 o = vec2(float(k & 1), float(k >> 1));
		float w = (o.x > 0.5 ? wv.x : 1.0 - wv.x) * (o.y > 0.5 ? wv.y : 1.0 - wv.y);
		vec4 h = hash42(ic + o + 17.0);
		float a = h.x * 6.2831853;
		mat2 r = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
		vec2 u = r * uv + h.yz * 13.0;
		sa[k] = lin4(textureGrad(ar_tex, u, r * dx, r * dy));
		sn[k] = NH(nh_tex, u, r * dx, r * dy);
		sn[k].rg = transpose(r) * (sn[k].rg - 0.5) + 0.5;
		score[k] = sn[k].a + w * 1.2;
		top = max(top, score[k]);
	}
	vec4 acc = vec4(0.0);
	vec4 nacc = vec4(0.0);
	float wsum = 0.0;
	for (int k = 0; k < 4; k++) {
		float b = max(score[k] - top + 0.12, 0.0);
		acc += b * sa[k];
		nacc += b * sn[k];
		wsum += b;
	}
	nh = nacc / max(wsum, 1e-4);
	return acc / max(wsum, 1e-4);
}

void fragment() {
	vec2 wp = world_pos.xz;
	vec2 wx = dFdx(wp);
	vec2 wy = dFdy(wp);
#ifdef GROUND_AA
	// The pixel's footprint on the ground (m), for fading sub-pixel dots.
	float foot = length(wx) + length(wy);
#endif
	vec3 nrm = normalize(world_nrm);
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(gfx_detail.z, gfx_detail.w, dist);
	vec2 fuv = ((wp - field_origin) / field_size * (1.0 / field_texel - 1.0) + 0.5) * field_texel;
	vec2 f = texture(field, clamp(fuv, vec2(0.0), vec2(1.0))).rg;
	if (any(lessThan(fuv, vec2(0.0))) || any(greaterThan(fuv, vec2(1.0)))) {
		f = vec2(1000.0, 0.0);
	}
	// Two overlapping roads can have the same lateral offset and be
	// hundreds of stations apart. Don't blend paint from a third corner
	// into the grass where the ground switches to the other road.
	vec2 rate = fwidth(f) / max(length(wx) + length(wy), 1e-4);
	if (rate.x > 6.0 || rate.y > 6.0) {
		f = vec2(1000.0, 0.0);
	}
	float lat = f.r;
	float ad = abs(lat);
	float tx = (f.g + 0.5) / point_count;
	vec4 meta = texture(track_data, vec2(tx, 1.5 / data_rows));
	vec4 edges = texture(track_data, vec2(tx, 2.5 / data_rows));
	// Raised fill shares the outfield material. Don't project the kerbs,
	// worn shoulder or gravel of a road underneath onto the tunnel roof.
	float raised = smoothstep(0.02, 0.45, UV2.x);
	ad = mix(ad, max(ad, half_width + curb_width + 4.0), raised);
	meta *= 1.0 - raised;
	edges.rgb *= 1.0 - raised;

	vec4 n_big = texture(noise_map, wp * 0.0021);
	float n_lo = n_big.r;
	float n_mid = n_big.g;
	float n_cell = n_big.b;
	vec4 clumps = texture(noise_map, wp * 0.05);
	float n_hi = clumps.a;

	float near = 1.0 - smoothstep(14.0 + 8.0 * n_mid, 25.0 + 14.0 * n_mid, ad);
	vec3 albedo = vec3(0.0);
	vec4 nh = vec4(0.5, 0.5, 0.9, 0.5);
	float ao = 1.0;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float growth = 0.0;
#endif

	// Broad, broken swaths in the cut grass. Filter even on mobile where
	// a regular unfiltered pattern beats against the road at grazing angles.
	float mow_k = (ad + 1.8 * n_mid + 0.75 * clumps.r + 0.3 * clumps.g) / (2.0 * mow_width);
	float mow_w = fwidth(mow_k);
	if (near > 0.001) {
		vec4 ln;
		vec4 la = layer(lawn_ar, NHT(lawn_nh, lawn_ar), wp / lawn_size, wx / lawn_size, wy / lawn_size, detail, ln);
		float lay = smoothstep(0.23, 0.7, clumps.r) * (1.0 - smoothstep(0.025, 0.07, 1.0 - nrm.y));
		float mow = 1.0 + mow_contrast * lay * sin(TAU * mow_k) * (1.0 - smoothstep(0.18, 0.48, mow_w));
		// Use the packed height and AO to separate light tips from thatch.
		vec3 lc = la.rgb * lin3(lawn_tint);
		float contrast = 0.6 * (la.a - 0.81);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		growth += near * la.a;
#else
		contrast += 0.76 * (ln.a - 0.34);
#endif
		lc *= 1.0 + detail * contrast;
		albedo += lc * mow * near;
		nh += (ln - vec4(0.5, 0.5, 0.9, 0.5)) * near;
		ao *= mix(1.0, la.a, 0.5 * near * detail);
	}
	if (near < 0.999) {
		vec4 mn;
		vec4 ma = layer(meadow_ar, NHT(meadow_nh, meadow_ar), wp / meadow_size, wx / meadow_size, wy / meadow_size, detail, mn);
		vec3 meadow = ma.rgb * lin3(meadow_tint);
		float far = 1.0 - near;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		growth += far * ma.a;
#endif
		albedo += meadow * far;
		nh += (mn - vec4(0.5, 0.5, 0.9, 0.5)) * far;
		ao *= mix(1.0, ma.a, 0.5 * far * detail);
	}

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Recover shallow grass relief from the existing occlusion channel.
	// Solve in ground coordinates so the light stays put as the view
	// turns. Mip filtering flattens the gradient in the distance.
	vec2 dh = vec2(dFdx(growth), dFdy(growth)) * 0.007;
	float area = wx.x * wy.y - wx.y * wy.x;
	vec2 slope_xz = vec2(wy.y * dh.x - wx.y * dh.y, wx.x * dh.y - wy.x * dh.x);
	slope_xz *= sign(area) / max(abs(area), 0.000001);
	nh.rg += vec2(-0.5, 0.5) * clamp(slope_xz, vec2(-0.22), vec2(0.22));
#endif

	// A worn fringe where the mower and tyres track the edge. Its width
	// follows the clumps rather than a straight band of paint.
	float edge = ad - half_width;
	float fringe = 0.1 + 0.52 * n_hi + 0.34 * clumps.g;
	vec2 worn_edges = 1.0 - smoothstep(vec2(0.0), vec2(fringe), abs(vec2(edge, edge - curb_width)));
	float worn = mix(worn_edges.x, worn_edges.y, meta.g);
	albedo *= grass_tone(n_big, clumps, 1.0 - near);
	albedo *= mix(vec3(1.0), vec3(1.38, 0.88, 0.81), worn);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	// Reuse the close-range detail sample for straw amongst the blades.
	// WebGL keeps the colour variation without needing another texture unit.
	float dry = detail * (0.4 * worn + 0.26 * smoothstep(0.54, 0.9, clumps.g + (n_hi - 0.5) * 0.4));
	if (dry > 0.001) {
		vec3 straw = textureGrad(dry_ar, wp / 3.3, wx / 3.3, wy / 3.3).rgb;
		albedo = mix(albedo, straw * vec3(0.56, 0.53, 0.46), dry);
	}
#endif

#ifdef WIND_IN_GRASS
	// Where the blades fade below pixel size, the cut and uncut
	// swaths still read through their shadows and changes in grain.
	float tall = sward_height(clumps);
	float thatch = (0.32 + 0.68 * tall) * near * (1.0 - 0.72 * worn);
	albedo *= (0.93 + 0.24 * (clumps.r - 0.5) - 0.29 * thatch);
	ao *= 1.0 - 0.42 * thatch;
#else
	// Keep a trace of the shaded roots beyond the short blade draw.
	float thatch = sward_height(clumps) * (1.0 - 0.72 * worn);
	albedo *= 0.95 + 0.19 * (clumps.r - 0.5) - 0.23 * thatch;
	ao *= 1.0 - 0.22 * thatch;
#endif
	// Beyond the woods the country is open, on tracks that have a Frontier.
	float wild = tended.z > tended.x ? wild_share(wp, n_big, clumps) * (1.0 - near) : 0.0;
	if (wild > 0.0) {
		vec3 photo = lin4(textureGrad(meadow_ar, wp / 3.1, wx / 3.1, wy / 3.1)).rgb;
		albedo = mix(albedo, wild_ground(photo, n_big, texture(noise_map, wild_drift(wp)), clumps), wild);
	}
	float slope = 1.0 - nrm.y;
	float rock = smoothstep(0.34, 0.48, slope + (n_mid - 0.5) * 0.1);
	float corner = abs(meta.a);
	float inside = clamp(-sign(meta.a) * sign(lat), 0.0, 1.0);
	float verge = (1.0 - smoothstep(half_width + curb_width + 0.5, half_width + curb_width + 4.0 + 2.0 * n_hi, ad)) * step(half_width, ad);
	float cut = verge * corner * inside * smoothstep(0.55, 0.8, n_hi + n_mid * 0.3);
	float dirt = smoothstep(0.86, 0.94, n_lo * 0.5 + n_cell * 0.15 + n_mid * 0.45) * (1.0 - near) * 0.05 + smoothstep(0.36, 0.46, slope + (n_hi - 0.5) * 0.1) * (1.0 - rock) * 0.25 * (1.0 - near) + cut * 0.15;
	// A strip of disturbed earth at each pile cap, broken into outcrops
	// farther up the cut. Reuse the outfield noise and rock projection.
	if (bank_soil > 0.0) {
		float patch = (clumps.r - 0.5) * 0.55 + (clumps.g - 0.5) * 0.32 + (n_hi - 0.5) * 0.18;
		float bank = smoothstep(0.0, 0.48, bank_soil);
		float apron = smoothstep(0.57, 0.96, bank_soil + patch * 0.69);
		float exposure = slope + 0.7 * patch;
		rock = max(rock, bank * smoothstep(0.24, 0.42, exposure));
		dirt = max(dirt, max(apron, bank * 0.68 * smoothstep(0.11, 0.34, exposure)));
	}
	// Worn shoulders expose earth where the grass thins out. Follow
	// the tuft mask and leave a soft contact line at the tarmac.
	float scuff = worn * smoothstep(0.25, 0.77, 0.64 * clumps.g + 0.36 * (1.0 - n_hi) + 0.12 * corner);
	albedo *= 1.0 - 0.25 * worn * worn;
	dirt = clamp(dirt + 0.77 * scuff, 0.0, 1.0);
	if (dirt > 0.001) {
		vec4 da = lin4(textureGrad(dirt_ar, wp / 3.0, wx / 3.0, wy / 3.0));
		vec4 dn = NH(dirt_nh, wp / 3.0, wx / 3.0, wy / 3.0);
		float hb = clamp(dirt * 1.6 - 0.3 + (dn.a - 0.5) * 0.8, 0.0, 1.0);
		vec3 earth = mix(da.rgb, vec3(dot(da.rgb, vec3(0.28, 0.53, 0.19))) * vec3(0.84, 0.8, 0.74), bank_soil * 0.73);
		albedo = mix(albedo, earth, hb);
		nh = mix(nh, dn, hb);
	}
	if (rock > 0.001) {
		vec3 bw = pow(abs(nrm), vec3(4.0));
		bw /= bw.x + bw.y + bw.z;
		vec3 px = dFdx(world_pos) / 6.0;
		vec3 py = dFdy(world_pos) / 6.0;
		vec4 ra = lin4(textureGrad(rock_ar, world_pos.zy / 6.0, px.zy, py.zy)) * bw.x + lin4(textureGrad(rock_ar, wp / 6.0, px.xz, py.xz)) * bw.y + lin4(textureGrad(rock_ar, world_pos.xy / 6.0, px.xy, py.xy)) * bw.z;
		vec4 rn = NH(rock_nh, wp / 6.0, px.xz, py.xz);
		float hb = clamp(rock * 1.5 - 0.25 + (rn.a - 0.5) * 0.9, 0.0, 1.0);
		albedo = mix(albedo, ra.rgb * vec3(0.78, 0.82, 0.8), hb);
		nh = mix(nh, rn, hb);
	}

	float gz = lat * sign(edges.g);
	float gdepth = min(gz - abs(edges.r), abs(edges.g) - gz);
	float rz = lat * sign(edges.b);
	float rwid = smoothstep(0.5, 2.0, abs(edges.b) - half_width);
	float rin = rz - half_width;
	float rw = max(fwidth(rin), 0.002);
	float rn = 0.5;
	if (rin > -0.5 * rw && rwid > 0.0) {
		rn = textureGrad(noise_map, wp * 0.7 + 0.13, wx * 0.7, wy * 0.7).a;
	}
	float rout = abs(edges.b) - rz + (rn - 0.5) * 0.4 * rwid;
	float runoff = clamp(rin / rw + 0.5, 0.0, 1.0) * smoothstep(-0.1, 0.1, rout) * step(ad, 900.0);
	float rdirt = (1.0 - smoothstep(0.0, 0.5, -rout)) * (1.0 - runoff) * rwid * step(0.0, rin) * step(ad, 900.0);

	float gravel = 0.0;
	float stones = 0.0;
	vec4 gn = vec4(0.5, 0.5, 0.9, 0.5);
	vec3 gcol = vec3(0.0);
	vec2 rut_tilt = vec2(0.0);
	float gd = -10.0;
	// The two edges coincide on straights without a gravel trap. Skip
	// the stone samples and tyre spray there, including the start grid.
	float gwid = smoothstep(0.4, 1.5, abs(edges.g) - abs(edges.r));
	if (gwid > 0.0 && gdepth > -1.5 && ad < 900.0) {
		vec4 ga = stochastic(gravel_ar, NHT(gravel_nh, gravel_ar), wp / gravel_size, wx / gravel_size, wy / gravel_size, gn);
		float big = textureGrad(noise_map, wp * 0.055 + 0.21, wx * 0.055, wy * 0.055).r;
		float wob = (textureGrad(noise_map, wp * 0.06 + 0.5, wx * 0.06, wy * 0.06).g - 0.5) * 0.5 + (textureGrad(noise_map, wp * 0.21, wx * 0.21, wy * 0.21).a - 0.5) * 0.26 + (textureGrad(noise_map, wp * 0.9 + 0.3, wx * 0.9, wy * 0.9).b - 0.5) * 0.1 + (textureGrad(noise_map, wp * 4.1 + 0.7, wx * 4.1, wy * 4.1).g - 0.5) * 0.06;
		gd = mix(min(gdepth, -0.5), gdepth + wob, gwid);
		float gw = clamp(fwidth(gd), 0.02, 0.5);
		gravel = smoothstep(-gw, gw, gd + (gn.a - 0.5) * 0.1);
		float clump = 0.0;
		if (gd < 0.25) {
			float tuft_n = textureGrad(noise_map, wp * 2.9 + 0.1, wx * 2.9, wy * 2.9).a * 0.7 + textureGrad(noise_map, wp * 9.0, wx * 9.0, wy * 9.0).b * 0.3;
			clump = smoothstep(0.7, 0.8, tuft_n) * (1.0 - smoothstep(0.0, 0.25, gd));
		}
		gravel *= 1.0 - clump;

		vec3 gmean = lin4(textureLod(gravel_ar, vec2(0.5), 11.0)).rgb;
		float gfp = length(wx) + length(wy);
		float near_g = 1.0 - smoothstep(0.004, 0.02, gfp);
		vec3 gc = max(gmean + (ga.rgb - gmean) * gravel_contrast, vec3(0.0)) * mix(1.0, ga.a, 0.5 + 0.3 * near_g);
		float cavity = smoothstep(0.12, 0.45, gn.a);
		gc *= mix(1.0, 0.6 + 0.4 * cavity, near_g);
		float lum = dot(gc, vec3(0.333));
		vec3 stone = mix(vec3(lum), gc, gravel_sat);
		float grain_k = smoothstep(0.006, 0.04, gfp) * (1.0 - smoothstep(0.4, 1.5, gfp));
		if (grain_k > 0.0) {
			float grain = textureGrad(noise_map, wp * 1.3 + 0.3, wx * 1.3, wy * 1.3).b * 0.55 + textureGrad(noise_map, wp * 0.45 + 0.6, wx * 0.45, wy * 0.45).a * 0.45;
			stone *= mix(1.0, 0.72 + 0.56 * grain, grain_k);
		}
		vec2 dr_uv = wp * 0.16 + 0.27;
		float dr0 = textureLod(noise_map, dr_uv, 1.0).r;
		float drx = textureLod(noise_map, dr_uv + vec2(0.004, 0.0), 1.0).r;
		float drz = textureLod(noise_map, dr_uv + vec2(0.0, 0.004), 1.0).r;
		vec2 drift_tilt = vec2(drx - dr0, drz - dr0) * 1.6;
		stone *= 0.93 + 0.14 * smoothstep(0.3, 0.7, dr0);
		float far_g = smoothstep(0.008, 0.05, gfp);
		if (far_g > 0.001) {
			vec2 muv = vec2(wp.x * 0.8 - wp.y * 0.6, wp.x * 0.6 + wp.y * 0.8) / (gravel_size * 2.7);
			vec3 gmac = lin4(textureGrad(gravel_ar, muv + 0.37, wx / (gravel_size * 2.7), wy / (gravel_size * 2.7))).rgb;
			float mlum = dot(gmac - gmean, vec3(0.333)) / max(dot(gmean, vec3(0.333)), 0.01);
			stone *= mix(1.0, clamp(0.9 + mlum * 3.5, 0.45, 1.5), far_g);
		}
		gn.rg = vec2(0.5) + (gn.rg - vec2(0.5)) * mix(1.3, 2.2, near_g);

		vec2 g = wp * 22.0;
		vec2 cell = floor(g);
		vec4 h = hash42(cell);
		float r = mix(0.16, 0.34, h.z);
		float dd = length(fract(g) - (0.25 + 0.5 * h.xy));
		float density = exp(min(gd, 0.0) * 2.5) * 0.32 * (1.0 - gravel) * gwid * (0.6 + 0.8 * big);

		float rz2 = gz - abs(edges.r);
		float rake_vis = smoothstep(0.09, 0.025, fwidth(rz2 * 6.6));
		float rake_ph = 0.0;
		if (rake_vis > 0.0) {
			rake_ph = rz2 * 41.9 + (textureGrad(noise_map, wp * 0.5, wx * 0.5, wy * 0.5).a - 0.5) * 2.0;
		}
		float rake_w = sin(rake_ph);
		float rake = 1.0 + 0.04 * rake_w * rake_vis;
		float oc = textureGrad(noise_map, wp * 0.33 + 0.59, wx * 0.33, wy * 0.33).b;
		float mott = textureGrad(noise_map, wp * 2.3 + 0.17, wx * 2.3, wy * 2.3).a * 0.6 + textureGrad(noise_map, wp * 6.1 + 0.4, wx * 6.1, wy * 6.1).g * 0.4;
		float ob_k = 1.0 - smoothstep(0.3, 1.0, gfp);
		float macro_m = 0.93 + 0.14 * oc;
		if (ob_k > 0.0) {
			float ob = textureGrad(noise_map, wp * 1.1 + 0.37, wx * 1.1, wy * 1.1).g;
			macro_m *= mix(1.0, 0.93 + 0.14 * ob, ob_k);
		}
		rake *= (0.95 + 0.1 * mott) * macro_m;
		float lip_shade = (1.0 - 0.12 * (1.0 - smoothstep(0.0, 0.2, gd)) * step(0.0, gd)) * (0.95 + 0.1 * big);
		rake *= lip_shade;
		float ruts = 0.0;
		float rim_k = 0.0;
		float rut_slope = 0.0;
		float spray = 0.0;
		float wv = max(fwidth(rz2), 0.01);
		{
			float cl = 44.0;
			float cu = edges.a / cl;
			vec4 rh = hash42(vec2(floor(cu), 3.0));
			float fu = fract(cu);
			float len = 0.3 + 0.55 * rh.x;
			if (rh.w < 0.6 && fu < len) {
				float path = (fu * cl) * (0.08 + 0.25 * rh.y) - 0.5;
				float x = rz2 - path;
				for (int tside = -1; tside <= 1; tside += 2) {
					float tl = len * (tside < 0 ? 1.0 : 0.6 + 0.3 * rh.z);
					float fade = (1.0 - smoothstep(tl * 0.5, tl, fu)) * smoothstep(-0.5, 0.2, path) * (0.6 + 0.4 * (tside < 0 ? 1.0 : rh.z));
					float xt = x - float(tside) * 0.8;
					float ax = abs(xt);
					float core = 1.0 - smoothstep(0.04, 0.13 + wv, ax);
					float rim = smoothstep(0.1, 0.17, ax) * (1.0 - smoothstep(0.24, 0.34 + wv, ax));
					ruts = max(ruts, core * fade);
					rim_k = max(rim_k, rim * fade);
					float prof = (ax < 0.13 ? -sign(xt) * 0.9 * (ax / 0.13) : (ax < 0.32 ? sign(xt) * 0.6 * (1.0 - (ax - 0.13) / 0.19) : 0.0));
					rut_slope += prof * fade * (1.0 - smoothstep(0.08, 0.3, wv));
				}
				spray = max(spray, (1.0 - smoothstep(len * 0.5, len, fu)) * (1.0 - smoothstep(0.0, 1.6, abs(x))) * (1.0 - smoothstep(-0.6, 0.1, gd)));
			}
		}
		density = min(density + spray * gwid * 0.9, 0.95);
		stones = (1.0 - smoothstep(r - 0.08, r + 0.08, dd)) * step(h.w, density) * step(gd, 0.05) * detail;
#ifdef GROUND_AA
		// A stone is about 2 cm across: once a pixel is wider, use how much of the
		// ground they cover on average (a fifth of a cell, in density of the cells).
		stones = mix(stones, 0.2 * density * step(gd, 0.05) * detail, smoothstep(0.015, 0.04, foot));
#endif
		vec2 grad_rz = vec2(dFdx(rz2), dFdy(rz2));
		mat2 jac = mat2(wx, wy);
		vec2 world_grad = abs(determinant(jac)) > 1e-12 ? inverse(transpose(jac)) * grad_rz : vec2(0.0);
		vec2 gg = vec2(dFdx(gd), dFdy(gd));
		vec2 lip_grad = abs(determinant(jac)) > 1e-12 ? inverse(transpose(jac)) * gg : vec2(0.0);
		float lip_k = (1.0 - smoothstep(0.0, 0.3, abs(gd))) * 0.9;
		float bx = textureLod(noise_map, (wp + vec2(1.5, 0.0)) * 0.05 + 0.4, 2.0).g;
		float bz = textureLod(noise_map, (wp + vec2(0.0, 1.5)) * 0.05 + 0.4, 2.0).g;
		float b0 = textureLod(noise_map, wp * 0.05 + 0.4, 2.0).g;
		rut_tilt = world_grad * (rut_slope * 0.9 + cos(rake_ph) * 0.025 * rake_vis) - lip_grad * lip_k * 0.6 + vec2(bx - b0, bz - b0) * 0.12 + drift_tilt;
		float tone = 0.95 + 0.1 * textureGrad(noise_map, wp * 0.09 + 0.2, wx * 0.09, wy * 0.09).g;
		gcol = stone * gravel_gain * lin3(gravel_tint) * tone * rake * (1.0 - 0.4 * ruts) * (1.0 + 0.22 * rim_k);
		ao *= mix(1.0, 1.0 - 0.5 * ruts, gravel);
		ao *= mix(1.0, mix(1.0, ga.a, 0.8 * detail), gravel);
	}

	// Blend the clipped turf into the lawn, following the same clumps as
	// the grass blades. Bring the outer margin in first at the ends.
	float across_t = ad - half_width - curb_width;
	float taper = smoothstep(0.45, 1.0, meta.b);
	float margin = (clumps.r - 0.5) * 0.55 + (clumps.g - 0.5) * 0.6 + (n_hi - 0.5) * 0.48;
	float outer = across_t + margin + (1.0 - taper) * 0.75;
	float turf = 0.72 * taper * smoothstep(-0.25, -0.05, across_t) * (1.0 - smoothstep(0.08, gravel_gap, outer));
	turf *= (1.0 - runoff) * (1.0 - gravel);
	float turf_rough = 1.0;
	if (turf > 0.001) {
		vec2 tuv = vec2(wp.x + wp.y, wp.x - wp.y) * (0.7071 / turf_size);
		vec2 tdx = vec2(wx.x + wx.y, wx.x - wx.y) * (0.7071 / turf_size);
		vec2 tdy = vec2(wy.x + wy.y, wy.x - wy.y) * (0.7071 / turf_size);
		vec4 ta = textureGrad(turf_ar, tuv, tdx, tdy);
		vec4 tn = NH(turf_nh, tuv, tdx, tdy);
		vec4 tb = textureGrad(turf_ar, tuv * 3.7 + 0.31, tdx * 3.7, tdy * 3.7);
		float fib = 1.0 + ((ta.r - 0.5) * 0.7 + (tb.r - 0.5) * 0.6) * turf_contrast;
		float corner_k = clamp(abs(meta.a) * 1.5, 0.0, 1.0);
		float n_scuff = textureGrad(noise_map, wp * 0.09, wx * 0.09, wy * 0.09).a;
		float wear = clamp(smoothstep(0.6, 0.85, n_scuff * 0.7 + n_mid * 0.4) * (1.0 - smoothstep(0.0, 0.6, across_t)) * corner_k, 0.0, 1.0) * 0.5;
		vec4 tg = lin4(textureGrad(asphalt_ar, wp / 0.9, wx / 0.9, wy / 0.9));
		float tgv = clamp(dot(tg.rgb, vec3(0.333)) * 4.4, 0.0, 1.0);
		vec3 tc = lin3(turf_color) * mix(1.0, fib, 0.35) * (0.95 + 0.1 * n_mid) * mix(1.0, 0.86 + 0.24 * tgv, detail);
		tc *= 1.0 - smoothstep(0.2, 0.05, tgv) * 0.3 * detail;
		float fade_n = textureGrad(noise_map, wp * 0.17 + 0.8, wx * 0.17, wy * 0.17).g;
		vec3 bare = tg.rgb * lin3(asphalt_tint) * 4.7;
		tc = mix(tc, mix(tc, bare, 0.55), smoothstep(0.55, 0.8, fade_n) * 0.7);
		tc = mix(tc, tc * vec3(0.9, 0.86, 0.8), wear);
#ifdef WIND_IN_GRASS
		// The mat at a kerb is clipped short. Fibres wear through to
		// black granules and dirt along the inner wheel path.
		float thread = 0.6 * n_scuff + 0.4 * fade_n;
		float scuffed = smoothstep(0.52, 0.77, thread + 0.23 * wear) * detail;
		tc *= 0.78 + 0.32 * fib + 0.25 * (clumps.g - 0.5);
		tc = mix(tc, bare * vec3(1.28, 0.97, 0.63), scuffed * 0.72);
#endif
		albedo = mix(albedo, tc, turf);
		vec4 tgn = NH(asphalt_nh, wp / 0.9, wx / 0.9, wy / 0.9);
		nh = mix(nh, vec4(mix(vec2(0.5), mix(tn.rg, tgn.rg, 0.6), 0.6), 0.82, tgn.a), turf * mix(1.0, 0.7, wear));
		ao = mix(ao, ao * mix(1.0, ta.a * tb.a, 0.6 * detail), turf);
		turf_rough = mix(1.0, 0.85, turf);
	}

	if (gravel > 0.001 || stones > 0.001) {
		float hb = max(gravel, stones);
		vec3 sc = stones > 0.001 && gravel < 0.999 ? gcol * 0.8 : gcol;
		albedo = mix(albedo, sc, hb);
		nh = mix(nh, vec4(gn.rg, max(gn.b, 0.82), gn.a), hb);
	}

	float runoff_paint_k = 0.0;
	if (rdirt > 0.001) {
		float dn = textureGrad(noise_map, wp * 1.3 + 0.21, wx * 1.3, wy * 1.3).b;
		vec3 dirt_c = vec3(0.2, 0.17, 0.12) * (0.85 + 0.3 * dn);
		albedo = mix(albedo, dirt_c, rdirt * (0.35 + 0.4 * dn));
		vec2 sg = wp * 16.0;
		vec4 sh2 = hash42(floor(sg));
		float sdot = (1.0 - smoothstep(0.18, 0.3, length(fract(sg) - (0.3 + 0.4 * sh2.xy)))) * step(sh2.w, 0.25 * rdirt) * detail;
#ifdef GROUND_AA
		sdot = mix(sdot, 0.045 * rdirt * detail, smoothstep(0.02, 0.06, foot));
#endif
		albedo = mix(albedo, vec3(0.38, 0.35, 0.3) * (0.7 + 0.5 * sh2.z), sdot);
	}
	if (runoff > 0.001) {
		vec2 auv = wp / 3.2;
		vec4 pa = lin4(textureGrad(asphalt_ar, auv, wx / 3.2, wy / 3.2));
		vec4 pn = NH(asphalt_nh, auv, wx / 3.2, wy / 3.2);
		float ag = clamp(dot(pa.rgb, vec3(0.333)) * 4.4, 0.0, 1.0);
		vec3 tarmac = pa.rgb * lin3(asphalt_tint) * 5.4 * (0.92 + 0.16 * textureGrad(noise_map, wp * 0.03 + 0.6, wx * 0.03, wy * 0.03).g);
		float u = (edges.a + rz * stripe_slant) / stripe_width;
		float uw = max(fwidth(u), 1e-4) * 1.2 + 0.03;
		vec2 ue = vec2(u - 0.5 * uw, u + 0.5 * uw);
		vec2 fl = floor(ue * 0.5);
		vec2 cum = fl + clamp(ue - 2.0 * fl - 1.0, 0.0, 1.0);
		float red = clamp((cum.y - cum.x) / uw, 0.0, 1.0);
		vec3 paint = mix(runoff_a, runoff_b, red);
		float behind = rz - half_width - curb_width;
		float pdw = max(fwidth(behind), 0.02);
		float paint_k = (1.0 - smoothstep(runoff_paint - pdw - 0.04, runoff_paint + pdw + 0.04, behind + (textureGrad(noise_map, wp * 1.7, wx * 1.7, wy * 1.7).a - 0.5) * 0.06)) * smoothstep(0.3, 0.7, meta.r);
		vec4 pg = lin4(textureGrad(asphalt_ar, wp / 0.9, wx / 0.9, wy / 0.9));
		float pgv = clamp(dot(pg.rgb, vec3(0.333)) * 4.4, 0.0, 1.0);
		vec3 painted = paint * mix(1.0, 0.9 + 0.16 * pgv, detail);
		painted *= 1.0 - smoothstep(0.2, 0.05, pgv) * 0.25 * detail;
		vec3 surf = mix(tarmac, painted, paint_k);
		float outer_k = smoothstep(0.55, 1.0, (rz - half_width) / max(abs(edges.b) - half_width, 1.0));
		float dust_n = textureGrad(noise_map, wp * 0.35 + 0.9, wx * 0.35, wy * 0.35).g;
		surf = mix(surf, surf * vec3(1.06, 1.02, 0.94), outer_k * smoothstep(0.45, 0.75, dust_n) * 0.4);
		surf *= (0.94 + 0.12 * textureGrad(noise_map, wp * 0.04 + 0.3, wx * 0.04, wy * 0.04).r);
		albedo = mix(albedo, surf, runoff);
		runoff_paint_k = paint_k;
		float runoff_rough = mix(0.9, 0.8, paint_k);
		nh = mix(nh, vec4(mix(vec2(0.5), pn.rg, mix(0.8, 0.3, paint_k)), runoff_rough, pn.a), runoff);
		ao = mix(ao, mix(1.0, pa.a, 0.5 * detail), runoff);
	}

	float grassy = 1.0 - max(max(max(gravel, stones), runoff), rock);
	ROUGHNESS = clamp(max(nh.b, 0.97 * grassy * (1.0 - turf)) * mix(1.0, turf_rough, turf), 0.3, 1.0);
	SPECULAR = mix(mix(mix(0.4, 0.0, grassy), 0.13, turf), mix(0.3, 0.14, runoff_paint_k), runoff);
	// Gravel drains quickly. Paved runoff, packed mud and the short
	// turf next to kerbs hold continuous water in their depressions.
	if (rainfall > 0.0) {
		float cover = smoothstep(0.22, 0.76, 0.41 * clumps.r + 0.36 * clumps.g + 0.23 * n_mid + 0.12 * (0.5 - nh.a));
		float short_grass = grassy * (1.0 - turf) * (1.0 - max(dirt, rdirt));
		float saturation = rainfall * (0.7 + 0.3 * cover);
		float film = saturation * max(runoff, 0.57 * max(turf, max(dirt, rdirt)));
		albedo *= 1.0 - saturation * mix(0.57, 0.23, short_grass) - 0.17 * film;
		ROUGHNESS = mix(ROUGHNESS, 0.53 + 0.21 * short_grass - 0.16 * cover, saturation);
		ROUGHNESS = mix(ROUGHNESS, 0.12, film);
		SPECULAR = mix(SPECULAR, 0.34 - 0.15 * short_grass + 0.05 * film, saturation);
		nh.rg = mix(nh.rg, vec2(0.5), 0.92 * film);
	}
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	float und = grassy * smoothstep(20.0, 60.0, ad);
	vec3 nu = nrm;
	ALBEDO = albedo;
	if (und > 0.0) {
		float u0 = textureLod(noise_map, wp * 0.0055, 4.0).r;
		vec2 rg = vec2(0.0);
		vec4 wv_dir[5] = vec4[5](vec4(0.83, 0.55, 0.041, 0.0), vec4(-0.39, 0.92, 0.057, 1.3), vec4(0.97, -0.24, 0.083, 2.1), vec4(0.21, 0.98, 0.031, 4.0), vec4(-0.71, -0.7, 0.112, 0.7));
		for (int wi = 0; wi < 5; wi++) {
			vec4 q = wv_dir[wi];
			float ph = dot(wp, q.xy) * q.z + q.w;
			rg += q.xy * cos(ph) * (0.9 / (1.0 + float(wi) * 0.35));
		}
		float und_k = mix(0.12, 0.03, smoothstep(40.0, 160.0, dist));
		nu = normalize(nrm + vec3(-rg.x, 0.0, -rg.y) * und_k * und);
		float macro_g = textureGrad(noise_map, wp * 0.0042 + 0.3, wx * 0.0042, wy * 0.0042).r;
		ALBEDO = albedo * (1.0 + (u0 - 0.5) * 0.06 * und) * (1.0 + (macro_g - 0.5) * 0.1 * und);
	}
	ALBEDO *= shade;
	nu = normalize(nu + vec3(-rut_tilt.x, 0.0, -rut_tilt.y) * gravel * (1.0 - runoff));
	vec3 n = detail > 0.001 ? world_normal(nu, nh.rg, detail) : nu;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION += flood_light(world_pos, n, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	FAR_SHADOW_APPLY(world_pos, n)
	COMPAT_ENCODE_OUTPUT
}
