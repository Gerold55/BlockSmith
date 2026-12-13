// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "SunShafts.h"
#include "VoxelVolume.h"
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <iostream>
#include <string>

namespace {
const char* kVS = R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { uv = P[gl_VertexID] * 0.5 + 0.5; gl_Position = vec4(P[gl_VertexID], 0.0, 1.0); }
)";
const char* kMarchHead = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D depthTex;
uniform int useDepth;
uniform mat4 invViewProj;
uniform vec3 cameraPos;
uniform vec3 sunDir;
uniform vec3 sunColor;
uniform float strength;
uniform int u_Steps;
uniform int u_TraceSteps;
uniform float u_TraceDist;
uniform float u_MaxDist;
uniform float u_WaterMaxDist;
uniform float u_AirG, u_AirScale, u_AirBase;
uniform float u_WaterG, u_WaterScale, u_WaterBase, u_WaterGain, u_WaterDepthFade, u_WaterTravelFade;
uniform float u_SkyGain, u_GroundGain, u_SunShine, u_SunHalo;
uniform vec3 u_WaterColor, u_WaterAbsorb;
)";
const char* kMarchMain = R"(
void main() {
    // where this pixel's view ray ends: the scene there, or (sky) the far end of the march
    float d = useDepth == 1 ? texture(depthTex, uv).r : 1.0;
    vec4 w = invViewProj * vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    vec3 end = w.xyz / w.w;
    vec3 ray = end - cameraPos;
    float dist = length(ray);
    ray /= max(dist, 0.0001);
    bool sky = d >= 0.99999;
    bool camWet = voxIsWater(ivec3(floor(cameraPos)));
    float maxDist = camWet ? u_WaterMaxDist : u_MaxDist;                  // (under water you can't see far)
    if (sky) dist = maxDist;
    dist = min(dist, maxDist);
    int kSteps = u_Steps;
    float stepLen = dist / float(kSteps);
    // interleaved gradient noise: an even spread of start points from pixel to pixel, which the
    // soft upscale below smooths into clean beams (no blotches)
    float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float c = dot(ray, sunDir);
    // how light scatters toward the eye: mostly forward (toward the sun), very little sideways,
    // so open air stays clear and the beams show where there's shade around them.
    // Water scatters far more, and more evenly: its beams show whichever way you look.
    float g = u_AirG;
    float phaseAir = (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * c, 1.5) * u_AirScale + u_AirBase;
    float gw = u_WaterG;
    float phaseWater = (1.0 - gw * gw) / pow(1.0 + gw * gw - 2.0 * gw * c, 1.5) * u_WaterScale + u_WaterBase;
    vec3 sideDir = normalize(cross(sunDir, vec3(0.0, 1.0, 0.0)) + vec3(0.0001, 0.0, 0.0));
    vec3 sum = vec3(0.0);
    float travelledWet = 0.0;
    for (int k = 0; k < kSteps; ++k) {
        vec3 p = cameraPos + ray * ((float(k) + jitter) * stepLen);
        ivec3 cell = ivec3(floor(p));
        float o = voxOpacity(cell);
        if (o > 0.9) break;                                 // inside a block: nothing past it
        float T = voxTransmittance(p, p + sunDir * u_TraceDist, u_TraceSteps);
        // beams are LIGHT NEXT TO SHADE: lit here, and the sun is blocked a couple of blocks to the side
        // (a canopy, a roof's edge, a cave mouth). Open air with nothing around it only gets a faint glow,
        // so the beams stand out through leaves instead of the whole sky glowing around the sun.
        float Tair = T;
        if (T > 0.02) {
            float T2 = voxTransmittance(p + sideDir * 2.5, p + sideDir * 2.5 + sunDir * u_TraceDist, u_TraceSteps);
            Tair = T * mix(0.10, 1.0, 1.0 - T2);
        }
        if (abs(o - 0.094118) < 0.002) {
            // in water: blue-green beams, dimmer the deeper they are and the more water
            // between them and the eye
            travelledWet += stepLen;
            float depth = voxWaterDepth(p);
            vec3 fade = exp(-(depth * u_WaterDepthFade + travelledWet * u_WaterTravelFade) * u_WaterAbsorb);
            sum += T * phaseWater * u_WaterGain * fade * u_WaterColor;
        } else {
            sum += vec3(Tair * phaseAir);
        }
    }
    // (open sky: only the shafts' own air, not a wall of glow around the sun)
    vec3 glow = sunColor * sum * stepLen * strength * (sky ? u_SkyGain : u_GroundGain);
    // a slight shine around the sun itself: a tight bright core and a wide faint halo, only on open sky and
    // only while the sun is up (small values on purpose - it is a shine, not a glare)
    if (sky) {
        float cc = max(c, 0.0);
        glow += sunColor * (pow(cc, 220.0) * u_SunShine + pow(cc, 14.0) * u_SunHalo) * strength * smoothstep(-0.05, 0.12, sunDir.y);
    }
    // soft shoulder: faint beams stay as they are, but looking straight at the sun the glow levels off
    // instead of adding up to a huge white blob (the forward scatter peaks sharply toward the sun)
    color = vec4(glow / (1.0 + glow * 2.5), 1.0);
}
)";
// Added over the frame: a soft 9-tap upscale (the half-size glow without its noise)
const char* kComp = R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform vec2 texel;        // of the half-size glow
uniform float blur;        // how far the 9 taps reach, in glow pixels
void main() {
    vec3 c = texture(src, uv).rgb * 4.0;
    c += (texture(src, uv + texel * vec2(blur, 0.0)).rgb + texture(src, uv - texel * vec2(blur, 0.0)).rgb +
          texture(src, uv + texel * vec2(0.0, blur)).rgb + texture(src, uv - texel * vec2(0.0, blur)).rgb) * 2.0;
    c += texture(src, uv + texel * vec2(blur, blur)).rgb + texture(src, uv - texel * vec2(blur, blur)).rgb +
         texture(src, uv + texel * vec2(blur, -blur)).rgb + texture(src, uv - texel * vec2(blur, -blur)).rgb;
    color = vec4(c / 16.0, 1.0);
}
)";

} // namespace

