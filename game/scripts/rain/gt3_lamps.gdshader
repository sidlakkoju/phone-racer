shader_type spatial;
#include "res://scripts/world/compat_color.gdshaderinc"

// The RS has one surface for the bumper light guides, four DRL cups and
// the convex projector in each wing. Dimensions in the HD model's metres.
PER_OBJECT float drl_energy = 0.0;
PER_OBJECT float beam_energy = 0.0;
varying vec3 local;
varying vec3 forward;

void vertex() {
	local = VERTEX;
	forward = -MODELVIEW_MATRIX[2].xyz;
	// Seat the running lights at the mouths of the four recessed cups.
	if (local.y > 0.5 && local.z > -1.68) {
		VERTEX.z -= 0.034;
	}
}

void fragment() {
	vec2 p = vec2(abs(local.x) - 0.6987, local.y - 0.6817);
	float axis = max(0.0, dot(normalize(forward), VIEW));
	vec3 white = vec3(0.83, 0.93, 1.0);
	ALBEDO = vec3(0.044, 0.054, 0.062);
	METALLIC = 0.64;
	ROUGHNESS = 0.19;
	if (local.y < 0.5) {
		// A slim line of emitters, behind the lower lens.
		float strip = 1.0 - smoothstep(0.003, 0.007, abs(local.y - 0.414));
		float pitch = abs(local.x) / 0.011;
		float ribs = cos(TAU * pitch) * (1.0 - smoothstep(0.15, 0.9, fwidth(pitch)));
		EMISSION = white * drl_energy * (0.008 + (0.163 + ribs * 0.057) * strip);
	} else if (local.z < -1.68) {
		// The lens focuses the arc ahead. Viewed across the hood it
		// shows the blue coating and the curved cut-off shield behind it.
		vec2 uv = p / vec2(0.040, 0.038);
		float r = length(uv);
		float rim = smoothstep(0.74, 1.0, r);
		vec2 ray = (transpose(mat3(VIEW_MATRIX * MODEL_MATRIX)) * VIEW).xy;
		vec2 offset = uv + 0.47 * ray * vec2(sign(local.x), 1.0);
		float arc = 1.0 - smoothstep(-0.14, 0.07, offset.y - 0.14 * offset.x * offset.x);
		float field = exp(-4.0 * dot(offset, offset)) * (0.42 + 0.58 * arc);
		vec3 coat = mix(vec3(0.04, 0.16, 0.27), vec3(0.21, 0.10, 0.28), rim);
		float focus = pow(axis, 38.0);
		ALBEDO = coat * 0.34;
		ROUGHNESS = 0.066;
		CLEARCOAT = 1.0;
		CLEARCOAT_ROUGHNESS = 0.021;
		EMISSION = beam_energy * (coat * 0.032 + white * ((0.018 + 1.43 * focus) * field + (0.11 * focus + 0.009 * arc) * (1.0 - rim)));
	} else {
		// The four milky optics are separate pieces of the imported lamp.
		vec2 q = (abs(p) - vec2(0.0565, 0.0338)) / vec2(0.022, 0.012);
		float centre = 1.0 - smoothstep(0.46, 1.08, length(q));
		float energy = drl_energy * (0.087 + centre * (0.35 + 0.28 * pow(axis, 7.0)));
		EMISSION = white * energy;
	}
	COMPAT_ENCODE_OUTPUT
}
