// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Skybox.h"
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <cmath>
#include <iostream>
#include <algorithm>
#include <cmath>

const char* skyboxVertexShader = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
out vec3 FragPos;

uniform mat4 view;
uniform mat4 projection;

void main() {
    FragPos = aPos;
    // Remove translation from the view matrix so the skybox stays centered on the camera
    mat4 rotView = mat4(mat3(view));
    vec4 clipPos = projection * rotView * vec4(aPos, 1.0);
    // Force z = w so the skybox is always rendered at the maximum depth (far plane)
    gl_Position = clipPos.xyww;
}
)";

const char* skyboxFragmentShader = R"(
#version 330 core
out vec4 FragColor;
in vec3 FragPos;

uniform float u_SunPosY; // ranges from -1.0 (midnight) to +1.0 (noon)
uniform float u_StarDensity;    // 0..1: chance that a sky cell has a star
uniform float u_StarBrightness; // 0 = no stars, 1 = normal
uniform float u_StarSize;       // 1 = normal, under 1 = smaller stars
uniform vec3 u_SunDir;          // toward the sun
uniform float u_SkyBrightness;  // 1 = as is (Lighting Low/High: a little deeper)
uniform float u_SkyHalo;        // the soft glow around the sun (0 = none)
uniform float u_Aurora;         // 0 = none .. 1 = a strong aurora (sky.set_aurora)
uniform vec3  u_AuroraLow;      // its colour at the bottom of the curtains
uniform vec3  u_AuroraHigh;     // and at the top
uniform float u_AuroraSpeed;    // how fast it ripples
uniform float u_AuroraSize;     // how big its folds are
uniform float u_AuroraDir;      // where it hangs (radians, compass: 0 north)
uniform int   u_AuroraNight;    // 1 = only at night
uniform float u_AuroraHaze;     // how much soft glow spreads round the curtains (0 = none)
uniform float u_AuroraPixels;   // the pixel style: square sky pixels, this many across 90 degrees (0 = smooth)
uniform float u_Time;

)" BLOCKSMITH_SKY_GLSL R"(
// The aurora: thin sheets of light hanging over the land like curtains, as the real thing is.
// Each sheet stands over a wandering line on the ground (a ring all round the sky, and a ribbon
// curling overhead), from a lower edge that wanders up and down to far above it. Following the
// line of sight out across the ground, each place it passes through a sheet adds that sheet's light
// at that height - more the longer the sight line runs inside it: faint where a sheet is seen face
// on, bright where it folds and is seen edge on. That, and the sheets overlapping, is what makes
// it look like an aurora rather than a glowing band. Fine streaks run up the sheets; the low colour
// glows at the bright lower edge, fading up into the high colour.
float auroraHash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float auroraNoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(auroraHash(i), auroraHash(i + vec2(1.0, 0.0)), f.x),
               mix(auroraHash(i + vec2(0.0, 1.0)), auroraHash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// the ring: how far (across it) a ground point is from its line; its folds wander slowly
float auroraRing(vec2 p, float t) {
    float r = length(p);
    vec2 a = p / max(r, 1e-4);
    float sz = max(u_AuroraSize, 0.05);
    float f1 = auroraNoise(a * 1.7 / sz + vec2(t * 0.012, 3.0)) * 2.0 - 1.0;
    float f2 = auroraNoise(a * 5.0 / sz + vec2(-t * 0.025, 8.0)) * 2.0 - 1.0;
    float f3 = auroraNoise(a * 13.0 / sz + vec2(t * 0.04, 21.0)) * 2.0 - 1.0;
    return r - 0.62 + f1 * 0.2 + f2 * 0.07 + f3 * 0.02;
}
// the ribbon overhead
float auroraRibbon(vec2 p, float t) {
    float x = p.x / max(u_AuroraSize, 0.05);
    float big = auroraNoise(vec2(x * 0.5 + 17.0 + t * 0.01, 17.0)) * 2.0 - 1.0;
    float mid = auroraNoise(vec2(x * 1.6 - t * 0.03, 21.0)) * 2.0 - 1.0;
    float fine = auroraNoise(vec2(x * 4.5 + t * 0.05, 25.0)) * 2.0 - 1.0;
    return p.y + 0.1 + big * 0.35 + mid * 0.1 + fine * 0.03;
}
// the light a sheet gives at height h (1 = the usual lower edge), at a place along it (s)
void auroraGlow(float h, float s, float seed, float t, inout float lowA, inout float highA, float amount) {
    // the lower edge wanders up and down along the sheet
    float base = 1.0 + 0.35 * auroraNoise(vec2(s * 2.0 + seed, t * 0.02 + seed));
    float k = (h - base) / 2.1;
    if (k < 0.0) return;
    // streaks: fine and sharp, straight up the sheet, shimmering slowly; brightness drifting along it
    float st = auroraNoise(vec2(s * 30.0 + t * 0.06, seed)) * 0.6 + auroraNoise(vec2(s * 75.0 - t * 0.1, seed + 3.0)) * 0.4;
    float streak = 0.15 + 2.0 * pow(st, 3.0);
    float pulse = 0.25 + 0.75 * smoothstep(0.25, 0.75, auroraNoise(vec2(s * 1.3 - t * 0.05, seed + 9.0)));
    float lowGlow = smoothstep(0.0, 0.025, k) * exp(-k * 5.0);
    float highGlow = smoothstep(0.06, 0.35, k) * exp(-(k - 0.3) * 2.8) * 0.45;
    float a = amount * streak * pulse;
    lowA += lowGlow * a;
    highA += highGlow * a;
}
vec3 skyAurora(vec3 d, float t) {
    // The pixel style: one colour per square sky pixel (a fixed grid on the sky, like the stars
    // and the moon's pixels), so it sits with a pixel-art sky
    bool pixel = u_AuroraPixels > 0.0;
    if (pixel) d = normalize((floor(d * u_AuroraPixels) + 0.5) / u_AuroraPixels);
    // turned toward u_AuroraDir
    float ca = cos(-u_AuroraDir), sa = sin(-u_AuroraDir);
    d = vec3(d.x * ca - d.z * sa, d.y, d.x * sa + d.z * ca);
    if (d.y < 0.01) return vec3(0.0);
    t *= u_AuroraSpeed;
    // The line of sight's track across the ground, and how its height grows along it. (Ground
    // distances are scaled: a sheet at height h over ground point p is seen along d.xz / d.y * h * 0.22.)
    float flat_ = length(d.xz);
    vec2 dir = flat_ > 1e-5 ? d.xz / flat_ : vec2(1.0, 0.0);
    float rise = d.y / max(flat_, 1e-5) / 0.22;                       // height per unit of ground distance
    // where the sight line is between the sheets' lowest edge and their top: only there can it meet them
    float s0 = 0.95 / rise, s1 = 3.6 / rise;
    const int N = 48;
    float ds = (s1 - s0) / float(N);
    const float T = 0.05;                                             // how thick a sheet is
    float lowA = 0.0, highA = 0.0;
    float hazeLow = 0.0, hazeHigh = 0.0;     // the soft glow the sheets light the air around them with
    float wr0 = auroraRing(dir * s0, t), wo0 = auroraRibbon(dir * s0, t * 0.8);
    for (int i = 1; i <= N; ++i) {
        float s = s0 + ds * float(i);
        vec2 p = dir * s;
        float wr = auroraRing(p, t), wo = auroraRibbon(p, t * 0.8);
        // The haze: real aurora light spreads into a soft glow round its curtains. Near a sheet (in
        // any direction, not just through it), added up along the sight line: wider and fainter than
        // the sheets, strongest low down, with no streaks.
        {
            float near_ = exp(-wr * wr * 30.0) + 0.75 * exp(-wo * wo * 30.0);
            float hk = (s * rise - 1.1) / 2.1;
            float lowP = smoothstep(-0.12, 0.08, hk) * exp(-max(hk, 0.0) * 3.0);
            float highP = smoothstep(0.05, 0.4, hk) * exp(-max(hk - 0.35, 0.0) * 2.2) * 0.5;
            float w = near_ * ds;
            hazeLow += lowP * w;
            hazeHigh += highP * w;
        }
        // through the ring's sheet between the last step and this one?
        if (wr0 * wr <= 0.0) {
            float f = wr0 / (wr0 - wr);
            float sc = s - ds + ds * f;
            float slope = abs(wr - wr0) / ds;                          // how square on it's crossed
            float inside = min(T / max(slope, 1e-3), 0.6);             // the sight line's length in it
            vec2 pc = dir * sc;
            vec2 a = pc / max(length(pc), 1e-4);
            float along = atan(a.y, a.x) * 1.9;                        // (place along the ring)
            auroraGlow(sc * rise, along, 0.0, t, lowA, highA, inside);
        }
        if (wo0 * wo <= 0.0) {
            float f = wo0 / (wo0 - wo);
            float sc = s - ds + ds * f;
            float slope = abs(wo - wo0) / ds;
            float inside = min(T / max(slope, 1e-3), 0.6) * 0.85;
            vec2 pc = dir * sc;
            auroraGlow(sc * rise, pc.x / max(u_AuroraSize, 0.05), 40.0, t, lowA, highA, inside);
        }
        wr0 = wr; wo0 = wo;
    }
    // (the haze, kept soft: a faint glow even where the sight line runs a long way through it)
    hazeLow *= 0.8 * u_AuroraHaze;
    hazeHigh *= 0.8 * u_AuroraHaze;
    hazeLow = hazeLow / (1.0 + hazeLow * 3.0);
    hazeHigh = hazeHigh / (1.0 + hazeHigh * 3.0);
    float accLow = lowA * 13.0 + hazeLow, accHigh = highA * 13.0 + hazeHigh;
    // (very bright where several sheets line up: rolled off softly, so the colour holds)
    accLow = accLow / (1.0 + accLow * 0.9);
    accHigh = accHigh / (1.0 + accHigh * 0.9);
    if (pixel) {
        // the pixel style, like a hand-drawn texture: each pixel mostly one colour (the stronger),
        // in a few flat steps (spaced closer at the dim end, so faint glow still shows)
        if (accLow >= accHigh) accHigh *= 0.3; else accLow *= 0.3;
        accLow = sqrt(accLow);
        accHigh = sqrt(accHigh);
        accLow = floor(accLow * 5.0 + 0.5) / 5.0;
        accHigh = floor(accHigh * 5.0 + 0.5) / 5.0;
        accLow *= accLow;
        accHigh *= accHigh;
    }
    vec3 acc = u_AuroraLow * accLow + u_AuroraHigh * accHigh;
    // (the brightest parts of the lower edge a little whiter)
    acc += vec3(0.3) * u_AuroraLow * smoothstep(0.55, 0.9, accLow);
    // (thinner near the horizon, where it's far away through more air)
    return acc * 1.5 * smoothstep(0.01, 0.12, d.y);
}
uniform float u_Nebula;
uniform vec3  u_NebulaA;
uniform vec3  u_NebulaB;
uniform float u_NebulaScale;
uniform float u_NebulaSpeed;
uniform float u_Vortex;
uniform vec3  u_VortexDir;
uniform float u_VortexSize;
uniform vec3  u_VortexA;
uniform vec3  u_VortexB;
uniform float u_VortexSpin;
float nHash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float nNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(nHash(i), nHash(i + vec3(1, 0, 0)), f.x), mix(nHash(i + vec3(0, 1, 0)), nHash(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(nHash(i + vec3(0, 0, 1)), nHash(i + vec3(1, 0, 1)), f.x), mix(nHash(i + vec3(0, 1, 1)), nHash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float nFbm(vec3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 5; i++) { s += a * nNoise(p); p = p * 2.03 + vec3(11.7, 3.1, 7.3); a *= 0.5; }
    return s;
}
// Soft drifting nebula clouds: two layers of folded noise in two colours, thicker toward the horizon and in bands.
vec3 skyNebula(vec3 d, float t) {
    vec3 p = d * 2.4 * u_NebulaScale;
    vec3 drift = vec3(t * 0.006, 0.0, t * 0.004) * u_NebulaSpeed;
    float warp = nFbm(p * 0.7 + drift + 5.0);
    float n1 = nFbm(p + warp * 1.6 + drift);
    float n2 = nFbm(p * 1.9 - warp * 1.2 - drift * 1.5 + 9.0);
    float cloud = smoothstep(0.38, 0.85, n1);
    float wisps = smoothstep(0.45, 0.9, n2) * 0.7;
    vec3 col = mix(u_NebulaA, u_NebulaB, smoothstep(0.3, 0.8, n2 + 0.25 * warp)) * (cloud * 0.9 + wisps * 0.6);
    col += vec3(0.9, 0.7, 1.0) * pow(smoothstep(0.7, 1.0, n1 * n2 * 1.8), 2.0) * 0.35;   // bright cores
    return col * (0.35 + 0.65 * smoothstep(-0.1, 0.5, d.y));
}
// The vortex: a black core ringed by a thin bright edge, with spiral arms of colour winding in around it.
vec3 skyVortex(vec3 d, float t, inout float coreMask) {
    vec3 up = abs(u_VortexDir.y) < 0.95 ? vec3(0, 1, 0) : vec3(1, 0, 0);
    vec3 ex = normalize(cross(up, u_VortexDir)), ey = cross(u_VortexDir, ex);
    float c = dot(d, u_VortexDir);
    if (c <= 0.0) return vec3(0.0);
    float ang = acos(clamp(c, -1.0, 1.0));
    float r = ang / max(u_VortexSize, 0.01);
    if (r > 1.6) return vec3(0.0);
    vec2 q = vec2(dot(d, ex), dot(d, ey));
    float th = atan(q.y, q.x);
    float core = 0.26;
    float spin = t * 0.05 * u_VortexSpin;
    float ph = th + log(max(r, 0.05)) * 3.2 - spin;
    float arm = 0.5 + 0.5 * sin(ph * 3.0);
    float tex = nFbm(vec3(cos(ph) * r * 2.4, sin(ph) * r * 2.4, r * 1.5) + 2.0);
    arm = clamp(arm * 0.65 + tex * 0.7, 0.0, 1.0);
    float body = smoothstep(1.25, 0.32, r) * smoothstep(core * 0.95, core * 1.5, r);
    vec3 col = mix(u_VortexA, u_VortexB, arm) * body * (0.25 + 0.9 * arm);
    float rim = exp(-pow((r - core * 1.12) * 16.0, 2.0));                 // the bright photon ring
    col += mix(u_VortexB, vec3(1.0), 0.25) * rim * 0.75;
    col += u_VortexA * exp(-max(r - 0.3, 0.0) * 3.2) * 0.10;             // a wide faint glow around all of it
    coreMask = smoothstep(core * 1.04, core * 0.88, r);
    return col * (1.0 - coreMask);
}
void main() {
    vec3 normalizedDir = normalize(FragPos);
    float y = normalizedDir.y;
    float sunFactor = clamp(u_SunPosY, -1.0f, 1.0f);
    vec3 skyColor = blocksmithSky(normalizedDir, normalize(u_SunDir), u_SkyHalo);

    // Stars: one possible star per cell of a fixed grid on the sky sphere. Each star is a small
    // soft dot of a fixed size, so it stays put and steady when the camera moves or turns
    // (no per-pixel noise, which flickers). Count and brightness come from sky.set_stars in Lua.
    if (y > 0.0f && (sunFactor < 0.15f || u_SkyPalette == 1) && u_StarDensity > 0.0f && u_StarBrightness > 0.0f) {
        const float cells = 90.0f;                        // grid resolution around the sky
        vec3 p = normalizedDir * cells;
        vec3 cell = floor(p);
        float h = fract(sin(dot(cell, vec3(127.1f, 311.7f, 74.7f))) * 43758.5453f);
        if (h < u_StarDensity) {
            // Where in the cell the star sits (kept away from the edges), and how bright it is
            vec3 jitter = vec3(fract(h * 17.13f), fract(h * 31.71f), fract(h * 57.37f));
            vec3 starPos = cell + 0.25f + 0.5f * jitter;
            float d = length(p - starPos);
            float size = (0.15f + 0.08f * fract(h * 91.3f)) * u_StarSize; // in cells (a few pixels: big enough not to shimmer)
            float dotShape = 1.0f - smoothstep(size * 0.4f, size, d);
            float brightness = 0.45f + 0.55f * fract(h * 7.77f);
            float nightIntensity = u_SkyPalette == 1 ? 1.0f : clamp((-sunFactor + 0.15f) * 2.5f, 0.0f, 1.0f);
            float horizonFade = smoothstep(0.0f, 0.25f, y);   // fewer, dimmer stars near the horizon
            skyColor += vec3(dotShape * brightness * nightIntensity * horizonFade * u_StarBrightness);
        }
    }


    if (u_Nebula > 0.0f) skyColor += skyNebula(normalizedDir, u_Time) * u_Nebula;
    if (u_Vortex > 0.0f) {
        float coreMask = 0.0f;
        vec3 v = skyVortex(normalizedDir, u_Time, coreMask);
        skyColor = mix(skyColor, vec3(0.01f, 0.0f, 0.02f), coreMask * min(u_Vortex, 1.0f));
        skyColor += v * u_Vortex;
    }

    // The aurora (night only: it fades out as the sky gets light)
    if (u_Aurora > 0.0f && y > 0.0f) {
        float night = u_AuroraNight == 1 ? clamp((-sunFactor + 0.05f) * 4.0f, 0.0f, 1.0f) : 1.0f;
        if (night > 0.0f) skyColor += skyAurora(normalizedDir, u_Time) * u_Aurora * night;
    }

    // (dimmer and a touch richer in colour, for Lighting Low/High)
    if (u_SkyBrightness < 0.999f) {
        float l = dot(skyColor, vec3(0.299f, 0.587f, 0.114f));
        skyColor = max(mix(vec3(l), skyColor, 1.0f + (1.0f - u_SkyBrightness) * 1.2f), vec3(0.0f)) * u_SkyBrightness;
    }
    FragColor = vec4(skyColor, 1.0f);
}
)";

// The picture layers: one pass each over the same cube
static const char* skyLayerFragmentShader = R"(
#version 330 core
out vec4 FragColor;
in vec3 FragPos;
uniform sampler2D u_Tex;
uniform int   u_Dome;
uniform vec3  u_Dir;
uniform float u_Size;       // half the angular width (radians)
uniform float u_Aspect;
uniform float u_Rot;        // radians
uniform vec3  u_Color;
uniform float u_Strength;
uniform int   u_Blend;
uniform float u_Frames;
uniform float u_Frame;
uniform float u_Pulse;
uniform float u_PulseSpeed;
uniform float u_Time;
void main() {
    vec3 d = normalize(FragPos);
    vec2 uv;
    if (u_Dome == 1) {
        float lon = atan(d.x, -d.z) / 6.2831853 + 0.5 + u_Rot / 6.2831853;
        float lat = asin(clamp(d.y, -1.0, 1.0)) / 3.14159265 + 0.5;
        uv = vec2(lon, 1.0 - lat);
    } else {
        vec3 up = abs(u_Dir.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        vec3 ex = normalize(cross(up, u_Dir)), ey = cross(u_Dir, ex);
        float c = dot(d, u_Dir);
        if (c <= 0.02) discard;
        vec2 q = vec2(dot(d, ex), dot(d, ey)) / c / tan(u_Size);
        float cr = cos(u_Rot), sr = sin(u_Rot);
        q = vec2(q.x * cr + q.y * sr, -q.x * sr + q.y * cr);
        q.x /= max(u_Aspect, 0.01);
        if (abs(q.x) > 1.0 || abs(q.y) > 1.0) discard;
        uv = vec2(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
    }
    if (u_Frames > 1.0) uv.y = (uv.y + floor(u_Frame)) / u_Frames;
    vec4 t = texture(u_Tex, uv);
    float pulse = 1.0 + u_Pulse * sin(u_Time * u_PulseSpeed);
    vec3 col = t.rgb * u_Color * u_Strength * pulse;
    if (u_Blend == 0) FragColor = vec4(col * t.a, 1.0);
    else FragColor = vec4(col, t.a * min(u_Strength, 1.0));
}
)";

void Skybox::init() {
    static const float skyboxVertices[] = {
        -1.0f,  1.0f, -1.0f, -1.0f, -1.0f, -1.0f,  1.0f, -1.0f, -1.0f,
         1.0f, -1.0f, -1.0f,  1.0f,  1.0f, -1.0f, -1.0f,  1.0f, -1.0f,
        -1.0f, -1.0f,  1.0f, -1.0f, -1.0f, -1.0f, -1.0f,  1.0f, -1.0f,
        -1.0f,  1.0f, -1.0f, -1.0f,  1.0f,  1.0f, -1.0f, -1.0f,  1.0f,
         1.0f, -1.0f, -1.0f,  1.0f, -1.0f,  1.0f,  1.0f,  1.0f,  1.0f,
         1.0f,  1.0f,  1.0f,  1.0f,  1.0f, -1.0f,  1.0f, -1.0f, -1.0f,
        -1.0f, -1.0f,  1.0f,  1.0f, -1.0f,  1.0f,  1.0f,  1.0f,  1.0f,
         1.0f,  1.0f,  1.0f, -1.0f,  1.0f,  1.0f, -1.0f, -1.0f,  1.0f,
        -1.0f,  1.0f, -1.0f,  1.0f,  1.0f, -1.0f,  1.0f,  1.0f,  1.0f,
         1.0f,  1.0f,  1.0f, -1.0f,  1.0f,  1.0f, -1.0f,  1.0f, -1.0f,
        -1.0f, -1.0f, -1.0f, -1.0f, -1.0f,  1.0f,  1.0f, -1.0f, -1.0f,
         1.0f, -1.0f, -1.0f, -1.0f, -1.0f,  1.0f,  1.0f, -1.0f,  1.0f
    };
    m_cube.setLayout(3, { {0, 3, 0} });
    m_cube.setData(skyboxVertices, sizeof(skyboxVertices) / sizeof(float));
    m_sky.create("Skybox", skyboxVertexShader, skyboxFragmentShader);
    m_layer.create("SkyLayer", skyboxVertexShader, skyLayerFragmentShader);
}

void Skybox::render(const glm::mat4& view, const glm::mat4& projection, float sunPosY) {
    rhi::setDepthFuncLessEqual(true);   // the sky passes the depth test at the far plane
    rhi::setDepthWrite(false);          // and doesn't write depth, so it stays behind everything
    rhi::setCull(false);                // (inner cube faces must render)

    m_sky.use();
    m_sky.setMat4("view", glm::value_ptr(view));
    m_sky.setMat4("projection", glm::value_ptr(projection));
    m_sky.setFloat("u_SunPosY", sunPosY);
    {
        glm::vec3 sd = sunDirection;
        if (glm::dot(sd, sd) < 1e-6f) sd = glm::vec3(0.0f, sunPosY, 0.0f);
        sd.y = sunPosY;            // (the height always matches the time given)
        if (glm::dot(sd, sd) < 1e-6f) sd = glm::vec3(1.0f, 0.0f, 0.0f);
        m_sky.setVec3("u_SunDir", sd.x, sd.y, sd.z);
    }
    m_sky.setFloat("u_StarDensity", starDensity);
    m_sky.setFloat("u_StarBrightness", starBrightness);
    m_sky.setFloat("u_StarSize", starSize);
    m_sky.setFloat("u_SkyBrightness", brightness);
    m_sky.setFloat("u_SkyHalo", sunHalo);
    m_sky.setFloat("u_Aurora", aurora);
    m_sky.setVec3("u_AuroraLow", auroraLow.r, auroraLow.g, auroraLow.b);
    m_sky.setVec3("u_AuroraHigh", auroraHigh.r, auroraHigh.g, auroraHigh.b);
    m_sky.setFloat("u_AuroraSpeed", auroraSpeed);
    m_sky.setFloat("u_AuroraSize", auroraSize);
    m_sky.setFloat("u_AuroraDir", glm::radians(auroraDirection));
    m_sky.setInt("u_AuroraNight", auroraNightOnly ? 1 : 0);
    m_sky.setFloat("u_AuroraPixels", auroraPixels);
    m_sky.setFloat("u_AuroraHaze", auroraHaze);
    m_sky.setFloat("u_Time", time);
    setSkyLookUniforms(m_sky);
    m_cube.drawTriangles();

    // The picture layers (sky.set_layer), in order, over the sky
    if (!g_SkyLayers.empty() && m_layer.valid()) {
        std::vector<const SkyLayer*> order;
        for (const SkyLayer& l : g_SkyLayers) if (l.tex) order.push_back(&l);
        std::stable_sort(order.begin(), order.end(), [](const SkyLayer* a, const SkyLayer* b) { return a->order < b->order; });
        m_layer.use();
        m_layer.setMat4("view", glm::value_ptr(view));
        m_layer.setMat4("projection", glm::value_ptr(projection));
        m_layer.setFloat("u_Time", time);
        m_layer.setInt("u_Tex", 0);
        for (const SkyLayer* l : order) {
            rhi::setBlend(l->blend == 0 ? rhi::Blend::Additive : rhi::Blend::Alpha);
            l->tex->bind(0);
            m_layer.setInt("u_Dome", l->dome ? 1 : 0);
            m_layer.setVec3("u_Dir", l->dir.x, l->dir.y, l->dir.z);
            m_layer.setFloat("u_Size", std::min(l->size * 0.5f, 1.45f));
            m_layer.setFloat("u_Aspect", l->aspect);
            m_layer.setFloat("u_Rot", glm::radians(l->rotation + l->spin * time));
            m_layer.setVec3("u_Color", l->color.r, l->color.g, l->color.b);
            m_layer.setFloat("u_Strength", l->strength);
            m_layer.setInt("u_Blend", l->blend);
            m_layer.setFloat("u_Frames", static_cast<float>(l->frames));
            m_layer.setFloat("u_Frame", l->frameTime > 0.0f && l->frames > 1 ? std::fmod(time / l->frameTime, static_cast<float>(l->frames)) : 0.0f);
            m_layer.setFloat("u_Pulse", l->pulse);
            m_layer.setFloat("u_PulseSpeed", l->pulseSpeed);
            m_cube.drawTriangles();
        }
        rhi::setBlend(rhi::Blend::None);
    }

    // Restore default states
    rhi::setCull(true);
    rhi::setDepthWrite(true);
    rhi::setDepthFuncLessEqual(false);
}
