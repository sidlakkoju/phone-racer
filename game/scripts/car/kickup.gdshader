shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled, skip_vertex_transform, fog_disabled;

// Everything a car throws up beyond the circuit, in one draw call: water in sheets, drops
// and mist, and sand in clods, grains and dust. A particle is written once, when it leaves
// the tyre (see kickup.gd). From then on its flight is worked out here from its age.
#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform float now = 0.0;
#ifdef KICKUP_SOFT
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
#endif

// Sheet, drop, mist, grains, dust: air drag (1/s), growth (m/s), how far it smears along
// its path (s) and how much gravity it feels.
const vec4 WAYS[5] = {
	vec4(1.5, 0.95, 0.030, 0.9), vec4(0.5, 0.0, 0.010, 1.0), vec4(3.4, 1.15, 0.0, 0.10),
	vec4(1.1, 0.55, 0.026, 1.0), vec4(2.8, 1.05, 0.0, 0.03)
};

varying flat float kind;
varying flat float seed;
varying flat float part;
varying flat vec4 tint;
varying float above;

void vertex() {
	// The columns carry the launch velocity, (birth, life, size) and (kind, seed, floor).
	vec3 speed = MODEL_MATRIX[0].xyz;
	vec3 span = MODEL_MATRIX[1].xyz;
	vec3 what = MODEL_MATRIX[2].xyz;
	float age = now - span.x;
	part = age / max(span.y, 0.001);
	kind = what.x;
	seed = what.y;
	tint = COLOR;
	vec4 way = WAYS[int(kind + 0.5)];
	if (part < 0.0 || part >= 1.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		VERTEX = vec3(0.0);
		above = 0.0;
	} else {
		float slowed = (1.0 - exp(-way.x * age)) / way.x;
		vec3 at = MODEL_MATRIX[3].xyz + speed * slowed;
		at.y -= 4.9 * way.w * age * slowed * (1.0 + way.x * age * 0.33);
		vec3 heading = speed * exp(-way.x * age) - vec3(0.0, 9.8 * way.w * slowed, 0.0);
		vec3 eye = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
		vec3 way_eye = mat3(VIEW_MATRIX) * heading * way.z;
		vec2 smear = way_eye.xy - eye.xy * way_eye.z / min(-0.1, eye.z);
		float far = length(smear);
		vec2 axis = far > 0.0005 ? smear / far : vec2(cos(seed * 6.28), sin(seed * 6.28));
		vec2 across = vec2(-axis.y, axis.x);
		float size = span.z + way.y * age * (0.6 + 0.8 * seed);
		vec2 corner = UV * 2.0 - 1.0;
		vec2 by = axis * corner.x * (size + far) + across * corner.y * size;
		eye.xy += by;
		VERTEX = eye;
		POSITION = PROJECTION_MATRIX * vec4(eye, 1.0);
		// Fades into the ground or the water it came from.
		above = at.y + (mat3(INV_VIEW_MATRIX) * vec3(by, 0.0)).y - what.z;
		// Never a wall of white against the lens.
		tint.a *= smoothstep(0.5 + size * 0.5, 1.6 + size, -eye.z);
	}
	NORMAL = normalize(mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0) + vec3(0.0, 0.0, 0.35));
}

void fragment() {
	vec2 xy = UV * 2.0 - 1.0;
	float round_ = 1.0 - dot(xy, xy);
	if (round_ <= 0.0) {
		discard;
	}
	vec4 broad = texture(noise_map, UV * 0.16 + vec2(seed * 7.13, seed * 3.7));
	vec4 fine = texture(noise_map, UV * 0.55 + vec2(seed * 3.1, seed * 9.2));
	float a;
	vec3 c = tint.rgb;
	if (kind < 0.5) {
		// A sheet tears into strings and holes as it spreads.
		float web = 1.0 - abs(broad.a * 0.6 + fine.g * 0.4 - 0.5) * 2.0;
		float body = round_ * 0.75 + web * 0.55 + (fine.a - 0.5) * 0.5;
		a = smoothstep(0.42 + part * 0.62, 0.86 + part * 0.5, body) * (1.0 - part * part);
		c *= 0.82 + 0.36 * fine.r;
	} else if (kind < 1.5) {
		a = smoothstep(0.0, 0.5, round_) * (1.0 - smoothstep(0.7, 1.0, part));
	} else if (kind < 2.5) {
		a = round_ * round_ * (0.35 + broad.a) * smoothstep(0.0, 0.12, part) * (1.0 - part) * (1.0 - part);
	} else if (kind < 3.5) {
		// Thousands of grains: only specks of the noise are left as it spreads.
		vec4 speck = texture(noise_map, UV * vec2(1.9, 3.1) + seed * 5.0, -1.0);
		vec4 dot_ = texture(noise_map, UV * vec2(3.7, 5.9) - seed * 3.0, -1.0);
		float cloud = round_ * round_ * (0.45 + 0.9 * broad.a);
		float grain = (speck.r - 0.5) * 1.0 + (dot_.g - 0.5) * 1.3;
		a = clamp(cloud * (1.0 - 0.55 * part) + grain * (0.45 + 0.6 * part) * smoothstep(0.0, 0.5, round_) - 0.12 - 0.22 * part, 0.0, 1.0);
		a *= (1.0 - part * part) * 1.15;
		c *= 0.86 + 0.3 * dot_.r;
	} else {
		a = round_ * round_ * (0.25 + 1.1 * broad.a * fine.a * 1.6) * smoothstep(0.0, 0.10, part) * (1.0 - part) * (1.0 - part);
	}
	a *= smoothstep(-0.02, 0.10, above);
#ifdef KICKUP_SOFT
	float z = texture(depth_map, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float room = VERTEX.z - behind.z / behind.w;
	a *= smoothstep(0.0, kind < 1.5 || (kind > 2.5 && kind < 3.5) ? 0.06 : 0.45, room);
#endif
	ALBEDO = c;
	ROUGHNESS = 1.0;
	// Light comes through spray and dust from behind.
	BACKLIGHT = c * 0.45;
	ALPHA = clamp(a * tint.a, 0.0, 1.0);
	COMPAT_ENCODE_OUTPUT
}