bool SunShafts::init() {
    if (m_ready) return true;
    if (m_failed) return false;
    if (!m_march.create("SunShafts", kVS, (std::string(kMarchHead) + BLOCKSMITH_VOXEL_TRACE_GLSL + kMarchMain).c_str()) ||
        !m_comp.create("SunShafts", kVS, kComp)) {
        m_failed = true;
        return false;
    }
    m_ready = true;
    return true;
}

void SunShafts::resize(int w, int h, int div) {
    if (w == m_w && h == m_h && div == m_div) return;
    m_w = w; m_h = h; m_div = div;
    m_depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
    m_half.allocate(std::max(1, w / div), std::max(1, h / div), rhi::Format::RGBA16F, rhi::Filter::Linear);
    m_target.setColor(m_half);
    rhi::RenderTarget::bindScreen();
}

void SunShafts::apply(int width, int height, const glm::mat4& invViewProj, const glm::vec3& camera,
                      const glm::vec3& sunDir, const glm::vec3& sunColor, float strength, const VoxelVolume& voxels,
                      const SunShaftParams& p) {
    if (width <= 0 || height <= 0 || strength <= 0.0f || !init()) return;
    const int div = std::clamp(static_cast<int>(std::lround(p.resolutionDivisor)), 1, 4);
    resize(width, height, div);

    // how far away each pixel is
    if (m_depthOk) {
        m_depth.bind(0);
        if (!m_depth.copyFromTarget(width, height)) {
            m_depthOk = false;
            std::cerr << "[SunShafts] can't copy the depth buffer here: sun shafts are off" << std::endl;
        }
    }
    if (!m_depthOk) return;

    rhi::StateScope scope;                      // puts program, viewport, depth/blend/cull back at the end
    rhi::apply(rhi::PassState{});
    m_pass.begin();

    // the glow, at 1/div size
    m_target.bind();
    m_march.use();
    voxels.bind(rhi::ProgramView(m_march.nativeGL()), 3, true);
    m_depth.bind(0);
    m_march.setInt("depthTex", 0);
    m_march.setInt("useDepth", 1);
    m_march.setMat4("invViewProj", glm::value_ptr(invViewProj));
    m_march.setVec3("cameraPos", camera.x, camera.y, camera.z);
    const glm::vec3 sd = glm::normalize(sunDir);
    m_march.setVec3("sunDir", sd.x, sd.y, sd.z);
    m_march.setVec3("sunColor", sunColor.r, sunColor.g, sunColor.b);
    m_march.setFloat("strength", strength);
    m_march.setInt("u_Steps", std::clamp(static_cast<int>(std::lround(p.steps)), 1, 64));
    m_march.setInt("u_TraceSteps", std::clamp(static_cast<int>(std::lround(p.traceSteps)), 1, 96));
    m_march.setFloat("u_TraceDist", p.traceDistance);
    m_march.setFloat("u_MaxDist", p.maxDistance);
    m_march.setFloat("u_WaterMaxDist", p.waterMaxDistance);
    m_march.setFloat("u_AirG", p.airScatter);
    m_march.setFloat("u_AirScale", p.airScale);
    m_march.setFloat("u_AirBase", p.airBase);
    m_march.setFloat("u_WaterG", p.waterScatter);
    m_march.setFloat("u_WaterScale", p.waterScale);
    m_march.setFloat("u_WaterBase", p.waterBase);
    m_march.setFloat("u_WaterGain", p.waterGain);
    m_march.setFloat("u_WaterDepthFade", p.waterDepthFade);
    m_march.setFloat("u_WaterTravelFade", p.waterTravelFade);
    m_march.setFloat("u_SkyGain", p.skyGain);
    m_march.setFloat("u_SunShine", p.sunShine);
    m_march.setFloat("u_SunHalo", p.sunHalo);
    m_march.setFloat("u_GroundGain", p.groundGain);
    m_march.setVec3("u_WaterColor", p.waterColor.r, p.waterColor.g, p.waterColor.b);
    m_march.setVec3("u_WaterAbsorb", p.waterAbsorb.r, p.waterAbsorb.g, p.waterAbsorb.b);
    m_pass.draw();

    // added over the frame
    rhi::RenderTarget::bindScreen();
    scope.restoreViewport();
    rhi::PassState add;
    add.blend = rhi::Blend::Additive;
    rhi::apply(add);
    m_comp.use();
    m_half.bind(0);
    m_comp.setInt("src", 0);
    m_comp.setVec2("texel", static_cast<float>(div) / width, static_cast<float>(div) / height);
    m_comp.setFloat("blur", p.blur);
    m_pass.draw();
}
