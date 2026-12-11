// The web's baked far shadow (FarShadow, scripts/world/far_shadow.gd), for the
// ground: road, kerbs, terrain, the turf over structures and the playground's
// pavement. On the web the sun's live shadow fades out 150-200 m from the
// camera; past that the stands, buildings and the rest of the static scenery
// cast their shadow from a depth map drawn once from the sun.
//
// Only shaders given the FAR_SHADOW define (Graphics.far_shadow_define, the web's
// daylight variants) have any of this; elsewhere FAR_SHADOW_APPLY is empty and
// the shader is the code it always was. With far_shadow_fade.z (the shade's
// strength) at 0, as at night or before a bake, the branch is skipped and the
// picture is the same to the bit.
//
// Compatibility draws the shadowed sun in a pass of its own, and a fragment()
// can't reach a light, so the shade darkens ALBEDO, and SPECULAR so the sun's
// sheen goes too: the ground's sky light dims with them, which the factor makes
// up for. The two passes are encoded to sRGB separately and added, so the
// factor is worked out in that encoded space, where a scale k on the linear
// light is close to a scale k^(1/2.4). Where the
// live shadow is fading out (fade.x to fade.y metres of view depth, as
// Graphics.shadow_fade reports it), the factor only adds what the live shadow
// has dropped, so near shade and far shade meet without a seam.
#ifndef FAR_SHADOW_INCLUDED
#define FAR_SHADOW_INCLUDED
#ifdef FAR_SHADOW

uniform sampler2D far_shadow_map : filter_nearest, repeat_disable;
// World position to the map: u, v in 0..1 across it and the depth from the sun
// in 0..1 (dot(p, xyz) + w each).
uniform vec4 far_shadow_u = vec4(0.0);
uniform vec4 far_shadow_v = vec4(0.0);
uniform vec4 far_shadow_z = vec4(0.0);
// The map's size in texels, and the bias's constant part in depth units.
uniform vec4 far_shadow_texel = vec4(1.0, 1.0, 0.0, 0.0);
// A texel's width and height (along u and v) in depth units.
uniform vec2 far_shadow_slope = vec2(0.0);
// x, y: view depths (m) where the live shadow starts and ends fading out;
// z: how much of the sun the shade keeps out (0 turns the far shadow off);
// w: the ground's sky light against the sun's at N.L = 1, in linear light, as
// measured against the live shadow (Graphics.far_shadow_sky).
uniform vec4 far_shadow_fade = vec4(0.0);
// Towards the sun, in world space.
uniform vec3 far_shadow_sun = vec3(0.0, 1.0, 0.0);

// The nearest caster's depth in one texel (1 where there is none).
float far_shadow_depth(ivec2 at) {
	vec2 e = texelFetch(far_shadow_map, at, 0).rg;
	return 1.0 - (e.r + e.g * (1.0 / 255.0));
}

// How much of the map's texel grid position t is in the baked shade at depth z,
// 0..1: the four texels around it compared and blended bilinearly.
float far_shadow_pcf(vec2 t, float z) {
	vec2 f = fract(t);
	ivec2 i = ivec2(floor(t));
	ivec2 top = ivec2(far_shadow_texel.xy) - 1;
	float s00 = step(far_shadow_depth(clamp(i, ivec2(0), top)), z);
	float s10 = step(far_shadow_depth(clamp(i + ivec2(1, 0), ivec2(0), top)), z);
	float s01 = step(far_shadow_depth(clamp(i + ivec2(0, 1), ivec2(0), top)), z);
	float s11 = step(far_shadow_depth(clamp(i + ivec2(1, 1), ivec2(0), top)), z);
	return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

// How much of the point is in the baked shade, 0..1. px and py are how the
// world point moves to the next pixel across and down. Far off a pixel covers
// several texels, and one lookup would catch a thin shadow (a pole's) in some
// pixels and miss it in the next, a dotted line that crawls as the camera
// moves; there four lookups spread over the pixel (a rotated grid) average it
// into a fainter, steady line.
float far_shadow_cover(vec3 p, vec3 n, float nl, vec3 px, vec3 py) {
	vec2 uv = vec2(dot(p, far_shadow_u.xyz) + far_shadow_u.w, dot(p, far_shadow_v.xyz) + far_shadow_v.w);
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) {
		return 0.0;
	}
	// The slope bias: how much depth the ground's plane spans across the texels
	// compared, the more the more it leans from the sun.
	vec2 lean = vec2(abs(dot(n, normalize(far_shadow_u.xyz))), abs(dot(n, normalize(far_shadow_v.xyz)))) / max(nl, 0.05);
	float slope = min(dot(lean, far_shadow_slope), 24.0 * max(far_shadow_slope.x, far_shadow_slope.y));
	float z = min(dot(p, far_shadow_z.xyz) + far_shadow_z.w, 0.999) - far_shadow_texel.z - 1.5 * slope;
	vec2 t = uv * far_shadow_texel.xy - 0.5;
	// The pixel's steps in texels, and in depth.
	vec2 tx = vec2(dot(px, far_shadow_u.xyz), dot(px, far_shadow_v.xyz)) * far_shadow_texel.xy;
	vec2 ty = vec2(dot(py, far_shadow_u.xyz), dot(py, far_shadow_v.xyz)) * far_shadow_texel.xy;
	if (max(dot(tx, tx), dot(ty, ty)) <= 1.0) {
		return far_shadow_pcf(t, z);
	}
	vec2 zs = vec2(dot(px, far_shadow_z.xyz), dot(py, far_shadow_z.xyz));
	const vec2 o0 = vec2(-0.125, -0.375);
	const vec2 o1 = vec2(0.375, -0.125);
	const vec2 o2 = vec2(0.125, 0.375);
	const vec2 o3 = vec2(-0.375, 0.125);
	return 0.25 * (far_shadow_pcf(t + o0.x * tx + o0.y * ty, z + dot(o0, zs))
		+ far_shadow_pcf(t + o1.x * tx + o1.y * ty, z + dot(o1, zs))
		+ far_shadow_pcf(t + o2.x * tx + o2.y * ty, z + dot(o2, zs))
		+ far_shadow_pcf(t + o3.x * tx + o3.y * ty, z + dot(o3, zs)));
}

// The factor on ALBEDO (linear) at world point p with world normal n, view depth d.
float far_shadow_albedo(vec3 p, vec3 n, float d) {
	// Taken before any branch, where every pixel of a quad still runs together.
	vec3 px = dFdx(p);
	vec3 py = dFdy(p);
	float op = far_shadow_fade.z;
	if (op <= 0.0 || d <= far_shadow_fade.x) {
		return 1.0;
	}
	float nl = dot(n, far_shadow_sun);
	if (nl <= 0.0) {
		return 1.0;
	}
	float cover = far_shadow_cover(p, n, nl, px, py);
	if (cover <= 0.0) {
		return 1.0;
	}
	// How far the live shadow has faded out here, as the renderer fades it.
	float w = smoothstep(far_shadow_fade.x, far_shadow_fade.y, d);
	const float g = 0.41666667;
	float sky = pow(far_shadow_fade.w / nl, g);
	float want = pow(1.0 - op * cover, g);
	float live = pow(1.0 - op * (1.0 - w) * cover, g);
	return pow((sky + want) / (sky + live), 2.4);
}

#define FAR_SHADOW_APPLY(p, n) { float far_k = far_shadow_albedo(p, n, -VERTEX.z); ALBEDO *= far_k; SPECULAR *= sqrt(far_k); }
#else
#define FAR_SHADOW_APPLY(p, n)
#endif
#endif
