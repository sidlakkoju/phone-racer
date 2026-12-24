shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/env_common.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D patch_ar : source_color, DETAIL_FILTER, repeat_enable;
uniform sampler2D patch_nh : DETAIL_FILTER, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D track_data : filter_linear, repeat_enable;
global uniform vec4 gfx_detail;
uniform float point_count = 1.0;
uniform float data_rows = 4.0;
uniform float track_length = 1.0;
uniform float half_width = 6.5;
uniform float curb_width = 1.4;
uniform float grid_first = 8.0;
uniform float grid_step = 7.5;
uniform float grid_side = 2.8;
uniform float grid_slots = 12.0;
uniform float asphalt_size = 3.2;
uniform vec3 asphalt_tint : source_color = vec3(0.728, 0.853, 0.943);
uniform float asphalt_gain = 3.75;
uniform vec3 paint_white : source_color = vec3(0.95, 0.95, 0.94);
uniform vec3 rubber_color : source_color = vec3(0.124, 0.128, 0.137);
uniform vec3 box_yellow : source_color = vec3(0.93, 0.72, 0.1);
uniform vec3 pit_coat : source_color = vec3(0.52, 0.52, 0.5);
uniform float pit_side = 0.0;
uniform vec4 pit_lane = vec4(11.5, 25.0, -90.0, 50.0);
uniform vec4 pit_marks = vec4(-115.0, 72.0, -136.0, 62.0);
uniform vec4 pit_marks2 = vec4(94.0, -93.0, 50.0, 0.0);
uniform vec4 pit_boxes = vec4(0.0, 6.0, 0.0, 0.0);
uniform vec2 pit_ends = vec2(-170.0, 170.0);
uniform vec3 pit_span = vec3(-170.0, 0.5, 1.0);
uniform sampler2D pit_profile : filter_linear, repeat_disable;

#if defined(WET_ROAD) || defined(AFTER_RAIN)
uniform float wet_time = 10.0;
#endif
#ifdef WET_ROAD
uniform sampler2D wheel_paths : filter_linear, repeat_enable;
#ifndef METAL_RAYS
uniform sampler2D reflection : source_color, filter_linear, repeat_disable;
uniform vec4 reflected_eye;
#endif
#endif
#ifdef METAL_RAYS
uniform sampler2D metal_rays : filter_linear, repeat_disable;
uniform vec4 metal_eye;
#endif

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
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

#if (defined(PAVEMENT_DETAIL) && defined(WET_ROAD)) || defined(AFTER_RAIN)
// One impact per cell and cycle. Reseed after the last crest dies so a
// fixed point never keeps dripping in the same place. The two slopes
// break up the reflected sky. The third component catches the bright rim.
vec3 rain_impact(vec2 p, vec2 dx, vec2 dy, float density, float seconds) {
	vec2 cell = p * density;
	cell.x += 0.47 * floor(cell.y);
	vec2 id = floor(cell);
	vec4 h = hash42(id);
	float clock = seconds * (1.15 + 0.76 * h.z) + h.w;
	float t = fract(clock);
	vec2 q = fract(cell) - (0.31 + 0.38 * hash42(id + floor(clock) * vec2(2.0, 7.0)).xy);
	float radius = length(q);
	vec2 radial = q / max(radius, 0.001);
	float footprint = density * (abs(dot(dx, radial)) + abs(dot(dy, radial)));
	float width = 0.017 + 0.54 * footprint;
	float wave = (radius - 0.017 - (0.148 + 0.083 * h.x) * t) / width;
	float crest = exp(-wave * wave);
	float crown = (1.0 - smoothstep(0.05, 0.23, t)) * crest;
	float visibility = (0.017 / width) * smoothstep(0.0, 0.04, t) * (1.0 - smoothstep(0.25, 0.94, t));
	// Only crests facing the brighter sky light up, never an even
	// white circle. The short secondary ring trails the first one.
	float arc = 0.14 + 0.86 * pow(abs(dot(radial, vec2(0.56, 0.828))), 3.0);
	float echo = exp(-pow(abs(wave + 2.8), 2.0)) * smoothstep(0.38, 0.64, t);
	return vec3(radial * wave * crest * 0.13, arc * (crest * 0.082 + echo * 0.043 + crown * 0.23)) * visibility;
}
#endif

void fragment() {
	float s = UV.x;
	float d = UV.y;
	vec2 sdw = vec2(fwidth(s), fwidth(d));
	float fi = UV2.x;
	vec2 tu = vec2((fi + 0.5) / point_count, 0.5 / data_rows);
	vec4 line = texture(track_data, tu);
	vec4 meta = texture(track_data, vec2(tu.x, 1.5 / data_rows));
	float on_track = step(abs(d), half_width);
	vec2 wp = world_pos.xz;
	vec2 wx = dFdx(wp);
	vec2 wy = dFdy(wp);
#ifdef GROUND_AA
	// The pixel's footprint on the road (m), for fading sub-pixel dots.
	float foot = length(wx) + length(wy);
#endif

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
		ar = lin4(tiled(asphalt_ar, t, tw));
	} else {
		nh = vec4(0.5, 0.5, textureGrad(asphalt_nh, t.uv_a, t.dx, t.dy).b, 0.5);
		ar = lin4(textureGrad(asphalt_ar, t.uv_a, t.dx, t.dy));
	}

	vec4 n_big = texture(noise_map, wp * 0.0045);
	float macro = n_big.r;
	float meso = n_big.g;
	// The three paving passes run with the circuit. Vary their grain
	// along the lap, feather the darker joins and filter them at distance.
