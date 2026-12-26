shader_type spatial;
#ifdef CLEAR_AIR
// At night the scene's fog is black. The sea fades into the sky it mirrors instead.
render_mode shadows_disabled, fog_disabled;
#else
render_mode shadows_disabled;
#endif

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/shore.gdshaderinc"

global uniform float world_time;
uniform float haze = 0.4;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;

// Cars in the water (see frontier_wake.gd): where they have pushed it (x, z, when, how
// hard), their hulls (x, z, heading) and (half width, half length, speed, how deep in).
// Nothing is worked out beyond wake_box.
#ifdef FRONTIER_HD
#define WAKE_DROPS 28
#define WAKE_DISC 0.8
#else
#define WAKE_DROPS 12
// Fewer drops lie farther apart.
#define WAKE_DISC 1.5
#endif
uniform float wake_now = 0.0;
uniform vec4 wake_box = vec4(1e9);
uniform vec4 wake_drops[28];
uniform vec4 hull_at[4];
uniform vec4 hull_size[4];
// Height of the floor over the water, its rise forward and to the right, and how upright.
uniform vec4 hull_lean[4];
uniform int hulls = 0;

varying vec3 world_pos;

// Slope of the water in xy, churned water in z.
vec3 wake(vec2 p) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < WAKE_DROPS; i++) {
		vec4 d = wake_drops[i];
		if (d.w <= 0.0) {
			continue;
		}
		float age = wake_now - d.z;
		vec2 off = p - d.xy;
		float r = max(length(off), 0.01);
		float front = 0.7 + 1.7 * age;
		float wide = 0.45 + 0.24 * age;
		float x = (r - front) / wide;
		if (x < 3.0) {
			float fade = d.w * (1.0 - smoothstep(1.5, 6.0, age));
			// A short train of waves behind the leading ring.
			float train = exp(-x * x * (x > 0.0 ? 1.6 : 0.42));
			sum.xy += off / r * (cos(x * 3.4) * train * fade * smoothstep(0.0, 0.25, age) / (0.75 + 0.33 * age));
			float disc = WAKE_DISC + 0.42 * age;
			// Drops lie close together, so the most churned one counts.
			sum.z = max(sum.z, d.w * exp(-r * r / (disc * disc)) * exp(-age * 0.75));
		}
	}
	return sum;
}

void vertex() {
	world_pos = VERTEX;
}

// The bubbles at the edge of a patch of foam: thin where it is breaking up.
float lace(vec4 a, vec4 b) {
	float web = 1.0 - abs((a.a * 0.55 + b.a * 0.45) * 2.0 - 1.0);
	return smoothstep(0.55, 0.96, web);
}

