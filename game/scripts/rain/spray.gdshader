shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
#include "res://scripts/world/compat_color.gdshaderinc"
#ifdef PORTABLE_RAIN
const int samples = 12;
uniform vec4 contacts[26];
#else
const int samples = 48;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
uniform vec4 contacts[98];
#endif
uniform int head;
uniform float phase;

varying vec2 turbulence;
varying flat float opacity;
varying flat float jet;

void vertex() {
	int lane = INSTANCE_ID % 2;
#ifdef PORTABLE_RAIN
	int i = INSTANCE_ID / 2;
	jet = 0.0;
#else
	int i = INSTANCE_ID / 4;
	jet = float((INSTANCE_ID / 2) % 2);
#endif
	int slot = (head + samples - i) % samples;
	vec4 older = contacts[2 + slot * 2 + lane];
	vec4 newer = i == 0 ? contacts[lane] : contacts[2 + ((slot + 1) % samples) * 2 + lane];
	vec3 travel = newer.xyz - older.xyz;
	float span = length(travel);
	vec3 along = travel / max(span, 0.001);
	vec3 outward = cross(along, vec3(0, 1, 0)) * (lane == 0 ? -1.0 : 1.0);
	float age = i == 0 ? phase * 0.5 : float(i) + phase - 0.5;
	float t = age / float(samples);
	float power = (older.w + newer.w) * 0.5;

	// Coarse drops skim the road. Fine droplets carry a little of the
	// tire's velocity before drag takes over and the wake rolls outwards.
	float drift = 1.0 - exp(-8.0 * t);
	vec3 center = 0.5 * (newer.xyz + older.xyz);
	float seed = fract(float(slot) * 0.618 + float(lane) * 0.39);
	center += travel * (1.65 * drift) - along * 0.22;
	center += outward * (0.04 + drift * mix(0.36 + seed * 0.28, 0.24, jet));
	center.y += mix(0.065 + t * (1.04 + 0.48 * seed), 0.04 + t * 0.3, jet);
	vec3 p = (VIEW_MATRIX * vec4(center, 1.0)).xyz;
	vec3 motion = mat3(VIEW_MATRIX) * travel;
	// Project each segment onto the image plane and span it completely.
	// This covers the metres travelled between frames at race speed.
	vec2 axis = motion.xy - p.xy * motion.z / min(-0.1, p.z);
	float length_on_screen = length(axis);
	axis = length_on_screen > 0.0001 ? axis / length_on_screen : vec2(1, 0);
	vec2 across = vec2(-axis.y, axis.x);
	float width = mix(0.22 + t * 2.28, 0.13 + t * 0.72, jet);
	float reach = width + length_on_screen * mix(0.95, 1.3, jet);
	float fade = 1.0 - smoothstep(0.06, mix(0.97, 0.24, jet), t);
	// Avoid a solid white wall where a chase camera enters its own mist.
	float clear = smoothstep(0.7 + width, 2.1 + width, -p.z);
	// Many projected segments overlap when looking straight into a wake.
	// Limit their combined opacity so the next car's lamps remain visible.
	float coverage = span / max(reach + 0.14 * span, 0.01);
	coverage *= mix(0.27, 1.0, smoothstep(0.02, 0.41, length_on_screen / max(span, 0.001)));
	opacity = power * fade * clear * coverage * mix(0.25, 0.18, jet);
	vec2 corner = UV * 2.0 - 1.0;
	p.xy += (axis * reach * corner.x + across * width * corner.y) * step(0.001, opacity);
	VERTEX = p;
	turbulence = vec2(seed - t * 0.21, seed * 9.0 + t * 0.17)
			+ corner * mix(vec2(0.15, 0.13), vec2(0.02, 0.31), jet);
}

void fragment() {
	vec4 noise = texture(noise_map, turbulence);
	vec2 xy = UV * 2.0 - 1.0;
	float density = 1.0 - smoothstep(0.02, 1.0, length(xy) + 0.29 * (noise.g - 0.5));
#ifdef PORTABLE_RAIN
	float soft = 1.0;
#else
	// Use the displaced view position for soft intersections at road level.
	float z = texture(depth_map, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float soft = smoothstep(0.0, mix(0.27, 0.09, jet), VERTEX.z - scene.z / scene.w);
#endif
	ALBEDO = vec3(0.49, 0.56, 0.63) * (0.65 + 0.5 * noise.r);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = srgb_out(ALBEDO);
#endif
	ALPHA = opacity * density * soft * (0.45 + noise.a);
}
