#include "res://scripts/world/flood.gdshaderinc"
#ifndef DETAIL_FILTER
#define DETAIL_FILTER filter_linear_mipmap
#endif

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, DETAIL_FILTER, repeat_enable;
uniform sampler2D normal_tex : hint_normal, DETAIL_FILTER, repeat_enable;
uniform sampler2D emission_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float use_orm = 1.0;
uniform float use_normal = 1.0;
uniform float normal_depth = 1.0;
uniform float vertex_ao = 1.0;
uniform float ao_strength = 0.8;
uniform float roughness_scale = 1.0;
uniform float metallic_scale = 1.0;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float emission_facing = 0.0;
uniform float alpha_cut = 0.4;
uniform float alpha_gain = 1.0;
uniform float base_dark = 0.2;
uniform bool joint_trim = true;
// 0 for surfaces the circuit's floodlights cannot reach, such as tunnel linings.
uniform float flood_gain = 1.0;
uniform float tone_var = 0.03;
#ifdef RAIN_RUNOFF
uniform sampler2D runoff : filter_linear_mipmap, repeat_enable;
uniform bool wet;
#endif
#ifdef FLAG_WAVE
uniform float wave_amp = 0.42;
uniform float wave_speed = 6.5;
uniform float flag_length = 2.4;
PER_OBJECT vec4 flag_rect = vec4(0.0, 0.0, 1.0, 1.0);
global uniform float flag_clock;
#endif
#ifdef GLASS
uniform vec4 glass_rows = vec4(0.25, 0.375, 0.5625, 0.625);
uniform float interior_gain = 0.2;
uniform float interior_depth = 0.35;
uniform vec3 glass_f0 = vec3(0.33, 0.39, 0.43);
uniform float glass_rough = 0.06;
uniform float pane_warp = 0.035;
uniform float window_night = 0.0;
uniform float room_boost = 1.0;
uniform float always_lit = 0.0;
#endif
#ifdef LAMP
PER_OBJECT vec4 lamp_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
PER_OBJECT float lamp_energy = 0.0;
#endif
#ifdef LED
uniform vec4 led_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float led_count = 10.0;
uniform float panel_scale = 1.0;
#endif

global uniform float gfx_dither;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
// WebGL has per-instance parameter slots for a few hundred objects, fewer than
// the circuit's furniture, so the web build skips the LOD fade and tone jitter.
const vec4 lod_fade = vec4(0.0);
const float inst_tone = 1.0;
#else
instance uniform vec4 lod_fade = vec4(0.0);
instance uniform float inst_tone = 1.0;
#endif

varying flat vec2 lod_keep;
varying vec4 model_pos;
#ifdef GLASS
varying flat float glass_face;
#endif

