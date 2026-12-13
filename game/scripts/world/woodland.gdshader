shader_type spatial;
// A sun-facing card casts onto the ground but would cut a straight seam
// across its camera-facing counterpart. Use baked occlusion on the crown.
render_mode cull_disabled, specular_disabled, shadows_disabled, skip_vertex_transform;

// Albedo with baked skylight occlusion. RGB operations below are simple
// multipliers; the engine handles the sRGB conversion on Compatibility.
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 tint;

void vertex() {
	// A cylindrical billboard, so trunks stay planted through camera roll
	// and elevation changes. Face each view (including the sun shadow pass).
	vec3 to_eye = PROJECTION_MATRIX[3].w > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec3 facing = normalize(vec3(to_eye.x + 0.0001, 0.0, to_eye.z));
	vec3 right = cross(vec3(0.0, 1.0, 0.0), facing);
	float height = VERTEX.y + 0.5;
	float lean = (fract(INSTANCE_CUSTOM.w * 13.0) - 0.5) * 0.2;
	vec3 pos = MODEL_MATRIX[3].xyz + right * (VERTEX.x + lean * height) * MODEL_MATRIX[0].x;
	pos.y += height * MODEL_MATRIX[1].y;
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;
	// Present a rounded crown to the sun instead of lighting a flat plane.
	vec3 n = vec3(0.0, 1.0, 0.0) + right * (UV.x - 0.5) * 1.35 + facing * 0.32;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	UV.x = INSTANCE_CUSTOM.w < 0.5 ? 1.0 - UV.x : UV.x;
	UV = INSTANCE_CUSTOM.xy + UV * vec2(INSTANCE_CUSTOM.y < 0.25 ? 0.25 : 0.125, 0.5);
	tint = mix(vec3(0.39, 0.54, 0.66), vec3(0.94, 0.85, 0.72), INSTANCE_CUSTOM.z);
	tint *= mix(0.53, 1.0, height);
}

void fragment() {
	// Limit the footprint to mip 5 (32 texels, including the diagonal).
	// At mip 6 the cell borders start to merge into the adjacent crowns.
	vec2 limit = vec2(22.0 / 2048.0, 22.0 / 1024.0);
	vec4 leaf = textureGrad(canopy, UV, clamp(dFdx(UV), -limit, limit), clamp(dFdy(UV), -limit, limit));
	ALBEDO = leaf.rgb * tint;
	ROUGHNESS = 1.0;
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.38;
}