#ifdef PAVEMENT_DETAIL
	// Weathered binder between paving passes and pale, crushed stone.
	// The fine layer uses an independent scan, with grains a few mm wide.
	vec4 pores = texture(noise_map, wp * 0.39);
	vec4 pebbles = texture(patch_ar, wp * 0.86);
	vec4 relief = texture(patch_nh, wp * 0.86);
	float grit = clamp((dot(pebbles.rgb, vec3(0.333)) - 0.045) * 17.0, -0.46, 0.88);
	nh.rg += (relief.rg - vec2(0.497)) * (0.74 * detail);
	// Repeat a whole number of paving runs over a lap, including the
	// transverse joints at the start of each replacement strip.
	float lap = s / track_length;
	float lane_id = floor((d + half_width) * (1.5 / half_width));
	float across = abs(d) - half_width / 3.0;
	float weave = 0.074 * (meso - 0.5) + 0.032 * (pores.g - 0.5) + 0.016 * (pores.a - 0.5);
	float joint = abs(across + weave);
	float panels = max(1.0, round(track_length / 58.0));
	float panel = lap * panels + 0.31 * lane_id + 0.16;
	vec4 repair = hash42(vec2(mod(floor(panel), panels), lane_id * 7.3));
	vec2 panel_size = vec2(1.7 + 6.5 * repair.x, half_width / 3.0);
	vec2 gap = vec2(abs((fract(panel) - 0.5) * (track_length / panels)), abs(d - (lane_id - 1.0) * 2.0 * half_width / 3.0));
	vec2 address = smoothstep(-0.015 - sdw, 0.015 + sdw, panel_size - gap + weave);
	float repaved = address.x * address.y * step(0.73, repair.y) * on_track;
	float tar = aa_band_w(gap.x - weave, panel_size.x - 0.024, panel_size.x + 0.024, sdw.x) * address.y * step(0.73, repair.y) * on_track;
#else
	float joint = abs(abs(d) - half_width / 3.0 + 0.055 * (meso - 0.5));
#endif
	float seal = aa_band_w(joint, -0.034, 0.034, sdw.y) * on_track;
#ifdef PAVEMENT_DETAIL
	vec4 streaks = texture(noise_map, vec2(lap * round(track_length / 140.0), d * 0.078));
#else
	vec4 streaks = texture(noise_map, vec2(s * 0.003, d * 0.082));
#endif
	float lay = (streaks.g - 0.5) * 0.19 + (streaks.a - 0.5) * 0.115;
	float tone = 1.0 + 0.32 * (macro - 0.5) + 0.22 * (meso - 0.5) + lay;
	vec3 stone = ar.rgb * lin3(asphalt_tint);
	vec3 albedo = mix(stone, vec3(dot(stone, vec3(0.213, 0.715, 0.072))), 0.5);
	albedo *= asphalt_gain * tone * (1.0 - seal * (0.13 + 0.24 * streaks.r));
	float rough = clamp(0.74 + 0.15 * nh.b - 0.064 * seal + lay * 0.4, 0.65, 0.98);
	vec4 gh = hash42(floor(wp * 70.0));
	float sparkle = step(0.985, gh.x) * detail * smoothstep(0.35, 0.1, length(fract(wp * 70.0) - gh.yz));
#ifdef GROUND_AA
	// Glints are half a centimetre across: past that a pixel only hits or misses one
	// and they twinkle, so use their average cover (1.5% of cells, a sixth of each).
	sparkle = mix(sparkle, 0.0025 * detail, smoothstep(0.008, 0.025, foot));
#endif
	float nstr = detail;
	float ao = mix(1.0, ar.a, 0.6 * detail);
#ifdef PAVEMENT_DETAIL
	float seam = max(seal * (0.46 + 0.40 * pores.r), tar);
	float weathering = (streaks.r - 0.5) * 0.36 + (pores.r - 0.5) * 0.18;
	float chips_exposed = 1.0 + weathering + (0.68 * grit + 0.18 * (pores.a - 0.5)) * detail;
	albedo *= chips_exposed * (1.0 - 0.31 * repaved - 0.45 * seam);
	rough = clamp(rough - 0.16 * repaved - 0.24 * seam + 0.18 * grit + weathering * 0.52, 0.36, 0.94);
	ao *= mix(1.0, pebbles.a, 0.85 * detail);
	sparkle *= 1.0 - smoothstep(0.004, 0.022, length(wx) + length(wy));
