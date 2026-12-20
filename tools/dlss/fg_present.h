#pragma once

#include <volk.h>

// Single swapchain, graphics and present on one queue. All calls on the render thread.
namespace FgPresent {
// Append this to the primary submission. Null leaves Godot's real frame untouched.
// The swapchain needs TRANSFER_SRC|DST. Generated is RGBA8 UNORM, GENERAL, TRANSFER_SRC.
VkCommandBuffer prepare(VkDevice device, VkPhysicalDevice physical, uint32_t family, VkQueue queue,
		VkSwapchainKHR chain, VkImage acquired, VkFormat format, VkExtent2D extent, VkImage generated);
// Call inside the queue lock after a successful first present, only if prepare returned non-null.
VkResult second(VkQueue queue, const VkSemaphore *per_image_semaphores);
// Before destroying the chain or device, with the graphics queue externally synchronized.
void shutdown(VkSwapchainKHR chain = VK_NULL_HANDLE);
VkResult present(VkQueue queue, VkPresentInfoKHR &info, bool generated);

void ready(VkImage image, VkExtent2D extent);
VkImage consume(VkExtent2D extent);
bool measure();
void enable_wait(VkDevice device);
VkQueue owner(VkSwapchainKHR chain = VK_NULL_HANDLE);
} // namespace FgPresent
