shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/grass.gdshaderinc"
#include "res://scripts/world/flood.gdshaderinc"

uniform sampler2D blades : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform float fade_end;

varying vec3 world_pos;
varying vec3 ground_normal;
varying vec3 tone;

void vertex() {
	// The four corners of a tuft have the same root. Shift all the roots
	// within each patch independently of the camera and expand into cards.
	vec2 root = fract(VERTEX.xz + fract(INSTANCE_CUSTOM.w) * vec2(9.7, 4.5));
	vec3 base = vec3(root.x, 0.0, root.y) + INSTANCE_CUSTOM.xyz * root.x * root.y;
	vec3 p = (MODEL_MATRIX * vec4(base, 1.0)).xyz;
	float fade = 1.0 - smoothstep(fade_end * 0.42, fade_end, distance(CAMERA_POSITION_WORLD, p));
	vec4 field_noise = textureLod(noise_map, p.xz * 0.0021, 0.0);
	vec4 clumps = textureLod(noise_map, p.xz * 0.05, 1.0);
	// Only exposed patch edges taper into the underlying lawn. The turf,
	// gravel and road can each cut a different outline into the same batch.
	int edges = int(INSTANCE_CUSTOM.w);
	if (edges != 0) {
		float along = min((edges & 1) != 0 ? root.x : 1.0, (edges & 2) != 0 ? 1.0 - root.x : 1.0);
		float across = min((edges & 4) != 0 ? root.y : 1.0, (edges & 8) != 0 ? 1.0 - root.y : 1.0);
		float growth = min(along, across) + 0.55 * (clumps.g - 0.5) + 0.36 * (clumps.a - 0.5);
		fade *= smoothstep(-0.1, 0.7, growth);
	}
	tone = grass_tone(field_noise, clumps, 0.0);
	float straw = smoothstep(0.51, 0.81, clumps.g + (clumps.a - 0.5) * 0.42);
	tone *= mix(vec3(1.0), vec3(1.55, 1.02, 0.79), straw);
	// Sink roots below the drawn ground. At distance each tuft recedes
	// into the matching lawn before the renderer drops the whole batch.
	float h = VERTEX.y * fade * (0.68 + 0.64 * clumps.a);
	VERTEX = base + vec3(UV2.x, h - 0.055, UV2.y);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(cross(MODEL_MATRIX[0].xyz, MODEL_MATRIX[2].xyz));
	ground_normal = n * sign(n.y);
}

void fragment() {
	vec4 tuft = lin4(texture(blades, UV));
	float side = abs(COLOR.r * 2.0 - 1.0);
	ALPHA = tuft.a * (1.0 - smoothstep(0.68, 1.0, side));
	ALPHA_SCISSOR_THRESHOLD = 0.36;
	// Grade each blade from its shaded root to a pale tip. Both sides
	// take the light of the ground rather than the card's plane.
	float tip = 1.0 - UV.y;
	ALBEDO = tuft.rgb * tone * vec3(0.325, 0.36, 0.77) * (0.23 + 1.92 * tip);
	ROUGHNESS = 0.97;
	SPECULAR = 0.0;
	NORMAL = (VIEW_MATRIX * vec4(ground_normal, 0.0)).xyz;
	EMISSION = flood_light(world_pos, ground_normal, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD);
	COMPAT_ENCODE_OUTPUT
}
