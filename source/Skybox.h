// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "rhi/Rhi.h"
#include <memory>
#include <glm/glm.hpp>
#include <vector>
#include <string>

// A game's own sky (sky.set_palette / set_nebula / set_vortex): colours for the sky from the horizon up, drifting nebula clouds and
// a huge swirling vortex, in place of the day/night sky. The fog takes the same colours, so far-off land melts into it.
struct SkyLook {
    bool palette = false;
    glm::vec3 zenith{ 0.10f, 0.04f, 0.25f }, mid{ 0.30f, 0.12f, 0.45f }, horizon{ 0.55f, 0.30f, 0.65f }, below{ 0.10f, 0.06f, 0.20f };
    float nebula = 0.0f;                       // 0 = none .. 1
    glm::vec3 nebulaA{ 0.45f, 0.15f, 0.75f }, nebulaB{ 0.10f, 0.55f, 0.65f };
    float nebulaScale = 1.0f, nebulaSpeed = 1.0f;
    float vortex = 0.0f;                       // 0 = none .. 1
    glm::vec3 vortexDir{ 0.0f, 0.6f, -0.8f };  // toward it (normalised)
    float vortexSize = 0.45f;                  // outer radius, radians
    glm::vec3 vortexA{ 0.55f, 0.15f, 0.95f }, vortexB{ 0.95f, 0.45f, 1.0f };
    float vortexSpin = 1.0f;
};
inline SkyLook g_SkyLook;

// A picture in the sky (sky.set_layer): a sprite (a moon, a planet, a vortex a mod painted) or a dome (a whole painted sky wrapped
// round you), drawn over the sky and under the world. Several can be on at once; they draw in `order`.
struct SkyLayer {
    std::string id;
    std::unique_ptr<rhi::Texture2D> tex;       // the picture (made by sky.set_layer)
    int texW = 0, texH = 0;
    bool dome = false;
    glm::vec3 dir{ 0.0f, 0.6f, -0.8f };        // toward the middle of a sprite
    float size = 0.4f;                         // a sprite's angular width, radians
    float aspect = 1.0f;                       // width / height
    float rotation = 0.0f, spin = 0.0f;        // degrees, degrees per second
    glm::vec3 color{ 1.0f, 1.0f, 1.0f };
    float strength = 1.0f;
    int blend = 0;                             // 0 = add light, 1 = normal transparency
    float pulse = 0.0f, pulseSpeed = 1.0f;     // brightness breathes by this much
    int frames = 1;                            // a vertical strip of square frames
    float frameTime = 0.0f;                    // seconds per frame (0 = frame 1 only)
    int order = 0;
};
inline std::vector<SkyLayer> g_SkyLayers;
// The game's own sky (g_SkyLook) into a shader that includes BLOCKSMITH_SKY_GLSL. `P` is an rhi::Program or rhi::ProgramView.
template <class P> void setSkyLookUniforms(const P& p) {
    const SkyLook& k = g_SkyLook;
    p.setInt("u_SkyPalette", k.palette ? 1 : 0);
    p.setVec3("u_SkyZenith", k.zenith.r, k.zenith.g, k.zenith.b);
    p.setVec3("u_SkyMid", k.mid.r, k.mid.g, k.mid.b);
    p.setVec3("u_SkyHorizon", k.horizon.r, k.horizon.g, k.horizon.b);
    p.setVec3("u_SkyBelow", k.below.r, k.below.g, k.below.b);
    p.setFloat("u_Nebula", k.nebula);
    p.setVec3("u_NebulaA", k.nebulaA.r, k.nebulaA.g, k.nebulaA.b);
    p.setVec3("u_NebulaB", k.nebulaB.r, k.nebulaB.g, k.nebulaB.b);
    p.setFloat("u_NebulaScale", k.nebulaScale);
    p.setFloat("u_NebulaSpeed", k.nebulaSpeed);
    p.setFloat("u_Vortex", k.vortex);
    p.setVec3("u_VortexDir", k.vortexDir.x, k.vortexDir.y, k.vortexDir.z);
    p.setFloat("u_VortexSize", k.vortexSize);
    p.setVec3("u_VortexA", k.vortexA.r, k.vortexA.g, k.vortexA.b);
    p.setVec3("u_VortexB", k.vortexB.r, k.vortexB.g, k.vortexB.b);
    p.setFloat("u_VortexSpin", k.vortexSpin);
}

class Skybox {
public:
    Skybox() = default;

    void init();
    void render(const glm::mat4& view, const glm::mat4& projection, float sunPosY);
    // Which way the sun is (the sunset glow is on its side of the sky). Set before render.
    glm::vec3 sunDirection{ 0.0f, 1.0f, 0.0f };
    // The soft glow around the sun: 0 = none (the standard look), 1 = Lighting Low/High
    float sunHalo = 0.0f;

