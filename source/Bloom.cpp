// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Bloom.h"
#include "rhi/Rhi.h"
#include <algorithm>
#include <iostream>

namespace {
const char* kVS = R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { uv = P[gl_VertexID] * 0.5 + 0.5; gl_Position = vec4(P[gl_VertexID], 0.0, 1.0); }
)";
// The bright parts (a soft knee above the threshold), four samples averaged down to half size
const char* kBright = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform sampler2D depth;
uniform int useDepth;
uniform vec2 texel;
uniform float threshold;
uniform vec2 fade;        // distance where the glow starts fading, and where it's gone
uniform vec2 clipZ;       // near, far
uniform float lumMix;
uniform float kneePow;
void main() {
    float near_ = 1.0;
    if (useDepth == 1) {
        float d = texture(depth, uv).r;
        if (d >= 0.99999) { color = vec4(0.0); return; }           // the sky
        float z = 2.0 * clipZ.x * clipZ.y / (clipZ.y + clipZ.x - (d * 2.0 - 1.0) * (clipZ.y - clipZ.x));
        near_ = 1.0 - smoothstep(fade.x, max(fade.y, fade.x + 1.0), z);
        if (near_ <= 0.0) { color = vec4(0.0); return; }
    }
    vec3 c = (texture(src, uv + texel * vec2(-0.5, -0.5)).rgb + texture(src, uv + texel * vec2(0.5, -0.5)).rgb +
              texture(src, uv + texel * vec2(-0.5, 0.5)).rgb + texture(src, uv + texel * vec2(0.5, 0.5)).rgb) * 0.25;
    // (brightness between the brightest channel and the luminance: a yellow sand face isn't
    // treated as a lamp)
    float b = mix(dot(c, vec3(0.2126, 0.7152, 0.0722)), max(c.r, max(c.g, c.b)), lumMix);
    float knee = clamp((b - threshold) / max(1.0 - threshold, 0.01), 0.0, 1.0);
    color = vec4(c * pow(knee, kneePow) * near_, 1.0);
}
)";
// Down one level: the centre and four diagonal taps (dual-filter blur: smooth, no blockiness)
const char* kDown = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform vec2 texel;        // of the source
void main() {
    vec3 c = texture(src, uv).rgb * 4.0;
    c += texture(src, uv + texel * vec2(-1.0, -1.0)).rgb;
    c += texture(src, uv + texel * vec2( 1.0, -1.0)).rgb;
    c += texture(src, uv + texel * vec2(-1.0,  1.0)).rgb;
    c += texture(src, uv + texel * vec2( 1.0,  1.0)).rgb;
    color = vec4(c / 8.0, 1.0);
}
)";
// Up one level (added onto the bigger level): a tent of eight taps
const char* kUp = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform vec2 texel;        // of the source
uniform float weight;
void main() {
    vec3 c = texture(src, uv + texel * vec2(-2.0, 0.0)).rgb + texture(src, uv + texel * vec2(2.0, 0.0)).rgb +
             texture(src, uv + texel * vec2(0.0, -2.0)).rgb + texture(src, uv + texel * vec2(0.0, 2.0)).rgb;
    c += (texture(src, uv + texel * vec2(-1.0, -1.0)).rgb + texture(src, uv + texel * vec2(1.0, -1.0)).rgb +
          texture(src, uv + texel * vec2(-1.0, 1.0)).rgb + texture(src, uv + texel * vec2(1.0, 1.0)).rgb) * 2.0;
    color = vec4(c / 12.0 * weight, 1.0);
}
)";
// Onto the frame (screen blend: GL_ONE, GL_ONE_MINUS_SRC_COLOR), a touch warm
const char* kComp = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform float strength;
uniform vec3 tint;
uniform float rolloff;
void main() {
    vec3 g = texture(src, uv).rgb * strength;
    g *= tint;
    color = vec4(mix(g, g / (1.0 + g), rolloff), 1.0);       // (soft roll-off: very bright glow never clips)
}
)";

} // namespace

bool Bloom::init() {
    if (m_ready) return true;
    if (m_failed) return false;
    if (!m_bright.create("Bloom", kVS, kBright) || !m_down.create("Bloom", kVS, kDown) ||
        !m_up.create("Bloom", kVS, kUp) || !m_comp.create("Bloom", kVS, kComp)) {
        m_failed = true;
        return false;
    }
    m_ready = true;
    return true;
}

