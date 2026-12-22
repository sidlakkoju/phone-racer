shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/grass.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"

global uniform float world_time;
#ifndef GRASS_BLADES
uniform sampler2D blades : source_color, filter_linear_mipmap, repeat_disable;
#endif
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform float fade_end;

varying vec3 world_pos;
varying vec3 ground_normal;
varying vec3 tone;

void vertex() {
	// The vertices of a leaf or tuft have the same root. Randomise
	// the root positions once per patch, independently of the camera.
	vec2 root = fract(VERTEX.xz + fract(INSTANCE_CUSTOM.w) * vec2(9.7, 4.5));
	vec3 base = vec3(root.x, 0.0, root.y) + INSTANCE_CUSTOM.xyz * root.x * root.y;
	vec3 p = (MODEL_MATRIX * vec4(base, 1.0)).xyz;
	float dist = distance(CAMERA_POSITION_WORLD, p);
	float fade = 1.0 - smoothstep(fade_end * 0.42, fade_end, dist);
	vec4 field_noise = textureLod(noise_map, p.xz * 0.0021, 0.0);
	vec4 clumps = textureLod(noise_map, p.xz * 0.05, 1.0);
	// Only exposed patch edges taper into the underlying lawn. The turf,
	// gravel and road can each cut a different outline into the same batch.
	int edges = int(INSTANCE_CUSTOM.w);
	if (edges != 0) {
		float along = min((edges & 1) != 0 ? root.x : 1.0, (edges & 2) != 0 ? 1.0 - root.x : 1.0);
		float across = min((edges & 4) != 0 ? root.y : 1.0, (edges & 8) != 0 ? 1.0 - root.y : 1.0);
		float edge_growth = min(along, across) + 0.55 * (clumps.g - 0.5) + 0.36 * (clumps.a - 0.5);
#ifdef WIND_IN_GRASS
		fade *= smoothstep(-0.13, 0.45, edge_growth);
#else
		fade *= smoothstep(-0.1, 0.7, edge_growth);
#endif
	}
	tone = grass_tone(field_noise, clumps, 0.0);
	float straw = smoothstep(0.51, 0.81, clumps.g + (clumps.a - 0.5) * 0.42);
	tone *= mix(vec3(1.0), vec3(1.55, 1.02, 0.79), straw);
	// Sink roots below the drawn ground. At distance each tuft recedes
	// into the matching lawn before the renderer drops the whole batch.
	float h = VERTEX.y * fade * (0.68 + 0.64 * clumps.a);
#ifdef WIND_IN_GRASS
	// The same wind crosses the close blades and the distant tufts.
	vec2 wind = vec2(0.62, -0.78);
	float gust = sin(dot(p.xz, wind) * 0.24 - world_time * 1.8);
	float ripple = sin(dot(p.xz, vec2(1.6, -2.1)) - 4.15 * world_time + 2.4 * clumps.g);
	vec2 flow = wind * (0.19 + 0.17 * gust + 0.08 * ripple + 0.15 * rainfall);
	float growth = sward_height(clumps);
	vec3 n = normalize(cross(MODEL_MATRIX[0].xyz, MODEL_MATRIX[2].xyz));
	ground_normal = n * sign(n.y);
#ifdef GRASS_BLADES
	// Give each crown a different orientation on each repeat. This also
	// keeps the pale stems from leaning in identical rows along the verge.
	float t = UV.y;
	vec2 dir = UV2 * (1.0 - 2.0 * step(0.5, fract(INSTANCE_CUSTOM.w)));
	vec2 across = vec2(-dir.y, dir.x);
	float height = h * (0.86 + 0.47 * growth);
	float width;
	vec2 bend;
	if (COLOR.r > 0.97) {
		// Thin ryegrass stem. The top segment bends as one piece so the
		// two rows of seeds stay attached even in a gust.
		height *= smoothstep(0.31, 0.68, clumps.r + 0.36 * (COLOR.a - 0.5));
		float arc = 0.63 * t + max(t - 0.63, 0.0) * 0.77;
		width = 0.0032 + COLOR.g * 0.0021;
		bend = (dir * (0.14 + 0.28 * COLOR.b) + flow) * height * arc;
		h = height * t;
		tone *= mix(vec3(0.072, 0.104, 0.033), vec3(0.269, 0.211, 0.11), smoothstep(0.5, 0.82, t));
		ground_normal.xz += across * UV.x * 0.72;
	} else if (COLOR.r > 0.9) {
		// Low rosettes have a long petiole and wide, ribbed leaves.
		float reach = 0.4 + 0.74 * COLOR.a;
		height *= 0.92 - 0.26 * clumps.g;
		across += dir * (0.45 + t * (COLOR.a - 0.5));
		width = mix(0.009, 0.017, COLOR.g);
		bend = (dir * reach + flow * 0.5) * height * t;
		h = height * t * (1.48 - t * (0.37 + 0.51 * COLOR.a));
		tone *= mix(vec3(0.039, 0.092, 0.023), vec3(0.092, 0.148, 0.044), COLOR.b);
		ground_normal.xz += dir * (0.96 - t) + across * UV.x * 0.64;
	} else if (COLOR.r > 0.86) {
		// Moist clumps support small blooms, concentrated in the spring
		// grass. The same lateral stem motion drives all the petals.
		float moist = smoothstep(0.35, 0.58, clumps.r * 0.65 + COLOR.b * 0.35);
		height *= moist;
		vec2 axis = vec2(COLOR.g, COLOR.a) - vec2(0.5);
		width = mix(0.0051, 0.010, step(0.9, t)) * moist;
		bend = (axis + flow * 0.45) * height * t;
		h = height * t;
		tone = mix(vec3(0.045, 0.094, 0.02), vec3(0.43, 0.387, 0.292), smoothstep(0.91, 1.0, t));
		ground_normal.xz += across * UV.x * 1.2;
	} else {
		float lean = COLOR.r;
		width = mix(0.0031, 0.0063, COLOR.g);
		across += dir * ((COLOR.a - 0.5) * 1.65 * t);
		vec2 spread = dir * (0.21 + 1.15 * lean);
		bend = (spread * (0.41 + 0.59 * t) + flow * t) * height * t;
		h = height * t * (1.0 - (0.4 * lean + 0.08 * rainfall) * t);
		tone *= mix(vec3(0.031, 0.081, 0.022), vec3(0.134, 0.148, 0.061), COLOR.b * COLOR.b);
		tone *= 0.72 + 0.62 * COLOR.a;
		ground_normal.xz += dir * (0.62 - 0.49 * lean) + across * UV.x * 0.55;
	}
	bend += across * UV.x * width * fade;
	ground_normal.xz -= flow * t;
	ground_normal = normalize(ground_normal);
#else
	// Broad cutouts fill the thatch below the ribbons, then carry
	// the silhouette once individual blades are smaller than pixels.
#ifdef SHORT_GRASS
	// The portable strips span a wider patch. Keep a narrow profile
	// and taper the width with the height as the roots recede.
	h *= 0.89 + 0.34 * growth;
	UV2 *= vec2(0.85, 0.65) * (0.4 + 0.6 * fade);
	tone *= mix(vec3(1.17, 1.09, 1.12), vec3(0.90, 1.0, 1.10), straw);
#else
	h *= 1.16 + 0.25 * growth + 0.45 * smoothstep(6.0, 16.0, dist);
	UV2 *= 1.0 + 0.27 * (1.0 - smoothstep(8.0, 14.0, dist));
#endif
	UV.x = mix(UV.x, 1.0 - UV.x, step(0.5, fract(INSTANCE_CUSTOM.w)));
	tone *= vec3(0.77, 0.86, 0.97) * (1.13 - 0.23 * growth);
	vec2 bend = flow * h;
	base.xz += UV2;
	ground_normal.xz += UV2 * 1.6 + flow * (1.0 - UV.y);
	ground_normal = normalize(ground_normal);
#endif
	base.x += dot(MODEL_MATRIX[0].xz, bend) / dot(MODEL_MATRIX[0].xz, MODEL_MATRIX[0].xz);
	base.z += dot(MODEL_MATRIX[2].xz, bend) / dot(MODEL_MATRIX[2].xz, MODEL_MATRIX[2].xz);
	VERTEX = base + vec3(0.0, h - 0.055, 0.0);
#else
	VERTEX = base + vec3(UV2.x, h - 0.055, UV2.y);
	vec3 n = normalize(cross(MODEL_MATRIX[0].xyz, MODEL_MATRIX[2].xyz));
	ground_normal = n * sign(n.y);
#endif
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
#ifdef GRASS_BLADES
	float tip = min(UV.y, 1.0);
	// A thin midrib and darker edges break up long, flat highlights.
	float rib = 1.0 - smoothstep(0.0, 0.14 + fwidth(UV.x), abs(UV.x));
	rib *= 1.0 - smoothstep(0.15, 0.72, fwidth(UV.x));
	ALBEDO = tone * (0.29 + 1.11 * tip * tip) * (1.0 - 0.17 * abs(UV.x) + 0.28 * rib);
	if (COLOR.r > 0.9 && COLOR.r < 0.97) {
		float veins = abs(fract(tip * 11.0 - abs(UV.x) * 0.8) - 0.5);
		float detail = 1.0 - smoothstep(0.01, 0.05, fwidth(tip));
		ALBEDO *= 1.0 + 0.26 * (1.0 - smoothstep(0.0, 0.13, veins)) * detail + 0.24 * rib;
	}
#else
	vec4 tuft = lin4(texture(blades, UV));
#ifdef SHORT_GRASS
	// Tuck the corners into the soil so the profile follows the grass.
	float side = abs(fract(UV.x * 4.0) * 2.0 - 1.0);
	if (tuft.a * (1.0 - smoothstep(0.37, 0.96, side)) < 0.33) {
		discard;
	}
#else
	float side = abs(COLOR.r * 2.0 - 1.0);
	ALPHA = tuft.a * (1.0 - smoothstep(0.68, 1.0, side));
#ifdef WIND_IN_GRASS
	ALPHA_SCISSOR_THRESHOLD = 0.29;
#else
	ALPHA_SCISSOR_THRESHOLD = 0.36;
#endif
#endif
	// Grade each blade from its shaded root to a pale tip. Both sides
	// take the light of the ground rather than the card's plane.
	float tip = 1.0 - UV.y;
	ALBEDO = tuft.rgb * tone * vec3(0.325, 0.36, 0.77) * (0.23 + 1.92 * tip);
#endif
#ifdef WIND_IN_GRASS
	ALBEDO *= mix(vec3(1.0), vec3(0.81, 0.93, 0.84), rainfall);
	ROUGHNESS = 0.92 - rainfall * (0.23 + 0.31 * tip);
	SPECULAR = 0.05 + rainfall * (0.1 + 0.2 * tip);
#ifdef GRASS_BLADES
	float damp = rainfall * (0.1 + COLOR.a * 0.9) * tip;
	ROUGHNESS -= 0.13 * damp;
	SPECULAR += 0.12 * damp;
#endif
	AO = mix(0.26 + 0.74 * tip, 1.0, 0.36 * rainfall);
	AO_LIGHT_AFFECT = 0.53;
	BACKLIGHT = ALBEDO * vec3(0.57, 0.65, 0.28) * tip;
#else
	ROUGHNESS = 0.97;
	SPECULAR = 0.0;
#endif
	NORMAL = (VIEW_MATRIX * vec4(ground_normal, 0.0)).xyz;
	EMISSION = flood_light(world_pos, ground_normal, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	COMPAT_ENCODE_OUTPUT
}
