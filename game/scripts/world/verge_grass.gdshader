shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/grass.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"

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
	float gust = sin(dot(p.xz, wind) * 0.24 - TIME * 1.8);
	float ripple = sin(dot(p.xz, vec2(1.6, -2.1)) - 4.15 * TIME + 2.4 * clumps.g);
	vec2 flow = wind * (0.19 + 0.17 * gust + 0.08 * ripple + 0.15 * rainfall);
	float growth = sward_height(clumps);
	vec3 n = normalize(cross(MODEL_MATRIX[0].xyz, MODEL_MATRIX[2].xyz));
	ground_normal = n * sign(n.y);
#ifdef GRASS_BLADES
	// UV.y runs from the buried root to the free tip. Bend blades
	// outward from their shared crown, twisting as the stem flexes.
	float t = UV.y;
	vec2 dir = UV2;
	float lean = COLOR.r;
	float seed = smoothstep(0.84, 0.95, COLOR.b) * (1.0 - smoothstep(0.03, 0.15, lean));
	float height = h * (0.84 + 0.24 * growth + 0.18 * seed);
	float width = mix(0.0028, 0.0065, COLOR.g) * (1.0 - 0.46 * t);
	vec2 across = vec2(-dir.y, dir.x) + dir * ((COLOR.a - 0.5) * 1.8 * t);
	vec2 spread = dir * (0.14 + 1.06 * lean);
	vec2 bend = (spread + flow) * height * t * t + across * UV.x * width * fade;
	h = height * t * (1.0 - 0.28 * lean * t);
	ground_normal.xz += dir * (0.29 + 0.3 * lean) + across * UV.x * 0.36 - flow * t;
	ground_normal = normalize(ground_normal);
	tone *= mix(vec3(0.039, 0.084, 0.021), vec3(0.102, 0.127, 0.041), COLOR.b * COLOR.b);
	tone *= mix(vec3(1.0), vec3(1.56, 1.32, 0.97), seed) * (0.64 + 0.62 * COLOR.a);
#else
	// Broad cutouts fill the thatch below the ribbons, then carry
	// the silhouette once individual blades are smaller than pixels.
	h *= 0.99 + 0.43 * growth + 0.42 * smoothstep(6.0, 16.0, dist);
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
	float tip = UV.y;
	// A thin midrib and darker edges break up long, flat highlights.
	float rib = 1.0 - smoothstep(0.0, 0.14 + fwidth(UV.x), abs(UV.x));
	rib *= 1.0 - smoothstep(0.15, 0.72, fwidth(UV.x));
	ALBEDO = tone * (0.17 + 1.32 * tip * tip) * (1.0 - 0.27 * abs(UV.x) + 0.27 * rib);
#else
	vec4 tuft = lin4(texture(blades, UV));
	float side = abs(COLOR.r * 2.0 - 1.0);
	ALPHA = tuft.a * (1.0 - smoothstep(0.68, 1.0, side));
	ALPHA_SCISSOR_THRESHOLD = 0.36;
	// Grade each blade from its shaded root to a pale tip. Both sides
	// take the light of the ground rather than the card's plane.
	float tip = 1.0 - UV.y;
	ALBEDO = tuft.rgb * tone * vec3(0.325, 0.36, 0.77) * (0.23 + 1.92 * tip);
#endif
#ifdef WIND_IN_GRASS
	ALBEDO *= mix(vec3(1.0), vec3(0.87, 0.95, 0.82), rainfall);
	ROUGHNESS = 0.97 - rainfall * (0.32 + 0.38 * tip);
	SPECULAR = rainfall * (0.14 + 0.25 * tip);
	AO = mix(0.26 + 0.74 * tip, 1.0, 0.36 * rainfall);
	AO_LIGHT_AFFECT = 0.53;
	BACKLIGHT = ALBEDO * vec3(0.41, 0.48, 0.18) * tip;
#else
	ROUGHNESS = 0.97;
	SPECULAR = 0.0;
#endif
	NORMAL = (VIEW_MATRIX * vec4(ground_normal, 0.0)).xyz;
	EMISSION = flood_light(world_pos, ground_normal, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	COMPAT_ENCODE_OUTPUT
}
