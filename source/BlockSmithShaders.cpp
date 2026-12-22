// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "BlockSmithShaders.h"

#include <iostream>

namespace {
const char* kVertexShader = R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() {
    uv = P[gl_VertexID] * 0.5 + 0.5;
    gl_Position = vec4(P[gl_VertexID], 0.0, 1.0);
}
)";

const char* kFragmentShader = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D scene;
uniform float u_SunHeight;
uniform vec4 u_Grade;    // x saturation, y contrast, z warmth (sunlight tint), w vignette
uniform vec2 u_Split;    // x split-toning strength (violet shadows / golden lights), y highlight roll-off
void main() {
    vec3 source = texture(scene, uv).rgb;
    float luminance = dot(source, vec3(0.2126, 0.7152, 0.0722));
    vec3 vivid = mix(vec3(luminance), source, u_Grade.x);
    // Gentle S-curve around mid-grey: deeper shadows, brighter lights
    vivid = (vivid - 0.5) * u_Grade.y + 0.5;
    // Sunlight grade: strongest while the sun is up, turning to a sunset split (golden lights, violet shadows) as it sinks
    float day = smoothstep(-0.05, 0.35, u_SunHeight);
    float low = (1.0 - smoothstep(0.05, 0.45, u_SunHeight)) * smoothstep(-0.2, 0.05, u_SunHeight);
    float l = dot(vivid, vec3(0.2126, 0.7152, 0.0722));
    vivid *= mix(vec3(1.0), vec3(1.0 + u_Grade.z, 1.0 + u_Grade.z * 0.35, 1.0 - u_Grade.z * 0.9), day * (1.0 - low * 0.5));
    vec3 shadowTint = vec3(0.94, 0.88, 1.10);
    vec3 lightTint = vec3(1.10, 0.97, 0.82);
    vivid *= mix(vec3(1.0), mix(shadowTint, lightTint, smoothstep(0.15, 0.75, l)), u_Split.x * low);
    // Soft shoulder so bright sun-lit surfaces glow instead of clipping flat
    vivid = mix(vivid, 1.0 - exp(-vivid * 1.9), u_Split.y * smoothstep(0.55, 1.1, l));
    // Vignette: pulls the eye to the middle and darkens the corners a little
    vec2 q = uv - 0.5;
    vivid *= 1.0 - u_Grade.w * smoothstep(0.25, 0.85, dot(q, q) * 2.2);
    float night = 1.0 - smoothstep(-0.18, 0.25, u_SunHeight);
    vivid *= mix(1.0, 0.9, night);
    // Half a step of noise (interleaved gradient noise) before the 8-bit store: breaks up the bands in slow
    // gradients (sky, fog, shadows) without any visible grain
    float ign = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    vivid += (ign - 0.5) / 255.0;
    color = vec4(clamp(vivid, 0.0, 1.0), 1.0);
}
)";

} // namespace

bool BlockSmithShaders::init() {
    if (m_program.valid()) return true;
    if (m_failed) return false;
    if (!m_program.create("BlockSmith Shaders", kVertexShader, kFragmentShader)) {
        m_failed = true;
        return false;
    }
    return true;
}

void BlockSmithShaders::resize(int width, int height) {
    if (width == m_w && height == m_h) return;
    m_w = width;
    m_h = height;
    m_scene.allocate(width, height, rhi::Format::RGBA8, rhi::Filter::Linear);
}

BlockSmithShaders::Look BlockSmithShaders::lookForTier(int lightQuality) {
    if (lightQuality >= 2) return {1.30f, 1.07f, 0.07f, 0.22f, 0.9f, 0.55f};   // High: rich, warm, sunset split-toning, soft highlights
    if (lightQuality == 1) return {1.20f, 1.04f, 0.04f, 0.12f, 0.45f, 0.25f};  // Medium: a lighter version
    return {1.16f, 1.02f, 0.0f, 0.0f, 0.0f, 0.0f};                             // Low: the plain colour pass (not drawn at Low today)
}

void BlockSmithShaders::apply(int width, int height, float sunHeight, const Look& look) {
    if (width <= 0 || height <= 0 || !init()) return;
    resize(width, height);

    // The picture so far goes into a texture, and one pass over the whole screen reads it back with the colour work done
    if (!m_scene.copyFromTarget(width, height)) return;
    rhi::StateScope scope;           // (puts the program, viewport, depth/blend/cull and the render target back)
    scope.restoreViewport();
    rhi::setDepthTest(false);
    rhi::setBlend(rhi::Blend::None);
    rhi::setCull(false);
    rhi::setScissor(false);
    rhi::setDepthWrite(false);
    m_program.use();
    m_scene.bind(0);
    m_program.setInt("scene", 0);
    m_program.setFloat("u_SunHeight", sunHeight);
    m_program.setVec4("u_Grade", look.saturation, look.contrast, look.warmth, look.vignette);
    m_program.setVec2("u_Split", look.splitTone, look.shoulder);
    m_pass.begin();
    m_pass.draw();
    m_pass.end();
}
