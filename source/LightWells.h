// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Light wells: volumetric shafts of coloured light that fall from a fixed point (a ceiling lens, a stained-glass window, a
// crystal, a lamp) in a straight, possibly tilted, line - drawn by ONE fullscreen pass, not by blocks.
//
// For every pixel the view ray is clipped against each well's cone (analytic ray / cylinder test, then a short march inside),
// stopping where the scene is (the depth buffer), so beams pass behind pillars and islands and are cut by them. Inside the
// cone the light has
//   * a soft edge and a fade along its length (it dies out before it reaches the floor),
//   * long thin striations that drift slowly (like light through dusty air),
//   * a chromatic split across its width: warm gold in the core, prism cyan (#4ECDC4) in the middle, magenta-violet at the
//     rim (the "dispersion" of a prism), and a slow rainbow shift along its length,
//   * dust motes that glitter inside it,
// and where the cone meets something solid (an island, a temple roof, the floor) that surface is lit by a pool of coloured
// light with a moving caustic pattern. Nothing here reads the voxel world: it runs the same at any lighting quality.
//
// The wells come from Lua - the game says where they are, the engine only draws them:
//   sky.set_light_wells{ strength = 1, wells = { {x=, y=, z=, radius=8, length=70, dir={0.1,-1,0.05}, phase=0.3}, ... } }
//   (the list must be refreshed at least every 3 seconds or the beams switch off - a mod that stops calling it can't leave
//    stale beams behind; see games/craft_and_ruin/mods/prism/lightwells.lua for the one that does it each frame)
// Every number of the look is DATA (LightWellParams, also set from sky.set_light_wells and listed in mods/base/lightwells.lua).
// Drawing goes through the rendering layer (rhi/Rhi.h): no OpenGL calls in this module.

#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <string>
#include <vector>

struct LightWell {
    glm::vec3 pos{0.0f};                    // the centre of the lens (where the light starts)
    float radius = 8.0f;                    // blocks, at the lens
    glm::vec3 dir{0.0f, -1.0f, 0.0f};       // which way the light travels (normalised when drawn)
    float length = 70.0f;                   // blocks until it has faded out completely
    float phase = 0.0f;                     // any number: makes this well's striations and motes differ from the next
    float intensity = 1.0f;                 // 0..4, this well's own brightness
};

struct LightWellParams {
    float strength = 1.0f;          // overall amount (0 = off, up to 3)
    float steps = 14;               // samples inside each cone (4..48)
    float resolutionDivisor = 2;    // drawn at 1/n of the screen size (1..4)
    float blur = 1.2f;              // softness of the upscale, in pixels of the small image (0.5..3)
    float gain = 0.15f;            // brightness of the light in the air
    float widen = 0.55f;            // the cone gets this much wider by the end of its length (0 = a straight column)
    float softness = 0.55f;         // how soft the edge is: 0 = hard, 1 = fades from the very middle
    float striation = 0.55f;        // 0..1: how streaky the light is (0 = a smooth cone)
    float dispersion = 1.0f;        // 0..1: how far the colours split across the beam (0 = one colour)
    float poolGain = 0.55f;         // brightness of the lit patch where the light lands on a surface
    float moteGain = 1.4f;          // brightness of the dust motes (0 = none)
    float fogDensity = 0.0042f;     // the haze between you and the light dims it (so it matches the world's fog)
    float flowSpeed = 0.08f;        // how fast the striations drift
    float adaptive = 1.0f;          // 1 = the beams lower their own cost (fewer steps, smaller image) when frames run long, and
                                    // restore it when there is room again; 0 = always the exact steps / resolution above
    float targetFps = 60.0f;        // the frame rate the adaptive mode tries to hold (24..240)
    glm::vec3 coreColor = glm::vec3(1.00f, 0.84f, 0.50f);     // warm gold, in the middle of the beam
    glm::vec3 midColor = glm::vec3(0.306f, 0.804f, 0.769f);    // prism cyan #4ECDC4
    glm::vec3 rimColor = glm::vec3(0.78f, 0.36f, 0.95f);      // magenta-violet at the rim
};

