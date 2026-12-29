// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// VkCore.h - the Vulkan backend, part 1: loading Vulkan, picking the card, memory, images, buffers, the swapchain and the frame loop.
// Part 2 (VkDraw.h) is the state machine that turns the engine's "set state, bind, draw" calls into Vulkan commands.
// Both are header-only and everything is `inline`, like the OpenGL side of Rhi.h (the project's CMakeLists.txt lists every .cpp
// by hand and is left alone). Read docs/guides/vulkan_backend.md first: it explains WHY it is built this way.
//
// Needs Vulkan 1.3 (dynamic rendering + synchronization2 are what make this short and fast). Anything older falls back to OpenGL.
// Nothing here links against Vulkan: the loader is opened by GLFW at run time and every function is fetched by name, so a PC
// without a Vulkan driver just runs the OpenGL renderer.

#define VK_NO_PROTOTYPES
#include "vulkan/vulkan_core.h"
#include <GLFW/glfw3.h>
#include "RhiTypes.h"
#include "VkShaderTable.h"
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <chrono>
#include <functional>
#include <iostream>
#include <string>
#include <unordered_map>
#include <vector>

// glfw3.h only declares these when it saw the Vulkan header first; some files include it before this one, so say it again (identical).
extern "C" {
GLFWAPI VkResult glfwCreateWindowSurface(VkInstance instance, GLFWwindow* window, const VkAllocationCallbacks* allocator, VkSurfaceKHR* surface);
GLFWAPI GLFWvkproc glfwGetInstanceProcAddress(VkInstance instance, const char* procname);
}

namespace rhi { namespace vk {

// ---- every Vulkan function the backend calls ------------------------------------------------------------------------------
#define BS_VK_GLOBAL_FNS(X) X(vkCreateInstance) X(vkEnumerateInstanceExtensionProperties) X(vkEnumerateInstanceLayerProperties)
#define BS_VK_INSTANCE_FNS(X) \
    X(vkDestroyInstance) X(vkEnumeratePhysicalDevices) X(vkGetPhysicalDeviceProperties) X(vkGetPhysicalDeviceFeatures2) \
    X(vkGetPhysicalDeviceMemoryProperties) X(vkGetPhysicalDeviceQueueFamilyProperties) X(vkGetPhysicalDeviceFormatProperties) \
    X(vkEnumerateDeviceExtensionProperties) X(vkCreateDevice) X(vkGetDeviceProcAddr) X(vkGetPhysicalDeviceSurfaceSupportKHR) \
    X(vkGetPhysicalDeviceSurfaceCapabilitiesKHR) X(vkGetPhysicalDeviceSurfaceFormatsKHR) X(vkGetPhysicalDeviceSurfacePresentModesKHR) \
    X(vkDestroySurfaceKHR)
#define BS_VK_DEBUG_FNS(X) X(vkCreateDebugUtilsMessengerEXT) X(vkDestroyDebugUtilsMessengerEXT)
#define BS_VK_DEVICE_FNS(X) \
    X(vkDestroyDevice) X(vkGetDeviceQueue) X(vkDeviceWaitIdle) X(vkQueueSubmit2) X(vkQueuePresentKHR) X(vkCreateSwapchainKHR) \
    X(vkDestroySwapchainKHR) X(vkGetSwapchainImagesKHR) X(vkAcquireNextImageKHR) X(vkCreateImage) X(vkDestroyImage) \
    X(vkGetImageMemoryRequirements) X(vkBindImageMemory) X(vkCreateImageView) X(vkDestroyImageView) X(vkCreateBuffer) X(vkDestroyBuffer) \
    X(vkGetBufferMemoryRequirements) X(vkBindBufferMemory) X(vkAllocateMemory) X(vkFreeMemory) X(vkMapMemory) X(vkUnmapMemory) \
    X(vkCreateSampler) X(vkDestroySampler) X(vkCreateShaderModule) X(vkDestroyShaderModule) X(vkCreateDescriptorSetLayout) \
    X(vkDestroyDescriptorSetLayout) X(vkCreatePipelineLayout) X(vkDestroyPipelineLayout) X(vkCreateDescriptorPool) \
    X(vkDestroyDescriptorPool) X(vkResetDescriptorPool) X(vkAllocateDescriptorSets) X(vkUpdateDescriptorSets) \
    X(vkCreateGraphicsPipelines) X(vkDestroyPipeline) X(vkCreatePipelineCache) X(vkDestroyPipelineCache) X(vkGetPipelineCacheData) \
    X(vkCreateCommandPool) X(vkDestroyCommandPool) X(vkResetCommandPool) X(vkAllocateCommandBuffers) X(vkBeginCommandBuffer) \
    X(vkEndCommandBuffer) X(vkCreateFence) X(vkDestroyFence) X(vkWaitForFences) X(vkResetFences) X(vkCreateSemaphore) \
    X(vkDestroySemaphore) X(vkCmdBeginRendering) X(vkCmdEndRendering) X(vkCmdBindPipeline) X(vkCmdSetViewport) X(vkCmdSetScissor) \
    X(vkCmdSetBlendConstants) X(vkCmdSetDepthBias) X(vkCmdSetLineWidth) X(vkCmdBindDescriptorSets) X(vkCmdBindVertexBuffers) \
    X(vkCmdBindIndexBuffer) X(vkCmdDraw) X(vkCmdDrawIndexed) X(vkCmdPushConstants) X(vkCmdPipelineBarrier2) X(vkCmdCopyBuffer) \
    X(vkCmdCopyBufferToImage) X(vkCmdCopyImageToBuffer) X(vkCmdBlitImage) X(vkCmdClearAttachments) X(vkCmdWriteTimestamp2) \
    X(vkCreateQueryPool) X(vkDestroyQueryPool) X(vkGetQueryPoolResults) X(vkResetQueryPool) X(vkCmdFillBuffer)

#define BS_VK_DECLARE(n) inline PFN_##n n = nullptr;
BS_VK_GLOBAL_FNS(BS_VK_DECLARE) BS_VK_INSTANCE_FNS(BS_VK_DECLARE) BS_VK_DEBUG_FNS(BS_VK_DECLARE) BS_VK_DEVICE_FNS(BS_VK_DECLARE)
inline PFN_vkGetInstanceProcAddr vkGetInstanceProcAddrPtr = nullptr;

// ---- state -----------------------------------------------------------------------------------------------------------------
constexpr int kFrames = 3;                       // frames the CPU may be ahead of the card (v87: 3, so one slow frame on an old card does not stall the CPU into a visible hitch)
constexpr VkDeviceSize kRingChunk = 8u << 20;    // one block of the per-frame upload ring
constexpr VkDeviceSize kUboRange = 16384;        // the biggest uniform block any shader has (the tool checks); the Vulkan minimum is 16 KB

struct Alloc { int pool = -1, block = -1; VkDeviceMemory mem = VK_NULL_HANDLE; VkDeviceSize offset = 0, size = 0; uint8_t* mapped = nullptr; bool dedicated = false; };
struct Block { VkDeviceMemory mem = VK_NULL_HANDLE; VkDeviceSize size = 0; uint8_t* mapped = nullptr; std::vector<std::pair<VkDeviceSize, VkDeviceSize>> freeList; };
struct Pool { int type = 0; bool host = false; std::vector<Block> blocks; };
struct Buffer { VkBuffer buf = VK_NULL_HANDLE; Alloc a; VkDeviceSize size = 0; uint8_t* mapped() const { return a.mapped; } bool valid() const { return buf != VK_NULL_HANDLE; } };

struct Image {
    VkImage image = VK_NULL_HANDLE; VkImageView view = VK_NULL_HANDLE; Alloc a;
    int w = 0, h = 0, layers = 1, depthSlices = 1;
    VkFormat format = VK_FORMAT_UNDEFINED;
    int kind = 0;                 // 0 = 2D, 1 = 2D array, 2 = 3D
    bool depth = false, external = false, alive = false;
    VkImageLayout layout = VK_IMAGE_LAYOUT_UNDEFINED;
    int filter = 0, wrapU = 0, wrapV = 0, wrapW = 0;   // filter: 0 nearest, 1 linear; wrap: 0 clamp, 1 repeat
    int mips = 1;                 // mip levels (v86: the block array has a chain, sampled when anisotropic filtering is on)
    bool pendClearC = false, pendClearD = false; float clearColor[4] = {0, 0, 0, 1};   // a clear asked for while this was not being drawn to
};

struct RingChunk { Buffer buf; VkDeviceSize used = 0; VkDescriptorSet uboSet = VK_NULL_HANDLE; };
struct Frame {
    VkCommandPool pool = VK_NULL_HANDLE; VkCommandBuffer cmd = VK_NULL_HANDLE; VkFence fence = VK_NULL_HANDLE;
    VkSemaphore imageAvail = VK_NULL_HANDLE;
    std::vector<RingChunk> ring; size_t ringCur = 0;
    std::vector<VkDescriptorPool> descPools; size_t descPoolCur = 0;
    std::unordered_map<uint64_t, VkDescriptorSet> descCache;
    std::vector<std::function<void()>> dead;
    bool submitted = false;
};

struct Target { bool screen = true; unsigned image = 0; unsigned depth = 0; };   // (depth: an offscreen target may have a depth picture of its own)

struct State;
inline State& S();

struct State {
    bool active = false;        // the Vulkan backend is the one in use
    bool requested = false;     // the user (settings / env / flag) asked for it
    bool alive = false;         // device exists (false again after shutdown: destructors of late objects must not call Vulkan)
    std::string failReason;
    GLFWwindow* window = nullptr;

