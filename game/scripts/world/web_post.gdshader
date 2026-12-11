shader_type canvas_item;
render_mode unshaded;

// The web version's post-processing (View3D, Graphics.WEB.post_aa). It draws the
// 3D viewport's texture, already resolved from MSAA, tonemapped and sRGB-encoded,
// pixel for pixel into a picture of the same size, which View3D then scales to
// the window. Godot's Compatibility renderer ignores the FXAA and SMAA project
// settings, and its MSAA resolves before the tonemap pass when glow or colour
// adjustments are on, so bright edges stay stepped. One shader with a uniform per
// effect: switching an effect on or off compiles nothing.
//
// Motion blur (MotionBlur, scripts/world/motion_blur.gd): the camera's motion over
// a short shutter, with each pixel's depth taken from the road's plane under the
// car, since Compatibility gives this pass no depth buffer. It runs in the same
// pass as FXAA: a pixel that blurs by more than a couple of pixels is averaged
// along its motion, which smooths its edges as FXAA would, so it takes the blur;
// one that blurs less keeps FXAA's result, and the two blend in between.
//
// FXAA: NVIDIA FXAA 3.11 by Timothy Lottes, the PC "quality" path at preset 12
// (five search steps), rewritten for a Godot canvas shader. The texture holds
// sRGB-encoded colour, which is the perceptual space FXAA wants its luma in, so
// luma is taken straight from it. A pixel that isn't on an edge keeps its colour.
// FXAA has to run on the 3D's own pixels: run on the window's after an upscale,
// its result depends on where each window pixel falls between the 3D's, which
// dots the edges.
//
// FXAA 3.11 licence (NVIDIA GameWorks Graphics Samples, es3-kepler/FXAA/FXAA3_11.h):
// Copyright (c) 2014-2015, NVIDIA CORPORATION. All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//  * Redistributions of source code must retain the above copyright
//    notice, this list of conditions and the following disclaimer.
//  * Redistributions in binary form must reproduce the above copyright
//    notice, this list of conditions and the following disclaimer in the
//    documentation and/or other materials provided with the distribution.
//  * Neither the name of NVIDIA CORPORATION nor the names of its
//    contributors may be used to endorse or promote products derived
//    from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS ``AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
// PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL THE COPYRIGHT OWNER OR
// CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
// PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
// PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY
// OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

uniform bool fxaa = true;
// How much FXAA softens a pixel that stands out from all its neighbours (a thin
// line, a speck): 0 leaves them, 1 is FXAA's softest. Edges are smoothed either
// way. Off: it dims and greys small bright details, like the distant floodlights
// and lamp grids at night, and softens the track's grain, for little less flicker.
uniform float fxaa_subpix : hint_range(0.0, 1.0) = 0.0;
// The smallest local contrast FXAA treats as an edge, in luma (0..1), and as a
// fraction of the brightest neighbour: FXAA 3.11's default "quality" values,
// which leave more of the grain alone than its "high quality" ones.
uniform float fxaa_edge_min : hint_range(0.0, 0.2) = 0.0833;
uniform float fxaa_edge_rel : hint_range(0.0, 0.5) = 0.166;

uniform bool blur = false;
// The factor on a pixel's motion since the last frame (shutter x strength); 0 is
// no blur.
uniform float blur_scale = 0.0;
// The current camera's inverse projection, and the matrix from its space to the
// last frame's clip space.
uniform mat4 blur_inv_proj;
uniform mat4 blur_reproject;
// The ground's plane in the current camera's space: normal, distance.
uniform vec4 blur_plane = vec4(0.0, 1.0, 0.0, 0.0);
uniform float blur_far = 400.0;
// The longest blur, as a fraction of the picture's height.
uniform float blur_max = 0.03;
uniform int blur_taps = 8;
// The cars kept sharp (MotionBlur.MAX_CARS), the followed car's and the nearest
// others'; blur_car_count are set. blur_cars: UV centre and half size of each
// box's bounds on the screen, a quick test before the exact one. blur_boxes: three
// rows per car of the map from the camera's space to the box's, where the box
// is [-1, 1] on each axis.
uniform vec4 blur_cars[6];
uniform vec4 blur_boxes[18];
uniform int blur_car_count = 0;
// In the hood view, nothing below this UV y blurs (2: no such mask).
uniform float blur_floor = 2.0;

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

float luma_at(sampler2D tex, vec2 uv) {
	return luma(textureLod(tex, uv, 0.0).rgb);
}

