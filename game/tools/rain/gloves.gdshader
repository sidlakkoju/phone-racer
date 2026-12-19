shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D nap : repeat_enable, filter_linear_mipmap;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	// Grain follows the leather and suit without sliding under steering.
	vec2 st = local.xy + local.z * vec2(0.57, 0.83);
	vec4 thread = texture(nap, st * 1.5);
	vec4 pile = texture(nap, st * 6.7);
	vec3 cloth = pow(COLOR.rgb, vec3(2.2));
	float wear = (thread.a - 0.5) + 0.45 * (thread.g - 0.5);
	float occlusion = 1.0;
	if (UV.x > 0.5) {
		// Unwrap the cuff in metres. Stitch along the two edges of the strap.
		vec2 p = vec2(atan(local.x, local.y + 0.000001) * 0.047, local.z - 0.054);
		vec2 fw = max(fwidth(p), vec2(0.0002));
		float seam = abs(abs(p.y) - 0.014);
		float stitches = smoothstep(-0.2, 0.4, cos(p.x * 1430.0));
		float stitch = 1.0 - smoothstep(0.0004, 0.0009 + fw.y, seam);
		stitch *= 1.0 - smoothstep(0.001, 0.004, fw.x);
		cloth += vec3(0.07) * stitches * stitch;
		// Double embroidered chevron on the top of the wrist.
		float v = p.y - 0.48 * abs(p.x);
		float distance = max(abs(p.x) - 0.017, abs(abs(v + 0.004) - 0.0035) - 0.0021);
		float mask = 1.0 - smoothstep(-fw.y, fw.y, distance);
		cloth = mix(cloth, v > -0.004 ? vec3(0.79,0.76,0.64) : vec3(0.88,0.21,0.01), mask);
		occlusion = 0.49 + 0.51 * smoothstep(0.0, 0.014, abs(local.z - 0.094));
	}
	float fuzz = pow(1.0 - max(0.0, dot(NORMAL, VIEW)), 3.0);
	ALBEDO = occlusion * (cloth + vec3(0.01 * fuzz)) * (0.82 + 0.46 * wear + 0.4 * (pile.a - 0.5));
	ROUGHNESS = 0.76 + 0.14 * wear;
	SPECULAR = 0.31;
}