#endif

	float dl = d - line.r;
	float core = exp(-dl * dl / (2.0 * 0.5 * 0.5));
	float track_edge = abs(dl) - 0.78;
	float tracks = exp(-track_edge * track_edge / (2.0 * 0.22 * 0.22));
	float halo = exp(-dl * dl / (2.0 * 2.4 * 2.4));
	float streaky = 0.64 + 0.72 * streaks.a;
	float use = 0.5 + 0.3 * abs(meta.a) + 0.45 * line.b + 0.3 * line.a;
	float rubber = clamp((0.39 * core + 0.71 * tracks + 0.21 * halo) * use * streaky, 0.0, 1.0) * on_track;
#ifdef PAVEMENT_DETAIL
	// A collection of narrower rubber deposits inside the broad driving
	// line. The edges wander with each pass, especially under braking.
	vec4 scuff = texture(noise_map, vec2(lap * round(track_length / 93.0), dl * 0.43));
	float dark = smoothstep(0.37, 0.72, scuff.r * 0.56 + scuff.g * 0.29 + scuff.a * 0.15);
	float stroke = abs(track_edge + (scuff.r - 0.5) * 0.32);
	float locked = 1.0 - smoothstep(0.065, 0.18 + sdw.y, stroke);
	float pickup = (0.19 + 0.63 * line.b + 0.27 * line.a) * locked * on_track;
	rubber = clamp(rubber * (0.55 + dark) + pickup * dark, 0.0, 1.0);
#endif
	albedo *= 1.04;
	albedo = mix(albedo, lin3(rubber_color), rubber * 0.75);
	rough = mix(rough, 0.68, clamp(rubber * 1.2, 0.0, 1.0));
	sparkle *= 1.0 - rubber;
	nstr *= 1.0 - 0.45 * rubber;

	float corner = abs(meta.a);
	float outside = clamp(dl * sign(meta.a), 0.0, 10.0);
	float marble_zone = smoothstep(1.7, 2.6, abs(dl)) * corner * (0.35 + 0.65 * smoothstep(0.0, 2.0, outside));
	marble_zone *= 1.0 - smoothstep(half_width - 0.6, half_width - 0.1, abs(d));
	if (marble_zone > 0.01) {
		vec2 g = wp * 34.0;
		float dots = step(0.93 - 0.08 * marble_zone, hash12(floor(g))) * marble_zone;
#ifdef GROUND_AA
		// 3 cm pellets: blend to how many there are on average.
		dots = mix(dots, (0.07 + 0.08 * marble_zone) * marble_zone, smoothstep(0.015, 0.05, foot));
#endif
		float cluster = smoothstep(0.45, 0.75, textureGrad(noise_map, wp * 0.18, wx * 0.18, wy * 0.18).a);
		dots *= 0.3 + 0.7 * cluster;
		albedo = mix(albedo, vec3(0.02), dots * 0.6);
		rough = mix(rough, 0.95, dots);
		albedo = mix(albedo, albedo * 0.9, marble_zone * cluster * 0.3);
	}

	float ad = abs(d);
#ifdef PAVEMENT_DETAIL
	float edge = aa_band_w(ad + 0.17 * weave, half_width - 0.3, half_width - 0.05, sdw.y);
#else
	float edge = aa_band(ad, half_width - 0.3, half_width - 0.05);
#endif
	if (pit_side != 0.0 && d * pit_side > 0.0) {
		float sr0 = s < track_length * 0.5 ? s : s - track_length;
		float mouth = step(pit_ends.x, sr0) * step(sr0, pit_marks.z);
#ifdef GROUND_AA
		float dash = square_box(sr0 / 1.5, sdw.x / 1.5);
#else
		float dash = step(0.5, fract(sr0 / 3.0));
#endif
		edge *= 1.0 - mouth * dash;
	}
	float finish = aa_band(s < track_length * 0.5 ? s : s - track_length, -0.5, 0.5);
#ifdef GROUND_AA
	// The chequer is two square waves; filtering each over the pixel keeps the line
	// from crawling as the squares shrink.
	float cs = square_box((s < track_length * 0.5 ? s : s - track_length) / 0.5 + 10.0, sdw.x / 0.5);
	float cd = square_box(d / 0.5 + 40.0, sdw.y / 0.5);
	float checker = cs + cd - 2.0 * cs * cd;
#else
	float checker = mod(floor((s < track_length * 0.5 ? s : s - track_length) / 0.5 + 10.0) + floor(d / 0.5 + 40.0), 2.0);
#endif
	float finish_white = finish * checker * aa_band(ad, 0.0, half_width - 0.05);
	float finish_black = finish * (1.0 - checker) * aa_band(ad, 0.0, half_width - 0.05);
	float grid = 0.0;
	if (s > track_length - grid_first - grid_step * grid_slots - 5.0) {
		grid = grid_paint(s, d, sdw);
	}
	float pit_paint = 0.0;
	float pit_yellow = 0.0;
