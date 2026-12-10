#include "res://scripts/world/compat_color.gdshaderinc"

#ifndef DETAIL_FILTER
#define DETAIL_FILTER filter_linear_mipmap
#endif

// 1.0 on the web build, 0.0 elsewhere (Graphics.apply). It turns on the screen-space
// filtering of the ground's procedural patterns: stripes, dots and lines that a pixel
// can no longer resolve fade to their average instead of shimmering. Off, every
// shader takes its original path, so the native apps render as before.
global uniform float gfx_ground_aa;

// The integral of a square wave that is 1 where floor(x) is odd.
float square_cum(float x) {
	float f = floor(x * 0.5);
	return f + clamp(x - 2.0 * f - 1.0, 0.0, 1.0);
}

// How much of a pixel w wide around x lies where floor(x) is odd: the square wave
// box-filtered, so stripes narrower than a pixel blend to 0.5 instead of aliasing.
float square_box(float x, float w) {
	w = max(w, 1e-4);
	return clamp((square_cum(x + 0.5 * w) - square_cum(x - 0.5 * w)) / w, 0.0, 1.0);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec4 hash42(vec2 p) {
	vec4 p4 = fract(vec4(p.xyxy) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

struct Tiling {
	vec2 uv_a;
	vec2 uv_b;
	float f;
	vec2 dx;
	vec2 dy;
};

Tiling tiling(sampler2D noise_tex, vec2 uv, vec2 dx, vec2 dy) {
	Tiling t;
	float k = textureGrad(noise_tex, uv * 0.013, dx * 0.013, dy * 0.013).g;
	float l = k * 8.0;
	float ia = floor(l);
	t.f = fract(l);
	t.uv_a = uv + sin(vec2(3.0, 7.0) * ia);
	t.uv_b = uv + sin(vec2(3.0, 7.0) * (ia + 1.0));
	t.dx = dx;
	t.dy = dy;
	return t;
}

float tiling_weight(Tiling t, vec4 a, vec4 b) {
	return smoothstep(0.2, 0.8, t.f - 0.1 * dot(a.rgb - b.rgb, vec3(1.0)));
}

vec4 tiled(sampler2D tex, Tiling t, float w) {
	vec4 a = textureGrad(tex, t.uv_a, t.dx, t.dy);
	vec4 b = textureGrad(tex, t.uv_b, t.dx, t.dy);
	return mix(a, b, w);
}

vec3 world_normal(vec3 n, vec2 nxy, float strength) {
	vec3 t = vec3(1.0, 0.0, 0.0) - n * n.x;
	t = dot(t, t) > 1e-4 ? normalize(t) : normalize(cross(n, vec3(0.0, 0.0, 1.0)));
	vec3 b = normalize(cross(n, t));
	vec2 xy = (nxy * 2.0 - 1.0) * strength;
	float z = sqrt(max(1.0 - dot(xy, xy), 0.0));
	return normalize(t * xy.x + b * xy.y + n * z);
}

float aa_band(float x, float lo, float hi) {
	float w = max(fwidth(x), 1e-4);
	if (gfx_ground_aa > 0.5) {
		return clamp((min(x + 0.5 * w, hi) - max(x - 0.5 * w, lo)) / w, 0.0, 1.0);
	}
	return clamp((x - lo) / w + 0.5, 0.0, 1.0) * clamp((hi - x) / w + 0.5, 0.0, 1.0);
}

float aa_box(vec2 p, vec2 lo, vec2 hi) {
	return aa_band(p.x, lo.x, hi.x) * aa_band(p.y, lo.y, hi.y);
}

// With gfx_ground_aa, the band's exact coverage of the pixel: the same as the ramps
// below for a band wider than a pixel, but a thinner line fades to its true share of
// the pixel instead of staying near full strength and crawling.
float aa_band_w(float x, float lo, float hi, float w) {
	w = max(w, 1e-4);
	if (gfx_ground_aa > 0.5) {
		return clamp((min(x + 0.5 * w, hi) - max(x - 0.5 * w, lo)) / w, 0.0, 1.0);
	}
	return clamp((x - lo) / w + 0.5, 0.0, 1.0) * clamp((hi - x) / w + 0.5, 0.0, 1.0);
}

float aa_box_w(vec2 p, vec2 lo, vec2 hi, vec2 w) {
	return aa_band_w(p.x, lo.x, hi.x, w.x) * aa_band_w(p.y, lo.y, hi.y, w.y);
}