vec3 fxaa_pass(sampler2D tex, vec2 pos, vec2 px, float luma_m, vec3 rgb_m) {
	float luma_s = luma_at(tex, pos + vec2(0.0, px.y));
	float luma_e = luma_at(tex, pos + vec2(px.x, 0.0));
	float luma_n = luma_at(tex, pos - vec2(0.0, px.y));
	float luma_w = luma_at(tex, pos - vec2(px.x, 0.0));
	float range_max = max(max(luma_m, luma_s), max(max(luma_e, luma_n), luma_w));
	float range_min = min(min(luma_m, luma_s), min(min(luma_e, luma_n), luma_w));
	float range = range_max - range_min;
	if (range < max(fxaa_edge_min, range_max * fxaa_edge_rel)) {
		return rgb_m;
	}
	float luma_nw = luma_at(tex, pos + vec2(-px.x, -px.y));
	float luma_se = luma_at(tex, pos + vec2(px.x, px.y));
	float luma_ne = luma_at(tex, pos + vec2(px.x, -px.y));
	float luma_sw = luma_at(tex, pos + vec2(-px.x, px.y));

	// Which way the edge runs.
	float luma_ns = luma_n + luma_s;
	float luma_we = luma_w + luma_e;
	float luma_nese = luma_ne + luma_se;
	float luma_nwne = luma_nw + luma_ne;
	float luma_nwsw = luma_nw + luma_sw;
	float luma_swse = luma_sw + luma_se;
	float edge_horz = abs(-2.0 * luma_w + luma_nwsw) + abs(-2.0 * luma_m + luma_ns) * 2.0 + abs(-2.0 * luma_e + luma_nese);
	float edge_vert = abs(-2.0 * luma_s + luma_swse) + abs(-2.0 * luma_m + luma_we) * 2.0 + abs(-2.0 * luma_n + luma_nwne);
	bool horz_span = edge_horz >= edge_vert;

	// The sub-pixel blend: how far the pixel stands out from its 3x3 average.
	float subpix_a = (luma_ns + luma_we) * 2.0 + luma_nwsw + luma_nese;
	float subpix_c = clamp(abs(subpix_a * (1.0 / 12.0) - luma_m) / range, 0.0, 1.0);
	float subpix_f = (-2.0 * subpix_c + 3.0) * subpix_c * subpix_c;
	float subpix_h = subpix_f * subpix_f * fxaa_subpix;

	// Which side of the pixel the edge lies on.
	if (!horz_span) {
		luma_n = luma_w;
		luma_s = luma_e;
	}
	float length_sign = horz_span ? px.y : px.x;
	float gradient_n = luma_n - luma_m;
	float gradient_s = luma_s - luma_m;
	bool pair_n = abs(gradient_n) >= abs(gradient_s);
	float gradient_scaled = max(abs(gradient_n), abs(gradient_s)) * 0.25;
	if (pair_n) {
		length_sign = -length_sign;
	}
	float luma_nn = (pair_n ? luma_n : luma_s) + luma_m;
	bool luma_m_lt_zero = luma_m - luma_nn * 0.5 < 0.0;

	// Search both ways along the edge for its ends (preset 12: 1, 1.5, 2, 4, 12 pixels).
	vec2 pos_b = pos;
	if (horz_span) {
		pos_b.y += length_sign * 0.5;
	} else {
		pos_b.x += length_sign * 0.5;
	}
	vec2 off = horz_span ? vec2(px.x, 0.0) : vec2(0.0, px.y);
	vec2 pos_n = pos_b - off;
	vec2 pos_p = pos_b + off;
	float end_n = luma_at(tex, pos_n) - luma_nn * 0.5;
	float end_p = luma_at(tex, pos_p) - luma_nn * 0.5;
	bool done_n = abs(end_n) >= gradient_scaled;
	bool done_p = abs(end_p) >= gradient_scaled;
	float steps[4] = float[4](1.5, 2.0, 4.0, 12.0);
	for (int i = 0; i < 4; i++) {
		if (done_n && done_p) {
			break;
		}
		if (!done_n) {
			pos_n -= off * steps[i];
		}
		if (!done_p) {
			pos_p += off * steps[i];
		}
		if (i == 3) {
			break;
		}
		if (!done_n) {
			end_n = luma_at(tex, pos_n) - luma_nn * 0.5;
			done_n = abs(end_n) >= gradient_scaled;
		}
		if (!done_p) {
			end_p = luma_at(tex, pos_p) - luma_nn * 0.5;
			done_p = abs(end_p) >= gradient_scaled;
		}
	}

	// Blend towards the edge by how near its closer end is, if that end shows the
	// edge going the way this pixel does.
	float dst_n = horz_span ? pos.x - pos_n.x : pos.y - pos_n.y;
	float dst_p = horz_span ? pos_p.x - pos.x : pos_p.y - pos.y;
	bool direction_n = dst_n < dst_p;
	bool good_span = direction_n ? ((end_n < 0.0) != luma_m_lt_zero) : ((end_p < 0.0) != luma_m_lt_zero);
	float pixel_offset = good_span ? 0.5 - min(dst_n, dst_p) / (dst_n + dst_p) : 0.0;
	float offset = max(pixel_offset, subpix_h);
	vec2 at = pos;
	if (horz_span) {
		at.y += offset * length_sign;
	} else {
		at.x += offset * length_sign;
	}
	return textureLod(tex, at, 0.0).rgb;
}

