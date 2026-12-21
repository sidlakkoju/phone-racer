#include "fg_present.h"

#include <cstdio>

namespace {
struct Slot {
	VkCommandPool pool{};
	VkCommandBuffer cmd{};
	VkSemaphore acquired{};
	VkFence done{};
};

// Godot's render fence covers the original image only. Each slot has
// its own fence for the midpoint blit and its acquire semaphore.
struct State {
	VkDevice device{};
	VkQueue queue{};
	VkSwapchainKHR chain{};
	Slot slots[2];
	uint32_t index = 0;
	bool ready = false;
} state;

bool init(VkPhysicalDevice physical, uint32_t family, VkFormat format) {
	const VkDevice device = state.device;
	VkFormatProperties src{}, dst{};
	vkGetPhysicalDeviceFormatProperties(physical, VK_FORMAT_R8G8B8A8_UNORM, &src);
	vkGetPhysicalDeviceFormatProperties(physical, format, &dst);
	if (!(src.optimalTilingFeatures & VK_FORMAT_FEATURE_BLIT_SRC_BIT) ||
			!(dst.optimalTilingFeatures & VK_FORMAT_FEATURE_BLIT_DST_BIT)) {
		return false;
	}
	for (Slot &slot : state.slots) {
		VkCommandPoolCreateInfo pool{ VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO };
		pool.queueFamilyIndex = family;
		VkSemaphoreCreateInfo semaphore{ VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
		VkFenceCreateInfo fence{ VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
		fence.flags = VK_FENCE_CREATE_SIGNALED_BIT;
		if (vkCreateCommandPool(device, &pool, nullptr, &slot.pool) != VK_SUCCESS ||
				vkCreateSemaphore(device, &semaphore, nullptr, &slot.acquired) != VK_SUCCESS ||
				vkCreateFence(device, &fence, nullptr, &slot.done) != VK_SUCCESS) {
			return false;
		}
		VkCommandBufferAllocateInfo commands{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO };
		commands.commandPool = slot.pool;
		commands.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
		commands.commandBufferCount = 1;
		if (vkAllocateCommandBuffers(device, &commands, &slot.cmd) != VK_SUCCESS) {
			return false;
		}
	}
	return true;
}

VkImageMemoryBarrier transition(VkImage image, VkImageLayout from, VkAccessFlags src, VkImageLayout to, VkAccessFlags dst) {
	VkImageMemoryBarrier barrier{ VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER };
	barrier.srcAccessMask = src;
	barrier.dstAccessMask = dst;
	barrier.oldLayout = from;
	barrier.newLayout = to;
	barrier.srcQueueFamilyIndex = barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
	barrier.image = image;
	barrier.subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
	return barrier;
}

constexpr VkImageLayout present_layout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
constexpr VkImageLayout src = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
constexpr VkImageLayout dst = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
constexpr VkAccessFlags read_access = VK_ACCESS_TRANSFER_READ_BIT;
constexpr VkAccessFlags write_access = VK_ACCESS_TRANSFER_WRITE_BIT;
constexpr VkPipelineStageFlags transfer = VK_PIPELINE_STAGE_TRANSFER_BIT;
constexpr VkPipelineStageFlags all = VK_PIPELINE_STAGE_ALL_COMMANDS_BIT;
} // namespace

VkResult FgPresent::midpoint(VkDevice device, VkPhysicalDevice physical, uint32_t family, VkQueue queue,
		VkSwapchainKHR chain, const VkImage *images, const VkSemaphore *semaphores, VkFormat format,
		VkExtent2D extent, VkImage generated) {
	if (!generated || !extent.width || !extent.height ||
			(format != VK_FORMAT_B8G8R8A8_UNORM && format != VK_FORMAT_R8G8B8A8_UNORM)) {
		return VK_NOT_READY;
	}
	if (!state.chain) {
		state.device = device;
		state.queue = queue;
		state.chain = chain;
		state.ready = init(physical, family, format);
		if (!state.ready) {
			configure({});
			std::fprintf(stderr, "[DLSS-G] Swapchain setup unavailable, presenting real frames only.\n");
		}
	}
	if (!state.ready || state.chain != chain || state.queue != queue) {
		return VK_NOT_READY;
	}
	Slot &slot = state.slots[state.index];
	VkCommandBuffer cmd = slot.cmd;
	VkCommandBufferBeginInfo begin{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
	begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
	VkResult result;
	if ((result = vkGetFenceStatus(device, slot.done)) != VK_SUCCESS ||
			(result = vkResetCommandPool(device, slot.pool, 0)) != VK_SUCCESS ||
			(result = vkBeginCommandBuffer(cmd, &begin)) != VK_SUCCESS) {
		return result;
	}

	// The real frame has already been submitted and keeps its own WSI image.
	// Allow FIFO to release a buffer, but never wait indefinitely for a
	// synthetic frame. On timeout the caller still presents the original.
	constexpr uint64_t acquire_budget_ns = 16'666'667; // One 60 Hz interval.
	uint32_t index = 0;
	result = vkAcquireNextImageKHR(device, chain, acquire_budget_ns, slot.acquired, VK_NULL_HANDLE, &index);
	if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
		return result;
	}
	state.ready = false; // Do not reuse a signalled acquire semaphore if submitting fails.
	const VkImage image = images[index];
	const VkImageMemoryBarrier start[] = {
		transition(image, VK_IMAGE_LAYOUT_UNDEFINED, 0, dst, write_access),
		transition(generated, VK_IMAGE_LAYOUT_GENERAL, VK_ACCESS_MEMORY_WRITE_BIT, src, read_access),
	};
	vkCmdPipelineBarrier(cmd, all, transfer, 0, 0, nullptr, 0, nullptr, 2, start);
	VkImageBlit blit{};
	blit.srcSubresource = blit.dstSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 };
	blit.srcOffsets[1] = blit.dstOffsets[1] = { int32_t(extent.width), int32_t(extent.height), 1 };
	vkCmdBlitImage(cmd, generated, src, image, dst, 1, &blit, VK_FILTER_NEAREST);
	const VkImageMemoryBarrier finish[] = {
		transition(image, dst, write_access, present_layout, 0),
		transition(generated, src, read_access, VK_IMAGE_LAYOUT_GENERAL, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT),
	};
	vkCmdPipelineBarrier(cmd, transfer, all, 0, 0, nullptr, 0, nullptr, 2, finish);
	if ((result = vkEndCommandBuffer(cmd)) != VK_SUCCESS || (result = vkResetFences(device, 1, &slot.done)) != VK_SUCCESS) {
		return result;
	}
	VkSubmitInfo submit{ VK_STRUCTURE_TYPE_SUBMIT_INFO };
	submit.waitSemaphoreCount = 1;
	submit.pWaitSemaphores = &slot.acquired;
	submit.pWaitDstStageMask = &transfer;
	submit.commandBufferCount = 1;
	submit.pCommandBuffers = &cmd;
	submit.signalSemaphoreCount = 1;
	submit.pSignalSemaphores = &semaphores[index];
	if ((result = vkQueueSubmit(queue, 1, &submit, slot.done)) != VK_SUCCESS) {
		return result;
	}

	VkPresentInfoKHR info{ VK_STRUCTURE_TYPE_PRESENT_INFO_KHR };
	info.waitSemaphoreCount = 1;
	info.pWaitSemaphores = submit.pSignalSemaphores;
	info.swapchainCount = 1;
	info.pSwapchains = &chain;
	info.pImageIndices = &index;
	result = present(queue, info, true);
	if (result == VK_SUCCESS || result == VK_SUBOPTIMAL_KHR) {
		state.ready = true;
		state.index ^= 1;
	}
	return result;
}

VkQueue FgPresent::owner(VkSwapchainKHR chain) {
	return !chain || state.chain == chain ? state.queue : VK_NULL_HANDLE;
}

void FgPresent::shutdown(VkSwapchainKHR chain) {
	if (!state.device || (chain && state.chain != chain)) {
		return;
	}
	// Caller waited for the queue under the driver's submission lock.
	ready(VK_NULL_HANDLE, {});
	for (Slot &slot : state.slots) {
		vkDestroyCommandPool(state.device, slot.pool, nullptr);
		vkDestroyFence(state.device, slot.done, nullptr);
		vkDestroySemaphore(state.device, slot.acquired, nullptr);
	}
	state = {};
}
