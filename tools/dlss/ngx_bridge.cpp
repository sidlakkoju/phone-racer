#include "ngx_bridge.h"

#include <nvsdk_ngx_defs_dlssg.h>
#include <nvsdk_ngx_helpers.h>
#include <nvsdk_ngx_helpers_vk.h>
#include <unistd.h>

#include <atomic>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>

namespace {

constexpr NVSDK_NGX_ProjectIdDescription project = {
	"112f5b8c-ec7e-4665-9a34-0187f543ff7b", NVSDK_NGX_ENGINE_TYPE_CUSTOM, "Godot 4.8"
};
std::atomic_bool unavailable{false}, generation_disabled{false};
constexpr auto quality = NVSDK_NGX_PerfQuality_Value_MaxQuality;

bool check(NVSDK_NGX_Result result, const char *operation) {
	if (NVSDK_NGX_FAILED(result)) {
		std::fprintf(stderr, "[DLSS] %s failed (NGX 0x%08x)\n", operation, unsigned(result));
		return false;
	}
	return true;
}

bool error(const char *reason) {
	std::fprintf(stderr, "[DLSS] %s\n", reason);
	return false;
}

bool available(NVSDK_NGX_Parameter *caps) {
	int supported = 0;
	if (!check(NVSDK_NGX_Parameter_GetI(caps, NVSDK_NGX_Parameter_SuperSampling_Available, &supported), "Availability query")) {
		return false;
	}
	return supported || error("Super Resolution unavailable");
}

bool directory(const char *key, wchar_t *path, int access_mode) {
	const char *src = std::getenv(key);
	if (!src || *src != '/' || access(src, access_mode | X_OK) != 0) {
		return false;
	}
	std::mbstate_t state{};
	return std::mbsrtowcs(path, &src, PATH_MAX, &state) < PATH_MAX;
}

// Keep path storage alive across discovery, initialization and shutdown.
struct Config {
	wchar_t library[PATH_MAX]{}, cache[PATH_MAX]{};
	const wchar_t *path = library;
	NVSDK_NGX_FeatureCommonInfo common{};
	NVSDK_NGX_FeatureDiscoveryInfo discovery{};

