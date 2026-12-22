shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/flood.gdshaderinc"

uniform sampler2D signage : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D course : source_color, filter_linear, repeat_disable;
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
uniform bool named;
uniform bool wet;

// The one-shot viewport has no mipmaps. Filter the print over the projected
// pixel, particularly the small type on signs seen at a shallow angle.
vec3 course_print(vec2 st) {
	vec2 dx = dFdx(st) * 0.25;
	vec2 dy = dFdy(st) * 0.25;
	return 0.25 * (lin4(texture(course, st + dx + dy)).rgb + lin4(texture(course, st + dx - dy)).rgb
			+ lin4(texture(course, st - dx + dy)).rgb + lin4(texture(course, st - dx - dy)).rgb);
}

void fragment() {
	vec3 c = vec3(0.115, 0.135, 0.155);
	METALLIC = 0.65;
	ROUGHNESS = 0.46;
	if (UV2.x >= 0.0) {
		float aspect = UV2.y;
		vec2 p = UV * vec2(aspect, 1.0);
		vec2 fw = max(fwidth(p), vec2(0.00001));
		// Each sponsor occupies 2048 by 256 texels, printed at 5.6:1 on
		// the trackside hoardings. Extend the end colours into the margins.
		float split = named ? 0.602 : 1.0;
		float print_width = min(6.05, aspect * split);
		float u = (p.x - aspect * split * 0.5) / print_width + 0.5;
		vec2 addr = vec2(clamp(u, 0.008, 0.992), (UV2.x + mix(0.023, 0.977, UV.y)) / 8.0);
		c = lin4(texture(signage, addr)).rgb;
		// The Monkey Raceway row starts with chequers. Leave a white
		// margin instead of stretching the first column into stripes.
		if (abs(UV2.x - 3.0) < 0.5) {
			c = mix(vec3(0.93), c, smoothstep(-fw.x, 0.0, u * print_width));
		}
		float slant = p.x + (UV.y - 0.5) * 0.38;
		if (named) {
			vec2 st = vec2((UV.x - split) / (1.0 - split), UV.y);
			vec3 badge = course_print(st);
			float cut = slant - split * aspect;
			c = mix(c, badge, smoothstep(-fw.x, fw.x, cut));
			c = mix(c, vec3(0.88, 0.058, 0.021), 1.0 - smoothstep(0.044, 0.044 + fw.x, abs(cut)));
		} else {
			float edge = min(slant, aspect - slant);
			float stripe = 1.0 - smoothstep(0.12, 0.12 + fw.x, abs(edge - 0.74));
			c = mix(c, vec3(0.024, 0.029, 0.039), 1.0 - smoothstep(0.47, 0.47 + fw.x, edge));
			c = mix(c, vec3(0.88, 0.058, 0.021), stripe);
		}
		// Printed metal panels with narrow joints, a rolled rim and fixing heads.
		float joint = abs(fract(UV.x * 8.0 + 0.5) - 0.5) * aspect / 8.0;
		float rim = min(min(p.x, aspect - p.x), min(p.y, 1.0 - p.y));
		float bolt = length(vec2(joint - 0.036, min(p.y, 1.0 - p.y) - 0.046));
		float metal = 1.0 - smoothstep(0.009, 0.009 + fw.y, min(rim, bolt));
		metal *= min(1.0, 0.02 / fw.y);
		vec3 grime = texture(weather, p * vec2(0.7, 0.08)).rgb;
		c *= 0.94 + 0.1 * (grime.g - 0.5) - 0.18 * exp(-rim * 36.0);
		c *= 1.0 - 0.3 * (1.0 - smoothstep(0.002, 0.003 + fw.x, joint)) * min(1.0, 0.008 / fw.x);
		c = mix(c, vec3(0.21, 0.23, 0.26), metal);
		// Matte vinyl keeps the type readable when it faces a low sun.
		ROUGHNESS = (wet ? 0.29 : 0.68) + 0.14 * (grime.r - 0.5);
		SPECULAR = wet ? 0.5 : 0.33;
		METALLIC = metal * 0.65;
	}
	ALBEDO = c;
	EMISSION = flood_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, mat3(INV_VIEW_MATRIX) * NORMAL, c, ROUGHNESS, CAMERA_POSITION_WORLD);
	COMPAT_ENCODE_OUTPUT
}