struct LightWellField { const char* name; float LightWellParams::*member; float lo, hi; };
inline const std::vector<LightWellField>& lightWellFields() {
    static const std::vector<LightWellField> f = {
        {"steps", &LightWellParams::steps, 4, 48},
        {"resolution_divisor", &LightWellParams::resolutionDivisor, 1, 4},
        {"blur", &LightWellParams::blur, 0.5f, 3},
        {"gain", &LightWellParams::gain, 0, 2},
        {"widen", &LightWellParams::widen, 0, 2},
        {"softness", &LightWellParams::softness, 0, 1},
        {"striation", &LightWellParams::striation, 0, 1},
        {"dispersion", &LightWellParams::dispersion, 0, 1},
        {"pool_gain", &LightWellParams::poolGain, 0, 4},
        {"mote_gain", &LightWellParams::moteGain, 0, 8},
        {"fog_density", &LightWellParams::fogDensity, 0, 0.1f},
        {"flow_speed", &LightWellParams::flowSpeed, 0, 2},
        {"adaptive", &LightWellParams::adaptive, 0, 1},
        {"target_fps", &LightWellParams::targetFps, 24, 240},
    };
    return f;
}

class LightWells {
public:
    static constexpr int kMax = 12;

    // Replaces the list (Lua: sky.set_light_wells). `now` is the clock in seconds; the beams stay for 3 s from it.
    void set(std::vector<LightWell> w, double now) {
        if (w.size() > static_cast<size_t>(kMax)) w.resize(kMax);
        m_wells = std::move(w);
        m_stamp = now;
    }
    void clear() { m_wells.clear(); }
    bool active(double now) const { return !m_wells.empty() && now - m_stamp < 3.0 && params.strength > 0.0f; }
    const std::vector<LightWell>& wells() const { return m_wells; }
    LightWellParams params;
    // 0 = full quality ... 3 = cheapest (set by the adaptive governor, see govern())
    int quality() const { return m_level; }

