shader_type spatial;
render_mode cull_disabled;

// Meadow grass round the camera. Every patch stays put in a square that repeats across the
// world, and is drawn at the copy nearest the eye, so nothing runs per frame on the CPU.
// BLADES are ribbons close by. Without it, cards carry the sward out to where they are
// smaller than a pixel.
#include "res://scripts/world/wild.gdshaderinc"

global uniform float world_time;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D tufts : source_color, filter_linear_mipmap, repeat_disable;
// Height of the ground, how much grows on it and whether that is sand, over this rectangle (corner, 1 / size).
uniform sampler2D lie : filter_linear, repeat_disable;
uniform vec4 lie_area;
uniform float span = 32.0;
uniform float fade_end = 16.0;
uniform float rainfall = 0.0;

varying vec3 tone;
varying vec3 lean;

void vertex() {
	vec3 eye = CAMERA_POSITION_WORLD;
	float turn = INSTANCE_CUSTOM.z * TAU;
	mat2 spin = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
	vec2 home = INSTANCE_CUSTOM.xy * span + spin * VERTEX.xz;
	vec2 p = home + floor((eye.xz - home) / span + 0.5) * span;
	vec3 ground = textureLod(lie, (p - lie_area.xy) * lie_area.zw, 0.0).rgb;
	vec3 root = vec3(p.x, ground.x, p.y);
	float dist = distance(eye, root);
	float luck = COLOR.g;
	float grown = smoothstep(luck * 0.8, luck * 0.8 + 0.2, ground.y);
	// Thin out one plant at a time. All of them shrinking together shows as a ring.
	float fade = grown * (1.0 - smoothstep(0.72, 1.0, dist / (fade_end * (0.55 + 0.45 * COLOR.a))));
	vec3 ahead = -INV_VIEW_MATRIX[2].xyz;
	if (fade < 0.08 || dot(root - eye, ahead) < -2.0) {
		VERTEX = eye;
		tone = vec3(0.0);
		lean = vec3(0.0, 1.0, 0.0);
	} else {
		vec4 field = textureLod(noise_map, p * 0.0021, 0.0);
		vec4 drift = textureLod(noise_map, vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * 0.0093, 0.0);
		vec4 clumps = textureLod(noise_map, p * 0.05, 1.0);
		float sward = wild_sward(drift, clumps);
		tone = wild_tone(field, drift, clumps) * (0.8 + 0.4 * COLOR.b);
		// Marram: tall, pale and in tussocks.
		tone = mix(tone, vec3(0.165, 0.150, 0.080) * (0.75 + 0.5 * COLOR.b), ground.b * 0.8);
		fade *= mix(1.0, 1.5 * smoothstep(0.48, 0.6, clumps.a * 0.6 + clumps.g * 0.4), ground.b);
		float tall = VERTEX.y * fade * (0.5 + 0.75 * sward) * (0.75 + 0.6 * drift.r);
		vec2 wind = vec2(0.62, -0.78);
		float gust = sin(dot(p, wind) * 0.24 - world_time * 1.8);
		float ripple = sin(dot(p, vec2(1.6, -2.1)) - 4.15 * world_time + 6.0 * luck);
		vec2 flow = wind * (0.16 + 0.15 * gust + 0.07 * ripple + 0.15 * rainfall);
		vec2 dir = spin * UV2;
		float t = UV.y;
		vec3 at = root - vec3(0.0, 0.03, 0.0);
#ifdef BLADES
		vec2 across = vec2(-dir.y, dir.x);
		float width = mix(0.0045, 0.009, COLOR.b) * (1.0 + dist * 0.12);
		if (COLOR.r < 0.1) {
			// A blade.
			at.xz += (dir * (0.25 + 0.75 * COLOR.a) + flow) * tall * t * t + across * UV.x * width * fade;
			at.y += tall * t * (1.0 - 0.28 * t);
			tone *= mix(0.5, 1.45, t);
			lean = vec3(dir.x * 0.5 + across.x * UV.x * 0.5, 1.0, dir.y * 0.5 + across.y * UV.x * 0.5);
		} else if (COLOR.r < 0.4) {
			// A flowering stem, its head of seeds pale in the light.
			tall *= smoothstep(0.42, 0.6, drift.g * 0.5 + clumps.r * 0.3 + luck * 0.3);
			float head = smoothstep(0.66, 0.8, t);
			at.xz += (dir * 0.18 + flow * 1.3) * tall * t * t + across * UV.x * mix(0.0016, 0.011, head * (1.0 - smoothstep(0.93, 1.0, t))) * (1.0 + dist * 0.07);
			at.y += tall * t;
			tone = mix(tone, vec3(0.235, 0.185, 0.105), 0.35 + 0.65 * head);
			lean = vec3(across.x * UV.x * 0.6, 1.0, across.y * UV.x * 0.6);
		} else {
			// Buttercups, ox-eye daisies and knapweed, each keeping to its own drifts.
			float kind = drift.b + (luck - 0.5) * 0.3;
			float bloom = smoothstep(0.52, 0.66, field.a * 0.4 + drift.g * 0.35 + clumps.g * 0.25);
			tall *= bloom;
			at.xz += (vec2(COLOR.b, COLOR.a) - 0.5 + flow) * tall * 0.6 * t * t;
			at.y += tall * t;
			if (COLOR.r > 0.8) {
				at.xz += dir * (0.012 + 0.012 * luck) * bloom * (1.0 + dist * 0.05);
				tone = kind < 0.35 ? vec3(0.62, 0.42, 0.02) : (kind < 0.62 ? vec3(0.56, 0.55, 0.50) : vec3(0.26, 0.10, 0.30));
				tone *= mix(0.6, 1.0, length(UV2));
			} else {
				at.xz += across * UV.x * 0.002;
			}
			lean = vec3(0.0, 1.0, 0.0);
		}
#else
		// Cards stand taller than the ribbons they take over from, as only their tips show.
		at.xz += dir * (0.9 + 0.012 * dist) * smoothstep(0.09, 0.24, tall) + flow * tall * t * t;
		at.y += tall * t;
		lean = vec3(dir.x * 0.5, 1.0, dir.y * 0.5);
#endif
		VERTEX = at;
	}
	lean = normalize(lean);
}

void fragment() {
#ifdef BLADES
	ALBEDO = tone;
	float tip = UV.y;
#else
	vec4 leaf = texture(tufts, vec2(UV.x, 1.0 - UV.y));
	// The photo's tufts are cut off square. Fray their feet into the ground.
	float tip = min(UV.y * 1.4, 1.0);
	ALPHA = leaf.a * smoothstep(0.0, 0.22, tip - 0.16 * abs(fract(UV.x * 37.0) - 0.5) - 0.02);
	ALPHA_SCISSOR_THRESHOLD = 0.3;
	// The photo's own green gives way to the meadow's tone.
	float light = dot(leaf.rgb, vec3(0.2126, 0.7152, 0.0722)) * 6.6;
	ALBEDO = tone * mix(1.0, light, 0.7) * (0.78 + 0.6 * tip);
#endif
	ALBEDO *= mix(vec3(1.0), vec3(0.72, 0.8, 0.74), rainfall);
	ROUGHNESS = 0.92 - 0.35 * rainfall * tip;
	SPECULAR = 0.05 + 0.2 * rainfall * tip;
	AO = 0.6 + 0.4 * tip;
	AO_LIGHT_AFFECT = 0.5;
	BACKLIGHT = ALBEDO * vec3(0.6, 0.6, 0.35) * tip;
	NORMAL = normalize((VIEW_MATRIX * vec4(lean, 0.0)).xyz);
}