    VkInstance instance = VK_NULL_HANDLE; VkDebugUtilsMessengerEXT messenger = VK_NULL_HANDLE; VkSurfaceKHR surface = VK_NULL_HANDLE;
    VkPhysicalDevice phys = VK_NULL_HANDLE; VkDevice dev = VK_NULL_HANDLE; VkQueue queue = VK_NULL_HANDLE; uint32_t family = 0;
    VkPhysicalDeviceProperties props{}; VkPhysicalDeviceMemoryProperties mem{};
    bool wideLines = false; bool validation = false; bool timestamps = false;
    int aniso = 0; float anisoMax = 1.0f; bool anisoOk = false;   // v86: Settings > Video > Anisotropic Filtering (0 = off), the card's limit
    VkFormat depthFormat = VK_FORMAT_D32_SFLOAT;
    std::string vendor, renderer, version;
    VkPipelineCache pipelineCache = VK_NULL_HANDLE; std::string pipelineCachePath;

    // memory
    std::vector<Pool> pools;

    // images (index 0 is "none")
    std::vector<Image> images; std::vector<unsigned> freeImages;
    std::vector<unsigned> dirty;                     // images left in a transfer layout by an upload: back to "readable" before drawing
    std::unordered_map<uint32_t, VkSampler> samplers;
    unsigned dummy2D = 0, dummyArray = 0, dummy3D = 0;
    Buffer zeroBuffer;                               // 16 bytes (0,0,0,1): what a vertex input nobody feeds reads (OpenGL's default attribute)

    // swapchain
    VkSwapchainKHR swapchain = VK_NULL_HANDLE; VkFormat scFormat = VK_FORMAT_B8G8R8A8_UNORM; uint32_t scW = 0, scH = 0;
    std::vector<unsigned> scImages; std::vector<VkSemaphore> renderDone; unsigned depthImage = 0;
    uint32_t imageIndex = 0; bool screenOK = false; bool needRecreate = false; bool vsync = true; bool presentVsync = true;

    // frames
    Frame frames[kFrames]; int cur = 0; bool frameOpen = false; bool acquireWaited = true; uint64_t frameSerial = 1;
    VkDescriptorSetLayout uboLayout = VK_NULL_HANDLE; VkDescriptorSetLayout texLayouts[17] = {}; VkPipelineLayout pipeLayouts[17] = {};