float hash_lamp(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float lod_dither(vec2 p) {
	p += 5.588238 * mod(floor(TIME * 120.0), 64.0) * gfx_dither;
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void vertex() {
	lod_keep = vec2(1.0);
#ifdef STRUCTURE
	// Bent runs carry ground and cap heights in UV2. Rigid portals and
	// end posts supply the same pair per instance.
	levels = UV2 + INSTANCE_CUSTOM.xy;
	if (INSTANCE_CUSTOM.y > INSTANCE_CUSTOM.x) {
		levels.x += dot(INSTANCE_CUSTOM.zw, (MODEL_MATRIX * vec4(VERTEX, 0.0)).xz);
	}
#else
	// Joint trim of a barrier tile (TrackFurniture.items): its lean at the start and the
	// lean's change per metre, then the same for its drop.
	if (joint_trim) {
		VERTEX.x += VERTEX.z * (INSTANCE_CUSTOM.x + INSTANCE_CUSTOM.y * VERTEX.x);
		VERTEX.y += INSTANCE_CUSTOM.z + INSTANCE_CUSTOM.w * VERTEX.x;
	}
#endif
	model_pos = vec4((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, VERTEX.y);
#ifdef STRUCTURE
	if (levels.y > levels.x) {
		model_pos.w = model_pos.y - levels.x;
		// Keep board marks level even where the top of a poured wall rakes down.
		if (!precast && !vent && abs(NORMAL.y) < 0.1) {
			UV.y = -model_pos.y * 0.25;
		}
	}
#endif
	if (!IN_SHADOW_PASS && lod_fade.z + lod_fade.w > 0.0) {
		float d = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
		if (lod_fade.z > 0.0) {
			lod_keep.x = clamp((d - lod_fade.x + lod_fade.z) / (2.0 * lod_fade.z), 0.0, 1.0);
		}
		if (lod_fade.w > 0.0) {
			lod_keep.y = clamp((lod_fade.y + lod_fade.w - d) / (2.0 * lod_fade.w), 0.0, 1.0);
		}
	}
#ifdef FLAG_WAVE
	float u = UV2.x;
	float v = UV2.y;
	float ph = dot(NODE_POSITION_WORLD.xz, vec2(0.37, 0.21));
#ifdef FLAG_TIME
	float clock = TIME;
#else
	float clock = flag_clock;
#endif
	float t = clock * wave_speed;
	float k1 = 4.6;
	float k2 = 10.5;
	float p1 = u * k1 - t + ph + v * 0.5;
	float p2 = u * k2 - t * 1.6 + ph * 1.3 - v * 1.2;
	float gust = 0.75 + 0.25 * sin(clock * 0.7 + ph);
	float amp = wave_amp * gust * u;
	float w = (sin(p1) + 0.35 * sin(p2)) * amp;
	float dw = (cos(p1) * k1 + 0.35 * cos(p2) * k2) * amp + (sin(p1) + 0.35 * sin(p2)) * wave_amp * gust;
	float dwdv = (cos(p1) * 0.5 - 0.35 * 1.2 * cos(p2)) * amp;
	VERTEX.z += w;
	VERTEX.x -= u * (0.04 + 0.05 * (1.0 - gust)) * flag_length * (0.7 + 0.3 * cos(p1));
	VERTEX.y -= u * u * (0.22 * (1.2 - gust)) + 0.03 * u * sin(p1 * 0.5) - 0.09 * u * sin(p2 + v * 2.0);
	NORMAL = normalize(vec3(-dw / flag_length, -dwdv / 1.6, 1.0));
	TANGENT = normalize(vec3(1.0, 0.0, dw / flag_length));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
#endif
#ifdef GLASS
	// Keep the seed constant across a facade. The mesh offsets each floor's
	// glass UV by whole tiles so a room can never change halfway up a pane.
	glass_face = round(dot(NORMAL, vec3(7.0, 0.0, 13.0))) + floor(dot(MODEL_MATRIX[3].xz, vec2(0.02)));
#endif
	if (lod_keep.x <= 0.0 || lod_keep.y <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_keep.x < 1.0 || lod_keep.y < 1.0) {
		float h = lod_dither(FRAGCOORD.xy);
		if (h < 1.0 - lod_keep.x || h >= lod_keep.y) {
			discard;
		}
	}
	vec2 tex_uv = UV;
#ifdef FLAG_WAVE
	tex_uv = flag_rect.xy + clamp(UV, vec2(0.002), vec2(0.998)) * flag_rect.zw;
#endif
	vec4 a = lin4(texture(albedo_tex, tex_uv));
	vec3 c = a.rgb * lin3(tint) * mix(vec3(1.0), COLOR.rgb, vertex_ao);
	float upness = abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y);
	c *= 1.0 - base_dark * exp(-max(model_pos.w, 0.0) * 3.5) * (1.0 - smoothstep(0.5, 0.9, upness));
	c *= inst_tone;
	c *= 1.0 + tone_var * sin(model_pos.x * 0.37 + model_pos.z * 0.21) * sin(model_pos.z * 0.29 - model_pos.y * 0.53 + 1.7);
	ALBEDO = c;
	vec3 orm = mix(vec3(1.0, 0.8, 0.0), texture(orm_tex, UV).rgb, use_orm);
	ROUGHNESS = clamp(orm.g * roughness_scale, 0.04, 1.0);
	METALLIC = orm.b * metallic_scale;
#ifdef STRUCTURE
	vec2 grain_normal = weather_structure(model_pos.xyz, mat3(INV_VIEW_MATRIX) * NORMAL, UV, COLOR.rgb,
			ALBEDO, ROUGHNESS, METALLIC, SPECULAR, orm.r);
#endif
#ifdef TRUCK_PAINT
	// Clear coat belongs to the painted panels, not tyres, lenses or alloy.
	CLEARCOAT = 0.5 * step(0.4, a.r) * (1.0 - step(0.2, METALLIC)) * (1.0 - step(0.4, ROUGHNESS));
	CLEARCOAT_ROUGHNESS = 0.18;
#endif
#ifdef RAIN_RUNOFF
	// Broken films of water on horizontal ledges, narrow runoff on walls,
	// road spray along the bottom. Exclude sheltered tunnel linings.
	if (wet && flood_gain > 0.0) {
		vec3 n = mat3(INV_VIEW_MATRIX) * NORMAL;
		vec2 plane = vec2(abs(n.z) > abs(n.x) ? model_pos.x : model_pos.z, model_pos.y);
		vec4 grain = texture(runoff, model_pos.xz * 0.053);
		vec4 runs = texture(runoff, plane * vec2(0.153, 0.008));
		float film = smoothstep(0.28, 0.74, runs.g + (runs.a - 0.5) * 0.32);
		float ledge = smoothstep(0.35, 0.85, n.y);
		float splash = 1.0 - smoothstep(0.0, 0.65, model_pos.w + 0.36 * (grain.g - 0.5));
		float cover = mix(0.37 + 0.31 * film + 0.19 * splash, 0.63 + 0.35 * grain.r, ledge);
		cover *= smoothstep(-0.8, -0.05, n.y);
		ALBEDO *= 1.0 - vec3(0.54, 0.52, 0.47) * cover * (1.0 - 0.8 * METALLIC);
		ROUGHNESS = mix(ROUGHNESS, min(ROUGHNESS, 0.13), cover);
		CLEARCOAT = 0.55 * cover;
		CLEARCOAT_ROUGHNESS = 0.27 - 0.17 * cover;
	}
#endif
	AO = mix(1.0, orm.r, ao_strength * use_orm);
	AO_LIGHT_AFFECT = 0.2;
	if (use_normal > 0.5) {
		NORMAL_MAP = texture(normal_tex, tex_uv).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
#ifdef STRUCTURE
		NORMAL_MAP.xy += grain_normal;
#endif
	}
	vec3 e = lin3(emission_color) * emission_energy * lin4(texture(emission_tex, UV)).rgb;
	if (emission_facing > 0.0) {
		vec3 lens_n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
		lens_n = normalize(vec3(lens_n.x, lens_n.y * 0.25, lens_n.z));
		vec3 lens_v = normalize(CAMERA_POSITION_WORLD - (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		float facing = smoothstep(0.05, 0.6, dot(lens_n, lens_v));
		float vary = 0.92 + 0.16 * hash_lamp(floor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 1.7));
		e *= mix(1.0, (0.02 + 1.4 * facing) * vary, emission_facing);
	}
#ifdef LAMP
	e += lin4(lamp_color).rgb * lamp_energy * (0.25 + 0.75 * smoothstep(0.02, 0.25, max(a.r, max(a.g, a.b))));
#endif
#ifdef LED
	vec2 q = (UV - led_rect.xy) / led_rect.zw;
	vec2 g = q * led_count;
	vec2 cell = fract(g) - 0.5;
	float px = max(fwidth(g.x), fwidth(g.y));
	float r2 = dot(cell, cell);
	float sharp = clamp(1.0 - px * 1.2, 0.0, 1.0);
	float dot_ = exp(-r2 / mix(0.09, 0.035, sharp));
	float fill = mix(0.28, 0.2, sharp);
	float led = mix(fill, dot_, sharp);
	vec2 edge = min(q, 1.0 - q);
	float frame = smoothstep(0.035, 0.05, min(edge.x, edge.y));
	float view = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 0.6);
	float pulse = lin4(lamp_color).r > 0.5 ? 0.25 + 0.75 * (0.5 + 0.5 * sin(TIME * 3.4)) : 1.0;
	ALBEDO = vec3(0.01);
	ROUGHNESS = 0.6;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	AO = 1.0;
	FOG = vec4(0.0);
	e = lin4(lamp_color).rgb * lamp_energy * panel_scale * led / fill * frame * view * pulse;
	e += vec3(max(e.r, max(e.g, e.b))) * 0.45 * dot_ * dot_ * sharp;
#endif
#ifdef GLASS
	float pane = smoothstep(0.75, 0.95, orm.b);
	vec3 view_ts = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
	float facing = clamp(view_ts.z, 0.0, 1.0);
	float fres = pow(1.0 - facing, 5.0);
	float row = clamp((UV.y - glass_rows.x) / (glass_rows.y - glass_rows.x), 0.02, 0.98);
	vec2 room = vec2(floor(UV.x * 16.0), glass_face);
	vec2 run = vec2(floor(UV.x * 16.0 / 5.0), glass_face);
	vec4 rnd = fract(sin(vec4(dot(room, vec2(12.9898, 78.233)), dot(room, vec2(39.346, 11.135)), dot(room, vec2(73.156, 52.235)), dot(room, vec2(27.61, 94.27)))) * 43758.5453);
	float run_rnd = fract(sin(dot(run, vec2(91.73, 37.31))) * 43758.5453);
	vec3 wv = normalize(CAMERA_POSITION_WORLD - model_pos.xyz);
	float depth = interior_depth / max(facing, 0.3);
	vec2 offset = vec2(-view_ts.x, wv.y * 0.35) * depth;
	vec2 local = clamp(vec2(fract(UV.x * 16.0), row) + offset, vec2(0.02), vec2(0.98));
	vec2 in_uv = vec2((floor(rnd.x * 32.0) + local.x) / 32.0, mix(glass_rows.z, glass_rows.w, local.y));
	// Do not include the jumps between random atlas cells in the mip footprint.
	vec2 room_scale = vec2(0.5, (glass_rows.w - glass_rows.z) / (glass_rows.y - glass_rows.x));
	vec3 inside = lin4(textureGrad(albedo_tex, in_uv, dFdx(UV) * room_scale, dFdy(UV) * room_scale)).rgb;
	float lum = dot(inside, vec3(0.333));
	float ceiling = mix(1.0, 0.42, smoothstep(0.05, 0.95, row));
	float lit_day = step(0.3, rnd.y);
	float lit_night = step(0.25, run_rnd) * step(0.06, rnd.y);
	float lit = max(always_lit, mix(lit_day, lit_night, window_night));
	vec3 day_in = (min(inside, vec3(0.5)) * mix(0.7, 1.3, rnd.z) + vec3(0.03) * ceiling) * mix(vec3(1.05, 1.0, 0.92), vec3(0.94, 1.0, 1.07), rnd.w);
	vec3 lamp_tint = mix(vec3(1.0, 0.68, 0.39), vec3(0.83, 0.92, 1.0), run_rnd);
	vec3 night_in = lamp_tint * (ceiling * (0.045 + 1.2 * min(lum, 0.3)) + 1.4 * smoothstep(0.4, 0.85, lum)) * mix(0.8, 1.15, rnd.z);
	vec3 dark = vec3(0.045, 0.047, 0.05) * (0.6 + rnd.z) * min(1.0, 0.2 / max(interior_gain, 0.01));
	inside = mix(dark, mix(day_in, night_in, window_night), lit);
	float head = (1.0 - smoothstep(0.0, 0.2, row)) * pane;
	inside *= 1.0 - 0.55 * head * (1.0 - window_night);
	vec2 tilt = (rnd.zw - 0.5) * pane_warp * pane * (1.0 + 1.5 * fres);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL + TANGENT * tilt.x + BINORMAL * tilt.y, 0.0)).xyz);
	vec3 refl = reflect(-wv, wn);
	float ang = atan(refl.x, refl.z);
	float skyline = 0.014 + 0.006 * sin(ang * 5.0) + 0.003 * sin(ang * 13.0 + 1.3);
	float above = smoothstep(skyline - 0.03, skyline + 0.03, refl.y);
	vec3 f0 = glass_f0 * mix(0.42, 1.0, above) * mix(0.93, 1.07, rnd.x) * mix(1.0, 0.62, smoothstep(0.08, 0.75, refl.y)) * mix(1.0, 0.6, facing) * mix(1.0, 0.45, window_night);
	ALBEDO = mix(ALBEDO, f0, pane);
	METALLIC = mix(METALLIC, 1.0, pane);
	ROUGHNESS = mix(ROUGHNESS, glass_rough, pane);
	if (use_normal > 0.5) {
		NORMAL_MAP = vec3(NORMAL_MAP.xy + tilt * 0.5, NORMAL_MAP.z);
	}
	e += inside * interior_gain * room_boost * pane * (1.0 - fres) * mix(1.0, 1.0 - 0.45 * above * (1.0 - window_night), 1.0 - always_lit) * mix(1.0, 2.0, facing * (1.0 - window_night));
#endif
#ifndef LAMP
	vec3 flood_albedo = ALBEDO;
#ifdef GLASS
	flood_albedo = mix(ALBEDO, vec3(0.03), pane);
#endif
	e += flood_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz), flood_albedo, ROUGHNESS, CAMERA_POSITION_WORLD) * flood_gain;
#endif
	EMISSION = e;
#ifdef TRUCK_GLASS
	// Clear automotive glazing over modelled cabin geometry. Keep it separate
	// from the opaque architectural glass and its illuminated room treatment.
	float grazing = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 5.0);
	ALBEDO = vec3(0.055, 0.085, 0.09);
	ROUGHNESS = 0.085;
	METALLIC = 0.0;
	SPECULAR = 0.65;
	AO = 1.0;
	EMISSION = vec3(0.0);
	ALPHA = mix(0.38, 0.88, grazing);
#endif
	COMPAT_ENCODE_OUTPUT
#ifdef ALPHA_FENCE
	ALPHA = clamp(a.a * alpha_gain, 0.0, 1.0);
#endif
#ifdef ALPHA_CUT
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
#endif
}
