shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float age;
uniform float volume = 1.0;
uniform float exposure = 1.0;
uniform vec3 eye_speed;
varying flat float intensity;
varying flat float glint;

void vertex() {
	// Nested volumes give the near field individual heavy drops and put
	// finer streaks against the trees. Each wraps in world space.
	float size = fract(float(INSTANCE_ID) * 0.75488);
	float box = (INSTANCE_ID % 5 < 2 ? 15.0 : 39.0) * volume;
	vec3 wind = vec3(1.85, -6.1 - 3.2 * size, -1.45);
	// A stable per-drop offset without uploading thousands of transforms.
	vec3 hash = fract(vec3(float(INSTANCE_ID)) * vec3(0.1031, 0.1030, 0.0973));
	hash += dot(hash, hash.yxz + 33.33);
	vec3 seed = fract((hash.xxy + hash.yxx) * hash.zyx) * box;
	vec3 local = mod(seed + age * wind - CAMERA_POSITION_WORLD + 0.5 * box, box) - 0.5 * box;
	vec3 p = mat3(VIEW_MATRIX) * local;
	float speed = smoothstep(8.0, 44.0, length(eye_speed));
	vec3 delta = mat3(VIEW_MATRIX) * (wind - eye_speed) * mix(0.007, 0.013, size) * (1.0 - 0.37 * speed);
	vec2 projected = delta.xy - p.xy * delta.z / min(-0.1, p.z);
	float span = max(length(projected), 0.00001);
	vec2 axis = projected / span;
	float d = length(local);
	float fade = smoothstep(1.25, 2.6, d) * (1.0 - smoothstep(0.36, 0.5, d / box));
	float pixel = -p.z / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
	float radius = max(0.0012 + 0.0014 * size, pixel * mix(3.2, 2.25, speed));
	intensity = exposure * fade * (0.40 + 0.41 * size) * min(1.0, 0.006 / radius) * min(1.0, 0.165 / span);
	glint = size * size;
	p.xy += axis * (UV.y - 0.5) * min(span, 0.20) + vec2(-axis.y, axis.x) * radius * (2.0 * UV.x - 1.0);
	VERTEX = p;
}

void fragment() {
	vec2 r = UV * 2.0 - 1.0;
	ALBEDO = vec3(0.67, 0.79, 0.95) + vec3(1.15, 1.09, 0.96) * glint;
	ALPHA = intensity * max(0.0, 1.0 - dot(r, r));
}
