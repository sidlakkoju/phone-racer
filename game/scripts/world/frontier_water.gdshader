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

varying vec3 world_pos;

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
	ALBEDO = thin_haze(mix(c, vec3(0.60, 0.63, 0.63), foam), dist, haze);
	SPECULAR = 0.36;
	ROUGHNESS = mix(mix(0.07, 0.23, smoothstep(40.0, 1500.0, dist)), 0.75, foam);
	COMPAT_ENCODE_OUTPUT
}