#ifndef NO_PIT
	if (pit_side != 0.0 && d * pit_side > half_width - 0.1) {
		float pd = d * pit_side;
		float sr = s < track_length * 0.5 ? s : s - track_length;
		vec4 pb = texture(pit_profile, vec2(((sr - pit_span.x) / pit_span.y + 0.5) / pit_span.z, 0.5));
		float in_lane = step(pit_lane.z, sr) * step(sr, pit_lane.w);
		float road = step(pit_ends.x, sr) * step(sr, pit_ends.y) * (1.0 - in_lane);
		float lane_line = aa_band_w(pd, pit_lane.x + 6.0, pit_lane.x + 6.15, sdw.y) * in_lane;
		float boxes = 0.0;
		float yellow = 0.0;
		if (in_lane > 0.5 && pd > pit_lane.x - 0.05) {
			float work = smoothstep(pit_lane.x + 6.0, pit_lane.x + 6.15, pd);
			float agl = clamp(dot(ar.rgb, vec3(0.333)) * 4.0, 0.0, 1.0);
			float coat_n = textureGrad(noise_map, wp * 0.21 + 0.4, wx * 0.21, wy * 0.21).g;
			vec3 coat = lin3(pit_coat) * (0.95 + 0.07 * agl) * (0.94 + 0.1 * coat_n);
			float fl = pd - (pit_lane.x + 3.0);
			float lane_rub = (1.0 - smoothstep(0.7, 1.15, abs(fl))) * (1.0 - work) * (0.75 + 0.5 * streaky) * 0.5;
			albedo = mix(albedo, lin3(rubber_color), clamp(lane_rub, 0.0, 1.0) * 0.6);
			rough = mix(rough, 0.7, lane_rub);
			float jw = max(fwidth(sr), 1e-4);
			float joint_s = abs(fract(sr / 5.0 + 0.5) - 0.5) * 5.0;
			float joints = (1.0 - smoothstep(0.006, 0.006 + jw, joint_s)) * (1.0 - smoothstep(0.03, 0.12, jw)) * work;
			coat *= 1.0 - 0.45 * joints;
			albedo = mix(albedo, coat, work);
			rough = mix(rough, 0.56 + 0.06 * coat_n, work);
			nstr *= 1.0 - 0.7 * work;
			sparkle *= 1.0 - work;
			if (pit_boxes.w > 0.5) {
				float kf = clamp(floor((sr - pit_boxes.x) / pit_boxes.y + 0.5), 0.0, pit_boxes.z - 1.0);
				float lx = sr - (pit_boxes.x + kf * pit_boxes.y);
				float hw_box = abs(pit_boxes.y) * 0.5 - 0.35;
				vec2 q = vec2(lx, pd);
				float y0 = pit_lane.x + 6.5;
				float y1 = pit_lane.y - 0.3;
				float outer_box = aa_box_w(q, vec2(-hw_box, y0), vec2(hw_box, y1), sdw);
				float inner_box = aa_box_w(q, vec2(-hw_box + 0.1, y0 + 0.1), vec2(hw_box - 0.1, y1 - 0.1), sdw);
				float stop_y = y1 - 1.3;
				float stop_l = aa_box_w(q, vec2(-1.2, stop_y), vec2(1.2, stop_y + 0.1), sdw);
				yellow = clamp(outer_box - inner_box + stop_l, 0.0, 1.0);
				vec2 wq = vec2(abs(lx) - 0.8, pd);
				float wheels = aa_box_w(wq, vec2(-0.16, stop_y - 0.5), vec2(0.16, stop_y - 0.08), sdw) + aa_box_w(wq, vec2(-0.16, stop_y - 3.0), vec2(0.16, stop_y - 2.58), sdw);
				boxes = clamp(wheels, 0.0, 1.0);
				vec4 bh = hash42(vec2(kf, 3.7));
				float inbox = aa_box_w(q, vec2(-hw_box, y0), vec2(hw_box, y1), vec2(0.4));
				vec2 oq = vec2(lx - (bh.x - 0.5) * 0.8, pd - (stop_y - 1.6 + (bh.y - 0.5) * 0.8));
				float on = textureGrad(noise_map, wp * 0.9 + bh.zw, wx * 0.9, wy * 0.9).a;
				float oil = smoothstep(1.1, 0.2, length(oq * vec2(1.0, 0.8)) + (on - 0.5) * 0.9) * (0.35 + 0.5 * bh.z);
				float tn = textureGrad(noise_map, vec2(lx * 2.2, pd * 0.12) + bh.yx, vec2(dFdx(lx) * 2.2, dFdx(pd) * 0.12), vec2(dFdy(lx) * 2.2, dFdy(pd) * 0.12)).g;
				float tyre = exp(-wq.x * wq.x / 0.03) * smoothstep(y0 - 0.5, y0 + 1.5, pd) * (1.0 - smoothstep(stop_y - 2.6, stop_y - 1.8, pd)) * smoothstep(0.4, 0.7, tn) * (0.4 + 0.5 * bh.w);
				float patch_t = exp(-pow(length(vec2(wq.x, pd - (stop_y - 2.8)) * vec2(1.6, 0.9)), 2.0) / 0.12) * 0.6 * bh.y;
				float drip = smoothstep(0.72, 0.8, textureGrad(noise_map, wp * 0.25 + bh.xy, wx * 0.25, wy * 0.25).r) * inner_box;
				oil = max(oil, drip * 0.5);
				rough = mix(rough, 0.38, inner_box * (1.0 - oil) * 0.8);
				albedo = mix(albedo, vec3(0.03, 0.028, 0.026), clamp(oil * 0.7, 0.0, 0.7) * inbox);
				albedo = mix(albedo, lin3(rubber_color) * 0.5, clamp(tyre + patch_t, 0.0, 0.75) * inbox);
				rough = mix(rough, 0.35, oil * inbox * 0.8);
				rough = mix(rough, 0.75, clamp(tyre + patch_t, 0.0, 1.0) * inbox);
				yellow *= 1.0 - 0.3 * clamp(tyre + patch_t, 0.0, 1.0);
			}
		}
		float outer = aa_band_w(pd, pb.w - 0.3, pb.w - 0.12, sdw.y) * road * step(1.2, pb.w - pb.z);
		float diverged = step(half_width + 0.12, pb.z);
		float inner = aa_band_w(pd, pb.z + 0.02, pb.z + 0.27, sdw.y) * road * diverged;
		float island = step(half_width + 0.05, pb.x) * road;
		float nose = aa_band_w(pd, pb.x + 0.06, pb.x + 0.24, sdw.y) * island;
		float gore_area = step(pb.x, half_width + 0.01) * diverged * road;
		float mid = 0.5 * (half_width + pb.z);
		float dir = sr < 0.0 ? 1.0 : -1.0;
		float hatch = 0.0;
#ifdef GROUND_AA
		// The hatching's phase and its rate, taken where every pixel of the quad runs.
		float hatch_q = (sr * dir - abs(pd - mid)) / 2.0;
		float hatch_w = fwidth(hatch_q);
#endif
		if (gore_area > 0.5) {
			float hp = 2.0;
			float hatch_u = (sr * dir - abs(pd - mid)) / hp;
			float hk = floor(hatch_u);
			float sa = dir * hk * hp;
			vec4 pa = texture(pit_profile, vec2(((sa - pit_span.x) / pit_span.y + 0.5) / pit_span.z, 0.5));
			float full = step(1.0, pa.z - half_width) * step(pa.x, half_width + 0.01);
#ifdef GROUND_AA
			// Measured from the bar's middle, so both edges get filtered, and blended
			// to the bars' share once they are under a pixel apart.
			float bar = mix(aa_band_w(fract(hatch_u + 0.447) - 0.5, -0.053, 0.053, hatch_w), 0.106, smoothstep(0.5, 1.0, hatch_w));
			hatch = bar * full * aa_band_w(pd, half_width - 0.2, pb.z + 0.15, sdw.y);
#else
			hatch = aa_band_w(fract(hatch_u), 0.0, 0.106, fwidth(hatch_u)) * full * aa_band_w(pd, half_width - 0.2, pb.z + 0.15, sdw.y);
#endif
		}
		float letters = 0.0;
		float ls = pit_marks2.y - 22.0;
		if (abs(sr - ls) < 3.0 && road > 0.5) {
			float cx = 0.5 * (pb.z + pb.w);
			vec2 q = vec2((d - cx * pit_side) , sr - ls);
			vec2 cell = vec2(0.36, 0.72);
			float gap = 1.5;
			for (int li = 0; li < 3; li++) {
				vec2 o = vec2((float(li) - 1.0) * gap - 0.54, -1.8);
				vec2 g = (q - o) / cell;
				float L = 0.0;
				if (li == 0) {
					L = max(L, aa_box(g, vec2(0.0, 0.0), vec2(1.0, 5.0)));
					L = max(L, aa_box(g, vec2(0.0, 4.0), vec2(3.0, 5.0)));
					L = max(L, aa_box(g, vec2(0.0, 2.0), vec2(3.0, 3.0)));
					L = max(L, aa_box(g, vec2(2.0, 2.0), vec2(3.0, 5.0)));
				} else if (li == 1) {
					L = max(L, aa_box(g, vec2(1.0, 0.0), vec2(2.0, 5.0)));
					L = max(L, aa_box(g, vec2(0.0, 4.0), vec2(3.0, 5.0)));
					L = max(L, aa_box(g, vec2(0.0, 0.0), vec2(3.0, 1.0)));
				} else {
					L = max(L, aa_box(g, vec2(1.0, 0.0), vec2(2.0, 5.0)));
					L = max(L, aa_box(g, vec2(0.0, 4.0), vec2(3.0, 5.0)));
				}
				letters = max(letters, L);
			}
		}
		float limit_in = aa_band_w(sr, pit_lane.z - 0.45, pit_lane.z, sdw.x);
		float limit_out = aa_band_w(sr, pit_lane.w, pit_lane.w + 0.45, sdw.x);
		float limits = max(limit_in, limit_out) * aa_band_w(pd, max(pb.z, pit_lane.x) + 0.1, pit_lane.x + 6.0, sdw.y);
		pit_yellow = yellow;
		pit_paint = max(max(max(lane_line, boxes), max(outer, max(inner, nose))), max(max(hatch, letters), limits));
	}
