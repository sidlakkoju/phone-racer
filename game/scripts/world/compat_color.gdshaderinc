// Colour handling for the Compatibility renderer (the web build). There,
// textures and source_color uniforms reach the shader without their sRGB
// decode, and the renderer converts ALBEDO, EMISSION and a sky's COLOR from
// sRGB to linear after the shader has run. That is harmless for a plain
// texture-times-tint, but gains, added light and emission computed here would
// come out far too bright. So these shaders decode their colour inputs with
// lin3/lin4 (rgb only: alpha is never sRGB), work in linear light as they do
// under Forward+, and finish with COMPAT_ENCODE_OUTPUT, which hands the
// renderer values its own conversion turns back into what was computed.
// Everything here is the identity on Forward+ and Mobile.
#ifndef COMPAT_COLOR_INCLUDED
#define COMPAT_COLOR_INCLUDED

// Per-object values are instance uniforms, except on Compatibility, where every
// object with any takes 16 slots of a buffer that holds 64 to 256 of them; there
// each object has its own material copy instead (scripts/world/instance_param.gd).
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define PER_OBJECT uniform
#else
#define PER_OBJECT instance uniform
#endif

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY

// Exact sRGB decode, as the GPU does for sRGB textures under Forward+.
vec3 lin3(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec4 lin4(vec4 c) {
	return vec4(lin3(c.rgb), c.a);
}

// Inverse of the renderer's srgb_to_linear, x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878):
// its own pow approximation as a start, polished by two Newton steps so HDR
// values (emission, the sky) survive the round trip too.
vec3 srgb_out(vec3 l) {
	l = max(l, vec3(0.0));
	vec3 x = max(vec3(1.055) * pow(l, vec3(0.416666667)) - vec3(0.055), vec3(0.0));
	for (int i = 0; i < 2; i++) {
		vec3 f = x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) - l;
		vec3 d = x * (x * 0.915918033 + 1.364342222) + 0.012522878;
		x = max(x - f / d, vec3(0.0));
	}
	return x;
}

#define COMPAT_ENCODE_OUTPUT ALBEDO = srgb_out(ALBEDO); EMISSION = srgb_out(EMISSION);

// A shadowed sun is a pass of its own, encoded and then added to one that already has the
// whole of the fog. So hazy land came out whiter than the sky behind it: dim it to match.
vec3 thin_haze(vec3 albedo, float dist, float per_km) {
	return albedo * mix(0.3, 1.0, pow(1.0 - per_km, dist * 0.001));
}

#else

#define lin3(c) (c)
#define lin4(c) (c)
#define srgb_out(c) (c)
#define COMPAT_ENCODE_OUTPUT
#define thin_haze(c, d, k) (c)

#endif

#endif
