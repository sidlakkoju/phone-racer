shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
// The curtain of light around a refill pad. UV.y is the height above the ground in metres.

uniform float height = 9.0;
uniform vec3 middle;
varying float away;

void vertex() {
	away = length(CAMERA_POSITION_WORLD - middle);
}

void fragment() {
	float h = UV.y;
	float foot = exp(-h * 1.5);
	float top = 1.0 - h / height;
	// Only the foot stays lit close up, so it never veils the view of a car parked inside.
	float far = smoothstep(14.0, 40.0, away);
	ALBEDO = mix(vec3(0.03, 0.3, 1.0), vec3(0.25, 0.7, 1.0), foot);
	ALPHA = (mix(0.3, 0.55, far) * foot * smoothstep(1.0, 4.0, length(VERTEX)) + 0.34 * top * far) * smoothstep(0.0, 0.15, top);
}