#endif
	float paint = max(max(max(edge, grid), finish_white), pit_paint) * mix(1.0, 0.85, rubber);
	// Thin paint lets dark aggregate show through. The coarse mip
	// averages it away before the pits can turn into sparkling dots.
	float agg = smoothstep(0.005, 0.023, dot(ar.rgb, vec3(0.333)));
	float chips = (1.0 - agg) * detail * (0.1 + 0.22 * n_big.a);
#ifdef PAVEMENT_DETAIL
	// White and yellow hot-applied markings break away in flakes. Keep
	// wear correlated with exposed aggregate and tyre traffic at apexes.
	float erosion = smoothstep(0.56, 0.74, pores.g * 0.53 + pores.a * 0.47 - 0.18 * grit);
	float worn = detail * erosion * (0.64 + 0.27 * corner);
	chips = min(chips + worn + 0.17 * rubber, 0.96);
	agg *= (1.0 - 0.26 * pores.r + 0.36 * grit * detail);
	finish_black *= 1.0 - worn;
#endif
	paint *= 1.0 - chips;
	pit_yellow *= 1.0 - chips;
	albedo = mix(albedo, lin3(paint_white) * (0.74 + 0.19 * agg) * (0.97 + 0.03 * meso), paint);
	albedo = mix(albedo, lin3(box_yellow) * (0.85 + 0.15 * agg), pit_yellow);
	albedo = mix(albedo, vec3(0.012), finish_black);
	rough = mix(rough, 0.52, max(max(paint, pit_yellow), finish_black));
	nstr *= 1.0 - 0.45 * max(paint, finish_black);
	sparkle *= 1.0 - paint;
	rough = mix(rough, 0.18, sparkle);

	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = mix(0.35 - 0.1 * rubber, 0.9, sparkle);