// Sea, lake and river. UV.y is the depth of the bed in metres. The sky's reflection and
// the sun's glint are the renderer's own; this only supplies the waves and the colour.
// FRONTIER_HD (desktop) adds ripples, whitecaps and broken foam.
void fragment() {
	vec2 p = world_pos.xz;
	float t = world_time;
	vec2 across = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
	vec4 chop = texture(noise_map, p * 0.021 + t * vec2(0.0125, 0.0075));
	vec4 swell = texture(noise_map, across * 0.0057 - t * vec2(0.0025, 0.005));
	float sea = 1.0 - smoothstep(-650.0, -500.0, p.y);
	vec3 eye = CAMERA_POSITION_WORLD - world_pos;
	float dist = length(eye);
	float depth = max(UV.y, 0.0);
	// Seen edge on, waves hide their far sides, which would mirror the ground.
	float amount = mix(0.13, 0.40, sea) * min(1.0, 0.14 + 3.0 * eye.y / dist) * smoothstep(0.0, 1.2, depth + 0.3);
	vec2 tilt = (chop.rg - 0.5) * 0.7 + (swell.ga - 0.5);
#ifdef FRONTIER_HD
	vec4 ripple = texture(noise_map, across * 0.083 + t * vec2(-0.03, 0.02));
	vec4 gust = texture(noise_map, p * 0.0013 + t * vec2(0.0005, 0.0));
	tilt = tilt * 0.8 + (ripple.ga - 0.5) * 0.75 + (chop.ba - 0.5) * vec2(0.0, 0.45);
	// Wind streaks and calm patches.
	amount *= 0.62 + 0.75 * gust.g;
#endif
	tilt *= amount;
	// By a car: rings and foam, a wave piled against its nose, and no water in its cabin.
	float churn = 0.0;
	if (all(greaterThan(p, wake_box.xy)) && all(lessThan(p, wake_box.zw))) {
		vec3 w = wake(p);
		churn = w.z * (0.55 + 0.9 * swell.g);
		for (int i = 0; i < hulls; i++) {
			vec4 at = hull_at[i];
			vec4 size = hull_size[i];
			vec2 off = p - at.xy;
			vec2 q = vec2(off.x * -at.w + off.y * at.z, dot(off, at.zw));
			vec2 rim = abs(q) - size.xy + 0.35;
			float gap = length(max(rim, 0.0)) + min(max(rim.x, rim.y), 0.0) - 0.35;
			vec4 lean = hull_lean[i];
			float floor_ = lean.x + lean.y * q.y + lean.z * q.x;
			if (size.w > 0.1 && gap < -0.07 && floor_ < -0.05 && floor_ > -0.75 && lean.w > 0.75) {
				discard;
			}
			float way = q.y * sign(size.z);
			float pace = min(abs(size.z) / 9.0, 1.0);
			float nose = smoothstep(-0.2, 1.0, way / size.y) * pace * size.w;
			vec2 out_ = off / max(length(off), 0.01);
			w.xy += out_ * nose * 1.1 * exp(-max(gap, 0.0) * 1.5) * cos(max(gap, 0.0) * 4.2);
			churn += exp(-max(gap, 0.0) * mix(7.0, 1.9, nose)) * (0.22 + 1.1 * nose) * max(size.w, 0.25 * pace);
		}
		tilt += w.xy * 0.42;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(tilt.x, 1.0, tilt.y)), 0.0)).xyz);

	// Sand shows through the shallows. Then the water's own colour takes over.
	vec3 shallow = mix(vec3(0.050, 0.060, 0.038), vec3(0.060, 0.108, 0.092), sea);
	vec3 middle = mix(vec3(0.016, 0.034, 0.028), vec3(0.014, 0.048, 0.056), sea);
	vec3 deep = mix(vec3(0.007, 0.018, 0.018), vec3(0.005, 0.020, 0.032), sea);
	// Dark stones lie under the water in the coves.
	float cove = clamp(1.0 - COLOR.r - COLOR.g - COLOR.b - COLOR.a, 0.0, 1.0) * sea;
	shallow = mix(shallow, vec3(0.030, 0.056, 0.050), cove);
	vec3 c = mix(mix(vec3(0.115, 0.098, 0.068), vec3(0.040, 0.041, 0.036), cove), shallow, smoothstep(0.0, 1.1, depth));
	c = mix(c, middle, smoothstep(0.6, 5.5, depth));
	c = mix(c, deep, smoothstep(4.0, 13.0, depth + (swell.r - 0.5) * 4.0));

	// Swells steepen over the shallows, break in lines and leave torn foam behind.
	float ragged = chop.g * 0.6 + swell.a * 0.4;
	float phase = fract(-depth * 0.42 - t * 0.085 - swell.g * 1.3);
	float surf = smoothstep(0.80, 0.97, phase);
	float trail = smoothstep(0.25, 0.9, phase) * 0.5;
	float reach = sea * smoothstep(0.05, 0.6, depth) * smoothstep(3.4, 0.7, depth) * (1.0 - smoothstep(0.35, 1.0, fwidth(depth)));
#ifdef FRONTIER_HD
	float torn = lace(chop, ripple);
	surf = surf * smoothstep(0.38, 0.55, ragged) + trail * torn * smoothstep(0.42, 0.6, ragged);
#else
	surf = surf * smoothstep(0.4, 0.58, ragged) + trail * smoothstep(0.5, 0.68, ragged) * chop.a;
#endif
	float edge = smoothstep(0.6, 0.0, depth + (ragged - 0.5) * smoothstep(0.0, 0.4, depth) * 1.4) * mix(0.07, 1.0, sea);
	float foam = max(edge * wash_foam(texture(noise_map, p * 0.05)), surf * reach);
#ifdef FRONTIER_HD
	// Whitecaps on the open sea, in the gusts.
	float crest = chop.r * 0.45 + swell.g * 0.35 + ripple.r * 0.2 + (gust.g - 0.5) * 0.25;
	float caps = smoothstep(0.665, 0.74, crest) * (0.3 + 0.7 * torn) * smoothstep(5.0, 12.0, depth) * sea;
	foam = max(foam, caps * (1.0 - smoothstep(900.0, 2600.0, dist)) * 0.8);
#endif
	if (churn > 0.01) {
		vec4 froth = texture(noise_map, p * 0.31 + t * vec2(0.011, -0.007));
		vec4 bubbles = texture(noise_map, across * 0.9 - t * vec2(0.013, 0.009));
		float web = lace(froth, bubbles);
		// Fresh foam is a torn sheet. It thins to strings, then to scattered bubbles.
		float torn_ = smoothstep(1.0 - 0.85 * min(churn, 1.0), 1.25 - 0.55 * min(churn, 1.0), web * 0.75 + froth.r * 0.3 + (bubbles.g - 0.5) * 0.35);
		foam = max(foam, torn_ * (0.30 + 0.45 * min(churn, 1.0)));
		// Air stirred into the water turns it pale and milky.
		c = mix(c, vec3(0.17, 0.21, 0.19), min(churn, 1.0) * 0.28);
	}
	ALBEDO = thin_haze(mix(c, vec3(0.60, 0.63, 0.63), foam), dist, haze);
	SPECULAR = 0.36;
	ROUGHNESS = mix(mix(0.07, 0.23, smoothstep(40.0, 1500.0, dist)), 0.75, foam);
	COMPAT_ENCODE_OUTPUT
}