// The ray through the pixel at uv, from the eye, in the camera's space.
vec3 view_ray(vec2 uv) {
	vec4 r = blur_inv_proj * vec4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
	return r.xyz / r.w;
}

// How far the unit ray `dir` from the eye runs inside car i's box, in meters;
// 0 or less misses it (a slab test). MotionBlur.chord() is the same.
float chord(int i, vec3 dir) {
	vec4 r0 = blur_boxes[i * 3];
	vec4 r1 = blur_boxes[i * 3 + 1];
	vec4 r2 = blur_boxes[i * 3 + 2];
	vec3 o = vec3(r0.w, r1.w, r2.w);
	vec3 d = vec3(dot(r0.xyz, dir), dot(r1.xyz, dir), dot(r2.xyz, dir));
	d = (step(0.0, d) * 2.0 - 1.0) * max(abs(d), vec3(1e-6));
	vec3 t0 = (-1.0 - o) / d;
	vec3 t1 = (1.0 - o) / d;
	vec3 lo = min(t0, t1);
	vec3 hi = max(t0, t1);
	return min(min(hi.x, hi.y), hi.z) - max(max(lo.x, lo.y), max(lo.z, 0.0));
}

// 1 on a car (and the hood view's floor), 0 off them. A pixel is on a car when
// its ray passes through the car's box, fading in over the first 0.3 m of the
// ray inside it, so the mask follows the box's outline on the screen.
float car_mask(vec2 uv) {
	float m = smoothstep(blur_floor - 0.04, blur_floor, uv.y);
	vec3 dir = vec3(0.0);
	for (int i = 0; i < blur_car_count; i++) {
		vec4 box = blur_cars[i];
		vec2 q = abs(uv - box.xy) - box.zw;
		if (q.x < 0.0 && q.y < 0.0) {
			if (dir.z == 0.0) {
				dir = normalize(view_ray(uv));
			}
			m = max(m, smoothstep(0.0, 0.3, chord(i, dir)));
		}
	}
	return m;
}

// How far this pixel moved on the screen since the last frame, in UV: where its
// ray meets the ground's plane (within blur_far), or the camera's turn alone.
vec2 motion(vec2 uv) {
	vec2 ndc = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
	vec3 dir = view_ray(uv);
	vec4 p = vec4(dir, 0.0);
	float denom = dot(blur_plane.xyz, dir);
	if (abs(denom) > 1e-5) {
		float t = blur_plane.w / denom;
		if (t > 0.0 && t * length(dir) < blur_far) {
			p = vec4(dir * t, 1.0);
		}
	}
	vec4 prev = blur_reproject * p;
	if (prev.w <= 1e-5) {
		return vec2(0.0);
	}
	return (ndc - prev.xy / prev.w) * vec2(0.5, -0.5);
}

// Interleaved gradient noise (Jimenez 2014): spreads the taps' gaps into a fine
// grain instead of repeated copies.
float ign(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec3 blur_pass(sampler2D tex, vec2 uv, vec2 px, vec2 frag, vec3 rgb) {
	float keep = car_mask(uv);
	if (keep >= 1.0) {
		return rgb;
	}
	vec2 v = motion(uv) * blur_scale * (1.0 - keep);
	// Length in picture heights.
	float len = length(v * vec2(px.y / px.x, 1.0));
	if (len > blur_max) {
		v *= blur_max / len;
		len = blur_max;
	}
	float len_px = len / px.y;
	if (len_px < 0.75) {
		return rgb;
	}
	float j = ign(frag);
	vec3 sum = vec3(0.0);
	float weight = 0.0;
	float n = float(blur_taps);
	for (int i = 0; i < blur_taps; i++) {
		vec2 at = uv + v * ((float(i) + j) / n - 0.5);
		// Taps on the car are left out, so it doesn't smear into the road.
		float w = 1.0 - car_mask(at);
		sum += textureLod(tex, at, 0.0).rgb * w;
		weight += w;
	}
	if (weight < 0.01) {
		return rgb;
	}
	return mix(rgb, sum / weight, smoothstep(0.75, 2.5, len_px));
}

void fragment() {
	vec3 rgb = COLOR.rgb;
	if (fxaa) {
		rgb = fxaa_pass(TEXTURE, UV, TEXTURE_PIXEL_SIZE, luma(rgb), rgb);
	}
	if (blur && blur_scale > 0.0) {
		rgb = blur_pass(TEXTURE, UV, TEXTURE_PIXEL_SIZE, FRAGCOORD.xy, rgb);
	}
	COLOR.rgb = rgb;
}
