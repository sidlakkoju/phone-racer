#include "frame_generation.h"

#include "core/os/os.h"
#include "servers/rendering/renderer_rd/uniform_set_cache_rd.h"
#include "fg_ngx.h"
#include "fg_present.h"
#include "rendering_device_driver_vulkan.h"

#include <cstdlib>
#include <cstdio>

namespace {
using Image = NgxBridge::Image;
VkExtent2D screen{};
struct History {
	FgNgx ngx;
	NVSDK_NGX_Parameter *caps = nullptr;
	FgNgx::Camera camera{};
	RID color, depth, velocity, hudless, output, shader, pipeline;
	Size2i size, internal;
	uint64_t frame = 0, evaluated = 0;
	Image scene{}, z{}, motion{}, result{};
} h;

void release(RD *rd) {
	for (RID texture : { h.hudless, h.output }) {
		if (texture.is_valid()) {
			rd->free_rid(texture);
		}
	}
	h.hudless = h.output = h.color = RID();
	h.evaluated = 0;
}

void matrix(float *dst, const Projection &p) {
	for (int col = 0; col < 4; ++col) {
		for (int row = 0; row < 4; ++row) {
			*dst++ = p[col][row];
		}
	}
}

void vector3(float *dst, const Vector3 &v) {
	for (int i = 0; i < 3; ++i) {
		dst[i] = v[i];
	}
}

Image image(RD *rd, RID rid, Size2i size) {
	return { reinterpret_cast<VkImage>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE, rid)),
		reinterpret_cast<VkImageView>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE_VIEW, rid)),
		static_cast<VkFormat>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE_DATA_FORMAT, rid)),
		uint32_t(size.x), uint32_t(size.y) };
}

// Interpolating changing numerals produces a blend of two lap times. Only
// interpolate the 3D scene, then restore pixels changed by the canvas pass.
bool overlay_shader(RD *rd) {
	if (h.pipeline.is_valid()) {
		return true;
	}
	const char *source = R"glsl(#version 450
layout(local_size_x = 16, local_size_y = 16) in;
layout(binding=0, rgba8) uniform readonly image2D scene;
layout(binding=1, rgba8) uniform readonly image2D final_color;
layout(binding=2, rgba8) uniform writeonly image2D generated;
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(p, imageSize(generated)))) return;
	vec4 pixel = imageLoad(final_color, p);
	if (any(notEqual(pixel.rgb, imageLoad(scene, p).rgb))) imageStore(generated, p, pixel);
}
)glsl";
	RD::ShaderStageSPIRVData stage;
	stage.shader_stage = RD::SHADER_STAGE_COMPUTE;
	stage.spirv = rd->shader_compile_spirv_from_source(stage.shader_stage, source);
	if (stage.spirv.is_empty()) {
		return false;
	}
	h.shader = rd->shader_create_from_spirv({ stage }, "Roadster Racing overlay");
	if (h.shader.is_valid()) {
		h.pipeline = rd->compute_pipeline_create(h.shader);
	}
	return h.pipeline.is_valid();
}

void evaluate(RDD *, RDD::CommandBufferID id, void *) {
	const VkCommandBuffer cmd = RenderingDeviceDriverVulkan::racer_command_buffer(id);
	h.camera.reset |= !h.evaluated || h.frame != h.evaluated + 1;
	if (!h.ngx.evaluate(cmd, h.caps, h.scene, h.z, h.motion, h.result, h.camera)) {
		NgxBridge::disable_generation();
		return;
	}
	if (!h.camera.reset) {
		FgPresent::ready(h.result.image, { h.result.width, h.result.height });
	}
	h.evaluated = h.frame;
}
} // namespace

