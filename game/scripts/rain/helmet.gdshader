shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec3 accent : source_color = vec3(0.16, 0.38, 0.64);

float cover(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}

float slot(vec2 p, vec2 half_size) {
	vec2 q = abs(p) - half_size;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - 1.6;
}

void fragment() {
	// UV stores angle from the nose and height in millimetres.
	float a = UV.x;
	float h = UV.y;
	vec2 p = vec2(a * 120.0, h);
	float aa = clamp(0.55 * length(fwidth(p)), 0.25, 4.0);
	float finish = UV2.x;
	vec3 paint = vec3(0.006);
	float metal = 0.0;
	float rough = 0.49;
	float coat = 0.0;
	if (finish < 0.5) {
		// Diagonal carbon twill under satin clear coat. Fade before aliasing.
		vec2 fibre = vec2(p.x + h, p.x - h) * vec2(0.68, 1.02);
		float weave = cos(fibre.x) * cos(fibre.y) * (1.0 - smoothstep(0.65, 2.1, aa));
		paint = vec3(0.025, 0.032, 0.041) * (1.0 + 0.67 * weave);
		metal = 0.37;
		rough = 0.29 - 0.083 * weave;
		coat = 0.45;

		// Swept metallic pinline follows the cheekbone towards the rear.
		float sweep = h + 80.0 - 55.0 * smoothstep(0.9, 2.65, a);
		float band = smoothstep(0.64, 1.4, a);
		paint = mix(paint, lin3(accent), band * cover(abs(sweep) - 4.0, aa));
		paint = mix(paint, vec3(0.5), band * cover(abs(sweep + 7.0) - 0.9, aa));
		float flash = h - 8.0 - 108.0 * smoothstep(1.46, 2.45, a);
		paint = mix(paint, vec3(0.19, 0.21, 0.24), smoothstep(1.6, 1.95, a) * cover(abs(flash) - 2.1, aa));
		paint *= 0.43 + 0.57 * smoothstep(-121.0, -78.0, h);

		// Bevels around the angled chin slots and crown intake.
		vec2 chin = p - vec2(13.0, -78.0);
		chin.x += chin.y * 0.40;
		chin.x -= 11.6 * clamp(round(chin.x / 11.6), 0.0, 3.0);
		vec2 cheek = p - vec2(90.0, -59.0);
		cheek.y -= 0.25 * cheek.x;
		cheek.x -= 0.86 * cheek.y;
		vec2 brow = p - vec2(57.0, 67.0);
		brow.y -= 0.05 * brow.x;
		brow.x -= 0.6 * brow.y;
		float vent = min(slot(chin, vec2(1.5, clamp(13.0 - p.x * 0.17, 4.0, 12.0))), slot(cheek, vec2(17.0, 2.0)));
		vent = min(vent, slot(brow, vec2(17.0, 2.0)));
		paint += vec3(0.036 * cover(abs(vent - 1.0) - 0.68, aa));
		float cavity = cover(vent, aa);
		paint = mix(paint, vec3(0.001), cavity);
		rough += 0.5 * cavity;
		coat *= 1.0 - cavity;
	} else if (abs(finish - 2.0) < 0.5) {
		float taper = smoothstep(0.68, 1.55, a);
		float lip = min(min(h + 38.0 - 23.0 * taper, 31.0 - h - 14.0 * taper), (1.20 - a) * 95.0);
		lip = min(lip, 108.0 - 50.0 * a - 1.5 * abs(h));
		float lens = smoothstep(-aa, aa, lip);
		// Interference tint on the mirrored smoke coating.
		float rim = 1.0 - max(dot(NORMAL, VIEW), 0.0);
		vec3 tint = mix(vec3(0.11, 0.22, 0.30), vec3(0.22, 0.15, 0.085), smoothstep(0.1, 0.7, rim));
		paint = mix(vec3(0.008), tint, lens);
		metal = mix(0.26, 0.89, lens);
		rough = mix(0.24, 0.097, lens);
		coat = 0.41;
		paint += vec3(0.083 * cover(abs(lip + 2.9) - 0.72, aa));
		paint = mix(paint, lin3(accent), cover(abs(h - 37.0 + 14.0 * taper) - 1.3, aa));
	} else if (abs(finish - 3.0) < 0.5) {
		paint = vec3(0.49, 0.46, 0.42);
		metal = 0.9;
		rough = 0.25;
	}

	// Mask the sky reflection where the roof, dash and A pillars block it.
	vec3 r = transpose(mat3(VIEW_MATRIX * MODEL_MATRIX)) * reflect(-VIEW, NORMAL);
	float aperture = smoothstep(-0.28, -0.13, r.y) * (1.0 - smoothstep(0.24, 0.30, r.y));
	aperture *= 1.0 - smoothstep(0.08, 0.21, r.z);
	aperture *= smoothstep(0.03, 0.09, abs(r.z + 0.55 + r.y * 0.27));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// The GL renderer cannot override environment radiance per pixel.
	SPECULAR = 0.13 + 0.37 * aperture;
#else
	RADIANCE = vec4(vec3(0.018), 0.91 - aperture * 0.89);
#endif
	ALBEDO = srgb_out(paint);
	METALLIC = metal;
	ROUGHNESS = rough;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.14;
}

// The sun reaches the driver through tinted glass. Keep the environment
// sharp in the shield and cap the tiny direct glint independently.
void light() {
	float diffuse = max(0.0, dot(NORMAL, LIGHT));
	vec3 half_vector = normalize(VIEW + LIGHT);
	float specular = pow(max(0.0, dot(NORMAL, half_vector)), mix(470.0, 38.0, ROUGHNESS));
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * diffuse / PI;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * specular * (1.0 - smoothstep(0.08, 0.58, ROUGHNESS)) * 0.039;
}
