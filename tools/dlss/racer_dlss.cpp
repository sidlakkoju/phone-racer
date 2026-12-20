#include "racer_dlss.h"

#include "rendering_device_driver_vulkan.h"
#include "ngx_bridge.h"
#include "frame_generation.h"

namespace {
struct Dispatch {
	NgxBridge::Image color, depth, motion, output;
	Vector2 jitter;
	float seconds;
	bool reset;
};

// One render-thread history. A second viewport in the same frame uses stock FSR2.
// Driver callbacks are encoded as the RD graph is finalized, before the next frame.
NgxBridge bridge;
bool initialized = false;
bool failed = false;
RID last_output;
uint64_t last_frame = 0;
Dispatch dispatch;

NgxBridge::Image image(RD *rd, RID rid, Size2i size) {
	return {
		reinterpret_cast<VkImage>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE, rid)),
		reinterpret_cast<VkImageView>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE_VIEW, rid)),
		static_cast<VkFormat>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TEXTURE_DATA_FORMAT, rid)),
		uint32_t(size.x), uint32_t(size.y)
	};
}

void evaluate(RDD *, RDD::CommandBufferID id, void *) {
	const VkCommandBuffer cmd = RenderingDeviceDriverVulkan::racer_command_buffer(id);
	const auto &f = dispatch;
	if (!bridge.evaluate(cmd, f.color, f.depth, f.motion, f.output, f.jitter.x, f.jitter.y, f.seconds, f.reset)) {
		failed = true;
		WARN_PRINT("DLSS evaluation failed. Returning to FSR2.");
	}
}
} // namespace

bool RacerDLSS::requested() {
	return NgxBridge::requested() && !failed;
}

void RacerDLSS::upscale(RendererRD::FSR2Effect *fsr, RendererRD::FSR2Effect::Parameters &params, Size2i target, bool cut, uint64_t frame) {
	RD *rd = RD::get_singleton();
	const Size2i size = params.internal_size;
	const Size2i rounding = (size * 3 - target * 2).abs();
	if (!NgxBridge::requested() || failed || (last_output.is_valid() && last_frame == frame) ||
			rounding.x > 3 || rounding.y > 3) {
		params.reset_accumulation = failed && last_output == params.output && last_frame + 1 == frame;
		fsr->upscale(params);
		return;
	}
	if (!initialized) {
		initialized = bridge.init(reinterpret_cast<VkInstance>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TOPMOST_OBJECT)),
				reinterpret_cast<VkPhysicalDevice>(rd->get_driver_resource(RD::DRIVER_RESOURCE_PHYSICAL_DEVICE)),
				reinterpret_cast<VkDevice>(rd->get_driver_resource(RD::DRIVER_RESOURCE_LOGICAL_DEVICE)));
		if (!initialized) {
			failed = true;
			WARN_PRINT("DLSS initialization failed. Using FSR2.");
			fsr->upscale(params);
			return;
		}
	}

	// On first use or recreation, keep a valid resolved image even if NGX
	// declines the new dimensions. Subsequent frames run only one upscaler.
	const bool new_history = last_output != params.output || last_frame + 1 != frame;
	if (new_history) {
		params.reset_accumulation = true;
		fsr->upscale(params);
	}
	// Only the graphics queue uses this history. Other queues can be busy
	// streaming textures. Never block on any queue in ordinary frames.
	if (last_output.is_valid() && (dispatch.color.width != uint32_t(size.x) || dispatch.color.height != uint32_t(size.y) ||
			dispatch.output.width != uint32_t(target.x) || dispatch.output.height != uint32_t(target.y))) {
		auto *driver = static_cast<RenderingDeviceDriverVulkan *>(rd->get_device_driver());
		auto queue = reinterpret_cast<VkQueue>(rd->get_driver_resource(RD::DRIVER_RESOURCE_COMMAND_QUEUE));
		if (!driver->racer_wait_for_queue(queue)) {
			failed = true;
			WARN_PRINT("DLSS resize failed. Using FSR2.");
			return;
		}
	}
	if (NgxBridge::generate()) {
		FrameGeneration::begin(bridge.capabilities(), params, target, frame, cut || new_history);
	}
	last_output = params.output;
	last_frame = frame;
	dispatch = { image(rd, params.color, size), image(rd, params.depth, size),
		image(rd, params.velocity, size), image(rd, params.output, target), params.jitter, params.delta_time, cut || new_history };
	RD::CallbackResource resources[] = {
		{ .rid = params.color, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ .rid = params.depth, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ .rid = params.velocity, .usage = RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		// NGX can clear via transfer as well as write via compute.
		{ .rid = params.output, .usage = RD::CALLBACK_RESOURCE_USAGE_GENERAL }
	};
	if (rd->driver_callback_add(evaluate, nullptr, VectorView<RD::CallbackResource>(resources, 4)) != OK) {
		failed = true;
		if (!new_history) {
			params.reset_accumulation = true;
			fsr->upscale(params);
		}
	}
}

void RacerDLSS::shutdown() {
	if (initialized) {
		FrameGeneration::shutdown();
		bridge.shutdown();
		initialized = false;
	}
	last_output = RID();
	failed = false;
}
