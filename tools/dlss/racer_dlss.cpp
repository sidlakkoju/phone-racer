#include "racer_dlss.h"

#include "rendering_device_driver_vulkan.h"
#include "ngx_bridge.h"
#ifndef RACER_DLSS_RELEASE
#include "frame_generation.h"
#include "fg_present.h"
#endif

#include <atomic>
#include <cstdlib>
#include <cstring>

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
constexpr int SR = 1;
constexpr int FG = 2;
// Only the script-facing counters and masks cross threads. Take one snapshot at
// frame start so a menu change cannot split motion, resolve and presentation.
std::atomic_int supported{0}, wanted{0}, active{0};
std::atomic_uint64_t presents{0}, midpoints{0};
bool resolved = false;
int mode = 0, last_mode = 0;
Size2i last_size, last_target;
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
		supported &= ~SR;
		WARN_PRINT("DLSS evaluation failed. Returning to FSR2.");
	} else {
		resolved = true;
	}
}

int available() {
	return supported.load() & (NgxBridge::generate() ? SR | FG : SR);
}
} // namespace

Dictionary RacerDLSS::status() {
	Dictionary result;
	result["available"] = available();
	result["requested"] = wanted.load();
	result["active"] = active.load();
	result["presents"] = presents.load(std::memory_order_relaxed);
	result["midpoints"] = midpoints.load(std::memory_order_relaxed);
	return result;
}

void RacerDLSS::set_mode(int mask) {
	wanted = mask & available();
}

bool RacerDLSS::initialize() {
	RD *rd = RD::get_singleton();
	// Other Forward+ drivers expose different native handles. Never pass
	// those pointers to Vulkan, even when an NVIDIA adapter is selected.
	if (!rd || !rd->get_device_driver() || rd->get_device_api_name() != "Vulkan" ||
			rd->get_device_vendor_name() != "NVIDIA" || !NgxBridge::requested()) {
		return false;
	}
	if (initialized) {
		return true;
	}
	initialized = bridge.init(reinterpret_cast<VkInstance>(rd->get_driver_resource(RD::DRIVER_RESOURCE_TOPMOST_OBJECT)),
			reinterpret_cast<VkPhysicalDevice>(rd->get_driver_resource(RD::DRIVER_RESOURCE_PHYSICAL_DEVICE)),
			reinterpret_cast<VkDevice>(rd->get_driver_resource(RD::DRIVER_RESOURCE_LOGICAL_DEVICE)));
	if (!initialized) {
		WARN_PRINT("DLSS initialization failed. Using stock rendering.");
		return false;
	}
#ifdef RACER_DLSS_RELEASE
	supported = SR;
	set_mode(SR);
#else
	const auto enabled = [](const char *key) {
		const char *value = std::getenv(key);
		return value && std::strcmp(value, "1") == 0;
	};
	supported = SR | FG;
	set_mode((enabled("GFX_DLSS") ? SR : 0) | (enabled("GFX_DLSSG") ? FG : 0));
#endif
	return true;
}

void RacerDLSS::begin_frame() {
	mode = wanted.load() & available();
	resolved = false;
#ifndef RACER_DLSS_RELEASE
	// A dropped present or a switch to native TAA must never reuse a mid-frame.
	FgPresent::ready(VK_NULL_HANDLE, {});
#endif
}

void RacerDLSS::presented(bool real, bool generated) {
	// Count successful WSI submissions, including real-only frames on
	// camera cuts and resizes. This cannot measure physical scanout.
	presents.fetch_add(int(real) + int(generated), std::memory_order_relaxed);
	if (generated) {
		midpoints.fetch_add(1, std::memory_order_relaxed);
	}
	active = (real && resolved ? SR : 0) | (generated ? FG : 0);
}

bool RacerDLSS::requested() {
	return mode != 0;
}

void RacerDLSS::upscale(RendererRD::FSR2Effect *fsr, RendererRD::FSR2Effect::Parameters &params, Size2i target, bool cut, uint64_t frame) {
	RD *rd = RD::get_singleton();
	const Size2i size = params.internal_size;
	const Size2i rounding = (size * 3 - target * 2).abs();
	const bool consecutive = last_output == params.output && last_frame + 1 == frame;
	if (!mode || (last_output.is_valid() && last_frame == frame) || rounding.x > 3 || rounding.y > 3) {
		params.reset_accumulation = consecutive && (last_mode & SR);
		fsr->upscale(params);
		return;
	}

	// A resolve change invalidates both temporal histories, even when the
	// output RID and scale stay the same. Keep a fallback on the first frame.
	const bool new_history = !consecutive || last_mode != mode;
	if (new_history || !(mode & SR)) {
		params.reset_accumulation = new_history || cut;
		fsr->upscale(params);
	}
	// Only the graphics queue uses this history. Other queues can be busy
	// streaming textures. Never block on any queue in ordinary frames.
	if (last_output.is_valid() && (last_size != size || last_target != target)) {
		auto *driver = static_cast<RenderingDeviceDriverVulkan *>(rd->get_device_driver());
		auto queue = reinterpret_cast<VkQueue>(rd->get_driver_resource(RD::DRIVER_RESOURCE_COMMAND_QUEUE));
		if (!driver->racer_wait_for_queue(queue)) {
			supported = 0;
			WARN_PRINT("DLSS resize failed. Using FSR2.");
			return;
		}
	}
#ifndef RACER_DLSS_RELEASE
	if (mode & FG) {
		FrameGeneration::begin(bridge.capabilities(), params, target, frame, cut || new_history);
	}
#endif
	last_output = params.output;
	last_frame = frame;
	last_mode = mode;
	last_size = size;
	last_target = target;
	if (!(mode & SR)) {
		return; // FSR2 supplies the scene, NGX only interpolates.
	}
	dispatch = { image(rd, params.color, size), image(rd, params.depth, size),
		image(rd, params.velocity, size), image(rd, params.output, target), params.jitter, params.delta_time, cut || new_history };
	RD::CallbackResource resources[] = {
		{ params.color, RD::CALLBACK_RESOURCE_TYPE_TEXTURE, RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ params.depth, RD::CALLBACK_RESOURCE_TYPE_TEXTURE, RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		{ params.velocity, RD::CALLBACK_RESOURCE_TYPE_TEXTURE, RD::CALLBACK_RESOURCE_USAGE_TEXTURE_SAMPLE },
		// NGX can clear via transfer as well as write via compute.
		{ params.output, RD::CALLBACK_RESOURCE_TYPE_TEXTURE, RD::CALLBACK_RESOURCE_USAGE_GENERAL }
	};
	if (rd->driver_callback_add(evaluate, nullptr, VectorView<RD::CallbackResource>(resources, 4)) != OK) {
		supported &= ~SR;
		if (!new_history) {
			params.reset_accumulation = true;
			fsr->upscale(params);
		}
	}
}

void RacerDLSS::shutdown() {
	if (initialized) {
#ifndef RACER_DLSS_RELEASE
		FrameGeneration::shutdown();
#endif
		bridge.shutdown();
		initialized = false;
	}
	last_output = RID();
	supported = 0;
	active = 0;
	wanted = 0;
	mode = 0;
}
