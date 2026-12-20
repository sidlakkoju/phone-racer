#include "fg_present.h"

#include <cstdio>
#include <vector>

namespace {
struct Slot {
	VkCommandPool pool{};
	VkCommandBuffer commands[2]{};
	VkBuffer real{};
	VkDeviceMemory memory{};
	VkSemaphore acquired{};
	VkFence done{};
};

// The private fence covers both submissions on the same queue. Godot's own
// render fence only covers the first. A slot is recycled after the second.
struct State {
	VkDevice device{};
	VkQueue queue{};
	VkSwapchainKHR chain{};
	std::vector<VkImage> images;
	Slot slots[2];
	uint32_t index = 0;
	bool ready = false;
	bool pending = false;
	VkBufferImageCopy copy{};
} state;

bool init(VkPhysicalDevice physical, uint32_t family, VkFormat format, VkExtent2D extent) {
	const VkDevice device = state.device;
	VkFormatProperties src{}, dst{};
	vkGetPhysicalDeviceFormatProperties(physical, VK_FORMAT_R8G8B8A8_UNORM, &src);
	vkGetPhysicalDeviceFormatProperties(physical, format, &dst);
	if (!(src.optimalTilingFeatures & VK_FORMAT_FEATURE_BLIT_SRC_BIT) ||
			!(dst.optimalTilingFeatures & VK_FORMAT_FEATURE_BLIT_DST_BIT)) {
		return false;
	}
	uint32_t count = 0;
	if (vkGetSwapchainImagesKHR(device, state.chain, &count, nullptr) != VK_SUCCESS || !count) {
		return false;
	}
	state.images.resize(count);
	if (vkGetSwapchainImagesKHR(device, state.chain, &count, state.images.data()) != VK_SUCCESS) {
		return false;
	}
	state.copy.imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 };
	state.copy.imageExtent = { extent.width, extent.height, 1 };
	VkPhysicalDeviceMemoryProperties memory{};
	vkGetPhysicalDeviceMemoryProperties(physical, &memory);

