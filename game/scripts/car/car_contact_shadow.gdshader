// Soft contact shadow under a car: quad 0 under the body, 1-4 under the tyres.
// The mesh only carries corners and an index; the script sets where each quad goes.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

// Centre x and z on the ground plane, then the quad's half size, in metres.
uniform vec4 shape[5];
// Height above the plane, opacity, yaw, and how far the edge fades out, in metres.
uniform vec4 look[5];
// Pulls the quads towards the camera by this fraction of their distance, along the
// view ray, so they win over the road without moving on screen.
uniform float pull = 0.0015;

varying vec2 v_pos;
varying vec2 v_half;
varying float v_soft;
varying float v_alpha;

void vertex() {
	int i = clamp(int(UV2.x + 0.5), 0, 4);
	vec4 s = shape[i];
	vec4 l = look[i];
	vec2 p = UV * s.zw;
	float c = cos(l.z);
	float n = sin(l.z);
	vec2 r = vec2(p.x * c + p.y * n, -p.x * n + p.y * c);
	vec3 view = (MODELVIEW_MATRIX * vec4(s.x + r.x, l.x, s.y + r.y, 1.0)).xyz;
	VERTEX = view * (1.0 - pull);
	v_pos = p;
	v_half = s.zw;
	v_soft = max(l.w, 0.01);
	v_alpha = l.y;
}

void fragment() {
	// Distance outside a rounded rectangle that stops v_soft short of the quad's edge.
	vec2 core = max(v_half - v_soft, vec2(0.0));
	float round_r = min(core.x, core.y) * 0.6;
	vec2 q = abs(v_pos) - (core - round_r);
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - round_r;
	float k = 1.0 - smoothstep(-0.4 * v_soft, v_soft, d);
	ALBEDO = vec3(0.0);
	ALPHA = v_alpha * k * k;
}
