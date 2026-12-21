shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
uniform vec4 flow; // cycle, engine load, airflow, daylight
varying vec2 eddy;
varying flat float opacity;

void vertex() {
	float seed = INSTANCE_CUSTOM.r - 0.5;
	float t = fract(flow.x + INSTANCE_CUSTOM.g);
	// Initially narrow and fast. Entrained air slows the jet and buoyancy
	// lifts it. With increasing speed the slipstream carries it flatter.
	float reach = 0.84 + 0.64 * flow.y + 0.85 * flow.z;
	float lift = 0.46 * t * t * (1.0 - flow.z);
	vec3 offset = vec3(seed * t * 0.29, lift + seed * t * 0.19, reach * t * (1.58 - 0.58 * t));
	vec3 p = MODELVIEW_MATRIX[3].xyz + mat3(MODELVIEW_MATRIX) * offset;
	vec2 corner = (UV * 2.0 - 1.0) * (0.047 + 0.41 * t);
	VERTEX = p + vec3(corner, 0.0);
	// A single evolving density field across overlapping puffs preserves
	// wispy edges. One tile scrolls in eight cycles, matching the CPU wrap.
	vec3 local = offset + transpose(mat3(MODELVIEW_MATRIX)) * vec3(corner, 0.0);
	local.x += INSTANCE_CUSTOM.b;
	eddy = vec2(local.z * 0.18 + local.x * 0.28, local.y * 0.33 + local.x * 0.10) - flow.x / 8.0;
	float end_on = abs(dot(normalize(p), MODELVIEW_MATRIX[2].xyz));
	opacity = smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.08, 1.0, t));
	opacity *= (0.072 + 0.036 * flow.y) * (1.0 - smoothstep(0.1, 1.0, flow.z));
	opacity *= 1.0 - 0.61 * smoothstep(0.6, 1.0, end_on);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	vec4 n = texture(noise_map, eddy);
	float cloud = 1.0 - smoothstep(0.0, 0.93, dot(q, q) + 0.52 * (n.g - 0.5));
	float z = texture(depth_map, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float soft = smoothstep(0.0, 0.065, VERTEX.z - scene.z / max(scene.w, 0.00001));
	ALBEDO = mix(vec3(0.17, 0.19, 0.23), vec3(0.35, 0.40, 0.45), flow.w);
	ALPHA = opacity * cloud * soft * smoothstep(0.10, 0.77, 0.72 * n.g + 0.18 * n.a + 0.10 * n.r);
}
