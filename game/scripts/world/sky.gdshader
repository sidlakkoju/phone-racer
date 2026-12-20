shader_type sky;
render_mode use_debanding;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D band_0 : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D band_1 : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D ridgelines : filter_linear_mipmap, repeat_enable;
uniform int tiles = 1;
uniform bool storm = false;
uniform float core_frac = 1.0;
uniform float pad_frac = 0.0;
uniform float band_bottom = 0.1745;
uniform float yaw = 0.0;
uniform float energy = 1.0;
uniform float sun_clamp = 8.0;
uniform vec3 ground_color = vec3(0.3);
uniform vec3 tint = vec3(1.0);
uniform vec4 warmth = vec4(1.0, 1.0, 1.0, 0.0);
uniform float warmth_height = 0.35;
uniform float warmth_base = 0.3;
uniform float visible_clamp = 65000.0;
uniform float visible_gain = 1.0;
uniform float cube_grade = 1.0;
uniform vec3 sky_base = vec3(0.0);
uniform vec4 dome = vec4(0.0);
uniform float dome_height = 0.15;
uniform float grade_mix = 0.0;
uniform vec3 grade_sun = vec3(1.0);
uniform vec3 grade_side = vec3(1.0);
uniform vec3 grade_opp = vec3(1.0);
uniform vec3 grade_zenith = vec3(1.0);
uniform float grade_height = 0.3;
uniform float grade_detail = 1.0;
uniform float grade_cube = 1.0;
uniform float grade_cube_sat = 1.0;
uniform float cube_energy = 1.0;
uniform vec4 halo = vec4(0.0);
uniform vec2 halo_width = vec2(0.05, 0.3);
uniform vec4 disc = vec4(0.0);
uniform vec4 glow = vec4(0.0);

vec2 polar(vec3 d) {
	float c = cos(yaw);
	float s = sin(yaw);
	vec3 r = vec3(c * d.x - s * d.z, d.y, s * d.x + c * d.z);
	float az = atan(r.x, -r.z);
	return vec2(fract(az / TAU), asin(clamp(r.y, -1.0, 1.0)));
}

vec3 band(vec2 p, float v) {
	float u2 = fract(p.x + 0.5);
	vec2 gx = vec2(dFdx(p.x), dFdx(v));
	vec2 gy = vec2(dFdy(p.x), dFdy(v));
	if (abs(dFdx(u2)) < abs(gx.x)) {
		gx.x = dFdx(u2);
	}
	if (abs(dFdy(u2)) < abs(gy.x)) {
		gy.x = dFdy(u2);
	}
	float ft = float(tiles);
	float t = min(floor(p.x * ft), ft - 1.0);
	vec2 uv = vec2((p.x * ft - t) * core_frac + pad_frac, v);
	vec2 sx = vec2(gx.x * ft * core_frac, gx.y);
	vec2 sy = vec2(gy.x * ft * core_frac, gy.y);
	return t < 0.5 ? textureGrad(band_0, uv, sx, sy).rgb : textureGrad(band_1, uv, sx, sy).rgb;
}

vec3 band_lod(vec2 p, float v, float lod) {
	float ft = float(tiles);
	float t = min(floor(p.x * ft), ft - 1.0);
	vec2 uv = vec2((p.x * ft - t) * core_frac + pad_frac, v);
	return t < 0.5 ? textureLod(band_0, uv, lod).rgb : textureLod(band_1, uv, lod).rgb;
}

vec3 graded(vec3 dir, vec2 p, float v, vec3 raw) {
	vec3 sun = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 0.2, -1.0);
	vec2 dh = normalize(dir.xz + vec2(1e-5, 0.0));
	vec2 sh = normalize(sun.xz + vec2(1e-5, 0.0));
	float phi = acos(clamp(dot(dh, sh), -1.0, 1.0)) / PI;
	vec3 hz = phi < 0.5 ? mix(grade_sun, grade_side, smoothstep(0.0, 1.0, phi * 2.0)) : mix(grade_side, grade_opp, smoothstep(0.0, 1.0, phi * 2.0 - 1.0));
	float e = max(p.y, 0.0);
	float w = exp(-e / grade_height);
	vec3 c = mix(grade_zenith, hz, w);
	float a = acos(clamp(dot(dir, sun), -1.0, 1.0));
	if (grade_detail > 0.0) {
		vec3 blur = band_lod(p, v, 5.0);
		float rl = dot(raw, vec3(0.2126, 0.7152, 0.0722));
		float bl = dot(blur, vec3(0.2126, 0.7152, 0.0722));
		float r = rl / max(bl, 1e-5);
		float hot = smoothstep(2.0, 6.0, max(rl, bl) / max(sun_clamp, 1e-3));
		// The night panorama contains a clipped solar disc. Its enormous
		// contribution to mip 5 leaves a square in both the local contrast
		// and the star residual. Fade out both across its footprint, even
		// on the 2K fallback, and let the preset draw the moon and aureole.
		bool night = energy < 0.01;
		float detail = night ? smoothstep(0.16, 0.25, a) : 1.0;
		c *= mix(1.0, clamp(r, 0.5, 1.8), grade_detail * (1.0 - hot) * detail);
		if (night) {
			c += max(raw - blur, vec3(0.0)) * (0.07 * detail);
		}
	}
	c += halo.rgb * halo.a * (exp(-a * a / (halo_width.x * halo_width.x)) + 0.35 * exp(-a / halo_width.y));
	c += disc.rgb * disc.a * (1.0 - smoothstep(0.004, 0.0075, a));
	c += glow.rgb * exp(-a / max(glow.a, 1e-4));
	return c;
}