#if defined(WET_ROAD) || defined(AFTER_RAIN)
	// Low spots fill first. Wheel paths clear the film, leaving a pair
	// of diffuse bands that follow the actual racing line around the lap.
#ifdef PAVEMENT_DETAIL
	// Water collects in shallow hollows across the lane. Near their
	// margins individual stones protrude through the film. Both contours
	// and waves stay in world metres on curved and cambered sections.
	vec4 pools = texture(noise_map, wp * 0.021);
	vec4 grain = texture(noise_map, wp * 0.075);
	vec4 hairlines = texture(noise_map, vec2(lap * round(track_length / 52.0), d * 0.45));
	float grooves = hairlines.g - 0.5 + 0.43 * (hairlines.a - 0.5);
	float depth = 0.36 * pools.r + 0.36 * pools.g + 0.21 * grain.g + 0.07 * grain.a;
	depth += 0.046 * (pores.g - 0.5) + 0.027 * (pores.a - 0.5) + 0.041 * grooves;
	depth += 0.047 * seam + 0.082 * (streaks.g - 0.5) - 0.024 * repaved;
	depth -= 0.082 * tracks + 0.02 * halo + 0.044 * dark * halo;
	float marking = max(max(paint, finish_black), pit_yellow);
	float film = smoothstep(0.285, 0.575, depth);
	float puddle = smoothstep(0.518, 0.555, depth - 0.041 * grit * detail - 0.035 * marking);
	float slick = mix(film, 1.0, puddle);
	ALBEDO *= mix(vec3(0.53, 0.55, 0.58), vec3(0.15, 0.17, 0.19), slick) + vec3(0.12 * marking);
	ROUGHNESS = mix(0.53 - 0.32 * film + 0.097 * grit - 0.075 * grooves - 0.055 * marking - 0.045 * seam, 0.08, puddle);
	SPECULAR = mix(0.29, 0.385, slick);
	nstr *= mix(0.53 - 0.44 * film, 0.015, puddle);
#else
#ifdef WET_ROAD
	vec4 pools = texture(noise_map, wp * 0.016);
	vec4 grain = texture(noise_map, wp * 0.072);
	vec4 hairlines = texture(noise_map, vec2(s * 0.017, d * 0.62));
	float grooves = hairlines.g - 0.5 + 0.55 * (hairlines.a - 0.5);
	float depth = 0.43 * pools.r + 0.28 * pools.g + 0.21 * grain.g + 0.08 * grain.a;
	depth += 0.076 * grooves;
	vec2 water_slope = grain.ga;