    // time: seconds (animates the striations and motes); fogTint: colour of the world's fog, added to nothing - only used to
    // dim the beams with distance the way the world is dimmed
    void apply(int width, int height, const glm::mat4& invViewProj, const glm::vec3& camera, float time) {
        if (width <= 0 || height <= 0 || m_wells.empty() || !init()) return;
        govern(time);
        static const float kStepScale[4] = {1.0f, 0.7f, 0.5f, 0.35f};
        static const int kDivAdd[4] = {0, 0, 1, 2};
        const int div = std::clamp(static_cast<int>(std::lround(params.resolutionDivisor)) + kDivAdd[m_level], 1, 4);
        const int steps = std::clamp(static_cast<int>(std::lround(params.steps * kStepScale[m_level])), 4, 48);
        resize(width, height, div);
        if (m_depthOk) {
            m_depth.bind(0);
            if (!m_depth.copyFromTarget(width, height)) {
                m_depthOk = false;
                std::cerr << "[LightWells] can't copy the depth buffer here: light wells are off" << std::endl;
            }
        }
        if (!m_depthOk) return;

        float a[kMax * 4], b[kMax * 4], c[kMax * 4];
        const int n = static_cast<int>(m_wells.size());
        for (int i = 0; i < kMax; ++i) {
            if (i < n) {
                const LightWell& w = m_wells[i];
                const glm::vec3 d = glm::length(w.dir) > 1e-4f ? glm::normalize(w.dir) : glm::vec3(0, -1, 0);
                a[i*4+0] = w.pos.x; a[i*4+1] = w.pos.y; a[i*4+2] = w.pos.z; a[i*4+3] = std::max(0.5f, w.radius);
                b[i*4+0] = d.x; b[i*4+1] = d.y; b[i*4+2] = d.z; b[i*4+3] = std::max(1.0f, w.length);
                c[i*4+0] = w.phase; c[i*4+1] = std::clamp(w.intensity, 0.0f, 4.0f); c[i*4+2] = 0; c[i*4+3] = 0;
            } else {
                for (int k = 0; k < 4; ++k) a[i*4+k] = b[i*4+k] = c[i*4+k] = 0.0f;
                b[i*4+3] = 1.0f; a[i*4+3] = 1.0f;
            }
        }

        rhi::StateScope scope;
        rhi::apply(rhi::PassState{});
        m_pass.begin();
        m_target.bind();
        m_march.use();
        m_depth.bind(0);
        m_march.setInt("depthTex", 0);
        m_march.setMat4("invViewProj", glm::value_ptr(invViewProj));
        m_march.setVec3("cameraPos", camera.x, camera.y, camera.z);
        m_march.setInt("u_Count", n);
        m_march.setVec4Array("u_WA", a, kMax);
        m_march.setVec4Array("u_WB", b, kMax);
        m_march.setVec4Array("u_WC", c, kMax);
        m_march.setInt("u_Steps", steps);
        m_march.setFloat("u_Time", time);
        m_march.setFloat("u_Strength", params.strength);
        m_march.setFloat("u_Gain", params.gain);
        m_march.setFloat("u_Widen", params.widen);
        m_march.setFloat("u_Soft", params.softness);
        m_march.setFloat("u_Stri", params.striation);
        m_march.setFloat("u_Disp", params.dispersion);
        m_march.setFloat("u_Pool", params.poolGain);
        m_march.setFloat("u_Mote", params.moteGain);
        m_march.setFloat("u_Fog", params.fogDensity);
        m_march.setFloat("u_Flow", params.flowSpeed);
        m_march.setVec3("u_Core", params.coreColor.r, params.coreColor.g, params.coreColor.b);
        m_march.setVec3("u_Mid", params.midColor.r, params.midColor.g, params.midColor.b);
        m_march.setVec3("u_Rim", params.rimColor.r, params.rimColor.g, params.rimColor.b);
        m_pass.draw();

        rhi::RenderTarget::bindScreen();
        scope.restoreViewport();
        rhi::PassState add;
        add.blend = rhi::Blend::Additive;
        rhi::apply(add);
        m_comp.use();
        m_half.bind(0);
        m_comp.setInt("src", 0);
        m_comp.setVec2("texel", static_cast<float>(div) / width, static_cast<float>(div) / height);
        m_comp.setFloat("blur", params.blur);
        m_pass.draw();
    }

private:
    // The frame-rate governor. Each call to apply() is one frame, so the gap between calls is the frame time. When frames run
    // clearly over the target for a moment, drop a quality level (cheaper beams); when they have run well under it for a
    // while, climb back. Climbing waits longer each time a climb was followed by a drop, so it settles instead of flapping.
    void govern(float now) {
        const double dt = now - m_lastT;
        m_lastT = now;
        if (params.adaptive < 0.5f) { m_level = 0; return; }
        if (dt <= 0.0 || dt > 0.25) return;                       // first frame after a pause: ignore
        const double target = 1.0 / std::clamp(static_cast<double>(params.targetFps), 24.0, 240.0);
        m_ema += (dt - m_ema) * 0.08;                              // ~12 frames of smoothing
        if (m_ema <= 0.0) m_ema = dt;
        const double since = now - m_changeT;
        if (m_ema > target * 1.2 && since > 0.7 && m_level < 3) {
            if (since < m_climbWait + 2.0 && m_climbedAt > 0.0) m_climbWait = std::min(60.0, m_climbWait * 2.0);  // we climbed too soon
            ++m_level; m_changeT = now;
        } else if (m_ema < target * 0.85 && since > m_climbWait && m_level > 0) {
            --m_level; m_changeT = now; m_climbedAt = now;
        }
    }
    int m_level = 0;
    double m_ema = 0.0, m_lastT = -1e9, m_changeT = -1e9, m_climbedAt = 0.0, m_climbWait = 4.0;

    std::vector<LightWell> m_wells;
    double m_stamp = -1e9;
    rhi::Texture2D m_depth, m_half;
    rhi::RenderTarget m_target;
    rhi::FullscreenPass m_pass;
    rhi::Program m_march, m_comp;
    int m_w = 0, m_h = 0, m_div = 0;
    bool m_failed = false, m_depthOk = true, m_ready = false;

