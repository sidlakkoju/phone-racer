shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D screen_tex : source_color, filter_linear, repeat_disable;
uniform vec2 texels = vec2(1024.0, 384.0);
uniform float energy = 3.0;
uniform float face = 0.012;
uniform float led_size = 0.42;

vec3 filtered(vec2 uv, vec2 ddx, vec2 ddy, int nx, int ny) {
	if (nx * ny == 1) {
		return lin4(textureLod(screen_tex, uv, 0.0)).rgb;
	}
	vec3 sum = vec3(0.0);
	for (int i = 0; i < nx; i++) {
		for (int j = 0; j < ny; j++) {
			vec2 o = ddx * ((float(i) + 0.5) / float(nx) - 0.5) + ddy * ((float(j) + 0.5) / float(ny) - 0.5);
			sum += lin4(textureLod(screen_tex, uv + o, 0.0)).rgb;
		}
	}
	return sum / float(nx * ny);
}

void fragment() {
	vec2 ddx = dFdx(UV);
	vec2 ddy = dFdy(UV);
	float fx = length(ddx * texels);
	float fy = length(ddy * texels);
	int nx = clamp(int(ceil(fx * 0.75)), 1, 8);
	int ny = clamp(int(ceil(fy * 0.75)), 1, 8);
	vec3 c = filtered(UV, ddx, ddy, nx, ny);
	float pix = max(fx, fy);
	float leds = 1.0 - smoothstep(0.22, 0.5, pix);
	if (leds > 0.0) {
		vec2 t = UV * texels;
		vec3 centre = lin4(textureLod(screen_tex, (floor(t) + 0.5) / texels, 0.0)).rgb;
		float r = length(fract(t) - 0.5);
		float dot_mask = 1.0 - smoothstep(led_size - 0.08, led_size + 0.04, r);
		c = mix(c, centre * dot_mask * 1.8, leds);
	}
	ALBEDO = vec3(face);
	ROUGHNESS = 0.42;
	SPECULAR = 0.3;
	EMISSION = c * energy;
	COMPAT_ENCODE_OUTPUT
}