#else
	// After rain uses the existing paving samples and the sky reflection.
	// Green and alpha vary over roughly 18 m and 5 m in world space. The
	// much narrower paving streaks break up the pools along the circuit.
	float grooves = streaks.g - 0.5;
	float depth = 0.43 * n_big.g + 0.34 * n_big.a + 0.23 * streaks.g;
	vec2 water_slope = vec2(n_big.a, streaks.a);
#endif
	depth += 0.14 * (streaks.a - 0.5) - 0.13 * tracks - 0.04 * halo;
	float film = smoothstep(0.28, 0.57, depth);
	float puddle = smoothstep(0.51, 0.545, depth + 0.035 * (0.5 - nh.a));
	ALBEDO *= mix(vec3(0.41, 0.44, 0.47), vec3(0.12, 0.14, 0.16), film);
	ROUGHNESS = mix(0.42 - 0.20 * film + 0.16 * (nh.b - 0.5) - 0.09 * grooves, 0.065, puddle);
	SPECULAR = mix(0.32, 0.39, film);
	nstr *= mix(0.37, 0.012, max(film, puddle));
	nh.rg += 0.04 * (water_slope - 0.5);
#endif
#endif
#ifdef WET_ROAD
	// Tire paths have a ragged dry core and a low ridge of displaced water.
	// Interpolate in the same longitudinal coordinate as the road triangles.
	vec4 paths = textureLod(wheel_paths, vec2(fi / point_count + 0.5 / float(textureSize(wheel_paths, 0).x), 0.5), 0.0);
	vec2 elapsed = wet_time - paths.yw;
	vec2 life = (1.0 - smoothstep(vec2(0.0), vec2(3.5), elapsed)) * step(vec2(0.001), paths.yw);
	vec2 lane = abs(paths.xz - d) + 0.022 * grooves;
	float antialias = 0.019 + min(0.1, 0.45 * sdw.y);
	vec2 cleared = life * (1.0 - smoothstep(vec2(0.134 - antialias), vec2(0.134 + antialias), lane));
	vec2 rim = life * (1.0 - smoothstep(vec2(0.0), vec2(antialias + 0.023), abs(lane - 0.158)));
	float trail = max(cleared.x, cleared.y) * (0.25 + 0.5 * film);
	float ridge = max(rim.x, rim.y);
	ROUGHNESS = mix(ROUGHNESS, 0.52 + 0.11 * grooves, trail);
	SPECULAR *= 1.0 - trail * 0.33;
	ALBEDO *= 1.0 - 0.24 * trail;
	nstr += detail * (0.22 * trail + 0.48 * ridge);
	EMISSION += vec3(0.022, 0.025, 0.027) * film * ridge * (0.68 + grooves);
#endif
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	vec3 n = nstr > 0.001 ? world_normal(normalize(world_nrm), nh.rg, nstr) : normalize(world_nrm);
#ifdef AFTER_RAIN
	// One layer of ripples on portable renderers. No extra texture reads.
	float water = (0.16 * film + 0.84 * puddle) * (1.0 - smoothstep(0.05, 0.14, max(length(wx), length(wy))));
	if (water > 0.015) {
		vec3 ripple = rain_impact(wp, wx, wy, 1.89, wet_time) * water;
		n = normalize(n + vec3(ripple.x, 0.0, ripple.y));
		EMISSION += vec3(0.64, 0.77, 0.94) * ripple.z;
	}
#endif
#ifdef WET_ROAD
#ifdef PAVEMENT_DETAIL
	// Wind corrugates the surface independently of the pavement normal.
	n.xz += ((grain.ga - 0.5) * 0.019 + (pores.ga - 0.5) * 0.013) * slick;
	// When a footprint grows wider than the ripple diameter, leave
	// only the wind texture. Two cell sizes avoid a grid of impacts.
	float water = (0.21 * film + 0.79 * puddle) * (1.0 - trail);
	water *= 1.0 - smoothstep(0.065, 0.21, max(length(wx), length(wy)));
	vec3 impacts = vec3(0.0);
	if (water > 0.015) {
		impacts = rain_impact(wp, wx, wy, 1.48, wet_time) + rain_impact(wp + 13.8, wx, wy, 2.37, wet_time);
		impacts *= water;
		n = normalize(n + vec3(impacts.x, 0.0, impacts.y));
		EMISSION += vec3(0.64, 0.77, 0.94) * impacts.z;
	}
#else
	// Short-lived capillary waves at drop impacts. Fade them out once
	// the projected footprint can no longer resolve the crest.
	float still = puddle * (1.0 - trail) * (1.0 - smoothstep(0.012, 0.045, max(sdw.x, sdw.y)));
	if (still > 0.001) {
		vec2 cell = wp * 1.65;
		vec3 seed = textureLod(noise_map, floor(cell) * 0.035, 0.0).rgb;
		float age = fract(wet_time * (1.32 + seed.x) + 17.0 * seed.y);
		vec2 q = fract(cell) - (0.25 + 0.5 * seed.yz);
		float wave = (length(q) - age * 0.24) * 36.0;
		float slope = wave * exp(-wave * wave) * (1.0 - age);
		n.xz += still * 0.028 * slope * q / max(length(q), 0.001);
	}
