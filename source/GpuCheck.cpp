// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "GpuCheck.h"
#include "rhi/Rhi.h"
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <string>
#include <vector>

namespace {

const char* kVS = R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { uv = P[gl_VertexID] * 0.5 + 0.5; gl_Position = vec4(P[gl_VertexID], 0.0, 1.0); }
)";
// The lighting's inner loop: rays stepping cell by cell through a 128^3 volume
const char* kFS = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler3D vol;
void main() {
    float total = 0.0;
    for (int l = 0; l < 5; ++l) {          // (4 lights and the sun)
        vec3 from = vec3(uv * 100.0 + 10.0, 20.0 + float(l));
        vec3 d = normalize(vec3(0.3 + 0.1 * float(l), 0.8, 0.5));
        ivec3 cell = ivec3(floor(from));
        ivec3 stp = ivec3(sign(d));
        vec3 inv = 1.0 / max(abs(d), vec3(1e-6));
        vec3 tMax = abs(vec3(cell) + max(vec3(stp), vec3(0.0)) - from) * inv;
        float T = 1.0;
        for (int i = 0; i < 96; ++i) {
            if (tMax.x < tMax.y && tMax.x < tMax.z) { cell.x += stp.x; tMax.x += inv.x; }
            else if (tMax.y < tMax.z)              { cell.y += stp.y; tMax.y += inv.y; }
            else                                   { cell.z += stp.z; tMax.z += inv.z; }
            T *= 1.0 - texelFetch(vol, cell & ivec3(127), 0).r;
        }
        total += T;
    }
    color = vec4(vec3(total * 0.2), 1.0);
}
)";

bool isSoftware(const std::string& r) {
    std::string l = r;
    std::transform(l.begin(), l.end(), l.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    for (const char* k : { "llvmpipe", "softpipe", "swrast", "swiftshader", "gdi generic", "microsoft basic render",
                           "software rasterizer" })
        if (l.find(k) != std::string::npos) return true;
    return false;
}

// The test, in ms for one 1920x1080 frame; < 0 if it couldn't run
float runTest() {
    const int W = 960, H = 540;
    rhi::StateScope scope;   // (the program, viewport, state and render target come back afterwards)

    // a volume of faint "blocks", so rays never stop early
    std::vector<uint8_t> cells(128 * 128 * 128);
    uint32_t seed = 12345;
    for (auto& c : cells) { seed = seed * 1664525u + 1013904223u; c = static_cast<uint8_t>((seed >> 24) & 3); }
    rhi::Texture3D vol;
    vol.allocateR8(128, 128, 128, cells.data());
    rhi::Texture2D target;
    target.allocate(W, H, rhi::Format::RGBA8, rhi::Filter::Nearest);
    rhi::RenderTarget rt;
    rt.setColor(target);
    float ms = -1.0f;
    rhi::Program prog;
    if (prog.create("GPU check", kVS, kFS)) {
        rhi::FullscreenPass pass;
        rt.bind();
        prog.use();
        vol.bind(0);
        prog.setInt("vol", 0);
        rhi::setDepthTest(false);
        rhi::setBlend(rhi::Blend::None);
        pass.begin();
        pass.draw();                                // warm up (compiling, uploads)
        rhi::waitForGpu();
        // Timed on the CPU around the wait for the GPU to finish: works with every driver, NVIDIA, AMD or Intel alike.
        // The best of three.
        float best = 1e9f;
        for (int run = 0; run < 3; ++run) {
            const auto t0 = std::chrono::steady_clock::now();
            pass.draw();
            rhi::waitForGpu();
            const auto t1 = std::chrono::steady_clock::now();
            best = std::min(best, std::chrono::duration<float, std::milli>(t1 - t0).count());
        }
        ms = best * (1920.0f * 1080.0f) / (static_cast<float>(W) * H);
        pass.end();
    }
    scope.restoreViewport();
    return ms;
}

} // namespace

GpuCaps detectGpuCaps(bool skipTest) {
    GpuCaps c;
    const std::string r = rhi::driverRenderer();
    c.renderer = r.empty() ? "unknown" : r;
    c.software = isSoftware(c.renderer);
    if (skipTest) {
        std::cout << "[GPU] " << c.renderer << ": check skipped (gpu_check = off) - every setting allowed" << std::endl;
        return c;
    }
    if (rhi::vulkan()) {   // the timing test is an OpenGL shader with no Vulkan version yet: do not misreport that as "card too slow"
        if (isSoftware(c.renderer)) { c.software = true; c.maxLightQuality = 0; c.bloom = false; c.lightReason = c.bloomReason = "Not available: no graphics card driver (software rendering)"; }
        std::cout << "[GPU] " << c.renderer << " (Vulkan): timing test not available yet - " << (c.software ? "software driver, lighting and bloom off" : "every setting allowed") << std::endl;
        return c;
    }
    const int max3d = rhi::maxTexture3DSize();
    if (c.software) {
        c.maxLightQuality = 0;
        c.bloom = false;
        c.lightReason = c.bloomReason = "Not available: no graphics card driver (software rendering)";
    } else if (max3d < 128) {
        c.maxLightQuality = 0;
        c.lightReason = "Not available on this graphics card";
    } else {
        c.testMs = runTest();
        if (c.testMs < 0.0f) {
            c.maxLightQuality = 0;
            c.lightReason = "Not available: this graphics card couldn't run the lighting test";
        } else if (c.testMs > 16.0f) {
            c.maxLightQuality = 0;
            c.lightReason = "Too slow on this graphics card";
        } else if (c.testMs > 6.0f) {
            c.maxLightQuality = 1;
            c.lightReason = "High is too slow on this graphics card";
        }
    }
    std::cout << "[GPU] " << c.renderer;
    if (c.testMs >= 0.0f) std::cout << ": lighting test " << c.testMs << " ms at 1920x1080";
    std::cout << " -> lighting up to " << (c.maxLightQuality == 2 ? "High" : c.maxLightQuality == 1 ? "Low" : "Off")
              << ", bloom " << (c.bloom ? "allowed" : "off") << std::endl;
    return c;
}
