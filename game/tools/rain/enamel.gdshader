shader_type spatial;
render_mode cull_disabled;

// The Roadster panels share authoring coordinates in metres, including the
// active wing and hood flap. Local decals therefore stay on the moving parts.
uniform vec3 base : source_color = vec3(0.035, 0.394, 0.352);
uniform bool racing = true;
uniform bool matte;
uniform bool wet = true;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
#ifdef GT3RS
uniform bool branded;
uniform bool silver;
uniform sampler2D deck_script : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D script_atlas : filter_linear_mipmap_anisotropic, repeat_disable;
#endif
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
	// Smooth pigment under a uniform lacquer. Keep the panel normals
	// intact so a strip light stays continuous as it crosses the fender.
	float pearl_coat = smoothstep(0.28, 0.75, min(base.r, min(base.g, base.b)));
	vec3 pigment = matte ? base * COLOR.rgb : base * (0.76 + 0.56 * view);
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
#ifdef GT3RS
	// Silver flake falls off towards grazing angles. Solid colours retain
	// their pigment under the same smooth lacquer.
	pigment = base * (silver ? (0.63 + 0.58 * view) : (0.94 + 0.08 * view));
	// Transfer the original decal UVs to the unwrapped HD doors and sills.
	// Their shared local coordinates keep the lettering on an open door.
	vec2 uv = vec2(0.5 - sign(p.x) * (0.693 * p.z + 0.006 * p.y - 0.0506),
		0.6524 - 0.6868 * p.y + 0.0057 * p.z);
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	if (branded && abs(p.x) > 0.78 && uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.342 && uv.y < 0.480) {
		vinyl = textureGrad(script_atlas, uv, dx, dy).a;
		vec3 film = max(max(base.r, base.g), base.b) < 0.08 ? vec3(0.52) : vec3(0.009, 0.010, 0.012);
		pigment = mix(pigment, film, vinyl);
	}
	// The smaller deck script sits directly below the raised letters.
	vec2 badge = vec2(0.5 + p.x / 0.218, 0.5 - (p.y - 0.702) / 0.020);
	vec2 bx = dFdx(badge), by = dFdy(badge);
	if (branded && p.z > 2.2 && abs(p.x) < 0.109 && badge.y > 0.0 && badge.y < 1.0) {
		vinyl = textureGrad(deck_script, badge, bx, by).a;
		pigment = mix(pigment, vec3(0.095, 0.002, 0.003), vinyl);
	}
#endif
	float grime = 0.0;
	if (wet) {
		// Spray leaving the front shoulder streaks up and aft. Use both a
		// broad damp stain and smaller deposits picked up behind each wheel.
		vec2 st = vec2(p.z + 0.53 * p.x, p.y - 0.115 * p.z);
		vec4 dust = texture(grain, st * vec2(0.61, 2.4));
		vec4 flecks = texture(grain, st * vec2(4.6, 7.0));
		float wake = smoothstep(-1.24, -0.96, p.z) * (1.0 - smoothstep(-0.91, 0.5, p.z));
		wake += smoothstep(1.70, 1.95, p.z);
		float limit = 0.39 + 0.23 * wake + 0.24 * (dust.g - 0.5);
		grime = (1.0 - smoothstep(0.17, limit, p.y))
			* smoothstep(0.29, 0.8, 0.42 * dust.r + 0.58 * flecks.g);
	}
	ALBEDO = mix(pigment, vec3(0.129, 0.109, 0.083), 0.29 * grime);
	if (matte) {
		// Water beads are a separate pass. The panel stays diffuse between drops.
		METALLIC = 0.0;
		SPECULAR = 0.32;
		ROUGHNESS = wet ? 0.59 : 0.67;
		CLEARCOAT = 0.0;
		CLEARCOAT_ROUGHNESS = 0.5;
	} else {
		float metal = (1.0 - vinyl) * (1.0 - grime);
#ifdef GT3RS
		METALLIC = (silver ? 0.54 : 0.06) * metal;
		SPECULAR = 0.5;
		ROUGHNESS = (wet ? 0.21 : 0.29) + 0.14 * grime + 0.15 * vinyl;
		CLEARCOAT = 0.9 - 0.25 * grime - (wet ? 0.16 : 0.62) * vinyl;
		CLEARCOAT_ROUGHNESS = (wet ? 0.045 : 0.10) + 0.09 * grime + 0.14 * vinyl;
#else
		METALLIC = 0.08 + (0.5 + 0.08 * pearl_coat) * metal;
		SPECULAR = 0.5;
		ROUGHNESS = (wet ? 0.18 : 0.22) + 0.12 * grime;
		CLEARCOAT = 1.0 - 0.25 * grime;
		CLEARCOAT_ROUGHNESS = (wet ? 0.04 : 0.07) + 0.08 * grime;
#endif
	}
}
