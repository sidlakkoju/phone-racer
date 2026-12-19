shader_type spatial;
uniform sampler2D nap : repeat_enable, filter_linear_mipmap;
uniform int kind;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	// Local coordinates keep the fibre orientation fixed on the moving yoke.
	vec2 p = local.xy + local.z * vec2(0.41, 0.91);
	vec4 grain = texture(nap, p * 15.0);
	vec4 fibres = texture(nap, p * 28.0);
	float pore = (grain.a - 0.5) + 0.5 * (fibres.r - 0.5);
	vec3 detail_light = vec3(0.0);
	float grazing = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
	vec3 dye = vec3(0.039, 0.041, 0.046);
	float shine = 0.031;
	ROUGHNESS = 0.89;
	SPECULAR = 0.23;
	if (kind == 4) {
		// Bias-cut carbon twill. Filter to the average beyond one pixel per tow.
		vec2 twill = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * p * 390.0;
		float detail = 1.0 - smoothstep(0.25, 0.82, length(fwidth(twill)));
		float over = step(2.0, mod(floor(twill.x) + floor(twill.y), 4.0));
		float rib = 0.5 + 0.5 * cos(6.283 * mix(twill.x, twill.y, over));
		dye = vec3(0.042, 0.049, 0.057) * (1.0 + detail * (over - rib));
		ROUGHNESS = 0.36 + detail * 0.16 * (rib - 0.5);
		METALLIC = 0.46;
		CLEARCOAT = 0.58;
		CLEARCOAT_ROUGHNESS = 0.18;
		shine = 0.006;
	} else if (kind == 2) {
		dye = vec3(0.034, 0.036, 0.038);
		ROUGHNESS = 0.52 + pore * 0.2;
		SPECULAR = 0.39;
		shine = 0.008;
		// The moulded boss on the yoke is edged in satin nickel.
		if (local.z > 0.05) {
			vec2 q = vec2(abs(local.x), local.y);
			float d = max(max(q.y - 0.0168, -q.y - 0.0175),
						  max(dot(q, vec2(0.71, 0.71)) - 0.0218, dot(q, vec2(0.86, -0.51)) - 0.0150));
			float aa = max(0.00018, fwidth(d));
			float rim = 1.0 - smoothstep(0.00015, 0.00068 + aa, abs(d));
			dye = mix(dye, vec3(0.007, 0.014, 0.020), 1.0 - smoothstep(-aa, aa, d));
			detail_light = rim * vec3(0.185, 0.183, 0.162);
		}
	} else if (kind == 3) {
		dye = vec3(0.078, 0.079, 0.079);
		shine = 0.046;
	} else if (kind == 0) {
		dye = vec3(0.029, 0.031, 0.034);
		shine = 0.018;
		if (local.z < -0.441 && local.z > -0.46 && local.y > 0.72) {
			float d = abs(local.y - 0.736);
			float aa = max(fwidth(d), 0.0003);
			float stitch = (1.0 - smoothstep(0.00026, 0.00068 + aa, d)) * smoothstep(-0.8, -0.1, cos(752.0 * local.x));
			detail_light = vec3(0.097, 0.068, 0.038) * stitch * (1.0 - smoothstep(0.002, 0.006, fwidth(local.x)));
		}
	}
	// The driver sees the bosses, knuckles and the veil of short fibres
	// on the dash from less than half a metre away.
	if (kind != 4) {
		vec3 nap_normal = mat3(VIEW_MATRIX * MODEL_MATRIX) * (grain.rgb + fibres.rgb * 0.5 - 0.75);
		NORMAL = normalize(NORMAL + nap_normal * (kind == 2 ? 0.145 : 0.085));
	}
	dye = (dye + shine * grazing) * (1.0 + pore * 1.13 + 0.16 * (fibres.a - 0.5));
	ALBEDO = dye;
	// Diffuse bounce from the glass roof on otherwise occluded surfaces.
	EMISSION = detail_light + dye * (0.16 + 0.11 * max(NORMAL.y, 0.0));
}
