shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
// The haze of light rising from a refill pad. UV.y is the height above the ground in
// metres and the normals point out from the pad.

uniform float height = 6.0;
uniform vec3 middle;
varying float away;
varying vec3 out_from;
varying vec3 at;

void vertex() {
	away = length(CAMERA_POSITION_WORLD - middle);
	out_from = NORMAL;
	at = VERTEX;
}

void fragment() {
	float h = UV.y;
	// Fade where the sheet turns edge on, so the shape has no outline.
	vec3 look = CAMERA_POSITION_WORLD - at;
	float facing = abs(dot(normalize(out_from), normalize(vec3(look.x, 0.0, look.z) + 1e-4)));
	float soft = pow(facing, 4.0);
	float up = 1.0 - smoothstep(0.0, height, h);
	float foot = exp(-h * 1.3) * smoothstep(0.0, 0.5, h);
	// Only the foot stays lit close up, so it never veils the view of a car parked inside.
	float far = smoothstep(14.0, 40.0, away);
	float breath = 0.92 + 0.08 * sin(TIME * 2.2);
	ALBEDO = mix(vec3(0.08, 0.36, 0.95), vec3(0.3, 0.68, 1.0), foot);
	ALPHA = (mix(0.12, 0.3, far) * foot * smoothstep(1.0, 4.0, length(VERTEX)) + 0.26 * up * up * far) * soft * breath;
}
