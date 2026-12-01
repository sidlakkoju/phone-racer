shader_type sky;
render_mode use_debanding;

uniform sampler2D band_0 : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D band_1 : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform int tiles = 1;
uniform float core_frac = 1.0;
uniform float pad_frac = 0.0;
uniform float band_bottom = 0.1745;
uniform float yaw = 0.0;
uniform float energy = 1.0;
uniform float sun_clamp = 8.0;
uniform vec3 ground_color = vec3(0.3);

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

void sky() {
	vec2 p = polar(EYEDIR);
	float v = min((PI * 0.5 - p.y) / (PI * 0.5 + band_bottom), 0.999);
	vec3 c = band(p, v);
	if (AT_CUBEMAP_PASS) {
		c = min(c, vec3(sun_clamp));
		c = mix(c, ground_color, smoothstep(0.0, -0.05, p.y));
	} else if (p.y < -band_bottom) {
		c = ground_color;
	}
	COLOR = c * energy;
}
