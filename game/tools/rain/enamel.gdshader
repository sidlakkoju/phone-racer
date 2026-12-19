shader_type spatial;
render_mode cull_disabled;

// The Roadster panels share authoring coordinates in metres, including the
// active wing and hood flap. Local decals therefore stay on the moving parts.
uniform vec3 base : source_color = vec3(0.035, 0.394, 0.352);
uniform bool racing = true;
uniform bool wet = true;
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
	float pearl_coat = smoothstep(0.28, 0.75, min(base.r, min(base.g, base.b)));
	vec3 pigment = base * (0.58 + 1.10 * view);
	// Pearlescent whites pick up a cooler grazing tint without washing
	// out the silhouette in backlight.
	pigment *= mix(vec3(1.0), mix(vec3(0.68, 0.79, 0.91), vec3(0.93, 0.91, 0.87), view), pearl_coat);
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
	// Spray leaving the front shoulder streaks up and aft. Use both a
	// broad damp stain and smaller deposits picked up behind each wheel.
	vec2 st = vec2(p.z + 0.53 * p.x, p.y - 0.115 * p.z);
	vec4 dust = texture(grain, st * vec2(0.61, 2.4));
	vec4 flecks = texture(grain, st * vec2(4.6, 7.0));
	float wake = smoothstep(-1.24, -0.96, p.z) * (1.0 - smoothstep(-0.91, 0.5, p.z));
	wake += smoothstep(1.70, 1.95, p.z);
	float limit = 0.39 + 0.23 * wake + 0.24 * (dust.g - 0.5);
	float grime = (1.0 - smoothstep(0.17, limit, p.y))
		* smoothstep(0.29, 0.8, 0.42 * dust.r + 0.58 * flecks.g);
	// Fine flakes and clearcoat texture are filtered with the surface
	// footprint, so the flanks keep a stable reflection from chase distance.
	vec2 uv = vec2(p.x + p.z, p.y + p.z * 0.28);
	vec4 peel = texture(grain, uv * 5.3);
	vec3 flake = texture(grain, uv * 31.7).rgb - 0.5;
	if (!wet) grime *= 0.32;
	float metal = (1.0 - vinyl) * (1.0 - grime);
	pigment *= 1.0 + metal * 0.16 * flake.r;
	// Subtle waviness beneath the lacquer. Limit micro-normal variation
	// as the footprint grows so reflected trees stay stable at speed.
	vec3 micro = (peel.rgb - 0.5) * 0.018 + flake * 0.028;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX * MODEL_MATRIX) * micro * (1.0 - smoothstep(0.0008, 0.0045, px)));
	ALBEDO = mix(pigment, vec3(0.129, 0.109, 0.083), 0.29 * grime);
	METALLIC = 0.08 + (0.5 + 0.08 * pearl_coat) * metal;
	ROUGHNESS = (wet ? 0.152 : 0.188) + 0.057 * peel.b + 0.12 * grime + 0.011 * flake.g;
	CLEARCOAT = 1.0 - 0.25 * grime;
	CLEARCOAT_ROUGHNESS = (wet ? 0.023 : 0.048) + 0.02 * peel.g + 0.08 * grime;
}