    static const char* vs() {
        return R"(
#version 330 core
const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 uv;
void main() { uv = P[gl_VertexID] * 0.5 + 0.5; gl_Position = vec4(P[gl_VertexID], 0.0, 1.0); }
)";
    }
    // The volumetric shader. (docs/guides/prism_light_wells.md walks through it.)
    static const char* fsMarch() {
        return R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D depthTex;
uniform mat4 invViewProj;
uniform vec3 cameraPos;
uniform int u_Count;
uniform vec4 u_WA[12];     // xyz = lens centre, w = radius at the lens
uniform vec4 u_WB[12];     // xyz = direction the light travels (unit), w = length
uniform vec4 u_WC[12];     // x = phase, y = intensity
uniform int u_Steps;
uniform float u_Time, u_Strength, u_Gain, u_Widen, u_Soft, u_Stri, u_Disp, u_Pool, u_Mote, u_Fog, u_Flow;
uniform vec3 u_Core, u_Mid, u_Rim;

float hash11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash31(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float vn(float x) { float i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(hash11(i), hash11(i + 1.0), f); }

// the colour across the beam: warm gold in the core -> prism cyan -> magenta-violet at the rim
vec3 prism(float r, float shift) {
    float t = clamp(r + shift, 0.0, 1.0);
    vec3 c = mix(u_Core, u_Mid, smoothstep(0.12, 0.50, t));
    c = mix(c, u_Rim, smoothstep(0.58, 0.98, t));
    return mix(u_Mid, c, u_Disp);
}

void main() {
    float d = texture(depthTex, uv).r;
    vec4 w4 = invViewProj * vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    vec3 end = w4.xyz / w4.w;
    vec3 ray = end - cameraPos;
    float dist = length(ray);
    ray /= max(dist, 1e-4);
    bool hit = d < 0.99999;
    if (!hit) dist = 600.0;
    float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    vec3 sum = vec3(0.0);
    for (int i = 0; i < u_Count; ++i) {
        vec3 O = u_WA[i].xyz;
        float R0 = u_WA[i].w;
        vec3 D = u_WB[i].xyz;
        float L = u_WB[i].w;
        float seed = u_WC[i].x;
        float inten = u_WC[i].y;
        float Rmax = R0 * (1.0 + u_Widen) * 1.05;
        // ray against the infinite cylinder of radius Rmax round the axis (the cone sits inside it)
        vec3 oc = cameraPos - O;
        float rd = dot(ray, D), od = dot(oc, D);
        vec3 rp = ray - D * rd, op = oc - D * od;
        float qa = dot(rp, rp), qb = dot(rp, op), qc = dot(op, op) - Rmax * Rmax;
        float t0, t1;
        if (qa < 1e-6) { if (qc > 0.0) continue; t0 = 0.0; t1 = dist; }
        else {
            float disc = qb * qb - qa * qc;
            if (disc <= 0.0) continue;
            float sq = sqrt(disc);
            t0 = (-qb - sq) / qa; t1 = (-qb + sq) / qa;
        }
        // keep only the part between the lens (s = 0) and the end of the light (s = L)
        if (abs(rd) > 1e-5) {
            float ta = (0.0 - od) / rd, tb = (L - od) / rd;
            t0 = max(t0, min(ta, tb)); t1 = min(t1, max(ta, tb));
        } else if (od < 0.0 || od > L) continue;
        t0 = max(t0, 0.0); t1 = min(t1, dist);
        if (t1 <= t0) continue;
        vec3 B1 = normalize(cross(D, abs(D.y) > 0.9 ? vec3(1, 0, 0) : vec3(0, 1, 0)));
        vec3 B2 = cross(D, B1);
        float stepLen = (t1 - t0) / float(u_Steps);
        vec3 acc = vec3(0.0);
        for (int k = 0; k < u_Steps; ++k) {
            float t = t0 + (float(k) + jitter) * stepLen;
            vec3 p = cameraPos + ray * t;
            vec3 rel = p - O;
            float s = dot(rel, D);
            float sn = clamp(s / L, 0.0, 1.0);
            vec3 q = rel - D * s;
            float rad = R0 * (1.0 + u_Widen * sn);
            float r = length(q) / rad;
            if (r >= 1.0) continue;
            float edge = smoothstep(1.0, mix(0.9, 0.05, u_Soft), r);
            // fades in just under the lens, fades out long before the end
            float along = smoothstep(0.0, 0.04, sn) * pow(1.0 - sn, 1.15);
            float ang = atan(dot(q, B2), dot(q, B1));
            // long thin streaks, drifting: angle-based so they run the length of the beam
            float st = 0.5 + 0.5 * sin(ang * (5.0 + seed * 3.0) + vn(ang * 3.0 + u_Time * u_Flow + seed * 9.0) * 5.0 + r * 4.0);
            float st2 = vn(ang * 7.0 + r * 5.0 - u_Time * u_Flow * 0.6 + seed * 17.0);
            float streak = mix(1.0, 0.25 + 0.75 * (0.55 * st + 0.45 * st2), u_Stri);
            // slow bands travelling down the beam
            float band = 0.82 + 0.18 * sin(s * 0.22 - u_Time * 0.5 + seed * 6.0);
            float dens = edge * along * streak * band;
            vec3 col = prism(r, 0.16 * sin(sn * 6.2832 + seed * 5.0) + (hash11(seed) - 0.5) * 0.2);
            // brightest right under the lens
            float hot = 1.0 + 2.5 * exp(-sn * 14.0);
            vec3 add = col * dens * hot;
            // dust motes: little bright specks in cells ~1.1 blocks, drifting down; only a few cells are lit
            if (u_Mote > 0.0) {
                vec3 cell = floor(p * 0.9 + vec3(0.0, u_Time * 0.15, 0.0));
                float h = hash31(cell + seed);
                if (h > 0.985) {
                    float tw = 0.5 + 0.5 * sin(u_Time * (1.0 + h * 4.0) + h * 60.0);
                    add += vec3(1.0, 0.95, 0.85) * tw * u_Mote * dens * 4.0;
                }
            }
            acc += add * stepLen * exp(-(t * u_Fog));
        }
        sum += acc * u_Gain * inten;
        // where the beam lands on something solid: a pool of coloured light with moving caustics
        if (hit) {
            vec3 rel = end - O;
            float s = dot(rel, D);
            if (s > 0.0 && s < L) {
                float sn = s / L;
                vec3 q = rel - D * s;
                float rad = R0 * (1.0 + u_Widen * sn);
                float r = length(q) / rad;
                if (r < 1.0) {
                    float edge = smoothstep(1.0, 0.2, r);
                    float fade = pow(1.0 - sn, 1.2);
                    float ca = sin(end.x * 1.7 + u_Time * 0.7 + sin(end.z * 1.3 + u_Time * 0.5) * 1.6)
                             * sin(end.z * 1.9 - u_Time * 0.6 + sin(end.x * 1.1 - u_Time * 0.4) * 1.6);
                    float caustic = 0.55 + 0.45 * pow(abs(ca), 0.6);
                    vec3 ang = prism(r, 0.12 * sin(end.x * 0.3 + end.z * 0.2));
                    sum += ang * edge * fade * caustic * u_Pool * inten * 0.16 * exp(-dist * u_Fog);
                }
            }
        }
    }
    vec3 glow = sum * u_Strength;
    color = vec4(glow / (1.0 + glow * 1.6), 1.0);       // soft shoulder: strong light levels off instead of burning out
}
)";
    }
    static const char* fsComp() {
        return R"(
#version 330 core
in vec2 uv;
out vec4 color;
uniform sampler2D src;
uniform vec2 texel;
uniform float blur;
void main() {
    vec3 c = texture(src, uv).rgb * 4.0;
    c += (texture(src, uv + texel * vec2(blur, 0.0)).rgb + texture(src, uv - texel * vec2(blur, 0.0)).rgb +
          texture(src, uv + texel * vec2(0.0, blur)).rgb + texture(src, uv - texel * vec2(0.0, blur)).rgb) * 2.0;
    c += texture(src, uv + texel * vec2(blur, blur)).rgb + texture(src, uv - texel * vec2(blur, blur)).rgb +
         texture(src, uv + texel * vec2(blur, -blur)).rgb + texture(src, uv - texel * vec2(blur, -blur)).rgb;
    color = vec4(c / 16.0, 1.0);
}
)";
    }

    bool init() {
        if (m_ready) return true;
        if (m_failed) return false;
        if (!m_march.create("LightWells", vs(), fsMarch()) || !m_comp.create("LightWells", vs(), fsComp())) {
            m_failed = true;
            return false;
        }
        m_ready = true;
        return true;
    }
    void resize(int w, int h, int div) {
        if (w == m_w && h == m_h && div == m_div) return;
        m_w = w; m_h = h; m_div = div;
        m_depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
        m_half.allocate(std::max(1, w / div), std::max(1, h / div), rhi::Format::RGBA16F, rhi::Filter::Linear);
        m_target.setColor(m_half);
        rhi::RenderTarget::bindScreen();
    }
};

inline LightWells g_LightWells;