	Config() {
		if (!directory("PHONE_RACER_NGX_DIR", library, R_OK) || !directory("PHONE_RACER_NGX_CACHE", cache, W_OK)) {
			error("Set PHONE_RACER_NGX_DIR and PHONE_RACER_NGX_CACHE to absolute SDK and writable cache directories");
			return;
		}
		common.PathListInfo = { &path, 1 };
		discovery.SDKVersion = NVSDK_NGX_Version_API;
		discovery.FeatureID = NVSDK_NGX_Feature_SuperSampling;
		discovery.Identifier.IdentifierType = NVSDK_NGX_Application_Identifier_Type_Project_Id;
		discovery.Identifier.v.ProjectDesc = project;
		discovery.ApplicationDataPath = cache;
		discovery.FeatureInfo = &common;
	}
};

const Config &config() {
	static const Config cfg;
	return cfg;
}

NVSDK_NGX_Resource_VK resource(const NgxBridge::Image &image, bool writable = false) {
	// MSAA-resolved depth is an R32 float color image on Forward+.
	const bool depth = image.format >= VK_FORMAT_D16_UNORM && image.format <= VK_FORMAT_D32_SFLOAT_S8_UINT && image.format != VK_FORMAT_S8_UINT;
	const VkImageSubresourceRange range = { depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
	return NVSDK_NGX_Create_ImageView_Resource_VK(image.view, image.image, range, image.format, image.width, image.height, writable);
}

} // namespace

bool NgxBridge::requested() {
	// The launcher opts into NGX discovery even when both effects start
	// off. Vulkan device extensions cannot be added after device creation.
	static const bool enabled = std::getenv("PHONE_RACER_NGX_DIR") != nullptr;
	return enabled && !unavailable;
}

void NgxBridge::disable() {
	if (!unavailable.exchange(true)) {
		error("Extension discovery failed or a required extension is missing. Using FSR2.");
	}
}

bool NgxBridge::generate() {
	return requested() && !generation_disabled;
}

void NgxBridge::disable_generation() {
	if (!generation_disabled.exchange(true)) {
		error("Frame generation unavailable. Keeping real frames.");
	}
}

bool NgxBridge::extensions(VkInstance instance, VkPhysicalDevice physical_device,
		uint32_t &count, const VkExtensionProperties *&properties, bool generation) {
	count = 0;
	properties = nullptr;
	auto info = config().discovery;
	if (generation) {
		info.FeatureID = NVSDK_NGX_Feature_FrameGeneration;
	}
	if (!info.FeatureInfo) {
		disable();
		return false;
	}
	VkExtensionProperties *names = nullptr;
	const auto result = instance
			? NVSDK_NGX_VULKAN_GetFeatureDeviceExtensionRequirements(instance, physical_device, &info, &count, &names)
			: NVSDK_NGX_VULKAN_GetFeatureInstanceExtensionRequirements(&info, &count, &names);
	if (!check(result, instance ? "Device extension query" : "Instance extension query")) {
		count = 0;
		if (generation) {
			disable_generation();
		} else {
			disable();
		}
		return false;
	}
	properties = names;
	return true;
}

bool NgxBridge::init(VkInstance instance, VkPhysicalDevice physical_device, VkDevice p_device) {
	const auto &cfg = config();
	if (!cfg.discovery.FeatureInfo) {
		return false;
	}
	if (device || !instance || !physical_device || !p_device || !vkGetInstanceProcAddr || !vkGetDeviceProcAddr || !vkGetPhysicalDeviceProperties) {
		return error("Invalid Vulkan initialization");
	}
	VkPhysicalDeviceProperties gpu{};
	vkGetPhysicalDeviceProperties(physical_device, &gpu);
	if (gpu.vendorID != 0x10de) {
		return error("Requires an NVIDIA GPU");
	}
	if (!check(NVSDK_NGX_VULKAN_Init_with_ProjectID(project.ProjectId, project.EngineType, project.EngineVersion,
					   cfg.cache, instance, physical_device, p_device, vkGetInstanceProcAddr, vkGetDeviceProcAddr, &cfg.common),
				"Init")) {
		return false;
	}
	device = p_device;
	if (!check(NVSDK_NGX_VULKAN_GetCapabilityParameters(&caps), "Capability query") || !available(caps) ||
			!check(NVSDK_NGX_VULKAN_AllocateParameters(&params), "Parameter allocation")) {
		shutdown();
		return false;
	}
	unsigned fg = 0;
	if (generate() && (NVSDK_NGX_FAILED(NVSDK_NGX_Parameter_GetUI(caps, NVSDK_NGX_Parameter_FrameGeneration_Available, &fg)) || !fg)) {
		disable_generation();
	}
	return true;
}

bool NgxBridge::create(VkCommandBuffer cmd, const Image &color, const Image &output) {
	unsigned opt_w = 0, opt_h = 0, max_w = 0, max_h = 0, min_w = 0, min_h = 0;
	float sharpness = 0.0f;
	if (!check(NGX_DLSS_GET_OPTIMAL_SETTINGS(caps, output.width, output.height, quality,
					   &opt_w, &opt_h, &max_w, &max_h, &min_w, &min_h, &sharpness),
				"Quality settings")) {
		return false;
	}
	if (color.width < min_w || color.height < min_h || color.width > max_w || color.height > max_h) {
		std::fprintf(stderr, "[DLSS] %ux%u outside Quality range %ux%u to %ux%u (optimal %ux%u)\n",
				color.width, color.height, min_w, min_h, max_w, max_h, opt_w, opt_h);
		return false;
	}
	if (feature) {
		// The caller waited for the graphics queue before changing dimensions.
		if (!check(NVSDK_NGX_VULKAN_ReleaseFeature(feature), "Release on resize")) {
			return false;
		}
		feature = nullptr;
	}
	NVSDK_NGX_DLSS_Create_Params desc{};
	desc.Feature.InWidth = color.width;
	desc.Feature.InHeight = color.height;
	desc.Feature.InTargetWidth = output.width;
	desc.Feature.InTargetHeight = output.height;
	desc.Feature.InPerfQualityValue = quality;
	desc.InFeatureCreateFlags = NVSDK_NGX_DLSS_Feature_Flags_IsHDR | NVSDK_NGX_DLSS_Feature_Flags_AutoExposure |
			NVSDK_NGX_DLSS_Feature_Flags_DepthInverted | NVSDK_NGX_DLSS_Feature_Flags_MVLowRes;
	if (!check(NGX_VULKAN_CREATE_DLSS_EXT1(device, cmd, 1, 1, &feature, params, &desc), "Create")) {
		return false;
	}
	input_size = { color.width, color.height };
	output_size = { output.width, output.height };
	return true;
}

bool NgxBridge::evaluate(VkCommandBuffer cmd, const Image &color, const Image &depth, const Image &motion,
		const Image &output, float jitter_x, float jitter_y, float seconds, bool reset) {
	const auto valid = [](const Image &i) {
		return i.image && i.view && i.format != VK_FORMAT_UNDEFINED && i.width && i.height;
	};
	if (!device || !cmd || !valid(color) || !valid(depth) || !valid(motion) || !valid(output) ||
			color.width != motion.width || color.height != motion.height || color.width != depth.width || color.height != depth.height) {
		return error("Invalid render inputs");
	}
	const bool recreate = !feature || input_size.width != color.width || input_size.height != color.height ||
			output_size.width != output.width || output_size.height != output.height;
	if (recreate && !create(cmd, color, output)) {
		return false;
	}

	auto src = resource(color), z = resource(depth), velocity = resource(motion), dst = resource(output, true);
	NVSDK_NGX_VK_DLSS_Eval_Params frame{};
	frame.Feature.pInColor = &src;
	frame.Feature.pInOutput = &dst;
	frame.pInDepth = &z;
	frame.pInMotionVectors = &velocity;
	frame.InJitterOffsetX = jitter_x;
	frame.InJitterOffsetY = jitter_y;
	// Godot writes unjittered previous UV minus current UV. NGX expects pixels.
	frame.InMVScaleX = float(color.width);
	frame.InMVScaleY = float(color.height);
	frame.InRenderSubrectDimensions = { color.width, color.height };
	frame.InReset = reset || recreate;
	frame.InFrameTimeDeltaInMsec = seconds * 1000.0f;
	frame.InPreExposure = 1.0f;
	frame.InExposureScale = 1.0f;
	if (!check(NGX_VULKAN_EVALUATE_DLSS_EXT(cmd, feature, params, &frame), "Evaluate")) {
		return false;
	}
	if (recreate) {
		std::fprintf(stderr, "[DLSS] Super Resolution Quality dispatched %ux%u -> %ux%u\n",
				color.width, color.height, output.width, output.height);
	}
	return true;
}

void NgxBridge::shutdown() {
	if (feature) {
		check(NVSDK_NGX_VULKAN_ReleaseFeature(feature), "Release");
		feature = nullptr;
	}
	if (params) {
		check(NVSDK_NGX_VULKAN_DestroyParameters(params), "Destroy parameters");
		params = nullptr;
	}
	if (caps) {
		check(NVSDK_NGX_VULKAN_DestroyParameters(caps), "Destroy capabilities");
		caps = nullptr;
	}
	if (device) {
		check(NVSDK_NGX_VULKAN_Shutdown1(device), "Shutdown");
		device = VK_NULL_HANDLE;
	}
}