void FrameGeneration::begin(NVSDK_NGX_Parameter *caps, const RendererRD::FSR2Effect::Parameters &params, Size2i target, uint64_t frame, bool reset) {
	// Avoid running NGX and the overlay when the surface cannot accept
	// a second image. Recheck on the next resize or fullscreen switch.
	if (screen.width != uint32_t(target.x) || screen.height != uint32_t(target.y)) {
		h.caps = nullptr;
		return;
	}
	if (h.size != target || h.internal != params.internal_size) {
		// The SR bridge waited for the queue before changing dimensions.
		release(RD::get_singleton());
		h.size = target;
		h.internal = params.internal_size;
	}
	h.caps = caps;
	h.color = RID();
	h.depth = params.depth;
	h.velocity = params.velocity;
	h.frame = frame;
	h.camera.near_z = params.z_near;
	h.camera.far_z = params.z_far;
	h.camera.jitter_x = params.jitter.x;
	h.camera.jitter_y = params.jitter.y;
	h.camera.seconds = params.delta_time;
	h.camera.reset = reset;
	FgPresent::ready(VK_NULL_HANDLE, {});
}

void FrameGeneration::scene(RID color, uint64_t frame, const Projection &proj, const Projection &prev_proj, const Transform3D &view, const Transform3D &prev_view) {
	if (h.frame != frame || !h.caps || h.color.is_valid() || !color.is_valid()) {
		return;
	}
	RD *rd = RD::get_singleton();
	auto f = rd->texture_get_format(color);
	if (f.format != RD::DATA_FORMAT_R8G8B8A8_UNORM || int(f.width) != h.size.x || int(f.height) != h.size.y ||
			f.array_layers != 1 || f.samples != RD::TEXTURE_SAMPLES_1 || !(f.usage_bits & RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT) || !(f.usage_bits & RD::TEXTURE_USAGE_STORAGE_BIT)) {
		return;
	}
	if (h.hudless.is_null()) {
		f.shareable_formats.clear();
		f.usage_bits = RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_CAN_COPY_TO_BIT | RD::TEXTURE_USAGE_STORAGE_BIT;
		h.hudless = rd->texture_create(f, RD::TextureView());
		f.usage_bits |= RD::TEXTURE_USAGE_CAN_COPY_FROM_BIT;
		h.output = rd->texture_create(f, RD::TextureView());
	}
	if (!h.hudless.is_valid() || !h.output.is_valid() ||
			rd->texture_copy(color, h.hudless, {}, {}, Vector3(f.width, f.height, 1), 0, 0, 0, 0) != OK) {
		NgxBridge::disable_generation();
		return;
	}
	h.color = color;
	// Godot's FSR2 reprojection uses [-1,1]. Build this one in Vulkan's [0,1].
	Projection correction;
	correction.set_depth_correction(true, true, true);
	const Projection current = correction * proj;
	const Projection inverse = current.inverse();
	const Projection reprojection = (correction * prev_proj) * prev_view.affine_inverse() * view * inverse;
	matrix(h.camera.projection, current);
	matrix(h.camera.inv_projection, inverse);
	matrix(h.camera.reprojection, reprojection);
	matrix(h.camera.inv_reprojection, reprojection.inverse());
	h.camera.fov_y = 2.0f * Math::atan(1.0f / Math::abs(proj[1][1]));
	vector3(h.camera.position, view.origin);
	vector3(h.camera.right, view.basis.get_column(0));
	vector3(h.camera.up, view.basis.get_column(1));
	vector3(h.camera.forward, -view.basis.get_column(2));
}

void FrameGeneration::composite(RID color, uint64_t frame) {
	if (h.frame != frame || !h.color.is_valid() || h.color != color) {
		return;
	}
	RD *rd = RD::get_singleton();

	h.scene = image(rd, h.hudless, h.size);
	h.z = image(rd, h.depth, h.internal);
	h.motion = image(rd, h.velocity, h.internal);
	h.result = image(rd, h.output, h.size);
	RD::CallbackResource resources[] = {
		{ .rid = h.hudless, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ .rid = h.depth, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ .rid = h.velocity, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ .rid = h.output, .usage = RD::CALLBACK_RESOURCE_USAGE_GENERAL }
	};
	if (!overlay_shader(rd) || rd->driver_callback_add(evaluate, nullptr, VectorView<RD::CallbackResource>(resources, 4)) != OK) {
		NgxBridge::disable_generation();
		return;
	}
	const RID set = UniformSetCacheRD::get_singleton()->get_cache(h.shader, 0,
			RD::Uniform(RD::UNIFORM_TYPE_IMAGE, 0, h.hudless),
			RD::Uniform(RD::UNIFORM_TYPE_IMAGE, 1, color),
			RD::Uniform(RD::UNIFORM_TYPE_IMAGE, 2, h.output));
	const auto list = rd->compute_list_begin();
	rd->compute_list_bind_compute_pipeline(list, h.pipeline);
	rd->compute_list_bind_uniform_set(list, set, 0);
	rd->compute_list_dispatch_threads(list, h.size.x, h.size.y, 1);
	rd->compute_list_end();
	h.color = RID();
}

