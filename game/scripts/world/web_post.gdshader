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

void fragment() {
	if (fxaa) {
		COLOR.rgb = fxaa_pass(TEXTURE, UV, TEXTURE_PIXEL_SIZE, luma(COLOR.rgb), COLOR.rgb);
	}
}