    // Stars (set from Lua with sky.set_stars): chance per sky cell (0..1) and brightness (0 = off)
    float starDensity = 0.06f;
    float starBrightness = 0.9f;
    float starSize = 1.0f;          // (sky.set_stars) 1 = normal
    // How bright the sky is drawn (1 = as is). Lighting Low/High set it a little lower and
    // deeper, so the sky sits right with the land's realistic light instead of washing it out.
    float brightness = 1.0f;
    // The aurora (sky.set_aurora): how strong (0 = none), its colours low and high in the
    // curtains, and the time (seconds) that moves them. It shows only at night.
    float aurora = 0.0f;
    glm::vec3 auroraLow{ 0.30f, 0.95f, 0.82f };
    glm::vec3 auroraHigh{ 0.55f, 0.34f, 1.00f };
    float auroraSpeed = 1.0f;        // how fast the curtains ripple
    float auroraSize = 1.0f;         // how big the folds are
    float auroraDirection = 0.0f;    // where in the sky it hangs: compass degrees (0 north, 90 east)
    bool auroraNightOnly = true;     // false: by day too (a strange dimension's sky)
    float auroraHaze = 1.0f;         // the soft glow round the curtains (0 = none, 1 = normal, up to 3)
    float auroraPixels = 0.0f;       // the pixel style: sky pixels across 90 degrees (0 = smooth)
    float time = 0.0f;

private:
    rhi::VertexBuffer m_cube;
    rhi::Program m_sky, m_layer;
};
// GLSL: the sky's colour looking along `d` (normalised) with the sun toward `sunDir`, without
// stars. Shared by the sky and the world's fog, so far-off land fades into exactly the sky
// behind it (no hard edge where the loaded world ends).
#define BLOCKSMITH_SKY_GLSL R"(
uniform int  u_SkyPalette;            // 1 = the game's own sky colours (sky.set_palette)
uniform vec3 u_SkyZenith;
uniform vec3 u_SkyMid;
uniform vec3 u_SkyHorizon;
uniform vec3 u_SkyBelow;
vec3 blocksmithPaletteSky(vec3 d) {
    float y = d.y;
    float t = clamp(y, 0.0, 1.0);
    vec3 c = mix(u_SkyHorizon, u_SkyMid, smoothstep(0.0, 0.40, t));
    c = mix(c, u_SkyZenith, smoothstep(0.30, 1.0, t));
    c += u_SkyHorizon * exp(-abs(y) * 7.0) * 0.22;           // a glowing haze band on the horizon
    if (y < 0.0) c = mix(c, u_SkyBelow, clamp(-y * 3.0, 0.0, 1.0));
    return c;
}
// halo: the soft glow around the sun (0 = none, the standard look; 1 with Lighting Low/High)
vec3 blocksmithSky(vec3 d, vec3 sunDir, float halo) {
    if (u_SkyPalette == 1) return blocksmithPaletteSky(d);
    float y = d.y;
    vec3 dayZenith    = vec3(0.32, 0.52, 0.90);
    vec3 dayHorizon   = vec3(0.62, 0.76, 0.94);
    vec3 sunsetZenith = vec3(0.14, 0.17, 0.34);
    vec3 nightZenith  = vec3(0.01, 0.012, 0.035);
    vec3 nightHorizon = vec3(0.03, 0.04, 0.09);
    // Around sunset the glow is on the sun's side of the sky: orange there, a cooler dusky
    // violet-blue the other way round
    vec2 hd = d.xz, hs = sunDir.xz;
    float toward = 0.5;
    if (dot(hd, hd) > 1e-6 && dot(hs, hs) > 1e-6) toward = dot(normalize(hd), normalize(hs)) * 0.5 + 0.5;
    vec3 sunsetHorizon = mix(vec3(0.46, 0.42, 0.58), vec3(0.96, 0.52, 0.24), toward * toward);
    vec3 sunsetBand    = mix(vec3(0.20, 0.12, 0.24), vec3(0.55, 0.22, 0.20), toward * toward);

    float sunFactor = clamp(sunDir.y, -1.0, 1.0);
    vec3 topColor, horizonColor;
    if (sunFactor > 0.0) {
        float t = clamp(sunFactor * 2.0 - 1.0, 0.0, 1.0);
        float t2 = smoothstep(0.0, 0.35, sunFactor);        // the horizon clears quickly after sunrise
        topColor     = mix(sunsetZenith, dayZenith, t);
        horizonColor = mix(sunsetHorizon, dayHorizon, t2);
    } else {
        float t = clamp(-sunFactor * 2.0, 0.0, 1.0);
        topColor     = mix(sunsetZenith, nightZenith, t);
        horizonColor = mix(sunsetHorizon, nightHorizon, t);
    }
    float altitude = clamp(y, 0.0, 1.0);
    vec3 skyColor = mix(horizonColor, topColor, pow(altitude, 0.55));
    float horizonGlow = exp(-abs(y) * 4.0);
    float sunsetIntensity = max(0.0, 1.0 - abs(sunFactor) * 3.33);
    skyColor += sunsetBand * horizonGlow * sunsetIntensity;
    skyColor += horizonColor * horizonGlow * 0.2 * (1.0 - sunsetIntensity);
    // A soft bright halo around the sun (wider and warmer when it's low)
    float cs = max(dot(d, sunDir), 0.0);
    float sunUp = smoothstep(-0.15, 0.05, sunFactor);
    vec3 haloCol = mix(vec3(1.0, 0.55, 0.25), vec3(1.0, 0.95, 0.85), smoothstep(0.0, 0.4, sunFactor));
    skyColor += haloCol * (pow(cs, 6.0) * 0.22 + pow(cs, 48.0) * 0.25) * sunUp * halo;
    // Below the horizon (seen where the land isn't loaded yet, or from high up): the horizon's
    // own colour, a little deeper - not black in the middle of the day
    if (y < 0.0) skyColor = mix(skyColor, horizonColor * 0.8, clamp(-y * 2.0, 0.0, 1.0));
    return skyColor;
}
)"