// One distant relief map, separate from the rotating HDR panorama. Its
// channels store the optical depth and two sun angles (art/env/scripts/ridgelines.py).
// The haze picks up the sky colour towards the sun. Keep the same contours
// in the sky radiance texture that the car and architectural glass reflect.
vec3 horizon(vec3 sky_color, vec2 p, vec3 dir) {
	vec3 dx = dFdx(dir);
	vec3 dy = dFdy(dir);
	if (p.y > 0.26 || p.y < -0.05) {
		return sky_color;
	}
	vec2 uv = vec2(p.x - yaw / TAU, clamp(1.0 - p.y / 0.26, 0.012, 0.988));
	// Use angular derivatives, continuous through the panorama's wrap.
	vec2 du = vec2(-dir.z, dir.x) / (TAU * max(dot(dir.xz, dir.xz), 0.01));
	vec4 ridge = textureGrad(ridgelines, uv, vec2(dot(dx.xz, du), -dx.y / 0.26), vec2(dot(dy.xz, du), -dy.y / 0.26));
	float low_sun = 1.0 - smoothstep(0.18, 0.68, LIGHT0_DIRECTION.y);
	float direct = mix(ridge.g, ridge.b, low_sun);
	vec3 land = vec3(0.021, 0.036, 0.043) + direct * mix(vec3(0.101, 0.106, 0.094), vec3(0.28, 0.129, 0.061), low_sun);
	vec3 haze = mix(vec3(0.28, 0.395, 0.55), vec3(0.46, 0.265, 0.245), low_sun);
	float forward_scatter = max(dot(dir, LIGHT0_DIRECTION), 0.0);
	haze += vec3(0.58, 0.34, 0.14) * low_sun * pow(forward_scatter, 9.0);
	vec3 c = mix(land, haze, ridge.r);
	c *= min(1.0, energy * 13.0);
	return mix(sky_color, c, ridge.a * smoothstep(-0.05, 0.0, p.y));
}

void sky() {
	vec2 p = polar(EYEDIR);
	float v = min((PI * 0.5 - p.y) / (PI * 0.5 + band_bottom), 0.999);
	vec3 c = band(p, v);
	vec3 raw = c;
	if (warmth.a > 0.0) {
		float toward = LIGHT0_ENABLED ? 0.5 + 0.5 * dot(EYEDIR, LIGHT0_DIRECTION) : 0.5;
		float h = exp(-max(p.y, 0.0) / warmth_height);
		c *= mix(vec3(1.0), warmth.rgb, warmth.a * h * (warmth_base + (1.0 - warmth_base) * toward * toward));
	}
	c *= tint;
	if (AT_CUBEMAP_PASS) {
		c = mix(raw, c, cube_grade);
	}
	if (AT_CUBEMAP_PASS) {
		c = min(c, vec3(sun_clamp));
		c = mix(c, ground_color, smoothstep(0.0, -0.05, p.y));
	} else if (p.y < -band_bottom) {
		c = ground_color;
	}
	vec3 add = sky_base + dome.rgb * dome.a * exp(-max(p.y, 0.0) / dome_height);
	vec3 g = vec3(0.0);
	if (grade_mix > 0.0) {
		g = graded(EYEDIR, p, v, raw);
		if (p.y < 0.0) {
			g = mix(g, ground_color, smoothstep(0.0, -0.05, p.y));
		}
	}
	if (!AT_CUBEMAP_PASS) {
		c = min(c, vec3(visible_clamp));
		COLOR = mix(c * energy + add, g, grade_mix) * visible_gain;
	} else {
		vec3 gc = mix(vec3(dot(g, vec3(0.2126, 0.7152, 0.0722))), g, grade_cube_sat) * grade_cube;
		COLOR = mix(c * energy + add * cube_grade, clamp(gc, vec3(0.0), vec3(sun_clamp)), grade_mix) * cube_energy;
	}
	// The Compatibility renderer converts COLOR from sRGB after this (with the
	// environment's sky energy, 1 here, applied first).
	// Rain carries its own photographed tree line. The cloud break is
	// broad enough to light the wet road without a second solar disc.
	if (storm) {
		float opening = pow(max(0.0, dot(EYEDIR, LIGHT0_DIRECTION)), 24.0);
		COLOR += vec3(0.46, 0.35, 0.24) * opening;
		if (!AT_CUBEMAP_PASS) {
			float land = (1.0 - smoothstep(0.12, 0.60, dot(raw, vec3(0.2126, 0.7152, 0.0722))))
					* (1.0 - smoothstep(0.14, 0.30, p.y));
			COLOR = mix(COLOR, vec3(0.18, 0.235, 0.31), 0.76 * land);
		}
	} else {
		COLOR = horizon(COLOR, p, EYEDIR);
	}
	COLOR = srgb_out(COLOR);
}
