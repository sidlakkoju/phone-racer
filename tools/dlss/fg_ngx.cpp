#include "fg_ngx.h"

#include <nvsdk_ngx_helpers_dlssg_vk.h>
#include <nvsdk_ngx_helpers_vk.h>

#include <cstdio>
#include <cstring>
#include <limits>

namespace {

bool check(NVSDK_NGX_Result result, const char *operation) {
	if (NVSDK_NGX_FAILED(result)) {
		std::fprintf(stderr, "[DLSS-G] %s failed (NGX 0x%08x)\n", operation, unsigned(result));
		return false;
	}
	return true;
}

NVSDK_NGX_Resource_VK resource(const FgNgx::Image &image, bool writable = false) {
	// Resolved depth can be an R32 float color image.
	const bool z = image.format >= VK_FORMAT_D16_UNORM && image.format <= VK_FORMAT_D32_SFLOAT_S8_UINT && image.format != VK_FORMAT_S8_UINT;
	const VkImageSubresourceRange range = { z ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
	return NVSDK_NGX_Create_ImageView_Resource_VK(image.view, image.image, range, image.format, image.width, image.height, writable);
}

void camera_constants(NVSDK_NGX_DLSSG_Opt_Eval_Params &opt, const FgNgx::Camera &cam) {
	// NGX uses row vectors with Y up in clip space. Godot's column-major
	// storage already gives the transpose in row-major order. Negate Y at
	// each clip-space endpoint, leaving view coordinates unchanged.
	for (int i = 0; i < 4; ++i) {
		opt.clipToLensClip[i][i] = 1.0f;
		for (int j = 0; j < 4; ++j) {
			const int k = 4 * i + j;
			const float in_y = i == 1 ? -1.0f : 1.0f;
			const float out_y = j == 1 ? -1.0f : 1.0f;
			opt.cameraViewToClip[i][j] = cam.projection[k] * out_y;
			opt.clipToCameraView[i][j] = cam.inv_projection[k] * in_y;
			opt.clipToPrevClip[i][j] = cam.reprojection[k] * in_y * out_y;
			opt.prevClipToClip[i][j] = cam.inv_reprojection[k] * in_y * out_y;
		}
	}
	std::memcpy(opt.cameraPos, cam.position, sizeof(cam.position));
	std::memcpy(opt.cameraRight, cam.right, sizeof(cam.right));
	std::memcpy(opt.cameraUp, cam.up, sizeof(cam.up));
	std::memcpy(opt.cameraFwd, cam.forward, sizeof(cam.forward));
	opt.cameraNear = cam.near_z;
	opt.cameraFar = cam.far_z;
	opt.cameraFOV = cam.fov_y;
	opt.jitterOffset[0] = cam.jitter_x;
	opt.jitterOffset[1] = cam.jitter_y;
	opt.depthInverted = true;
	// Motion already includes the camera, in unjittered previous UV minus
	// current UV. Frame Generation takes normalized motion, unlike DLSS SR.
	opt.mvecScale[0] = opt.mvecScale[1] = 1.0f;
	opt.cameraMotionIncluded = true;
	opt.motionVectorsInvalidValue = std::numeric_limits<float>::max();
}

} // namespace

bool FgNgx::create(VkCommandBuffer cmd, NVSDK_NGX_Parameter *caps, const Image &color, const Image &depth) {
	unsigned available = 0;
	if (!check(NVSDK_NGX_Parameter_GetUI(caps, NVSDK_NGX_Parameter_FrameGeneration_Available, &available), "Availability query") || !available) {
		std::fprintf(stderr, "[DLSS-G] Frame Generation unavailable\n");
		return false;
	}
	shutdown();
	if (!check(NVSDK_NGX_VULKAN_AllocateParameters(&params), "Allocate parameters")) {
		return false;
	}
	// The Vulkan helper forwards the backbuffer dimensions only.
	NVSDK_NGX_Parameter_SetUI(params, NVSDK_NGX_DLSSG_Parameter_InternalWidth, depth.width);
	NVSDK_NGX_Parameter_SetUI(params, NVSDK_NGX_DLSSG_Parameter_InternalHeight, depth.height);
	NVSDK_NGX_Parameter_SetUI(params, NVSDK_NGX_DLSSG_Parameter_ResourceNeverProvided_Flags,
			NVSDK_NGX_DLSSG_ResourceFlags_HUDLess | NVSDK_NGX_DLSSG_ResourceFlags_UI | NVSDK_NGX_DLSSG_ResourceFlags_UIAlpha);
	NVSDK_NGX_DLSSG_Create_Params desc{ color.width, color.height, unsigned(color.format), depth.width, depth.height, false };
	if (!check(NGX_VK_CREATE_DLSSG(cmd, 1, 1, &feature, params, &desc), "Create")) {
		return false;
	}
	std::fprintf(stderr, "[DLSS-G] 2x initialized at %ux%u (scene %ux%u)\n", color.width, color.height, depth.width, depth.height);
	render_size = { depth.width, depth.height };
	display_size = { color.width, color.height };
	display_format = color.format;
	return true;
}

bool FgNgx::evaluate(VkCommandBuffer cmd, NVSDK_NGX_Parameter *caps, const Image &color,
		const Image &depth, const Image &motion, const Image &output, const Camera &camera) {
	const auto valid = [](const Image &i) {
		return i.image && i.view && i.width && i.height && i.format != VK_FORMAT_UNDEFINED;
	};
	if (!cmd || !caps || !valid(color) || !valid(depth) || !valid(motion) || !valid(output) ||
			color.format != output.format || color.image == output.image ||
			color.width != output.width || color.height != output.height || depth.width != motion.width || depth.height != motion.height) {
		std::fprintf(stderr, "[DLSS-G] Invalid scene inputs\n");
		return false;
	}

	const bool recreate = !feature || display_size.width != color.width || display_size.height != color.height ||
			display_format != color.format || render_size.width != depth.width || render_size.height != depth.height;
	if (recreate && !create(cmd, caps, color, depth)) {
		return false;
	}

	auto src = resource(color), z = resource(depth), velocity = resource(motion), dst = resource(output, true);
	NVSDK_NGX_VK_DLSSG_Eval_Params frame{};
	frame.pBackbuffer = &src;
	frame.pDepth = &z;
	frame.pMVecs = &velocity;
	frame.pOutputInterpFrame = &dst;
	NVSDK_NGX_DLSSG_Opt_Eval_Params opt{};
	opt.multiFrameCount = opt.multiFrameIndex = 1;
	camera_constants(opt, camera);
	opt.cameraAspectRatio = float(color.width) / float(color.height);
	opt.reset = recreate || camera.reset;
	opt.depthSubrectSize = opt.mvecsSubrectSize = { depth.width, depth.height };
	opt.backbufferSubrectSize = opt.outputInterpSubrectSize = { color.width, color.height };
	NVSDK_NGX_Parameter_SetF(params, NVSDK_NGX_Parameter_FrameTimeDeltaInMsec, camera.seconds * 1000.0f);
	return check(NGX_VK_EVALUATE_DLSSG(cmd, feature, params, &frame, &opt), "Evaluate");
}

void FgNgx::shutdown() {
	if (feature) {
		check(NVSDK_NGX_VULKAN_ReleaseFeature(feature), "Release");
		feature = nullptr;
	}
	if (params) {
		check(NVSDK_NGX_VULKAN_DestroyParameters(params), "Destroy parameters");
		params = nullptr;
	}
}
