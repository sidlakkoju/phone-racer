extends CompositorEffect
## Sample the renderer's motion vectors before tone mapping. Keep the tracked
## body sharp, even as the road sweeps past and the wheels spin.

const SOURCE := """
#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set=0, binding=0) uniform sampler2D color_in;
layout(set=0, binding=1) uniform sampler2D velocity;
layout(set=0, binding=2, rgba16f) uniform writeonly image2D color_out;
layout(push_constant, std430) uniform Params { vec2 size; float exposure; float pad; } params;

void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(p, ivec2(params.size)))) return;
	if (params.exposure < 0.0) {
		imageStore(color_out, p, texelFetch(color_in, p, 0));
		return;
	}
	vec2 uv = (vec2(p) + 0.5) / params.size;
	vec2 v = texelFetch(velocity, p, 0).rg;
	float speed = length(v * params.size);
	vec2 span = v * min(params.exposure, 0.06 * params.size.y / max(speed, 0.01));
	vec4 color = texelFetch(color_in, p, 0);
	float weight = 1.0;
	if (length(span * params.size) > 1.0) {
		// Interleave shutter times across neighbouring pixels so fast
		// spokes and track paint don't break into equally spaced copies.
		float jitter = fract(52.982 * fract(dot(vec2(p), vec2(0.06711056, 0.00583715)))) - 0.5;
		// Exclude slower foreground pixels from streaks crossing the silhouette.
		for (int i = -8; i <= 8; ++i) {
			if (i == 0) continue;
			vec2 q = uv + span * ((float(i) + jitter) / 16.0);
			float tap = length(textureLod(velocity, q, 0).rg * params.size);
			float w = smoothstep(0.05, 0.48, tap / max(speed, 0.01));
			color += textureLod(color_in, q, 0) * w;
			weight += w;
		}
	}
	vec2 d = uv - 0.5;
	color /= weight;
	color.rgb *= 1.0 - 0.77 * dot(d, d);
	imageStore(color_out, p, color);
}
"""

var rd: RenderingDevice
var program: RID
var pipeline: RID
var sampler: RID
var exposure := 0.0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true
	RenderingServer.call_on_render_thread(_build)


func _build() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		return
	var source := RDShaderSource.new()
	source.source_compute = SOURCE
	var spirv := rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return
	program = rd.shader_create_from_spirv(spirv)
	pipeline = rd.compute_pipeline_create(program)
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sampler = rd.sampler_create(state)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd != null:
		if program.is_valid():
			rd.free_rid(program)
		if sampler.is_valid():
			rd.free_rid(sampler)


func _binding(slot: int, texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.binding = slot
	if slot == 2:
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	else:
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.add_id(sampler)
	u.add_id(texture)
	return u


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null or not pipeline.is_valid():
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	var flags := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	var snapshot := buffers.create_texture(&"rain", &"blur", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		flags, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, false, false)
	var color := buffers.get_color_layer(0)
	var motion := buffers.get_velocity_layer(0)
	# Scene color is sampleable and writable but not a transfer source.
	# Snapshot it in a separate dispatch so neighbours never race a write.
	_dispatch(color, motion, snapshot, size, -1.0)
	_dispatch(snapshot, motion, color, size, exposure)


func _dispatch(src: RID, motion: RID, dst: RID, size: Vector2i, amount: float) -> void:
	var uniforms := [_binding(0, src), _binding(1, motion), _binding(2, dst)]
	var bindings := UniformSetCacheRD.get_cache(program, 0, uniforms)
	var params := PackedFloat32Array([size.x, size.y, amount, 0]).to_byte_array()
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, bindings, 0)
	rd.compute_list_set_push_constant(list, params, params.size())
	rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	rd.compute_list_end()
