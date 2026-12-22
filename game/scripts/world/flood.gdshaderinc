#include "res://scripts/world/compat_color.gdshaderinc"

// Every declared sampler takes a texture unit even when unused, and WebGL on
// Apple devices has 16; only declare the ones this shader reads.
#ifndef NO_FLOOD
global uniform sampler2D flood_map_a : filter_nearest;
global uniform sampler2D flood_map_b : filter_nearest;
global uniform sampler2D flood_masts : filter_nearest;
#ifndef NO_FLOOD_CARS
global uniform sampler2D flood_cars : filter_nearest;
global uniform sampler2D flood_grid : filter_nearest;
#endif
#endif
global uniform vec4 flood_params;
global uniform vec4 flood_tint;

float flood_box(vec2 d, vec4 c1, float grow) {
	vec2 q = vec2(dot(d, vec2(-c1.y, c1.x)) / (c1.z * 0.6), dot(d, c1.xy) / (c1.w * 0.68));
	q *= q;
	float r = sqrt(sqrt(dot(q, q)));
	return 1.0 - smoothstep(0.8 - 0.3 * grow, 1.15 + 0.6 * grow, r);
}

float flood_shadow(vec3 p, ivec2 tc, out vec4 near0, out vec4 near1, out vec4 dir0, out vec4 dir1) {
	float occ = 1.0;
	int count = int(flood_tint.w + 0.5);
	near0 = vec4(0.0, -1e6, 0.0, 0.0);
	near1 = near0;
	dir0 = vec4(1.0);
	dir1 = vec4(1.0);
	int found = 0;
#if !defined(NO_FLOOD) && !defined(NO_FLOOD_CARS)
	vec2 gm = texelFetch(flood_grid, tc / 4, 0).rg * 255.0;
	int mask = int(gm.x + 0.5) + int(gm.y + 0.5) * 256;
	for (int i = 0; i < 16; i++) {
		if (i >= count || (mask >> i) == 0) {
			break;
		}
		if (((mask >> i) & 1) == 0) {
			continue;
		}
		vec4 c0 = texelFetch(flood_cars, ivec2(i, 0), 0);
		vec2 d = p.xz - c0.xz;
		// The grid covers both decks of a crossing. Allow for grade and
		// banking over the 8 m radius, then fade out below the car's road.
		float dy = p.y - c0.y;
		if (dot(d, d) > 64.0 || dy <= -2.5 || dy >= 1.2) {
			continue;
		}
		vec4 c1 = texelFetch(flood_cars, ivec2(i, 1), 0);
		// Share the height weight with each lamp's projected shadow.
		c0.w = smoothstep(-2.5, -1.5, dy) * (1.0 - max(dy, 0.0) / 1.2);
		occ *= 1.0 - 0.5 * flood_box(d, c1, 1.0) * c0.w;
		if (found == 0) {
			near0 = c0;
			dir0 = c1;
		} else if (found == 1) {
			near1 = c0;
			dir1 = c1;
		}
		found++;
	}
#endif
	return occ;
}

float flood_car_occ(vec3 p, vec3 l, vec4 c0, vec4 c1) {
	vec2 off = -l.xz / max(l.y, 0.15) * 1.8;
	off *= min(1.0, 7.0 * inversesqrt(max(dot(off, off), 1e-4)));
	vec2 d = p.xz - c0.xz;
	float t = clamp(dot(d, off) / max(dot(off, off), 1e-4), 0.0, 1.0);
	return 1.0 - 0.9 * flood_box(d - off * t, c1, t) * mix(1.0, 0.6, t) * c0.w;
}

vec3 flood_light(vec3 p, vec3 n, vec3 albedo, float rough, vec3 cam) {
#ifdef NO_FLOOD
	return vec3(0.0);
#else
	if (flood_params.w <= 0.0) {
		return vec3(0.0);
	}
	vec2 size = vec2(textureSize(flood_map_a, 0));
	vec2 uv = (p.xz - flood_params.xy) / (flood_params.z * size);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0) {
		return vec3(0.0);
	}
	ivec2 tc = ivec2(uv * size);
	vec4 ia = texelFetch(flood_map_a, tc, 0) * 255.0;
	if (ia.x < 0.5) {
		return vec3(0.0);
	}
	vec4 ib = texelFetch(flood_map_b, tc, 0) * 255.0;
	vec3 v = normalize(cam - p);
	float ndv = max(dot(n, v), 0.12);
	float a = max(rough, 0.4) * max(rough, 0.4);
	float a2 = a * a;
	float diff = 0.0;
	float spec = 0.0;
	float up = 0.0;
	float lit = 0.0;
	vec4 n0;
	vec4 n1;
	vec4 d0;
	vec4 d1;
	float contact = flood_shadow(p, tc, n0, n1, d0, d1);
	bool any0 = n0.y > -1e5;
	bool any1 = n1.y > -1e5;
	for (int k = 0; k < 8; k++) {
		float idx = k < 4 ? ia[k] : ib[k - 4];
		if (idx < 0.5) {
			break;
		}
		int i = int(idx + 0.5) - 1;
		vec4 m0 = texelFetch(flood_masts, ivec2(i * 3, 0), 0);
		vec4 m1 = texelFetch(flood_masts, ivec2(i * 3 + 1, 0), 0);
		vec4 m2 = texelFetch(flood_masts, ivec2(i * 3 + 2, 0), 0);
		float front = dot(m2.xy, m2.xy) > 0.5 ? smoothstep(-m2.w, 0.0, dot(p.xz, m2.xy) - m2.z) : 1.0;
		vec3 L = m0.xyz - p;
		float r2 = max(dot(L, L), 9.0);
		vec3 l = L * inversesqrt(r2);
		float cb = dot(-l, m1.xyz);
		float beam = smoothstep(m1.w, mix(m1.w, 1.0, 0.45), cb);
		float axz = length(m1.xz);
		float reach = (m0.y - p.y) * axz / max(-m1.y, 0.05);
		float dh = dot(p.xz - m0.xz, m1.xz / max(axz, 1e-4));
		beam *= mix(0.3, 1.0, smoothstep(0.25 * reach, 0.65 * reach, dh));
		float ndl = max(dot(n, l), 0.0);
		float e = m0.w * beam * front / r2;
		if (e <= 0.0) {
			continue;
		}
		lit += e * ndl;
		if (any0) {
			e *= flood_car_occ(p, l, n0, d0);
			if (any1) {
				e *= flood_car_occ(p, l, n1, d1);
			}
		}
		diff += e * ndl;
		up += e * max(l.y, 0.0);
		vec3 h = normalize(l + v);
		float nh = max(dot(n, h), 0.0);
		float dd = nh * nh * (a2 - 1.0) + 1.0;
		spec += e * ndl * a2 / (3.14159 * dd * dd) * 0.04 * 0.25 / ndv;
	}
	float shade = any0 ? diff / max(lit, 1e-6) : 1.0;
	diff += up * 0.2 * (1.0 - n.y);
	float green = albedo.g / max(max(albedo.r, albedo.b), 1e-3);
	vec3 base = albedo * mix(1.0, 0.6, smoothstep(1.1, 1.45, green));
	vec3 r = flood_tint.rgb * flood_params.w * contact * shade * (base * diff + vec3(spec));
	return (r.x + r.y + r.z < 64.0) ? r : vec3(0.0);
#endif
}