    // recording
    bool rendering = false; bool renderingScreen = true; unsigned renderingImage = 0;
    Target target;
    bool transferPending = false; bool vertexReadHazard = false;
    std::vector<VkImageMemoryBarrier2> barriers;
    bool pendClearScreenC = false, pendClearScreenD = false; float clearScreen[4] = {0, 0, 0, 1};
    std::vector<std::function<void()>> shutdownHooks;   // the drawing half (VkDraw.h) frees its own objects through these
};
inline State& S() { static State s; return s; }

inline bool usingVulkan() { return S().active; }
inline bool alive() { return S().alive; }
inline VkCommandBuffer cmd() { return S().frames[S().cur].cmd; }
inline Frame& frame() { return S().frames[S().cur]; }
// Destruction waits for the frame that may still use the object. While a frame is open that is the current one; between frames (after
// present, before the next beginFrame) the latest submitted frame is the one before `cur`, and filing it under `cur` would run it
// as soon as the NEXT frame starts, while that frame is still in flight.
inline void later(std::function<void()> f) {
    State& s = S(); if (!s.alive) return;
    const int slot = s.frameOpen ? s.cur : (s.cur + kFrames - 1) % kFrames;
    s.frames[slot].dead.push_back(std::move(f));
}
inline void report(const std::string& s) { std::cerr << "[Vulkan] " << s << std::endl; }

// v87: BS_VK_STATS=1 prints, once a second, how the frames went: frames per second, the CPU time spent recording a frame, the time spent
// waiting for the card, the slowest frame, "hitches" (a frame over 2.5x the second's average) and the pipelines built during play
// (each one is a possible stutter). Off by default; costs nothing then.
struct Stats {
    bool on = false; double t0 = 0, frameStart = 0, waitAcc = 0, cpuAcc = 0, worst = 0, pipeMs = 0, pipeWorst = 0; int frames = 0, hitches = 0, pipes = 0;
    std::vector<double> times;
};
inline Stats& stats() { static Stats s; return s; }
inline double nowMs() { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
inline void statsFrameEnd() {
    Stats& st = stats(); if (!st.on) return;
    const double t = nowMs();
    if (st.frameStart > 0) { const double ft = t - st.frameStart; st.times.push_back(ft); st.worst = std::max(st.worst, ft); ++st.frames; }
    st.frameStart = t;
    if (st.t0 == 0) st.t0 = t;
    if (t - st.t0 >= 1000.0 && st.frames > 0) {
        double avg = 0; for (double x : st.times) avg += x; avg /= st.times.size();
        for (double x : st.times) if (x > avg * 2.5 && x > 4.0) ++st.hitches;
        std::fprintf(stderr, "[VkStats] %d fps | frame avg %.2f ms worst %.2f ms | hitches %d | cpu wait for card %.2f ms/frame | pipelines built %d (%.1f ms, worst %.1f ms)\n",
                     st.frames, avg, st.worst, st.hitches, st.waitAcc / st.frames, st.pipes, st.pipeMs, st.pipeWorst);
        st.t0 = t; st.frames = 0; st.hitches = 0; st.worst = 0; st.waitAcc = 0; st.pipes = 0; st.pipeMs = 0; st.pipeWorst = 0; st.times.clear();
    }
}

#define BS_VK_CHECK(call) do { VkResult r_ = (call); if (r_ != VK_SUCCESS) { S().failReason = std::string(#call) + " failed (" + std::to_string(int(r_)) + ")"; report(S().failReason); return false; } } while (0)

// ---- loading ---------------------------------------------------------------------------------------------------------------
inline bool loadGlobal() {
    if (vkGetInstanceProcAddrPtr) return true;
    if (!glfwVulkanSupported()) { S().failReason = "no Vulkan loader found (no driver installed?)"; return false; }
    vkGetInstanceProcAddrPtr = reinterpret_cast<PFN_vkGetInstanceProcAddr>(glfwGetInstanceProcAddress(nullptr, "vkGetInstanceProcAddr"));
    if (!vkGetInstanceProcAddrPtr) { S().failReason = "vkGetInstanceProcAddr is missing"; return false; }
#define BS_LOAD_G(n) n = reinterpret_cast<PFN_##n>(vkGetInstanceProcAddrPtr(nullptr, #n));
    BS_VK_GLOBAL_FNS(BS_LOAD_G)
#undef BS_LOAD_G
    return vkCreateInstance != nullptr;
}
inline void loadInstance(VkInstance i, bool debug) {
#define BS_LOAD_I(n) n = reinterpret_cast<PFN_##n>(vkGetInstanceProcAddrPtr(i, #n));
    BS_VK_INSTANCE_FNS(BS_LOAD_I)
    if (debug) { BS_VK_DEBUG_FNS(BS_LOAD_I) }
#undef BS_LOAD_I
}
inline void loadDevice(VkDevice d) {
#define BS_LOAD_D(n) n = reinterpret_cast<PFN_##n>(vkGetDeviceProcAddr(d, #n));
    BS_VK_DEVICE_FNS(BS_LOAD_D)
#undef BS_LOAD_D
}

// ---- memory: a small block allocator (a few big allocations, many resources inside them) -----------------------------------
// Drivers allow only ~4000 vkAllocateMemory calls, and the world has thousands of buffers, so resources share big blocks.
// Buffers and images live in separate pools so bufferImageGranularity never matters.
inline int findMemType(uint32_t bits, VkMemoryPropertyFlags need, VkMemoryPropertyFlags prefer) {
    const auto& m = S().mem;
    int best = -1;
    for (uint32_t i = 0; i < m.memoryTypeCount; ++i) {
        if (!(bits & (1u << i))) continue;
        const VkMemoryPropertyFlags f = m.memoryTypes[i].propertyFlags;
        if ((f & need) != need) continue;
        if ((f & prefer) == prefer) return int(i);
        if (best < 0) best = int(i);
    }
    return best;
}
inline int poolFor(int type, bool host) {
    auto& ps = S().pools;
    for (size_t i = 0; i < ps.size(); ++i) if (ps[i].type == type && ps[i].host == host) return int(i);
    Pool p; p.type = type; p.host = host; ps.push_back(p);
    return int(ps.size() - 1);
}
inline bool allocMem(const VkMemoryRequirements& req, VkMemoryPropertyFlags need, VkMemoryPropertyFlags prefer, bool image, Alloc& out) {
    State& s = S();
    const int type = findMemType(req.memoryTypeBits, need, prefer);
    if (type < 0) { report("no memory type for a resource"); return false; }
    const bool host = (s.mem.memoryTypes[type].propertyFlags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) != 0;
    const VkDeviceSize blockSize = host ? (32u << 20) : (128u << 20);
    // pool index: one per (type, image or buffer); encode "image" in the pool by using a second pool list slot (type + 64)
    const int pool = poolFor(type + (image ? 64 : 0), host);
    Pool& p = s.pools[pool];
    auto make = [&](VkDeviceSize size) -> int {
        VkMemoryAllocateInfo ai{ VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO };
        ai.allocationSize = size; ai.memoryTypeIndex = uint32_t(type);
        Block b; b.size = size;
        if (vkAllocateMemory(s.dev, &ai, nullptr, &b.mem) != VK_SUCCESS) return -1;
        if (host) {
            void* ptr = nullptr;
            if (vkMapMemory(s.dev, b.mem, 0, VK_WHOLE_SIZE, 0, &ptr) != VK_SUCCESS) { vkFreeMemory(s.dev, b.mem, nullptr); return -1; }
            b.mapped = static_cast<uint8_t*>(ptr);
        }
        b.freeList.push_back({ 0, size });
        p.blocks.push_back(std::move(b));
        return int(p.blocks.size() - 1);
    };
    if (req.size > blockSize / 4) {            // big resource: its own allocation
        const int bi = make(req.size);
        if (bi < 0) { report("out of device memory"); return false; }
        Block& b = p.blocks[bi];
        b.freeList.clear();
        out = Alloc{ pool, bi, b.mem, 0, req.size, b.mapped, true };
        return true;
    }
    for (int attempt = 0; attempt < 2; ++attempt) {
        for (size_t bi = 0; bi < p.blocks.size(); ++bi) {
            Block& b = p.blocks[bi];
            for (size_t fi = 0; fi < b.freeList.size(); ++fi) {
                const VkDeviceSize start = b.freeList[fi].first, len = b.freeList[fi].second;
                const VkDeviceSize al = (start + req.alignment - 1) / req.alignment * req.alignment;
                if (al + req.size > start + len) continue;
                // split the free range
                const VkDeviceSize endUsed = al + req.size, endFree = start + len;
                std::vector<std::pair<VkDeviceSize, VkDeviceSize>> repl;
                if (al > start) repl.push_back({ start, al - start });
                if (endUsed < endFree) repl.push_back({ endUsed, endFree - endUsed });
                b.freeList.erase(b.freeList.begin() + fi);
                b.freeList.insert(b.freeList.begin() + fi, repl.begin(), repl.end());
                out = Alloc{ pool, int(bi), b.mem, al, req.size, b.mapped ? b.mapped + al : nullptr, false };
                return true;
            }
        }
        if (attempt == 0 && make(blockSize) < 0) { report("out of device memory"); return false; }
    }
    return false;
}
inline void freeMemNow(Alloc& a) {
    State& s = S();
    if (a.pool < 0 || !s.alive) { a = Alloc{}; return; }
    Pool& p = s.pools[a.pool]; Block& b = p.blocks[a.block];
    if (a.dedicated) {
        vkFreeMemory(s.dev, b.mem, nullptr); b.mem = VK_NULL_HANDLE; b.size = 0; b.mapped = nullptr;
        a = Alloc{}; return;
    }
    auto& fl = b.freeList;
    auto it = std::lower_bound(fl.begin(), fl.end(), std::make_pair(a.offset, VkDeviceSize(0)));
    it = fl.insert(it, { a.offset, a.size });
    // coalesce with the next and previous free range
    if (it + 1 != fl.end() && it->first + it->second == (it + 1)->first) { it->second += (it + 1)->second; fl.erase(it + 1); }
    if (it != fl.begin() && (it - 1)->first + (it - 1)->second == it->first) { (it - 1)->second += it->second; fl.erase(it); }
    a = Alloc{};
}

// ---- buffers ---------------------------------------------------------------------------------------------------------------
inline bool createBuffer(VkDeviceSize size, VkBufferUsageFlags usage, bool host, Buffer& out) {
    State& s = S();
    VkBufferCreateInfo bi{ VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO };
    bi.size = std::max<VkDeviceSize>(size, 16); bi.usage = usage; bi.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    VkBuffer b = VK_NULL_HANDLE;
    if (vkCreateBuffer(s.dev, &bi, nullptr, &b) != VK_SUCCESS) return false;
    VkMemoryRequirements req; vkGetBufferMemoryRequirements(s.dev, b, &req);
    Alloc a;
    const bool ok = host ? allocMem(req, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, 0, false, a)
                         : allocMem(req, 0, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, false, a);
    if (!ok) { vkDestroyBuffer(s.dev, b, nullptr); return false; }
    if (vkBindBufferMemory(s.dev, b, a.mem, a.offset) != VK_SUCCESS) { vkDestroyBuffer(s.dev, b, nullptr); freeMemNow(a); return false; }
    out.buf = b; out.a = a; out.size = size;
    return true;
}
inline void destroyBufferNow(Buffer& b) {
    if (!S().alive) { b = Buffer{}; return; }
    if (b.buf) vkDestroyBuffer(S().dev, b.buf, nullptr);
    freeMemNow(b.a); b = Buffer{};
}
// Frees once the card is done with this frame's work
inline void destroyBufferLater(Buffer& b) {
    if (!b.buf || !S().alive) { b = Buffer{}; return; }
    Buffer copy = b; b = Buffer{};
    later([copy]() mutable { destroyBufferNow(copy); });
}

// ---- the upload ring: staging data, per-frame vertex data and uniform blocks all come from here --------------------------
struct RingAlloc { VkBuffer buf = VK_NULL_HANDLE; VkDeviceSize offset = 0; uint8_t* ptr = nullptr; VkDescriptorSet set = VK_NULL_HANDLE; };
inline VkDescriptorSet makeUboSet(RingChunk& c);
inline RingAlloc ringAlloc(VkDeviceSize size, VkDeviceSize align, bool ubo = false) {
    State& s = S(); Frame& f = frame();
    align = std::max<VkDeviceSize>(align, 4);
    for (;;) {
        if (f.ringCur < f.ring.size()) {
            RingChunk& c = f.ring[f.ringCur];
            const VkDeviceSize off = (c.used + align - 1) / align * align;
            const VkDeviceSize need = ubo ? std::max(size, kUboRange) : size;
            if (off + need <= c.buf.size) {
                c.used = off + size;
                RingAlloc r; r.buf = c.buf.buf; r.offset = off; r.ptr = c.buf.mapped() + off;
                if (ubo) r.set = makeUboSet(c);
                return r;
            }
            if (c.used == 0 && c.buf.size < size) {           // an unused, too-small chunk: replace it with a big enough one
                destroyBufferNow(c.buf); f.ring.erase(f.ring.begin() + f.ringCur);
            } else { ++f.ringCur; continue; }
        }
        RingChunk c;
        const VkDeviceSize want = std::max<VkDeviceSize>(kRingChunk, size + kUboRange);
        if (!createBuffer(want, VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, true, c.buf)) {
            report("cannot allocate upload memory"); return RingAlloc{};
        }
        f.ring.push_back(c);
        f.ringCur = f.ring.size() - 1;
        (void)s;
    }
}
inline VkDescriptorSet makeUboSet(RingChunk& c) {
    if (c.uboSet) return c.uboSet;
    State& s = S();
    // the sets live in a persistent pool made on first use (never reset: one set per chunk)
    static VkDescriptorPool pool = VK_NULL_HANDLE; static uint32_t left = 0;
    if (!pool || !left) {
        VkDescriptorPoolSize ps{ VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 64 };
        VkDescriptorPoolCreateInfo pi{ VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO };
        pi.maxSets = 64; pi.poolSizeCount = 1; pi.pPoolSizes = &ps;
        if (vkCreateDescriptorPool(s.dev, &pi, nullptr, &pool) != VK_SUCCESS) return VK_NULL_HANDLE;
        left = 64;
    }
    VkDescriptorSetAllocateInfo ai{ VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO };
    ai.descriptorPool = pool; ai.descriptorSetCount = 1; ai.pSetLayouts = &s.uboLayout;
    if (vkAllocateDescriptorSets(s.dev, &ai, &c.uboSet) != VK_SUCCESS) return VK_NULL_HANDLE;
    --left;
    VkDescriptorBufferInfo bi{ c.buf.buf, 0, kUboRange };
    VkWriteDescriptorSet w{ VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET };
    w.dstSet = c.uboSet; w.dstBinding = 0; w.descriptorCount = 1; w.descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC; w.pBufferInfo = &bi;
    vkUpdateDescriptorSets(s.dev, 1, &w, 0, nullptr);
    return c.uboSet;
}

// ---- images and barriers ---------------------------------------------------------------------------------------------------
inline VkImageAspectFlags aspectOf(const Image& i) { return i.depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT; }
inline VkImageLayout sampledLayout(const Image& i) { return i.depth ? VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL; }
inline void layoutScope(VkImageLayout l, VkPipelineStageFlags2& stage, VkAccessFlags2& access) {
    switch (l) {
        case VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL: case VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL:
            stage = VK_PIPELINE_STAGE_2_VERTEX_SHADER_BIT | VK_PIPELINE_STAGE_2_FRAGMENT_SHADER_BIT; access = VK_ACCESS_2_SHADER_SAMPLED_READ_BIT; break;
        case VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL:
            stage = VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT; access = VK_ACCESS_2_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_2_COLOR_ATTACHMENT_WRITE_BIT; break;
        case VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL:
            stage = VK_PIPELINE_STAGE_2_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_2_LATE_FRAGMENT_TESTS_BIT;
            access = VK_ACCESS_2_DEPTH_STENCIL_ATTACHMENT_READ_BIT | VK_ACCESS_2_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT; break;
        case VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL: stage = VK_PIPELINE_STAGE_2_TRANSFER_BIT; access = VK_ACCESS_2_TRANSFER_READ_BIT; break;
        case VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL: stage = VK_PIPELINE_STAGE_2_TRANSFER_BIT; access = VK_ACCESS_2_TRANSFER_WRITE_BIT; break;
        default: stage = VK_PIPELINE_STAGE_2_NONE; access = 0; break;   // UNDEFINED, PRESENT_SRC
    }
}
inline void flushBarriers() {
    State& s = S();
    if (s.barriers.empty() && !s.transferPending) return;
    VkMemoryBarrier2 mb{ VK_STRUCTURE_TYPE_MEMORY_BARRIER_2 };
    VkDependencyInfo di{ VK_STRUCTURE_TYPE_DEPENDENCY_INFO };
    if (s.transferPending) {   // staged copies into vertex/index buffers: make them visible to the vertex fetch
        mb.srcStageMask = VK_PIPELINE_STAGE_2_TRANSFER_BIT; mb.srcAccessMask = VK_ACCESS_2_TRANSFER_WRITE_BIT;
        mb.dstStageMask = VK_PIPELINE_STAGE_2_VERTEX_INPUT_BIT; mb.dstAccessMask = VK_ACCESS_2_VERTEX_ATTRIBUTE_READ_BIT | VK_ACCESS_2_INDEX_READ_BIT;
        di.memoryBarrierCount = 1; di.pMemoryBarriers = &mb;
        s.transferPending = false;
    }
    di.imageMemoryBarrierCount = uint32_t(s.barriers.size()); di.pImageMemoryBarriers = s.barriers.data();
    vkCmdPipelineBarrier2(cmd(), &di);
    s.barriers.clear();
}
// Moves an image to `layout` (queued; flushBarriers() sends it). Never inside a render pass.
inline void toLayout(unsigned idx, VkImageLayout layout) {
    State& s = S(); Image& im = s.images[idx];
    if (im.layout == layout) return;
    VkImageMemoryBarrier2 b{ VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2 };
    layoutScope(im.layout, b.srcStageMask, b.srcAccessMask);
    layoutScope(layout, b.dstStageMask, b.dstAccessMask);
    if (im.layout == VK_IMAGE_LAYOUT_UNDEFINED) { b.srcStageMask = VK_PIPELINE_STAGE_2_NONE; b.srcAccessMask = 0; }
    b.oldLayout = im.layout; b.newLayout = layout;
    b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    b.image = im.image;
    b.subresourceRange = { aspectOf(im), 0, uint32_t(im.mips), 0, uint32_t(im.layers) };
    S().barriers.push_back(b);
    im.layout = layout;
}
inline void endRendering() {
    State& s = S();
    if (!s.rendering) return;
    vkCmdEndRendering(cmd());
    s.rendering = false;
    if (!s.renderingScreen && s.renderingImage && s.images[s.renderingImage].alive) {
        toLayout(s.renderingImage, sampledLayout(s.images[s.renderingImage]));   // a picture drawn into is next read as a texture
        flushBarriers();
    }
}
inline void beginFrame();
// Called before anything that must not happen inside a render pass (copies, uploads, barriers)
inline bool ensureOutside() {
    if (!S().frameOpen) beginFrame();
    endRendering();
    return S().alive;
}
// Gives every image an upload left in a transfer layout back to the layout shaders read it in
inline void flushDirty() {
    State& s = S();
    for (unsigned idx : s.dirty) {
        if (idx < s.images.size() && s.images[idx].alive && s.images[idx].layout != sampledLayout(s.images[idx])) toLayout(idx, sampledLayout(s.images[idx]));
    }
    s.dirty.clear();
}

inline unsigned newImageSlot() {
    State& s = S();
    if (!s.freeImages.empty()) { unsigned i = s.freeImages.back(); s.freeImages.pop_back(); return i; }
    if (s.images.empty()) s.images.emplace_back();   // slot 0 = none
    s.images.emplace_back();
    return unsigned(s.images.size() - 1);
}
inline VkFormat formatFor(Format f) {
    if (f == Format::Depth24) return S().depthFormat;
    return f == Format::RGBA16F ? VK_FORMAT_R16G16B16A16_SFLOAT : VK_FORMAT_R8G8B8A8_UNORM;
}
// kind 0 = 2D (layers=1), 1 = 2D array (layers), 2 = 3D (depthSlices)
inline unsigned createImage(int kind, int w, int h, int layersOrDepth, VkFormat fmt, bool depth, int attach /*0 none, 1 colour target, 2 depth target*/, unsigned reuse = 0, int mips = 1) {
    State& s = S();
    if (!s.alive) return 0;
    const unsigned idx = reuse ? reuse : newImageSlot();
    if (reuse && reuse < s.images.size() && s.images[reuse].alive && !s.images[reuse].external) {   // replacing a picture: the old one goes once the card is done with it
        Image old = s.images[reuse];
        later([old]() mutable { vkDestroyImageView(S().dev, old.view, nullptr); vkDestroyImage(S().dev, old.image, nullptr); freeMemNow(old.a); });
        s.images[reuse].alive = false;
    }
    Image n;
    n.w = w; n.h = h; n.kind = kind; n.format = fmt; n.depth = depth; n.mips = mips < 1 ? 1 : mips;
    n.layers = kind == 1 ? layersOrDepth : 1; n.depthSlices = kind == 2 ? layersOrDepth : 1;
    VkImageCreateInfo ci{ VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO };
    ci.imageType = kind == 2 ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D;
    ci.format = fmt; ci.extent = { uint32_t(w), uint32_t(h), uint32_t(n.depthSlices) };
    ci.mipLevels = uint32_t(n.mips); ci.arrayLayers = uint32_t(n.layers); ci.samples = VK_SAMPLE_COUNT_1_BIT; ci.tiling = VK_IMAGE_TILING_OPTIMAL;
    ci.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | (attach == 1 ? VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : 0) | ((attach == 2 || depth) ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : 0);   // (a depth picture that is only sampled still uses the read-only depth layout, which needs this usage)
    ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE; ci.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    if (vkCreateImage(s.dev, &ci, nullptr, &n.image) != VK_SUCCESS) { report("vkCreateImage failed"); if (!reuse) s.freeImages.push_back(idx); return 0; }
    VkMemoryRequirements req; vkGetImageMemoryRequirements(s.dev, n.image, &req);
    if (!allocMem(req, 0, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, true, n.a) || vkBindImageMemory(s.dev, n.image, n.a.mem, n.a.offset) != VK_SUCCESS) {
        vkDestroyImage(s.dev, n.image, nullptr); freeMemNow(n.a); if (!reuse) s.freeImages.push_back(idx); return 0;
    }
    VkImageViewCreateInfo vi{ VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO };
    vi.image = n.image; vi.viewType = kind == 2 ? VK_IMAGE_VIEW_TYPE_3D : (kind == 1 ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : VK_IMAGE_VIEW_TYPE_2D);
    vi.format = fmt; vi.subresourceRange = { VkImageAspectFlags(depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT), 0, uint32_t(n.mips), 0, uint32_t(n.layers) };
    if (vkCreateImageView(s.dev, &vi, nullptr, &n.view) != VK_SUCCESS) { vkDestroyImage(s.dev, n.image, nullptr); freeMemNow(n.a); if (!reuse) s.freeImages.push_back(idx); return 0; }
    n.alive = true;
    if (reuse) { n.filter = s.images[idx].filter; n.wrapU = s.images[idx].wrapU; n.wrapV = s.images[idx].wrapV; n.wrapW = s.images[idx].wrapW; }
    s.images[idx] = n;
    s.dirty.push_back(idx);   // (it starts UNDEFINED; before it is read it is made readable)
    return idx;
}
inline void imageRelease(unsigned& idx) {
    State& s = S();
    if (!idx) return;
    if (!s.alive || idx >= s.images.size() || !s.images[idx].alive) { idx = 0; return; }
    Image im = s.images[idx];
    s.images[idx] = Image{};
    if (s.target.image == idx) s.target = Target{};
    if (s.renderingImage == idx) { s.rendering = false; }   // (cannot happen in normal use: a target is released only after it is unbound)
    later([im]() mutable {
        if (!im.external) {
            vkDestroyImageView(S().dev, im.view, nullptr); vkDestroyImage(S().dev, im.image, nullptr); freeMemNow(im.a);
        }
    });
    s.freeImages.push_back(idx);
    idx = 0;
}
inline void setImageSampling(unsigned idx, int filter, int wrapU, int wrapV, int wrapW) {
    if (!idx) return;
    Image& im = S().images[idx]; im.filter = filter; im.wrapU = wrapU; im.wrapV = wrapV; im.wrapW = wrapW;
}
inline VkSampler samplerFor(const Image& im) {
    State& s = S();
    const bool mipped = im.mips > 1 && s.aniso > 0;   // v86: a picture with a mip chain is sampled with it (and anisotropically) when the setting is on
    const uint32_t key = uint32_t(im.filter) | uint32_t(im.wrapU) << 1 | uint32_t(im.wrapV) << 2 | uint32_t(im.wrapW) << 3 | (mipped ? (1u << 4 | uint32_t(s.aniso) << 5) : 0u);
    auto it = s.samplers.find(key);
    if (it != s.samplers.end()) return it->second;
    VkSamplerCreateInfo si{ VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO };
    si.magFilter = si.minFilter = im.filter ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
    si.mipmapMode = mipped ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST;
    if (mipped) {
        si.minFilter = VK_FILTER_LINEAR;   // (magnified stays as the picture says: blocks keep their hard pixels)
        if (s.anisoOk) { si.anisotropyEnable = VK_TRUE; si.maxAnisotropy = float(s.aniso) < s.anisoMax ? float(s.aniso) : s.anisoMax; }
    }
    si.addressModeU = im.wrapU ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    si.addressModeV = im.wrapV ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    si.addressModeW = im.wrapW ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    si.maxLod = mipped ? VK_LOD_CLAMP_NONE : 0.25f; si.borderColor = VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK;
    VkSampler smp = VK_NULL_HANDLE;
    vkCreateSampler(s.dev, &si, nullptr, &smp);
    s.samplers[key] = smp;
    return smp;
}

// Settings > Video > Anisotropic Filtering: 0 = off, else 2 / 4 / 8 / 16 (what the card allows). Samplers are made again with it.
inline void setAnisotropy(int level) {
    State& s = S();
    if (level == s.aniso) return;
    s.aniso = level < 0 ? 0 : level;
    if (!s.alive) return;
    std::unordered_map<uint32_t, VkSampler> old; old.swap(s.samplers);
    later([old]() { for (auto& kv : old) vkDestroySampler(S().dev, kv.second, nullptr); });
}

// Copies tightly described bytes into an image box (staged through the ring). The image is left in TRANSFER_DST until next drawn with.
inline bool uploadImageBox(unsigned idx, int x, int y, int z, int layer, int w, int h, int d, const void* data, size_t spanBytes, int rowLengthPx, int imageHeightPx, int mip = 0) {
    State& s = S();
    if (!idx || !data || !ensureOutside() || !s.images[idx].alive) return false;
    RingAlloc r = ringAlloc(spanBytes, 16);
    if (!r.buf) return false;
    std::memcpy(r.ptr, data, spanBytes);
    toLayout(idx, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    flushBarriers();
    Image& im = s.images[idx];
    VkBufferImageCopy c{};
    c.bufferOffset = r.offset; c.bufferRowLength = uint32_t(rowLengthPx); c.bufferImageHeight = uint32_t(imageHeightPx);
    c.imageSubresource = { aspectOf(im), uint32_t(mip), uint32_t(layer), 1 };
    c.imageOffset = { x, y, z }; c.imageExtent = { uint32_t(w), uint32_t(h), uint32_t(d) };
    vkCmdCopyBufferToImage(cmd(), r.buf, im.image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &c);
    s.dirty.push_back(idx);
    return true;
}


// ---- instance, card, device --------------------------------------------------------------------------------------------------
inline VKAPI_ATTR VkBool32 VKAPI_CALL debugCallback(VkDebugUtilsMessageSeverityFlagBitsEXT sev, VkDebugUtilsMessageTypeFlagsEXT, const VkDebugUtilsMessengerCallbackDataEXT* d, void*) {
    if (sev >= VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT) std::cerr << "[VkValidation] " << d->pMessage << std::endl;
    return VK_FALSE;
}
inline std::string vendorName(uint32_t id) {
    switch (id) {
        case 0x10DE: return "NVIDIA Corporation"; case 0x1002: case 0x1022: return "AMD"; case 0x8086: return "Intel";
        case 0x13B5: return "ARM"; case 0x5143: return "Qualcomm"; case 0x106B: return "Apple"; case 0x10005: return "Mesa";
        case 0x1010: return "Imagination"; default: { char b[32]; std::snprintf(b, sizeof(b), "vendor 0x%04X", id); return b; }
    }
}
inline bool createInstance() {
    State& s = S();
    const char* v = std::getenv("BS_VK_VALIDATION");
    bool wantVal = v && *v && *v != '0';
    std::vector<const char*> layers, exts;
    uint32_t n = 0;
    if (wantVal) {
        vkEnumerateInstanceLayerProperties(&n, nullptr);
        std::vector<VkLayerProperties> lp(n); vkEnumerateInstanceLayerProperties(&n, lp.data());
        bool have = false; for (auto& l : lp) if (!std::strcmp(l.layerName, "VK_LAYER_KHRONOS_validation")) have = true;
        if (have) layers.push_back("VK_LAYER_KHRONOS_validation"); else { report("BS_VK_VALIDATION set but the validation layer is not installed"); wantVal = false; }
    }
    uint32_t gn = 0; const char** ge = glfwGetRequiredInstanceExtensions(&gn);
    if (!ge || !gn) { s.failReason = "GLFW reports no Vulkan surface support on this system"; return false; }
    for (uint32_t i = 0; i < gn; ++i) exts.push_back(ge[i]);
    if (wantVal) {
        vkEnumerateInstanceExtensionProperties(nullptr, &n, nullptr);
        std::vector<VkExtensionProperties> ep(n); vkEnumerateInstanceExtensionProperties(nullptr, &n, ep.data());
        bool have = false; for (auto& e : ep) if (!std::strcmp(e.extensionName, VK_EXT_DEBUG_UTILS_EXTENSION_NAME)) have = true;
        if (have) exts.push_back(VK_EXT_DEBUG_UTILS_EXTENSION_NAME); else wantVal = false;
    }
    VkApplicationInfo ai{ VK_STRUCTURE_TYPE_APPLICATION_INFO };
    ai.pApplicationName = "BlockSmith"; ai.pEngineName = "BlockSmith"; ai.apiVersion = VK_API_VERSION_1_3;
    VkInstanceCreateInfo ci{ VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO };
    ci.pApplicationInfo = &ai; ci.enabledLayerCount = uint32_t(layers.size()); ci.ppEnabledLayerNames = layers.data();
    ci.enabledExtensionCount = uint32_t(exts.size()); ci.ppEnabledExtensionNames = exts.data();
    VkResult r = vkCreateInstance(&ci, nullptr, &s.instance);
    if (r != VK_SUCCESS) { s.failReason = "vkCreateInstance failed (" + std::to_string(int(r)) + ")"; return false; }
    loadInstance(s.instance, wantVal);
    s.validation = wantVal;
    if (wantVal && vkCreateDebugUtilsMessengerEXT) {
        VkDebugUtilsMessengerCreateInfoEXT mi{ VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT };
        mi.messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT;
        mi.messageType = VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT;
        mi.pfnUserCallback = debugCallback;
        vkCreateDebugUtilsMessengerEXT(s.instance, &mi, nullptr, &s.messenger);
        report("validation layer on");
    }
    return true;
}
inline bool formatOk(VkFormat f, VkFormatFeatureFlags need) {
    VkFormatProperties p; vkGetPhysicalDeviceFormatProperties(S().phys, f, &p);
    return (p.optimalTilingFeatures & need) == need;
}
inline bool pickDevice() {
    State& s = S();
    uint32_t n = 0; vkEnumeratePhysicalDevices(s.instance, &n, nullptr);
    if (!n) { s.failReason = "no Vulkan device"; return false; }
    std::vector<VkPhysicalDevice> devs(n); vkEnumeratePhysicalDevices(s.instance, &n, devs.data());
    const char* want = std::getenv("BS_VK_DEVICE");
    int bestScore = -1; VkPhysicalDevice best = VK_NULL_HANDLE; uint32_t bestFam = 0;
    for (uint32_t i = 0; i < n; ++i) {
        VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(devs[i], &p);
        if (p.apiVersion < VK_API_VERSION_1_3) { report(std::string(p.deviceName) + ": Vulkan 1.3 needed (this card offers older)"); continue; }
        uint32_t en = 0; vkEnumerateDeviceExtensionProperties(devs[i], nullptr, &en, nullptr);
        std::vector<VkExtensionProperties> ex(en); vkEnumerateDeviceExtensionProperties(devs[i], nullptr, &en, ex.data());
        bool swap = false; for (auto& e : ex) if (!std::strcmp(e.extensionName, VK_KHR_SWAPCHAIN_EXTENSION_NAME)) swap = true;
        if (!swap) continue;
        VkPhysicalDeviceVulkan13Features f13{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES };
        VkPhysicalDeviceFeatures2 f2{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2 }; f2.pNext = &f13;
        vkGetPhysicalDeviceFeatures2(devs[i], &f2);
        if (!f13.dynamicRendering || !f13.synchronization2 || !f2.features.shaderClipDistance) { report(std::string(p.deviceName) + ": missing dynamic rendering / synchronization2 / clip distance"); continue; }
        uint32_t qn = 0; vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qn, nullptr);
        std::vector<VkQueueFamilyProperties> qf(qn); vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qn, qf.data());
        int fam = -1;
        for (uint32_t q = 0; q < qn && fam < 0; ++q) {
            VkBool32 pres = VK_FALSE; vkGetPhysicalDeviceSurfaceSupportKHR(devs[i], q, s.surface, &pres);
            if ((qf[q].queueFlags & VK_QUEUE_GRAPHICS_BIT) && pres) fam = int(q);
        }
        if (fam < 0) continue;
        int score = p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 1000 : p.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 500
                  : p.deviceType == VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU ? 100 : 10;
        if (want && *want && (std::string(p.deviceName).find(want) != std::string::npos || std::to_string(i) == want)) score += 100000;
        if (score > bestScore) { bestScore = score; best = devs[i]; bestFam = uint32_t(fam); }
    }
    if (!best) { s.failReason = "no card with Vulkan 1.3 + dynamic rendering + synchronization2 that can show this window"; return false; }
    s.phys = best; s.family = bestFam;
    vkGetPhysicalDeviceProperties(best, &s.props);
    vkGetPhysicalDeviceMemoryProperties(best, &s.mem);
    return true;
}
inline bool createDevice() {
    State& s = S();
    VkPhysicalDeviceVulkan12Features f12{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES };
    VkPhysicalDeviceVulkan13Features f13{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES }; f13.pNext = &f12;
    VkPhysicalDeviceFeatures2 have{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2 }; have.pNext = &f13;
    vkGetPhysicalDeviceFeatures2(s.phys, &have);
    VkPhysicalDeviceVulkan12Features e12{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES };
    e12.hostQueryReset = f12.hostQueryReset;
    VkPhysicalDeviceVulkan13Features e13{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES }; e13.pNext = &e12;
    e13.dynamicRendering = VK_TRUE; e13.synchronization2 = VK_TRUE;
    VkPhysicalDeviceFeatures2 en{ VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2 }; en.pNext = &e13;
    en.features.shaderClipDistance = VK_TRUE;
    en.features.wideLines = have.features.wideLines;
    s.wideLines = have.features.wideLines == VK_TRUE;
    en.features.samplerAnisotropy = have.features.samplerAnisotropy;   // v86: anisotropic filtering, when the card has it
    s.anisoOk = have.features.samplerAnisotropy == VK_TRUE;
    s.anisoMax = s.props.limits.maxSamplerAnisotropy;
    float prio = 1.0f;
    VkDeviceQueueCreateInfo qi{ VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO };
    qi.queueFamilyIndex = s.family; qi.queueCount = 1; qi.pQueuePriorities = &prio;
    const char* exts[] = { VK_KHR_SWAPCHAIN_EXTENSION_NAME };
    VkDeviceCreateInfo di{ VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO };
    di.pNext = &en; di.queueCreateInfoCount = 1; di.pQueueCreateInfos = &qi; di.enabledExtensionCount = 1; di.ppEnabledExtensionNames = exts;
    BS_VK_CHECK(vkCreateDevice(s.phys, &di, nullptr, &s.dev));
    vkGetDeviceProcAddr = reinterpret_cast<PFN_vkGetDeviceProcAddr>(vkGetInstanceProcAddrPtr(s.instance, "vkGetDeviceProcAddr"));
    loadDevice(s.dev);
    {   // every function the backend calls must exist: a missing one would otherwise crash later, at the first call
        std::string missing;
#define BS_CHECK_D(n) if (!n) missing += std::string(missing.empty() ? "" : ", ") + #n;
        BS_VK_DEVICE_FNS(BS_CHECK_D)
#undef BS_CHECK_D
        if (!missing.empty()) { s.failReason = "the driver does not provide: " + missing; report(s.failReason); return false; }
    }
    vkGetDeviceQueue(s.dev, s.family, 0, &s.queue);
    uint32_t qn = 0; vkGetPhysicalDeviceQueueFamilyProperties(s.phys, &qn, nullptr);
    std::vector<VkQueueFamilyProperties> qf(qn); vkGetPhysicalDeviceQueueFamilyProperties(s.phys, &qn, qf.data());
    s.timestamps = f12.hostQueryReset && qf[s.family].timestampValidBits > 0 && s.props.limits.timestampPeriod > 0;
    // depth format
    const VkFormatFeatureFlags need = VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | VK_FORMAT_FEATURE_BLIT_SRC_BIT | VK_FORMAT_FEATURE_BLIT_DST_BIT | VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | VK_FORMAT_FEATURE_TRANSFER_DST_BIT;
    s.depthFormat = VK_FORMAT_UNDEFINED;
    for (VkFormat f : { VK_FORMAT_D32_SFLOAT, VK_FORMAT_X8_D24_UNORM_PACK32 }) if (formatOk(f, need)) { s.depthFormat = f; break; }
    if (s.depthFormat == VK_FORMAT_UNDEFINED) { s.failReason = "no usable depth format"; return false; }
    char ver[160];
    std::snprintf(ver, sizeof(ver), "Vulkan %u.%u.%u (driver %u.%u.%u)", VK_API_VERSION_MAJOR(s.props.apiVersion), VK_API_VERSION_MINOR(s.props.apiVersion), VK_API_VERSION_PATCH(s.props.apiVersion),
                  (s.props.driverVersion >> 22) & 0x3ff, (s.props.driverVersion >> 12) & 0x3ff, s.props.driverVersion & 0xfff);
    s.vendor = vendorName(s.props.vendorID); s.renderer = s.props.deviceName; s.version = ver;
    return true;
}

// ---- the swapchain ---------------------------------------------------------------------------------------------------------
inline void destroySwapchainImages() {
    State& s = S();
    for (unsigned idx : s.scImages) {
        if (idx && idx < s.images.size() && s.images[idx].alive) {
            vkDestroyImageView(s.dev, s.images[idx].view, nullptr);
            s.images[idx] = Image{}; s.freeImages.push_back(idx);
        }
    }
    s.scImages.clear();
    for (VkSemaphore sem : s.renderDone) vkDestroySemaphore(s.dev, sem, nullptr);
    s.renderDone.clear();
    if (s.depthImage) {
        Image im = s.images[s.depthImage]; s.images[s.depthImage] = Image{}; s.freeImages.push_back(s.depthImage); s.depthImage = 0;
        vkDestroyImageView(s.dev, im.view, nullptr); vkDestroyImage(s.dev, im.image, nullptr); freeMemNow(im.a);
    }
}
inline bool createSwapchain() {
    State& s = S();
    VkSurfaceCapabilitiesKHR caps; BS_VK_CHECK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(s.phys, s.surface, &caps));
    int fw = 0, fh = 0; glfwGetFramebufferSize(s.window, &fw, &fh);
    VkExtent2D ext = caps.currentExtent;
    if (ext.width == 0xFFFFFFFFu) ext = { uint32_t(std::max(fw, 0)), uint32_t(std::max(fh, 0)) };
    ext.width = std::min(std::max(ext.width, caps.minImageExtent.width), caps.maxImageExtent.width);
    ext.height = std::min(std::max(ext.height, caps.minImageExtent.height), caps.maxImageExtent.height);
    if (fw <= 0 || fh <= 0 || ext.width == 0 || ext.height == 0) {   // minimised: nothing to draw into until it comes back
        vkDeviceWaitIdle(s.dev); destroySwapchainImages();
        if (s.swapchain) { vkDestroySwapchainKHR(s.dev, s.swapchain, nullptr); s.swapchain = VK_NULL_HANDLE; }
        s.scW = s.scH = 0; s.screenOK = false; s.needRecreate = false; return true;
    }
    uint32_t fn = 0; vkGetPhysicalDeviceSurfaceFormatsKHR(s.phys, s.surface, &fn, nullptr);
    std::vector<VkSurfaceFormatKHR> fm(fn); vkGetPhysicalDeviceSurfaceFormatsKHR(s.phys, s.surface, &fn, fm.data());
    VkSurfaceFormatKHR chosen = fm.empty() ? VkSurfaceFormatKHR{ VK_FORMAT_B8G8R8A8_UNORM, VK_COLOR_SPACE_SRGB_NONLINEAR_KHR } : fm[0];
    for (auto& f : fm) if (f.format == VK_FORMAT_B8G8R8A8_UNORM && f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) { chosen = f; break; }
    if (chosen.format != VK_FORMAT_B8G8R8A8_UNORM)
        for (auto& f : fm) if (f.format == VK_FORMAT_R8G8B8A8_UNORM && f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) { chosen = f; break; }
    uint32_t pn = 0; vkGetPhysicalDeviceSurfacePresentModesKHR(s.phys, s.surface, &pn, nullptr);
    std::vector<VkPresentModeKHR> pm(pn); vkGetPhysicalDeviceSurfacePresentModesKHR(s.phys, s.surface, &pn, pm.data());
    auto has = [&](VkPresentModeKHR m) { return std::find(pm.begin(), pm.end(), m) != pm.end(); };
    VkPresentModeKHR mode = VK_PRESENT_MODE_FIFO_KHR;                    // vsync: always available
    if (!s.vsync) { if (has(VK_PRESENT_MODE_IMMEDIATE_KHR)) mode = VK_PRESENT_MODE_IMMEDIATE_KHR; else if (has(VK_PRESENT_MODE_MAILBOX_KHR)) mode = VK_PRESENT_MODE_MAILBOX_KHR; }
    uint32_t count = std::max(caps.minImageCount + 1, 3u);
    if (caps.maxImageCount) count = std::min(count, caps.maxImageCount);
    VkSwapchainCreateInfoKHR ci{ VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR };
    ci.surface = s.surface; ci.minImageCount = count; ci.imageFormat = chosen.format; ci.imageColorSpace = chosen.colorSpace; ci.imageExtent = ext;
    ci.imageArrayLayers = 1; ci.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    ci.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE; ci.preTransform = caps.currentTransform; ci.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    ci.presentMode = mode; ci.clipped = VK_TRUE; ci.oldSwapchain = s.swapchain;
    vkDeviceWaitIdle(s.dev);
    destroySwapchainImages();
    VkSwapchainKHR sc = VK_NULL_HANDLE;
    VkResult r = vkCreateSwapchainKHR(s.dev, &ci, nullptr, &sc);
    if (s.swapchain) vkDestroySwapchainKHR(s.dev, s.swapchain, nullptr);
    s.swapchain = VK_NULL_HANDLE;
    if (r != VK_SUCCESS) { s.failReason = "vkCreateSwapchainKHR failed (" + std::to_string(int(r)) + ")"; report(s.failReason); return false; }
    s.swapchain = sc; s.scFormat = chosen.format; s.scW = ext.width; s.scH = ext.height; s.presentVsync = s.vsync;
    uint32_t in = 0; vkGetSwapchainImagesKHR(s.dev, sc, &in, nullptr);
    std::vector<VkImage> imgs(in); vkGetSwapchainImagesKHR(s.dev, sc, &in, imgs.data());
    for (VkImage vi : imgs) {
        const unsigned idx = newImageSlot();
        Image im; im.image = vi; im.w = int(ext.width); im.h = int(ext.height); im.format = chosen.format; im.external = true; im.alive = true;
        VkImageViewCreateInfo vc{ VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO };
        vc.image = vi; vc.viewType = VK_IMAGE_VIEW_TYPE_2D; vc.format = chosen.format; vc.subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
        if (vkCreateImageView(s.dev, &vc, nullptr, &im.view) != VK_SUCCESS) return false;
        s.images[idx] = im; s.scImages.push_back(idx);
        VkSemaphoreCreateInfo sc2{ VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
        VkSemaphore sem; BS_VK_CHECK(vkCreateSemaphore(s.dev, &sc2, nullptr, &sem));
        s.renderDone.push_back(sem);
    }
    s.depthImage = createImage(0, int(ext.width), int(ext.height), 1, s.depthFormat, true, 2);
    if (!s.depthImage) { s.failReason = "cannot create the depth buffer"; return false; }
    s.needRecreate = false; s.screenOK = true;
    return true;
}

// ---- frames ------------------------------------------------------------------------------------------------------------------
inline bool createFrames() {
    State& s = S();
    for (int i = 0; i < kFrames; ++i) {
        Frame& f = s.frames[i];
        VkCommandPoolCreateInfo pi{ VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO }; pi.queueFamilyIndex = s.family;
        BS_VK_CHECK(vkCreateCommandPool(s.dev, &pi, nullptr, &f.pool));
        VkCommandBufferAllocateInfo ai{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO };
        ai.commandPool = f.pool; ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY; ai.commandBufferCount = 1;
        BS_VK_CHECK(vkAllocateCommandBuffers(s.dev, &ai, &f.cmd));
        VkFenceCreateInfo fi{ VK_STRUCTURE_TYPE_FENCE_CREATE_INFO }; fi.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        BS_VK_CHECK(vkCreateFence(s.dev, &fi, nullptr, &f.fence));
        VkSemaphoreCreateInfo si{ VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
        BS_VK_CHECK(vkCreateSemaphore(s.dev, &si, nullptr, &f.imageAvail));
    }
    return true;
}
inline void resetCachesForNewCommandBuffer();   // (VkDraw.h: forgets "what is bound" because a fresh command buffer starts empty)
inline void beginCommandBuffer() {
    VkCommandBufferBeginInfo bi{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO }; bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(cmd(), &bi);
    resetCachesForNewCommandBuffer();
}
inline void beginFrame() {
    State& s = S();
    if (s.frameOpen || !s.alive) return;
    Frame& f = frame();
    { const double w0 = stats().on ? nowMs() : 0.0; vkWaitForFences(s.dev, 1, &f.fence, VK_TRUE, UINT64_MAX); if (stats().on) stats().waitAcc += nowMs() - w0; }
    vkResetFences(s.dev, 1, &f.fence);
    for (auto& d : f.dead) d();
    f.dead.clear();
    for (size_t i = 0; i < f.ring.size(); ) {            // oversize chunks (a one-off big upload) go; the normal ones are reused
        f.ring[i].used = 0;
        if (f.ring[i].buf.size > kRingChunk + kUboRange + (1u << 20)) { destroyBufferNow(f.ring[i].buf); f.ring.erase(f.ring.begin() + i); } else ++i;
    }
    f.ringCur = 0;
    for (VkDescriptorPool p : f.descPools) vkResetDescriptorPool(s.dev, p, 0);
    f.descPoolCur = 0; f.descCache.clear();
    vkResetCommandPool(s.dev, f.pool, 0);
    s.frameOpen = true; ++s.frameSerial;
    s.vertexReadHazard = false; s.transferPending = false; s.barriers.clear();
    // window size / vsync changes -> a new swapchain
    int fw = 0, fh = 0; glfwGetFramebufferSize(s.window, &fw, &fh);
    if (s.needRecreate || s.vsync != s.presentVsync || uint32_t(fw) != s.scW || uint32_t(fh) != s.scH) createSwapchain();
    beginCommandBuffer();
    s.acquireWaited = true;
    if (s.screenOK) {
        for (int tries = 0; tries < 3; ++tries) {
            VkResult r = vkAcquireNextImageKHR(s.dev, s.swapchain, UINT64_MAX, f.imageAvail, VK_NULL_HANDLE, &s.imageIndex);
            if (r == VK_SUCCESS || r == VK_SUBOPTIMAL_KHR) { s.acquireWaited = false; if (r == VK_SUBOPTIMAL_KHR) s.needRecreate = true; break; }
            if (r == VK_ERROR_OUT_OF_DATE_KHR) { createSwapchain(); if (!s.screenOK) break; continue; }
            report("vkAcquireNextImageKHR failed (" + std::to_string(int(r)) + ")"); s.screenOK = false; break;
        }
        if (s.screenOK && s.acquireWaited) s.screenOK = false;
        if (s.screenOK) s.images[s.scImages[s.imageIndex]].layout = VK_IMAGE_LAYOUT_UNDEFINED;   // its old picture is of no interest
    }
}
inline unsigned screenImage() { return S().screenOK ? S().scImages[S().imageIndex] : 0; }

// Sends the recorded commands to the card. final: the frame is complete (present follows); otherwise the commands so far run and
// the CPU waits (a screenshot, a timing) and recording continues in the same frame.
inline void submit(bool final) {
    State& s = S();
    if (!s.frameOpen || !s.alive) return;
    Frame& f = frame();
    endRendering();
    if (final && s.screenOK) { toLayout(screenImage(), VK_IMAGE_LAYOUT_PRESENT_SRC_KHR); }
    flushBarriers();
    vkEndCommandBuffer(f.cmd);
    VkCommandBufferSubmitInfo cb{ VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO }; cb.commandBuffer = f.cmd;
    VkSemaphoreSubmitInfo wait{ VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO }, sig{ VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO };
    VkSubmitInfo2 si{ VK_STRUCTURE_TYPE_SUBMIT_INFO_2 };
    si.commandBufferInfoCount = 1; si.pCommandBufferInfos = &cb;
    if (!s.acquireWaited && s.screenOK) {
        wait.semaphore = f.imageAvail; wait.stageMask = VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_2_TRANSFER_BIT;
        si.waitSemaphoreInfoCount = 1; si.pWaitSemaphoreInfos = &wait; s.acquireWaited = true;
    }
    if (final && s.screenOK) {
        sig.semaphore = s.renderDone[s.imageIndex]; sig.stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
        si.signalSemaphoreInfoCount = 1; si.pSignalSemaphoreInfos = &sig;
    }
    VkFence fence = f.fence, tmp = VK_NULL_HANDLE;
    if (!final) { VkFenceCreateInfo fi{ VK_STRUCTURE_TYPE_FENCE_CREATE_INFO }; vkCreateFence(s.dev, &fi, nullptr, &tmp); fence = tmp; }
    VkResult r = vkQueueSubmit2(s.queue, 1, &si, fence);
    if (r != VK_SUCCESS) report("vkQueueSubmit2 failed (" + std::to_string(int(r)) + ")");
    if (final) {
        if (s.screenOK) {
            VkPresentInfoKHR pi{ VK_STRUCTURE_TYPE_PRESENT_INFO_KHR };
            pi.waitSemaphoreCount = 1; pi.pWaitSemaphores = &s.renderDone[s.imageIndex]; pi.swapchainCount = 1; pi.pSwapchains = &s.swapchain; pi.pImageIndices = &s.imageIndex;
            VkResult pr = vkQueuePresentKHR(s.queue, &pi);
            if (pr == VK_ERROR_OUT_OF_DATE_KHR || pr == VK_SUBOPTIMAL_KHR) s.needRecreate = true;
            else if (pr != VK_SUCCESS) report("vkQueuePresentKHR failed (" + std::to_string(int(pr)) + ")");
        }
        s.cur = (s.cur + 1) % kFrames; s.frameOpen = false;
        statsFrameEnd();
    } else {
        vkWaitForFences(s.dev, 1, &tmp, VK_TRUE, UINT64_MAX);
        vkDestroyFence(s.dev, tmp, nullptr);
        vkResetCommandPool(s.dev, f.pool, 0);
        beginCommandBuffer();
        s.vertexReadHazard = false;
    }
}
inline bool readScreenRGB(int w, int h, unsigned char* out);
// BS_VK_SHOT=<file.ppm> [BS_VK_SHOT_FRAME=n]: writes what is on screen after frame n (default 200) as a PPM, then goes on. A test hook:
// a software Vulkan driver in a virtual X display may not show its window to a screen grabber, but this reads the swapchain image itself.
inline void debugScreenshot() {
    static const char* path = std::getenv("BS_VK_SHOT");
    static const char* fr = std::getenv("BS_VK_SHOT_FRAME");
    static const char* trigger = std::getenv("BS_VK_SHOT_ON");   // a file: when it appears, shoot at the next frame and delete it
    static int frame = 0, want = fr && *fr ? std::atoi(fr) : 200;
    if (!path || !*path) return;
    ++frame;
    if (trigger && *trigger) { if (std::remove(trigger) != 0) return; }
    else if (frame != want) return;
    State& s = S();
    std::vector<unsigned char> px(size_t(s.scW) * s.scH * 3);
    if (!readScreenRGB(int(s.scW), int(s.scH), px.data())) return;
    if (FILE* f = std::fopen(path, "wb")) {
        std::fprintf(f, "P6\n%u %u\n255\n", s.scW, s.scH);
        for (int y = int(s.scH) - 1; y >= 0; --y) std::fwrite(px.data() + size_t(y) * s.scW * 3, 1, size_t(s.scW) * 3, f);   // (top row first in a PPM)
        std::fclose(f);
        std::cerr << "[Vulkan] screenshot written to " << path << std::endl;
    }
}
inline void present() {
    { static bool init = false; if (!init) { init = true; stats().on = std::getenv("BS_VK_STATS") != nullptr; } }
    static const bool trace = std::getenv("BS_VK_TRACE") != nullptr;
    if (trace) std::cerr << "[Vulkan] present: frameOpen=" << S().frameOpen << " screenOK=" << S().screenOK << " serial=" << S().frameSerial << std::endl;
    if (S().frameOpen) { debugScreenshot(); submit(true); }
}
inline void waitForGpu() { if (!S().alive) return; if (S().frameOpen) submit(false); vkDeviceWaitIdle(S().dev); }

// The picture on screen as RGB, bottom row first (like glReadPixels)
inline bool readScreenRGB(int w, int h, unsigned char* out) {
    State& s = S();
    if (!ensureOutside() || !s.screenOK) return false;
    w = std::min<int>(w, int(s.scW)); h = std::min<int>(h, int(s.scH));
    if (w <= 0 || h <= 0) return false;
    const unsigned src = screenImage();
    toLayout(src, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL); flushBarriers();
    Buffer rb;
    if (!createBuffer(VkDeviceSize(w) * h * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT, true, rb)) return false;
    VkBufferImageCopy c{}; c.bufferRowLength = uint32_t(w); c.bufferImageHeight = uint32_t(h);
    c.imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }; c.imageOffset = { 0, int(s.scH) - h, 0 }; c.imageExtent = { uint32_t(w), uint32_t(h), 1 };
    vkCmdCopyImageToBuffer(cmd(), s.images[src].image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, rb.buf, 1, &c);
    submit(false);
    const bool bgra = s.scFormat == VK_FORMAT_B8G8R8A8_UNORM;
    for (int r = 0; r < h; ++r) {                         // GL row r (from the bottom) is image row h-1-r of the copied part
        const uint8_t* row = rb.mapped() + size_t(h - 1 - r) * w * 4;
        unsigned char* o = out + size_t(r) * w * 3;
        for (int x = 0; x < w; ++x) { o[x * 3] = row[x * 4 + (bgra ? 2 : 0)]; o[x * 3 + 1] = row[x * 4 + 1]; o[x * 3 + 2] = row[x * 4 + (bgra ? 0 : 2)]; }
    }
    destroyBufferNow(rb);
    return true;
}

// ---- start and stop --------------------------------------------------------------------------------------------------------
inline std::string pipelineCacheFile() {
    const char* d = std::getenv("BS_VK_CACHE");
    return d && *d ? d : "cache/vulkan_pipelines.bin";
}
inline bool createCommonObjects();   // (VkDraw.h: descriptor layouts, pipeline layouts, dummy textures)
inline void shutdown() {
    State& s = S();
    if (!s.instance) return;
    if (s.dev) {
    vkDeviceWaitIdle(s.dev);
    for (auto& h : s.shutdownHooks) h();
    s.shutdownHooks.clear();
    for (auto& f : s.frames) {
        for (auto& d : f.dead) d();
        f.dead.clear();
        for (auto& c : f.ring) destroyBufferNow(c.buf);
        f.ring.clear();
        for (VkDescriptorPool p : f.descPools) vkDestroyDescriptorPool(s.dev, p, nullptr);
        f.descPools.clear();
        if (f.fence) vkDestroyFence(s.dev, f.fence, nullptr);
        if (f.imageAvail) vkDestroySemaphore(s.dev, f.imageAvail, nullptr);
        if (f.pool) vkDestroyCommandPool(s.dev, f.pool, nullptr);
        f = Frame{};
    }
    destroyBufferNow(s.zeroBuffer);
    destroySwapchainImages();
    for (size_t i = 1; i < s.images.size(); ++i) {
        Image& im = s.images[i];
        if (im.alive && !im.external) { vkDestroyImageView(s.dev, im.view, nullptr); vkDestroyImage(s.dev, im.image, nullptr); freeMemNow(im.a); }
        im = Image{};
    }
    for (auto& kv : s.samplers) vkDestroySampler(s.dev, kv.second, nullptr);
    s.samplers.clear();
    for (auto& p : s.pools) for (auto& b : p.blocks) if (b.mem) vkFreeMemory(s.dev, b.mem, nullptr);
    s.pools.clear();
    if (s.swapchain) vkDestroySwapchainKHR(s.dev, s.swapchain, nullptr);
    s.swapchain = VK_NULL_HANDLE;
    s.alive = false;
    vkDestroyDevice(s.dev, nullptr); s.dev = VK_NULL_HANDLE;
    }
    if (s.surface) vkDestroySurfaceKHR(s.instance, s.surface, nullptr);
    s.surface = VK_NULL_HANDLE;
    if (s.messenger && vkDestroyDebugUtilsMessengerEXT) vkDestroyDebugUtilsMessengerEXT(s.instance, s.messenger, nullptr);
    if (s.instance) vkDestroyInstance(s.instance, nullptr);
    s.instance = VK_NULL_HANDLE;   // (active stays true: late destructors must keep taking the Vulkan paths, which check `alive`)
}
// Brings the whole backend up on `window` (which was made without an OpenGL context). False (reason in failReason) -> the caller
// goes back to OpenGL on a fresh window.
inline bool init(GLFWwindow* window) {
    State& s = S();
    s.window = window;
    if (!loadGlobal()) return false;
    if (!createInstance()) return false;
    { VkResult r = glfwCreateWindowSurface(s.instance, window, nullptr, &s.surface); if (r != VK_SUCCESS) { s.failReason = "cannot make a Vulkan surface for the window"; shutdown(); return false; } }
    if (!pickDevice() || !createDevice()) { shutdown(); return false; }
    s.alive = true;
    if (!createFrames() || !createSwapchain() || !createCommonObjects()) { shutdown(); return false; }
    s.active = true;
    return true;
}

}} // namespace rhi::vk
