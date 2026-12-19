shader_type spatial;
render_mode cull_disabled;

// The Roadster panels share authoring coordinates in metres, including the
// active wing and hood flap. Local decals therefore stay on the moving parts.
uniform vec3 base : source_color = vec3(0.035, 0.394, 0.352);
uniform bool racing = true;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying vec3 panel;

void vertex() {
	panel = VERTEX;
}

float edge(float d, float pixel) {
	return 1.0 - smoothstep(-pixel, pixel, d);
}

// Stencilled two-digit race number on a painted disc. Units are metres.
float digits(vec2 p, float px) {
	p.x -= 0.135 * p.y;
	vec2 zero = abs(p + vec2(0.065, 0.0));
	float outside = length(max(zero - vec2(0.006, 0.061), 0.0)) - 0.055;
	float inside = length(max(zero - vec2(0.001, 0.06), 0.0)) - 0.018;
	float seven = max(abs(p.x - 0.068) - 0.059, abs(p.y - 0.095) - 0.021);
	float slash = max(abs(p.x - 0.074 - 0.31*p.y) - 0.024, abs(p.y + 0.012) - 0.104);
	return edge(min(max(outside, -inside), min(seven, slash)), px);
}

void fragment() {
	vec3 p = panel;
	vec3 pearl = vec3(0.81, 0.78, 0.67);
	vec3 copper = vec3(0.95, 0.32, 0.045);
	vec3 ink = vec3(0.006, 0.014, 0.022);
	float px = max(0.00015, 0.55 * max(length(dFdx(p)), length(dFdy(p))));
	float view = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Metallic flakes reflect the lightest hue face on, with a deeper
	// edge colour below the grazing reflection of the clear layer.
	vec3 pigment = base * (0.63 + 1.07 * view);
	float vinyl = 0.0;
	if (racing) {
		float band = edge(abs(p.x + 0.315) - 0.106, px);
		float pin = edge(abs(p.x + 0.45) - 0.013, px);
		float sill = edge(abs(p.y - 0.324 - 0.014 * p.z) - 0.013, px) * step(0.77, abs(p.x)) * smoothstep(-1.0, -0.96, p.z);
		pigment = mix(pigment, pearl, band);
		pigment = mix(pigment, copper, max(pin, sill));
		vinyl = max(max(pin, sill), band);
		vec2 side = vec2(-sign(p.x) * (p.z + 0.155), p.y - 0.547);
		vec2 hood = vec2(-p.x + 0.187, p.z + 1.883);
		bool door = abs(p.x) > 0.84;
		vec2 q = door ? side : hood;
		float r = length(q);
		float disc = edge(r - 0.196, px) * step(0.32, p.y);
		float ring = edge(abs(r - 0.205) - 0.002, px);
		pigment = mix(pigment, mix(pearl, ink, digits(q, px)), disc);
		pigment = mix(pigment, pearl, ring);
		vinyl = max(vinyl, max(disc, ring));
	}
	// Diffuse spray residue low on the flanks, under the clear water film.
	vec2 st = vec2(p.z + 0.53 * p.x, p.y + 0.11 * p.z);
	vec4 dirt = texture(grain, st * vec2(0.39, 0.94));
	float salt = (1.0 - smoothstep(0.23, 0.52, p.y)) * smoothstep(0.32, 0.76, dirt.g);
	ALBEDO = mix(pigment, vec3(0.135, 0.129, 0.115), 0.25 * salt);
	METALLIC = mix(0.57, 0.08, vinyl);
	ROUGHNESS = 0.217 + 0.06 * dirt.b + 0.09 * salt;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.026 + 0.043 * salt;
}