#endif
#ifndef METAL_RAYS
	// Restrict this pass to the matching camera. The rear-view display and
	// the environment probes see the same asphalt from other viewpoints.
	if (reflected_eye.w > 0.0 && distance(CAMERA_POSITION_WORLD, reflected_eye.xyz) < 0.03) {
		vec2 uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y);
		// The broken film between pools scatters the reflection along the
		// sightline. Only standing water resolves the spokes and lettering.
		float polish = mix(film * film, 1.0, puddle) * (1.0 - trail);
		uv += (nh.rg - 0.5) * vec2(0.031, 0.085) * (1.0 - 0.83 * polish);
		uv.y += (hairlines.r - 0.5) * 0.011;
#ifdef PAVEMENT_DETAIL
		uv += impacts.xy * 0.42;
		// Filter the low-resolution mirror in its own texels. As the
		// water thins, highlights stretch along the view direction.
		vec2 spread = mix(vec2(0.88, 1.34), vec2(0.48, 0.54), polish) / vec2(textureSize(reflection, 0));
		vec4 bottom = 0.25 * (textureLod(reflection, uv + spread, 0.0) + textureLod(reflection, uv - spread, 0.0)
				+ textureLod(reflection, uv + vec2(spread.x, -spread.y), 0.0) + textureLod(reflection, uv + vec2(-spread.x, spread.y), 0.0));
#else
		vec4 bottom = textureLod(reflection, uv, 0.0);
#endif
		float cover = bottom.a * (0.17 + 0.69 * polish) * (1.0 - 0.66 * trail);
		float grazing = 1.0 - clamp(dot(normalize(CAMERA_POSITION_WORLD - world_pos), n), 0.0, 1.0);
		float fresnel = 0.026 + 0.974 * pow(grazing, 5.0);
		ROUGHNESS = mix(ROUGHNESS, 0.93, cover);
		SPECULAR *= 1.0 - cover;
		EMISSION += bottom.rgb * fresnel * cover * 1.18;
	}
#endif
#endif
#ifdef METAL_RAYS
	// The native pass casts from the main eye in screen order. Other
	// cameras sharing these materials must keep the ordinary sky light.
	if (metal_eye.w > 0.0 && distance(CAMERA_POSITION_WORLD, metal_eye.xyz) < 0.03) {
#if defined(WET_ROAD) || defined(AFTER_RAIN)
		float polish = mix(film * film, 1.0, puddle);
#ifdef WET_ROAD
		polish *= 1.0 - trail;
#endif
		// Filter along the reflection and keep the distortion attached to
		// the paving. At grazing angles a thin film still scatters sky light.
		vec4 wave = textureGrad(noise_map, wp * 0.19, wx * 0.19, wy * 0.19);
		vec2 ripple = (wave.ga - 0.5) * vec2(0.016, 0.043) * (1.0 - 0.55 * polish);
		ripple += (nh.rg - 0.5) * vec2(0.019, 0.057) * ROUGHNESS;
		vec2 uv = SCREEN_UV + ripple;
#if defined(WET_ROAD) && defined(PAVEMENT_DETAIL)
		uv += impacts.xy * 0.42;
#endif
		vec2 blur = vec2(0.0, mix(2.5, 0.72, polish) / float(textureSize(metal_rays, 0).y));
		vec4 hit = 0.50 * textureLod(metal_rays, uv, 0.0)
				+ 0.25 * (textureLod(metal_rays, uv - blur, 0.0) + textureLod(metal_rays, uv + blur, 0.0));
		float weight = (0.20 + 0.68 * polish) * mix(0.76, 1.0, wave.r);
#ifdef WET_ROAD
		weight *= 1.0 - 0.66 * trail;
#endif
		float cover = hit.a * weight;
		float grazing = 1.0 - clamp(dot(normalize(CAMERA_POSITION_WORLD - world_pos), n), 0.0, 1.0);
		float fresnel = 0.021 + 0.979 * pow(grazing, 5.0);
		ROUGHNESS = mix(ROUGHNESS, 0.40, 0.66 * cover);
		SPECULAR *= 1.0 - 0.68 * cover;
		// Linear RGB is already premultiplied by the reflected silhouette.
		EMISSION += hit.rgb * fresnel * weight;
#else
		// Supplement the existing sun and tire shadows with sky occlusion.
		AO *= 1.0 - 0.25 * textureLod(metal_rays, SCREEN_UV, 0.0).a;
#endif
	}
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION += flood_light(world_pos, n, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	FAR_SHADOW_APPLY(world_pos, n)
	COMPAT_ENCODE_OUTPUT
}
