#pragma once

#include <volk.h>

struct NVSDK_NGX_Handle;
struct NVSDK_NGX_Parameter;
struct NVSDK_NGX_Resource_VK;

// One temporal history for the main upscaled viewport.
class NgxBridge {
public:
	struct Image {
		VkImage image;
		VkImageView view;
		VkFormat format;
		uint32_t width, height;
	};

	NgxBridge() = default;
	NgxBridge(const NgxBridge &) = delete;
	NgxBridge &operator=(const NgxBridge &) = delete;

	static NVSDK_NGX_Resource_VK resource(const Image &image, bool writable = false);
	static bool requested();
	static void disable();
	static bool generate();
	static void disable_generation();
	NVSDK_NGX_Parameter *capabilities() const { return caps; }
	// Query before instance creation with two null handles, then again before
	// device creation with both handles. Copy the SDK-owned names immediately.
	static bool extensions(VkInstance instance, VkPhysicalDevice physical_device,
			uint32_t &count, const VkExtensionProperties *&properties, bool generation = false);
	bool init(VkInstance instance, VkPhysicalDevice physical_device, VkDevice device);

	// Render thread only, outside a render pass. Inputs are SHADER_READ_ONLY_OPTIMAL
	// and output is GENERAL. Caller waits on the graphics queue before resize.
	bool evaluate(VkCommandBuffer cmd, const Image &color, const Image &depth, const Image &motion,
			const Image &output, float jitter_x, float jitter_y, float seconds, bool reset);
	// After GPU idle, before destroying the Vulkan device.
	void shutdown();

private:
	VkDevice device = VK_NULL_HANDLE;
	NVSDK_NGX_Parameter *caps = nullptr;
	NVSDK_NGX_Parameter *params = nullptr;
	NVSDK_NGX_Handle *feature = nullptr;
	VkExtent2D input_size{}, output_size{};

	bool create(VkCommandBuffer cmd, const Image &color, const Image &output);
};