	for (Slot &slot : state.slots) {
		VkBufferCreateInfo buffer{ VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO };
		buffer.size = VkDeviceSize(extent.width) * extent.height * 4;
		buffer.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
		if (vkCreateBuffer(device, &buffer, nullptr, &slot.real) != VK_SUCCESS) {
			return false;
		}
		VkMemoryRequirements req{};
		vkGetBufferMemoryRequirements(device, slot.real, &req);
		VkMemoryAllocateInfo alloc{ VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO };
		alloc.allocationSize = req.size;
		for (; alloc.memoryTypeIndex < memory.memoryTypeCount; ++alloc.memoryTypeIndex) {
			if ((req.memoryTypeBits & (1u << alloc.memoryTypeIndex)) &&
					(memory.memoryTypes[alloc.memoryTypeIndex].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) {
				break;
			}
		}
		if (alloc.memoryTypeIndex == memory.memoryTypeCount ||
				vkAllocateMemory(device, &alloc, nullptr, &slot.memory) != VK_SUCCESS ||
				vkBindBufferMemory(device, slot.real, slot.memory, 0) != VK_SUCCESS) {
			return false;
		}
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
		commands.commandBufferCount = 2;
		if (vkAllocateCommandBuffers(device, &commands, slot.commands) != VK_SUCCESS) {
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

VkCommandBuffer FgPresent::prepare(VkDevice device, VkPhysicalDevice physical, uint32_t family, VkQueue queue,
		VkSwapchainKHR chain, VkImage acquired, VkFormat format, VkExtent2D extent, VkImage generated) {
	if (!generated || !extent.width || !extent.height ||
			(format != VK_FORMAT_B8G8R8A8_UNORM && format != VK_FORMAT_R8G8B8A8_UNORM)) {
		return VK_NULL_HANDLE;
	}
	if (!state.chain) {
		state.device = device;
		state.queue = queue;
		state.chain = chain;
		state.ready = init(physical, family, format, extent);
		if (!state.ready) {
			std::fprintf(stderr, "[DLSS-G] Swapchain setup unavailable, presenting real frames only.\n");
		}
	}
	if (!state.ready || state.pending || state.chain != chain || state.queue != queue) {
		return VK_NULL_HANDLE;
	}
	Slot &slot = state.slots[state.index];
	VkCommandBuffer cmd = slot.commands[0];
	VkCommandBufferBeginInfo begin{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
	begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
	if (vkWaitForFences(device, 1, &slot.done, VK_TRUE, UINT64_MAX) != VK_SUCCESS ||
			vkResetCommandPool(device, slot.pool, 0) != VK_SUCCESS || vkBeginCommandBuffer(cmd, &begin) != VK_SUCCESS) {
		return VK_NULL_HANDLE;
	}

	// The primary render pass has already transitioned the image to PRESENT.
	// Keep its exact bytes, including the HUD, for the next acquired image.
	const VkImageMemoryBarrier start[] = {
		transition(acquired, present_layout, VK_ACCESS_MEMORY_WRITE_BIT, src, read_access),
		transition(generated, VK_IMAGE_LAYOUT_GENERAL, VK_ACCESS_MEMORY_WRITE_BIT, src, read_access),
	};
	vkCmdPipelineBarrier(cmd, all, transfer, 0, 0, nullptr, 0, nullptr, 2, start);
	vkCmdCopyImageToBuffer(cmd, acquired, src, slot.real, 1, &state.copy);
	const auto overwrite = transition(acquired, src, read_access, dst, write_access);
	vkCmdPipelineBarrier(cmd, transfer, transfer, 0, 0, nullptr, 0, nullptr, 1, &overwrite);

	VkImageBlit blit{};
	blit.srcSubresource = blit.dstSubresource = state.copy.imageSubresource;
	blit.srcOffsets[1] = blit.dstOffsets[1] = { int32_t(extent.width), int32_t(extent.height), 1 };
	vkCmdBlitImage(cmd, generated, src, acquired, dst, 1, &blit, VK_FILTER_NEAREST);
	const VkImageMemoryBarrier finish[] = {
		transition(acquired, dst, write_access, present_layout, 0),
		transition(generated, src, read_access, VK_IMAGE_LAYOUT_GENERAL, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT),
	};
	vkCmdPipelineBarrier(cmd, transfer, all, 0, 0, nullptr, 0, nullptr, 2, finish);
	state.pending = vkEndCommandBuffer(cmd) == VK_SUCCESS;
	return state.pending ? cmd : VK_NULL_HANDLE;
}

VkResult FgPresent::second(VkQueue queue, const VkSemaphore *per_image_semaphores) {
	if (!state.pending || queue != state.queue) {
		return VK_ERROR_INITIALIZATION_FAILED;
	}
	const VkDevice device = state.device;
	Slot &slot = state.slots[state.index];
	// Acquire only after presenting the interpolated frame. This also works
	// when WSI permits just one outstanding image, or returns the same index.
	uint32_t index = 0;
	VkResult result = vkAcquireNextImageKHR(device, state.chain, UINT64_MAX, slot.acquired, VK_NULL_HANDLE, &index);
	if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
		return result;
	}

	VkCommandBuffer cmd = slot.commands[1];
	VkCommandBufferBeginInfo begin{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
	begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
	if ((result = vkBeginCommandBuffer(cmd, &begin)) != VK_SUCCESS) {
		return result;
	}
	VkMemoryBarrier saved{ VK_STRUCTURE_TYPE_MEMORY_BARRIER };
	saved.srcAccessMask = write_access;
	saved.dstAccessMask = read_access;
	const VkImage image = state.images[index];
	const auto start = transition(image, VK_IMAGE_LAYOUT_UNDEFINED, 0, dst, write_access);
	vkCmdPipelineBarrier(cmd, transfer, transfer, 0, 1, &saved, 0, nullptr, 1, &start);
	vkCmdCopyBufferToImage(cmd, slot.real, image, dst, 1, &state.copy);
	const auto finish = transition(image, dst, write_access, present_layout, 0);
	vkCmdPipelineBarrier(cmd, transfer, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, 0, nullptr, 0, nullptr, 1, &finish);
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
	submit.pSignalSemaphores = &per_image_semaphores[index];
	if ((result = vkQueueSubmit(queue, 1, &submit, slot.done)) != VK_SUCCESS) {
		return result;
	}

	VkPresentInfoKHR info{ VK_STRUCTURE_TYPE_PRESENT_INFO_KHR };
	info.waitSemaphoreCount = 1;
	info.pWaitSemaphores = submit.pSignalSemaphores;
	info.swapchainCount = 1;
	info.pSwapchains = &state.chain;
	info.pImageIndices = &index;
	result = present(queue, info, false);
	if (result == VK_SUCCESS || result == VK_SUBOPTIMAL_KHR) {
		state.pending = false;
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
		vkDestroyBuffer(state.device, slot.real, nullptr);
		vkFreeMemory(state.device, slot.memory, nullptr);
	}
	state = {};
}
