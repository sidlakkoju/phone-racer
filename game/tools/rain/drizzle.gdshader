shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float age;
uniform vec3 eye_speed;
varying flat float intensity;

void vertex() {
	float size = fract(float(INSTANCE_ID) * 0.75488);
	vec3 wind = vec3(1.15, -5.1 - 3.8 * size, -0.67);
	vec3 seed = MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD;
	// Remove the MultiMesh translation and wrap in world coordinates so
	// orbiting or turning the car never rotates the falling water.
	vec3 local = mod(seed + age * wind - CAMERA_POSITION_WORLD + 18.0, 36.0) - 18.0;
	vec3 p = mat3(VIEW_MATRIX) * local;
	vec3 delta = mat3(VIEW_MATRIX) * (wind - eye_speed) * 0.009;
	vec2 projected = delta.xy - p.xy * delta.z / min(-0.1, p.z);
	float span = max(length(projected), 0.00001);
	vec2 axis = projected / span;
	float distance_to_eye = length(local);
	float fade = smoothstep(2.1, 3.4, distance_to_eye) * (1.0 - smoothstep(13.0, 18.0, distance_to_eye));
	float radius = max(0.0014, -p.z * 0.00076 / PROJECTION_MATRIX[1][1]);
	intensity = fade * (0.21 + 0.29 * size) * min(1.0, 0.0025 / radius) * min(1.0, 0.11 / span);
	p.xy += axis * (UV.y - 0.5) * span + vec2(-axis.y, axis.x) * radius * (2.0 * UV.x - 1.0);
	VERTEX = p;
}

void fragment() {
	vec2 r = UV * 2.0 - 1.0;
	ALBEDO = vec3(0.65, 0.74, 0.82);
	ALPHA = intensity * max(0.0, 1.0 - dot(r, r));
}