void FrameGeneration::shutdown() {
	// The second present has its own fence, outside Godot's frame ring.
	if (VkQueue queue = FgPresent::owner()) {
		static_cast<RenderingDeviceDriverVulkan *>(RD::get_singleton()->get_device_driver())->racer_wait_for_queue(queue);
		FgPresent::shutdown();
	}
	h.ngx.shutdown();
	release(RD::get_singleton());
	if (h.shader.is_valid()) {
		RD::get_singleton()->free_rid(h.shader);
		h.shader = h.pipeline = RID();
	}
	h.caps = nullptr;
}

namespace {
VkImage pending = VK_NULL_HANDLE;
VkExtent2D dimensions{};
VkDevice wait_device = VK_NULL_HANDLE;
PFN_vkWaitForPresentKHR wait_present = nullptr;
}

void FgPresent::configure(VkExtent2D extent) {
	screen = extent;
}

void FgPresent::ready(VkImage image, VkExtent2D extent) {
	pending = image;
	dimensions = extent;
}

VkImage FgPresent::consume(VkExtent2D extent) {
	const VkImage result = pending;
	pending = VK_NULL_HANDLE;
	return extent.width == dimensions.width && extent.height == dimensions.height ? result : VK_NULL_HANDLE;
}

bool FgPresent::measure() {
	static const bool active = std::getenv("RACER_FG_TIMING") != nullptr;
	return active;
}

void FgPresent::enable_wait(VkDevice device) {
	wait_device = device;
	wait_present = reinterpret_cast<PFN_vkWaitForPresentKHR>(vkGetDeviceProcAddr(device, "vkWaitForPresentKHR"));
}

VkResult FgPresent::present(VkQueue queue, VkPresentInfoKHR &info, bool generated) {
	static bool announced = false;
	if (generated && !announced) {
		std::fprintf(stderr, "[DLSS-G] Presenting interpolated and rendered frames\n");
		announced = true;
	}
	if (!measure() || info.swapchainCount != 1) {
		return vkQueuePresentKHR(queue, &info);
	}
	// Only wait on the first real image that responds to a new steering pulse.
	// Waiting on all presents would artificially serialize the benchmark.
	static uint64_t sequence = 0;
	static int previous = 0;
	const char *tag = std::getenv("RACER_STEER_EVENT");
	const int marker = tag ? std::atoi(tag) : 0;
	const bool sample = !generated && marker > previous && wait_present;
	VkPresentIdKHR id{ VK_STRUCTURE_TYPE_PRESENT_ID_KHR };
	if (sample) {
		++sequence;
		id.swapchainCount = 1;
		id.pPresentIds = &sequence;
		info.pNext = &id;
	}
	OS *os = OS::get_singleton();
	const auto submit = os->get_ticks_usec();
	const VkResult result = vkQueuePresentKHR(queue, &info);
	info.pNext = nullptr;
	const auto queued = os->get_ticks_usec();
	uint64_t complete = 0;
	if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
		std::fprintf(stderr, "[present-error] result=%d\n", int(result));
		return result;
	}
	if (sample) {
		previous = marker;
		if (wait_present(wait_device, *info.pSwapchains, sequence, 100000000) == VK_SUCCESS) {
			complete = os->get_ticks_usec();
		} else {
			std::fprintf(stderr, "[present-error] no completion for steering event %d\n", marker);
		}
	}
	std::fprintf(stderr, "[present] type=%s event=%d submit=%llu queued=%llu complete=%llu\n",
			generated ? "mid" : "real", marker, (unsigned long long)submit, (unsigned long long)queued, (unsigned long long)complete);
	return result;
}
