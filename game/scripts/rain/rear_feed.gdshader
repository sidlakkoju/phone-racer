shader_type spatial;
render_mode unshaded, fog_disabled;
uniform sampler2D video : source_color, filter_linear;

void fragment() {
	vec2 q = abs(UV - 0.5) * vec2(3.61, 1.0) - vec2(1.69, 0.38);
	float edge = length(max(q, vec2(0.0)));
	if (edge > 0.12) {
		discard;
	}
	// Horizontal reversal gives the familiar left/right ordering of a mirror.
	vec2 uv = vec2(1.0 - UV.x, UV.y);
	vec3 col = texture(video, (uv - 0.5) * vec2(1.036, 1.14) + 0.5).rgb;
	float shade = 1.0 - dot(UV - 0.5, UV - 0.5) * 0.65;
	vec3 bezel = vec3(0.003 + 0.032 * smoothstep(0.09, 0.12, edge));
	ALBEDO = mix(0.005 + col * vec3(0.63, 0.76, 0.83) * shade, bezel, smoothstep(0.045, 0.066, edge));
}
