#pragma once

#include <volk.h>

// Single swapchain, graphics and present on one queue. All calls on the render thread.
namespace FgPresent {
// Call after submitting the real frame and before presenting it, under the
// queue lock. VK_NOT_READY leaves the original image and semaphore untouched.
VkResult midpoint(VkDevice device, VkPhysicalDevice physical, uint32_t family, VkQueue queue,
		VkSwapchainKHR chain, const VkImage *images, const VkSemaphore *semaphores, VkFormat format,
		VkExtent2D extent, VkImage generated);
// Before destroying the chain or device, with the graphics queue externally synchronized.
void shutdown(VkSwapchainKHR chain = VK_NULL_HANDLE);
VkResult present(VkQueue queue, VkPresentInfoKHR &info, bool generated);

// Single-window SDR output. An empty extent suppresses generation work.
void configure(VkExtent2D extent);
void ready(VkImage image, VkExtent2D extent);
VkImage consume(VkExtent2D extent);
bool measure();
void enable_wait(VkDevice device);
VkQueue owner(VkSwapchainKHR chain = VK_NULL_HANDLE);
} // namespace FgPresent
