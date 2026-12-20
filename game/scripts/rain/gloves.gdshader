shader_type spatial;
render_mode specular_schlick_ggx;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D nap : repeat_enable, filter_linear_mipmap;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

// Stitch spacing and thread width in metres. Fade subpixel threads on cuts
// to the exterior to avoid more sparkle under the side glass.
float stitching(vec2 p) {
	vec2 fw = max(fwidth(p), vec2(0.0001));
	float thread = 1.0 - smoothstep(0.0002, 0.00055 + fw.y, abs(p.y));
	float loop = smoothstep(-0.65, 0.1, cos(p.x * 1850.0));
	return loop * thread * (1.0 - smoothstep(0.001, 0.003, max(fw.x, fw.y)));
}

void fragment() {
	// Cross the two grain directions so a sleeve never stretches the nap
	// into straight lines when the arm turns towards the camera.
	vec4 thread = texture(nap, (local.xy + local.z * vec2(0.57, 0.83)) * 2.2);
	vec4 pile = texture(nap, (local.yz + local.x * vec2(-0.9, 0.4)) * 3.1);
	float grain = (thread.a + pile.a - 1.0) + 0.25 * (thread.g - 0.5);
	vec3 cloth = pow(COLOR.rgb, vec3(2.2));
	float occlusion = 1.0;
	bool sleeve = UV.x > 1.5 || (UV.x > 0.5 && local.z > 0.094);
	if (UV.x < -1.5) {
		// Harness webbing, cast adjusters and the central jacket zip.
		if (UV.x < -3.5) {
			grain = 0.0;
		} else if (UV.x < -2.5) {
			float rib = 0.065 * cos(local.y * 3100.0);
			cloth *= 1.0 + rib * (1.0 - smoothstep(0.0005, 0.0016, fwidth(local.y)));
			cloth += vec3(0.041) * stitching(vec2(local.y, abs(UV.y) - 0.024));
			occlusion = 0.4 + 0.6 * smoothstep(0.0, 0.021, abs(local.y - 0.681));
		} else if (local.z < -0.13) {
			float welt = abs(local.x - 0.007);
			cloth *= 0.34 + 0.66 * smoothstep(0.002, 0.004, welt);
			cloth += vec3(0.047) * stitching(vec2(local.y, welt - 0.007));
			occlusion = 1.0 - smoothstep(0.722, 0.86, local.y) * 0.69;
		}
	} else if (UV.x > 0.5) {
		float around = atan(local.x, local.y + 0.000001) * 0.047;
		if (sleeve) {
			// Flat fell seam running up each arm, gathered at the elbow.
			float elbow = UV.x > 1.5 ? local.z : local.z - 0.276;
			float seam = abs(around) - 0.073 + 0.012 * sin(elbow * 15.0);
			float straight = smoothstep(0.007, 0.056, abs(elbow));
			cloth *= 1.0 - 0.35 * straight * (1.0 - smoothstep(0.0, 0.0025, abs(seam)));
			cloth += vec3(0.033) * straight * stitching(vec2(local.z, abs(seam) - 0.0027));
			occlusion = 0.68 + 0.32 * straight;
		} else {
			float edge = abs(local.z - 0.054) - 0.014;
			cloth += vec3(0.052) * stitching(vec2(around, edge));
		}
		if (UV.x < 1.5) {
			occlusion *= 0.42 + 0.58 * smoothstep(0.0, 0.013, abs(local.z - 0.094));
		}
	} else if (UV.x < -0.5 && local.x > 0.2) {
		// Curved suede panel over the back of the hand.
		float edge = abs(local.y + local.z * 0.40 - 0.014) + local.z * 0.12 - 0.024;
		cloth += vec3(0.047) * stitching(vec2(local.z, edge));
		occlusion = 0.58 + 0.42 * smoothstep(0.0, 0.018, abs(local.z - 0.084));
	}
	float fuzz = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = srgb_out(occlusion * (cloth + vec3(0.009 * fuzz)) * (0.91 + 0.47 * grain));
	METALLIC = UV.x < -3.5 ? 0.83 : 0.0;
	ROUGHNESS = METALLIC > 0.5 ? 0.29 : (sleeve ? 0.84 : 0.62) + 0.13 * grain;
	SPECULAR = sleeve ? 0.23 : 0.34;
}
