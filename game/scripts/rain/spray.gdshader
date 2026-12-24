shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
#include "res://scripts/world/compat_color.gdshaderinc"
#ifdef PORTABLE_RAIN
const int samples = 10;
uniform vec4 contacts[24];
#else
const int samples = 48;
const int per_tire = 16;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
uniform vec4 contacts[100];
#endif
// Two current rear contacts, the rear history ring and two live fronts.
const int splash_quads = 4;
uniform vec3 flow;
uniform int head;
uniform float phase;
varying vec2 turbulence;
varying float height;
varying flat float opacity;
varying flat float jet;
varying flat float drop;

void vertex() {
	int lane = INSTANCE_ID % 2;
	bool splash = INSTANCE_ID < splash_quads;
	int wake = max(0, INSTANCE_ID - splash_quads);
#ifdef PORTABLE_RAIN
	int i = wake / 2;
	int layer = 0;
#else
	int i = wake / (2 * per_tire);
	int layer = (wake / 2) % per_tire;
#endif
	jet = float(layer == 1);
	drop = float(layer >= 3);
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
	float seed = fract(float(slot) * 0.618 + float(lane) * 0.39 + float(layer) * 0.755);
	vec3 center = 0.5 * (newer.xyz + older.xyz);
	float drift = 1.0 - exp(-8.0 * t);
	vec3 offset = travel * (1.65 * drift) - along * 0.22;
	float width = 0.22 + t * 2.28;
	float fade = 1.0 - smoothstep(0.06, 0.97, t);
	float density = 0.25;
	// Low, narrow fans along each front tire. A short sheet starts at
	// the shoulder and a broader one disperses back along the sill.
	if (splash) {
		vec4 contact = contacts[2 + samples * 2 + lane];
		bool lip = INSTANCE_ID < 2;
		outward = MODEL_MATRIX[0].xyz * (lane == 0 ? -1.0 : 1.0);
		center = contact.xyz;
		power = contact.w;
		float spread = min(1.0, power);
		travel = (lip ? 0.37 : 0.54) * outward + (lip ? 0.62 : 1.94) * flow;
		offset = 0.10 * outward - (lip ? 0.14 : 0.11) * flow;
		offset += travel * UV.x * (0.35 + 0.65 * spread);
		offset += MODEL_MATRIX[1].xyz * (lip ? 0.025 : 0.047) * (0.65 + UV.x);
		width = (lip ? 0.071 : 0.164) * (0.68 + UV.x);
		density = lip ? 0.24 : 0.13;
		jet = 1.0;
		seed = float(lane) * 0.47 + float(lip) * 0.13;
		t = (float(head) + phase) / float(samples);
	}
#ifdef PORTABLE_RAIN
	else {
		offset += outward * (0.04 + drift * (0.36 + seed * 0.28));
		offset.y += 0.10 + t * (1.28 + 0.48 * seed);
	}
#else
	// A rising mist, a dense sheet close to the tread, then a wider,
	// irregular fan of water displaced sideways by the contact patch.
	else if (layer == 0) {
		offset += outward * (0.03 + drift * (0.16 + seed * 0.71));
		offset.y += 0.12 + drift * (0.27 + seed * 0.35) + t * 0.77;
		width = 0.255 + drift * 0.47 + 1.75 * t;
		density = 0.30;
	} else if (layer == 1) {
		offset += outward * (0.02 + drift * 0.23);
		offset.y += 0.067 + t * 0.63;
		width = 0.135 + t * 0.95;
		fade = 1.0 - smoothstep(0.015, 0.21, t);
		density = 0.20;
	} else if (layer == 2) {
		offset += outward * (0.11 + drift * (0.60 + seed * 0.78));
		offset.y += 0.047 + drift * 0.23;
		width = 0.10 + drift * 0.66;
		fade = 1.0 - smoothstep(0.04, 0.39, t);
		density = 0.16;
	} else {
		// Ballistic flecks keep a fixed launch velocity for their lifetime.
		// Their time of release is staggered along each sampled segment.
		float r = fract(seed * 31.93);
		float a = (float(i) + phase - r) * 0.02;
		float lift = 0.62 + 2.65 * fract(seed * 9.33);
		offset = -along * 0.18 + travel * (r - 0.5 + 0.6 * drift);
		offset += outward * (0.08 + a * (1.0 + seed * 6.4));
		offset.y += 0.047 + a * (lift - 4.905 * a);
		width = 0.0021 + 0.0035 * seed;
		fade = smoothstep(0.0, 0.012, a) * (1.0 - smoothstep(0.09, 0.33, a));
		density = 0.56;
	}
#endif
	vec3 p = (VIEW_MATRIX * vec4(center + offset, 1.0)).xyz;
	vec3 motion = mat3(VIEW_MATRIX) * travel;
	vec2 axis = motion.xy - p.xy * motion.z / min(-0.1, p.z);
	float projected = length(axis);
	axis = projected > 0.0001 ? axis / projected : vec2(1, 0);
	vec2 across = vec2(-axis.y, axis.x);
	float reach = splash ? 0.0 : width + projected * mix(1.0 + 0.27 * jet, 0.047, drop);
	float clear = splash
			? smoothstep(0.78, 1.90, -(VIEW_MATRIX * vec4(center, 1.0)).z)
			: smoothstep(0.63 + width, 1.75 + width, -p.z);
	// Looking down a wake compresses many samples onto the same pixel.
	float coverage = span / max(reach + 0.14 * span, 0.01);
	coverage *= mix(0.24, 1.0, smoothstep(0.02, 0.41, projected / max(span, 0.001)));
	opacity = power * clear * density * (splash ? 1.0 : fade * mix(coverage, 1.0, drop));
	vec2 corner = UV * 2.0 - 1.0;
	vec2 delta = axis * reach * corner.x + across * width * corner.y;
	p.xy += delta * step(0.001, opacity);
	VERTEX = p;
	// The projected quads can extend through the pavement. Fade above
	// the tangent plane even on devices without a scene depth texture.
	vec3 up = splash ? MODEL_MATRIX[1].xyz : vec3(0.0, 1.0, 0.0) - along * along.y;
	height = dot(up, offset + mat3(INV_VIEW_MATRIX) * vec3(delta, 0.0));
	if (splash) {
		turbulence = vec2(seed - 2.0 * t, seed * 9.0) + corner * vec2(0.18, 0.39);
	} else {
		turbulence = vec2(seed - t * 0.21, seed * 9.0 + t * 0.17)
				+ corner * mix(vec2(0.17, 0.14), vec2(0.03, 0.31), jet);
	}
}

void fragment() {
	vec4 noise = texture(noise_map, turbulence);
	vec2 xy = UV * 2.0 - 1.0;
	float radius = dot(xy, xy);
	float density = 1.0 - smoothstep(0.0, 0.96, radius * (1.16 + 0.40 * (noise.g - 0.5)));
	float soft = smoothstep(0.0, mix(0.15, 0.05, jet), height);
#ifndef PORTABLE_RAIN
	float z = texture(depth_map, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	soft *= smoothstep(0.0, mix(0.37, 0.105, jet), VERTEX.z - scene.z / scene.w);
	density *= mix(0.54 + 0.92 * texture(noise_map, turbulence * 2.21).b, 1.0, drop);
#endif
	ALBEDO = mix(vec3(0.42, 0.49, 0.57), vec3(1.62, 1.81, 2.03), drop) * (0.65 + 0.5 * noise.r);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = srgb_out(ALBEDO);
#endif
	ALPHA = opacity * density * soft * (0.45 + noise.a);
}
