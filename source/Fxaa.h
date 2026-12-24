// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Anti-aliasing (Settings > Video > Anti-Aliasing): FXAA, a post-process that smooths jagged edges.
// The finished 3D picture (before the HUD) is copied and drawn back through one shader that finds
// edges by their brightness and blends along them. It costs one full-screen pass and works the
// same on OpenGL and Vulkan (the Vulkan side uses the program's SPIR-V in vulkan/ShaderBlobs.h).
//
//   level 0  off
//   level 1  FXAA: only strong edges are smoothed (the pixel pictures of blocks stay crisp)
//   level 2  FXAA high: weaker edges too, and a wider blend
//
// g_AntiAlias (GraphicsOptions.h) holds the level; main.cpp calls g_Fxaa.apply() before the HUD.
// Lua: engine.get_setting("anti_aliasing") / engine.set_setting("anti_aliasing", level) like any video setting.

#include "rhi/Rhi.h"
#include <iostream>

class Fxaa {
public:
    // Smooths the picture drawn so far (the whole window). level: 1 or 2 (0 does nothing).
    void apply(int width, int height, int level) {
        if (width <= 0 || height <= 0 || level <= 0 || !init()) return;
        if (width != m_w || height != m_h) {
            m_w = width; m_h = height;
            m_scene.allocate(width, height, rhi::Format::RGBA8, rhi::Filter::Linear);
            rhi::RenderTarget::bindScreen();
        }
        rhi::StateScope scope;                  // puts program, viewport, depth/blend/cull back at the end
        rhi::apply(rhi::PassState{});           // no depth test, no depth writes, no culling, no blending
        m_pass.begin();
        m_scene.bind(0);
        m_scene.copyFromTarget(width, height);
        rhi::RenderTarget::bindScreen();
        scope.restoreViewport();
        m_prog.use();
        m_scene.bind(0);
        m_prog.setInt("src", 0);
        m_prog.setVec2("texel", 1.0f / width, 1.0f / height);
        // level 1: edges must differ by a good margin and the blend is short; level 2: gentler thresholds, wider blend
        m_prog.setVec2("edge", level >= 2 ? 0.0312f : 0.0833f, level >= 2 ? 0.0625f : 0.166f);   // (absolute, relative to the brightest)
        m_prog.setFloat("spanMax", level >= 2 ? 8.0f : 4.0f);
        m_pass.draw();
    }
private:
    bool init() {
        if (m_ready) return true;
        if (m_failed) return false;
        if (!m_prog.create("Fxaa", kVS, kFS)) { m_failed = true; std::cerr << "[Fxaa] the shader did not build: anti-aliasing stays off" << std::endl; return false; }
        m_ready = true;
        return true;
    }
    static constexpr const char* kVS = R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { uv = P[gl_VertexID] * 0.5 + 0.5; gl_Position = vec4(P[gl_VertexID], 0.0, 1.0); }
)";
    // FXAA after Timothy Lottes' public algorithm: the brightness of the four diagonal neighbours gives the edge's direction; two blends
    // along it are tried and the one that stays inside the local brightness range wins.
    static constexpr const char* kFS = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform vec2 texel;
uniform vec2 edge;      // x: smallest brightness step that counts, y: ... relative to the brightest neighbour
uniform float spanMax;  // how far (pixels) along an edge the blend reaches
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
void main() {
    vec3 rgbM  = texture(src, uv).rgb;
    vec3 rgbNW = texture(src, uv + texel * vec2(-1.0, -1.0)).rgb;
    vec3 rgbNE = texture(src, uv + texel * vec2( 1.0, -1.0)).rgb;
    vec3 rgbSW = texture(src, uv + texel * vec2(-1.0,  1.0)).rgb;
    vec3 rgbSE = texture(src, uv + texel * vec2( 1.0,  1.0)).rgb;
    float lM = luma(rgbM), lNW = luma(rgbNW), lNE = luma(rgbNE), lSW = luma(rgbSW), lSE = luma(rgbSE);
    float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));
    float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));
    if (lMax - lMin < max(edge.x, lMax * edge.y)) { color = vec4(rgbM, 1.0); return; }     // no edge here: untouched
    vec2 dir;
    dir.x = -((lNW + lNE) - (lSW + lSE));
    dir.y =  ((lNW + lSW) - (lNE + lSE));
    float reduce = max((lNW + lNE + lSW + lSE) * (0.25 * 0.125), 1.0 / 128.0);
    float rcpMin = 1.0 / (min(abs(dir.x), abs(dir.y)) + reduce);
    dir = clamp(dir * rcpMin, vec2(-spanMax), vec2(spanMax)) * texel;
    vec3 rgbA = 0.5 * (texture(src, uv + dir * (1.0 / 3.0 - 0.5)).rgb + texture(src, uv + dir * (2.0 / 3.0 - 0.5)).rgb);
    vec3 rgbB = rgbA * 0.5 + 0.25 * (texture(src, uv + dir * -0.5).rgb + texture(src, uv + dir * 0.5).rgb);
    float lB = luma(rgbB);
    color = vec4((lB < lMin || lB > lMax) ? rgbA : rgbB, 1.0);
}
)";
    rhi::Texture2D m_scene;
    rhi::FullscreenPass m_pass;
    rhi::Program m_prog;
    int m_w = 0, m_h = 0;
    bool m_ready = false, m_failed = false;
};
inline Fxaa g_Fxaa;