void Bloom::resize(int w, int h) {
    if (w == m_w && h == m_h) return;
    m_w = w; m_h = h;
    m_scene.allocate(w, h, rhi::Format::RGBA8, rhi::Filter::Linear);
    m_depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
    for (int i = 0; i < kLevels; ++i) {
        m_lw[i] = std::max(1, w >> (i + 1));
        m_lh[i] = std::max(1, h >> (i + 1));
        m_level[i].allocate(m_lw[i], m_lh[i], rhi::Format::RGBA16F, rhi::Filter::Linear);   // (smooth glow: no banding in the faint edges)
        m_target[i].setColor(m_level[i]);
    }
    rhi::RenderTarget::bindScreen();
}

void Bloom::apply(int width, int height, float strength, float threshold, float fadeStart, float fadeEnd,
                  float nearZ, float farZ, const BloomParams& p) {
    if (width <= 0 || height <= 0 || strength <= 0.0f || !init()) return;
    resize(width, height);
    const int lv = std::clamp(static_cast<int>(p.levels + 0.5f), 1, kLevels);
    rhi::StateScope scope;                      // puts program, viewport, depth/blend/cull back at the end
    rhi::apply(rhi::PassState{});               // no depth test, no depth writes, no culling, no blending
    m_pass.begin();

    // 1. the frame so far
    m_scene.bind(0);
    m_scene.copyFromTarget(width, height);
    // and how far away each pixel is (if this driver can copy the depth buffer; otherwise the
    // glow just isn't faded with distance)
    if (m_depthOk) {
        m_depth.bind(0);
        if (!m_depth.copyFromTarget(width, height)) {
            m_depthOk = false;
            std::cerr << "[Bloom] can't copy the depth buffer here: the glow won't fade with distance" << std::endl;
        }
    }
    // 2. its bright parts, at half size
    m_target[0].bind();
    m_bright.use();
    m_scene.bind(0);
    m_bright.setInt("src", 0);
    m_depth.bind(1);
    m_scene.bind(0);
    m_bright.setInt("depth", 1);
    m_bright.setInt("useDepth", m_depthOk ? 1 : 0);
    m_bright.setVec2("fade", fadeStart, fadeEnd);
    m_bright.setVec2("clipZ", nearZ, farZ);
    m_bright.setVec2("texel", 1.0f / width, 1.0f / height);
    m_bright.setFloat("lumMix", p.brightnessMix);
    m_bright.setFloat("kneePow", p.kneePower);
    m_bright.setFloat("threshold", std::clamp(threshold, 0.0f, 0.99f));
    m_pass.draw();
    // 3. down the chain: each level a blurred, half-size copy of the one before
    m_down.use();
    m_down.setInt("src", 0);
    for (int i = 1; i < lv; ++i) {
        m_target[i].bind();
        m_level[i - 1].bind(0);
        m_down.setVec2("texel", 1.0f / m_lw[i - 1], 1.0f / m_lh[i - 1]);
        m_pass.draw();
    }
    // 4. back up: each smaller level spread out and added onto the next bigger one, so the
    //    biggest ends up with all of them - the wide halo a little fainter than the core
    m_up.use();
    m_up.setInt("src", 0);
    rhi::PassState add;
    add.blend = rhi::Blend::Additive;
    rhi::apply(add);
    for (int i = lv - 1; i > 0; --i) {
        m_target[i - 1].bind();
        m_level[i].bind(0);
        m_up.setVec2("texel", 0.5f / m_lw[i], 0.5f / m_lh[i]);
        m_up.setFloat("weight", p.upWeight);
        m_pass.draw();
    }
    // 5. onto the frame, screen-blended: brightens without washing out
    rhi::RenderTarget::bindScreen();
    scope.restoreViewport();
    rhi::PassState screen;
    screen.blend = rhi::Blend::Screen;
    rhi::apply(screen);
    m_comp.use();
    m_level[0].bind(0);
    m_comp.setInt("src", 0);
    // (the chain adds about three levels' worth of light: scaled so the strength setting means
    // about what it did)
    m_comp.setFloat("strength", strength * p.compositeScale);
    m_comp.setVec3("tint", p.tint.r, p.tint.g, p.tint.b);
    m_comp.setFloat("rolloff", p.rolloff);
    m_pass.draw();
}
