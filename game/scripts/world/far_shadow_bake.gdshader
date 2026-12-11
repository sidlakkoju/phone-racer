shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_always;

// Draws a caster into the far shadow's depth map (FarShadow): each texel keeps
// the depth from the sun of the nearest caster, in two 8-bit channels. Only
// drawn by the Compatibility renderer, into an RGBA8 target with MSAA off.

#include "res://scripts/world/compat_color.gdshaderinc"

// World position to the map (see far_shadow.gdshaderinc), and the tile being
// drawn: clip = uv * tile.xy + tile.zw.
uniform vec4 bake_u;
uniform vec4 bake_v;
uniform vec4 bake_z;
uniform vec4 bake_tile;

varying float depth;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = vec2(dot(wp, bake_u.xyz) + bake_u.w, dot(wp, bake_v.xyz) + bake_v.w);
	depth = clamp(dot(wp, bake_z.xyz) + bake_z.w, 0.0, 1.0);
	// The nearest caster has the largest window depth (the renderer's depth test is
	// GEQUAL, cleared to 0).
	POSITION = vec4(uv * bake_tile.xy + bake_tile.zw, 1.0 - 2.0 * depth, 1.0);
}

// The colour that comes out as `v` in the 8-bit target: the renderer decodes
// ALBEDO with its sRGB approximation and encodes the result with its pow curve.
vec3 stored_as(vec3 v) {
	vec3 l = pow((max(v, vec3(0.0)) + 0.055) / 1.055, vec3(2.4));
	l = mix(l, vec3(0.0), lessThanEqual(v, vec3(0.0)));
	return srgb_out(l);
}

void fragment() {
	// e = 1 - depth, so a texel with no caster (cleared to 0) reads as the far end.
	float e = (1.0 - depth) * 255.0;
	float hi = floor(e);
	ALBEDO = stored_as(vec3(hi / 255.0, e - hi, 0.0));
}
