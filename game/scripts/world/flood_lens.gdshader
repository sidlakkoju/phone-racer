shader_type spatial;
render_mode cull_back;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform float energy = 0.0;
uniform vec3 tint = vec3(1.0);

varying flat float seed;

void vertex() {
	seed = float(INSTANCE_ID);
}

void fragment() {
	vec2 g = UV * vec2(4.0, 2.0);
	vec2 c = fract(g) - 0.5;
	vec2 cell = floor(g);
	float module = (1.0 - smoothstep(0.36, 0.44, abs(c.x))) * (1.0 - smoothstep(0.34, 0.42, abs(c.y)));
	float led = 0.75 + 0.25 * smoothstep(0.5, 0.1, length(fract(g * vec2(3.0, 3.0)) - 0.5));
	float vary = 0.8 + 0.4 * fract(sin(dot(cell + vec2(seed * 7.13, seed * 3.71), vec2(12.9898, 78.233))) * 43758.5453);
	float facing = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = vec3(0.025);
	ROUGHNESS = 0.18;
	METALLIC = 0.0;
	EMISSION = tint * energy * module * led * vary * (0.02 + facing);
	COMPAT_ENCODE_OUTPUT
}
