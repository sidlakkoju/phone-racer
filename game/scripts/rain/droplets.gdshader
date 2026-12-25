shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#ifndef PORTABLE_RAIN
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
#endif
#include "res://scripts/rain/sweep.gdshaderinc"
uniform bool side;
uniform float air;
uniform vec4 cycle; // seconds since sweep, last period, time, accumulated airflow
varying vec3 pane;

void vertex() {
	pane = VERTEX;
}

vec3 hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.xxy + v.yzz) * v.zyx);
}

#ifdef PORTABLE_RAIN
// A single layer of moving beads. Blending a dark rim and sky highlight
// over the scene keeps the tile buffer local on mobile and avoids a screen
// copy on WebGL. Only fragments within a bead need the exact blade timing.
vec4 portable_glass(vec2 q) {
	vec2 glass = side ? pane.zy : q;
	vec2 wind = side ? vec2(1.6, 0.28) : vec2(pane.x * 0.36, 1.0);
	vec2 grid = (glass - wind * cycle.w) * vec2(46.0, 45.0 - 12.0 * air);
	vec3 seed = hash(floor(grid));
	float stamp = cycle.z * 0.48 + seed.x;
	vec2 centre = fract(seed.xy + floor(stamp) * vec2(0.37, 0.61));
	vec2 p = fract(grid) - (0.24 + 0.52 * centre);
	float radius = 0.065 + 0.154 * seed.z * seed.z;
	float aa = max(0.015, 0.48 * length(fwidth(grid)));
	float mask = 1.0 - smoothstep(radius - aa, radius + aa, length(p));
	if (mask <= 0.0) return vec4(0.0);

	float age = side ? 6.0 : sweep(q, cycle.xy).x;
	float wet = smoothstep(0.0, 0.16, age - seed.y * (2.6 - 1.3 * air));
	float life = smoothstep(0.0, 0.032, fract(stamp)) * (1.0 - smoothstep(0.78, 1.0, fract(stamp)));
	vec2 slope = p / radius;
	vec2 sun = slope + vec2(0.21, -0.56);
	float glint = max(0.0, 1.0 - 4.0 * dot(sun, sun));
	float light = 0.035 + 1.32 * glint * glint + 0.36 * max(-slope.y, 0.0);
	vec3 tint = vec3(0.68, 0.76, 0.83) * light;
	return vec4(OUTPUT_IS_SRGB ? sqrt(tint) : tint, 0.64 * mask * wet * life * min(1.0, radius / aa));
}

void fragment() {
	vec4 bead = portable_glass(sweep_coords(pane));
	ALBEDO = bead.rgb;
	ALPHA = bead.a;
}
#else
#include "res://scripts/rain/runoff.gdshaderinc"

// Return lens slope and coverage. Offset the birth time within each cell
// so individual impacts come and go instead of the whole sheet fading.
vec3 bead(vec2 metres, float density, float age, float stretch) {
	vec2 grid = metres * density * vec2(1.0, stretch);
	vec2 cell = floor(grid);
	vec3 seed = hash(cell);
	float stamp = cycle.z * 0.48 + seed.x;
	vec3 drop = hash(cell + floor(stamp) * 31.0);
	vec2 q = fract(grid) - (0.25 + 0.5 * drop.xy);
	float r = 0.056 + 0.167 * drop.z * drop.z;
	float aa = max(0.015, 0.48 * length(fwidth(grid)));
	float life = smoothstep(0.0, 0.032, fract(stamp)) * (1.0 - smoothstep(0.78, 1.0, fract(stamp)));
	float wet = smoothstep(0.0, 0.16, age - seed.z * (1.32 - 0.69 * air));
	float mask = 1.0 - smoothstep(r - aa, r + aa, length(q));
	return vec3(q / r, mask * wet * life * r / max(r, aa));
}

void fragment() {
	vec2 q = sweep_coords(pane);
	vec2 wiped = side ? vec2(6.0, 0.0) : sweep(q, cycle.xy);
	float age = wiped.x;
	float wake = exp(-age * 6.0) * (0.5 + 0.5 * sin(wiped.y * 1380.0));
	vec2 glass = side ? vec2(pane.z, pane.y) : q;
	vec2 wind = side ? vec2(1.6, 0.28) : vec2(pane.x * 0.36, 1.0);
	vec3 fine = bead(glass, 64.0, age, 1.0);
	vec3 heavy = bead(glass - wind * cycle.w, 33.0, age, 0.93 - 0.33 * air);
	vec3 stream = glass_runoff(glass, side, air, cycle);
	stream.z *= smoothstep(0.18, 1.08, age) * (side ? 1.0 : 0.67);
	vec3 drop = heavy.z > fine.z ? heavy : fine;
	if (stream.z > drop.z) drop = stream;
	vec2 slope = vec2(drop.x, -drop.y);
	vec3 lens = textureLod(scene, SCREEN_UV - slope * vec2(0.012, 0.021), 0.0).rgb;
	float glint = exp(-12.0 * dot(slope + vec2(0.21, 0.56), slope + vec2(0.21, 0.56)));
	vec3 sky = vec3(0.68, 0.76, 0.83);
	vec3 refracted = lens * 0.59 + sky * (glint * 1.48 + 0.2 * max(slope.y, 0.0));
	float haze = 0.013 + 0.16 * wake + (side ? 0.024 : 0.0);
	float cover = drop.z * (0.91 - 0.32 * smoothstep(1.10, 1.17, pane.y));
	ALBEDO = (sky * haze * 0.38 + refracted * cover) / (haze + cover);
	ALPHA = min(haze + cover, 1.0);
}
#endif
