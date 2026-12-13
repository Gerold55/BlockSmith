// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Sun shafts: beams of sunlight in the air where it gets past leaves, branches and edges
// (lighting quality High). For each pixel, the view ray is walked a short way into the scene
// (up to what's drawn there), and at each step a ray toward the sun is traced through the blocks
// around the camera (VoxelVolume.h): where the sun reaches, the air glows a little - more when
// looking toward the sun. In water the light scatters much more: blue-green beams reach down
// from the surface. Drawn at half size and added over the 3D view.
//
// Every number that shapes the look is DATA (SunShaftParams below), set from Lua with
// sky.set_sun_shafts{...} (see mods/base/sunshafts.lua for all of them with their defaults).
// Drawing goes through the rendering layer (rhi/Rhi.h): no OpenGL calls in this module.

#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <vector>

class VoxelVolume;

struct SunShaftParams {
    // quality / cost
    float steps = 24;               // samples along each view ray (1..64)
    float traceSteps = 32;          // blocks stepped through on each ray toward the sun (1..96)
    float traceDistance = 80;       // how far toward the sun the shade check reaches, blocks
    float maxDistance = 110;         // how far into the air the beams are looked for, blocks
    float waterMaxDistance = 24;    // the same under water (you can't see far)
    float resolutionDivisor = 2;    // glow drawn at 1/n of the screen size (1 = full, 2 = half, 4 = quarter)
    float blur = 1.5f;              // softness of the upscale, in glow pixels (0.5..4)
    // air
    float airScatter = 0.55f;        // 0..0.95: how much light scatters forward (toward the sun) instead of evenly
    float airScale = 0.30f;         // strength of the forward scatter
    float airBase = 0.004f;         // the even glow in the air that is always there
    float skyGain = 0.022f;         // overall brightness looking at open sky
    float groundGain = 0.05f;       // overall brightness looking at the ground / blocks
    float sunShine = 0.07f;         // the tight bright core around the sun itself (0 = none)
    float sunHalo = 0.012f;         // the wide faint halo around the sun (0 = none)
    // water
    float waterScatter = 0.35f;
    float waterScale = 0.08f;       // strength of the forward scatter in water
    float waterBase = 0.03f;
    float waterGain = 16.0f;
    float waterDepthFade = 0.4f;    // how fast beams fade with depth under the surface
    float waterTravelFade = 0.8f;   // ... and with the distance through water to the eye
    glm::vec3 waterColor = glm::vec3(0.55f, 0.9f, 1.0f);       // tint of the beams in water
    glm::vec3 waterAbsorb = glm::vec3(0.16f, 0.06f, 0.045f);   // how fast red/green/blue fade in water (more = fades sooner)
};

struct SunShaftField { const char* name; float SunShaftParams::*member; float lo, hi; };
inline const std::vector<SunShaftField>& sunShaftFields() {
    static const std::vector<SunShaftField> f = {
        {"steps", &SunShaftParams::steps, 1, 64},
        {"trace_steps", &SunShaftParams::traceSteps, 1, 96},
        {"trace_distance", &SunShaftParams::traceDistance, 4, 256},
        {"max_distance", &SunShaftParams::maxDistance, 4, 256},
        {"water_max_distance", &SunShaftParams::waterMaxDistance, 4, 256},
        {"resolution_divisor", &SunShaftParams::resolutionDivisor, 1, 4},
        {"blur", &SunShaftParams::blur, 0.5f, 4},
        {"air_scatter", &SunShaftParams::airScatter, 0, 0.95f},
        {"air_scale", &SunShaftParams::airScale, 0, 2},
        {"air_base", &SunShaftParams::airBase, 0, 1},
        {"sky_gain", &SunShaftParams::skyGain, 0, 1},
        {"ground_gain", &SunShaftParams::groundGain, 0, 1},
        {"sun_shine", &SunShaftParams::sunShine, 0, 1},
        {"sun_halo", &SunShaftParams::sunHalo, 0, 1},
        {"water_scatter", &SunShaftParams::waterScatter, 0, 0.95f},
        {"water_scale", &SunShaftParams::waterScale, 0, 2},
        {"water_base", &SunShaftParams::waterBase, 0, 1},
        {"water_gain", &SunShaftParams::waterGain, 0, 100},
        {"water_depth_fade", &SunShaftParams::waterDepthFade, 0, 4},
        {"water_travel_fade", &SunShaftParams::waterTravelFade, 0, 4},
    };
    return f;
}

class SunShafts {
public:
    // strength: how much the air glows (0..2); sunColor: the sunlight's colour now; p: the look (g_SunShaftParams)
    void apply(int width, int height, const glm::mat4& invViewProj, const glm::vec3& camera, const glm::vec3& sunDir,
               const glm::vec3& sunColor, float strength, const VoxelVolume& voxels, const SunShaftParams& p);

private:
    rhi::Texture2D m_depth, m_half;
    rhi::RenderTarget m_target;
    rhi::FullscreenPass m_pass;
    rhi::Program m_march, m_comp;
    int m_w = 0, m_h = 0, m_div = 0;
    bool m_failed = false, m_depthOk = true, m_ready = false;
    bool init();
    void resize(int w, int h, int div);
};

// The look now (Lua: sky.set_sun_shafts{...}); back to the defaults when the mods reload.
inline SunShaftParams g_SunShaftParams;
