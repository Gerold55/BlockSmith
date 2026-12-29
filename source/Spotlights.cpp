// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Spotlights.h"
#include "VoxelVolume.h"
#include "BlockTextures.h"
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>

glm::vec3 SpotLight::direction() const {
    const float p = glm::radians(pan), t = glm::radians(tilt);
    return glm::normalize(glm::vec3(std::sin(p) * std::cos(t), std::sin(t), -std::cos(p) * std::cos(t)));
}

int Spotlights::add(const SpotLight& s) {
    m_spots.push_back(s);
    m_spots.back().active = true;
    return static_cast<int>(m_spots.size());
}
SpotLight* Spotlights::get(int id) {
    if (id < 1 || id > static_cast<int>(m_spots.size()) || !m_spots[id - 1].active) return nullptr;
    return &m_spots[id - 1];
}
bool Spotlights::remove(int id) {
    SpotLight* s = get(id);
    if (!s) return false;
    s->active = false;
    return true;
}
void Spotlights::clear() {
    m_spots.clear();
    m_drawn.clear();
    haze = 0.35f;
    hazeColor = glm::vec3(1.0f);
}
std::vector<int> Spotlights::ids() const {
    std::vector<int> out;
    for (size_t i = 0; i < m_spots.size(); ++i) if (m_spots[i].active) out.push_back(static_cast<int>(i + 1));
    return out;
}

float Spotlights::strobeFactor(const SpotLight& s, float time) const {
    if (s.strobe <= 0.0f) return 1.0f;
    const float phase = time * s.strobe - std::floor(time * s.strobe);
    return phase < 0.25f ? 1.0f : 0.0f;     // short flashes
}

void Spotlights::upload(const rhi::ProgramView& program, const glm::vec3& camera, float time) {
    // The brightest near the camera, up to kMaxSpots
    struct Pick { int id; float score; };
    std::vector<Pick> picks;
    for (size_t i = 0; i < m_spots.size(); ++i) {
        const SpotLight& s = m_spots[i];
        if (!s.active || s.dimmer <= 0.0f || s.intensity <= 0.0f || s.range <= 0.0f) continue;
        const float d = glm::distance(camera, s.position);
        if (d > s.range + 96.0f) continue;
        picks.push_back({ static_cast<int>(i + 1), s.dimmer * s.intensity * s.range / (1.0f + d) });
    }
    std::sort(picks.begin(), picks.end(), [](const Pick& a, const Pick& b) { return a.score > b.score; });
    if (picks.size() > static_cast<size_t>(kMaxSpots)) picks.resize(kMaxSpots);
    m_drawn.clear();

    glm::vec3 pos[kMaxSpots], dir[kMaxSpots], col[kMaxSpots];
    glm::vec4 cone[kMaxSpots], gobo[kMaxSpots];
    int n = 0;
    for (const Pick& p : picks) {
        const SpotLight& s = m_spots[p.id - 1];
        const float half = glm::radians(std::clamp(s.angle, 1.0f, 170.0f) * 0.5f);
        const float inner = half * (1.0f - std::clamp(s.softness, 0.0f, 1.0f));
        pos[n] = s.position;
        dir[n] = s.direction();
        col[n] = s.color * std::clamp(s.dimmer, 0.0f, 1.0f) * s.intensity * strobeFactor(s, time);
        cone[n] = glm::vec4(std::cos(half), std::cos(inner), s.range, s.shadows ? 1.0f : 0.0f);
        gobo[n] = glm::vec4(static_cast<float>(s.gobo), glm::radians(s.goboRotation + s.goboSpin * time),
                            std::tan(half), s.beam);
        m_drawn.push_back(p.id);
        ++n;
    }
    program.setInt("u_NumSpots", n);
    if (n == 0) return;
    program.setVec3Array("u_SpotPos", glm::value_ptr(pos[0]), n);
    program.setVec3Array("u_SpotDir", glm::value_ptr(dir[0]), n);
    program.setVec3Array("u_SpotColor", glm::value_ptr(col[0]), n);
    program.setVec4Array("u_SpotCone", glm::value_ptr(cone[0]), n);
    program.setVec4Array("u_SpotGobo", glm::value_ptr(gobo[0]), n);
}

// ---------------------------------------------------------------------------
// Beams: each drawn spot's cone, its far side; the fragment marches back along the view ray
// through the cone, adding the light scattered by the haze at each step (shadowed, stopped by
// blocks in the way)
// ---------------------------------------------------------------------------
namespace {
const char* kBeamVS = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
uniform mat4 u_Model;
uniform mat4 u_ViewProj;
out vec3 WorldPos;
void main() {
    vec4 w = u_Model * vec4(aPos, 1.0);
    WorldPos = w.xyz;
    gl_Position = u_ViewProj * w;
}
)";
const char* kBeamFSHead = R"(
#version 330 core
in vec3 WorldPos;
out vec4 FragColor;
uniform sampler2DArray textureArray;
#define BS_PAGE0 textureArray
uniform vec3 u_CameraPos;
uniform int u_Spot;            // which of the uploaded spots
uniform float u_Haze;
uniform vec3 u_HazeColor;
uniform int u_BeamSamples;     // steps along the view ray
uniform int u_BeamTrace;       // steps of each step's shadow ray (0 = no shadows in the beam)
)";
const char* kBeamFSMain = R"(
void main() {
    if (gl_FrontFacing) discard;              // the far side only: one march per pixel
    vec3 ray = WorldPos - u_CameraPos;
    float far = length(ray);
    if (far < 0.001) discard;
    ray /= far;
    // BEAM-CONE-MARCH: only the part of the view ray that is inside the cone gets samples
    int kSteps = max(u_BeamSamples, 4);
    vec3 apex = u_SpotPos[u_Spot];
    vec3 axis = u_SpotDir[u_Spot];
    float cosHalf = u_SpotCone[u_Spot].x;
    float reach = u_SpotCone[u_Spot].z;
    vec3 w = u_CameraPos - apex;
    float c2 = cosHalf * cosHalf;
    float cd = dot(ray, axis), wd = dot(w, axis);
    float qa = cd * cd - c2;
    float qb = 2.0 * (cd * wd - c2 * dot(ray, w));
    float qc = wd * wd - c2 * dot(w, w);
    // along the axis: from the lamp to its reach
    float s0 = 0.0, s1 = far;
    if (abs(cd) > 1e-5) {
        float ta = (0.0 - wd) / cd, tb = (reach - wd) / cd;
        s0 = max(s0, min(ta, tb)); s1 = min(s1, max(ta, tb));
    } else if (wd < 0.0 || wd > reach) discard;
    float aLo = s0, aHi = s1, bLo = 0.0, bHi = 0.0;
    float disc = qb * qb - 4.0 * qa * qc;
    if (abs(qa) > 1e-6) {
        if (disc < 0.0) {
            if (qa < 0.0) discard;                       // never inside the cone
        } else {
            float sq = sqrt(disc);
            float r1 = (-qb - sq) / (2.0 * qa), r2 = (-qb + sq) / (2.0 * qa);
            float lo = min(r1, r2), hi = max(r1, r2);
            if (qa < 0.0) { aLo = max(s0, lo); aHi = min(s1, hi); }              // between the roots
            else { aLo = s0; aHi = min(s1, lo); bLo = max(s0, hi); bHi = s1; }   // outside the roots
        }
    }
    float lenA = max(aHi - aLo, 0.0), lenB = max(bHi - bLo, 0.0);
    float total = lenA + lenB;
    if (total <= 0.0001) discard;
    float stepLen = total / float(kSteps);
    // steady noise (interleaved gradient): no clumps, no banding
    float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    vec3 acc = vec3(0.0);
    for (int k = 0; k < kSteps; ++k) {
        float u = (float(k) + jitter) * stepLen;
        float tt = (u < lenA) ? (aLo + u) : (bLo + (u - lenA));
        vec3 p = u_CameraPos + ray * tt;
        if (voxOpacity(ivec3(floor(p))) > 0.9) break;   // a block in the way: nothing past it shows
        acc += spotLightAt(p, vec3(0.0), u_Spot, u_BeamTrace);
    }
    float strength = u_Haze * u_SpotGobo[u_Spot].w * 0.06;
    vec3 c = acc * stepLen * strength * u_HazeColor;
    if (max(c.r, max(c.g, c.b)) < 0.002) discard;
    FragColor = vec4(c, 1.0);
}
)";

} // namespace

bool Spotlights::initBeams() {
    if (m_beamProgram.valid()) return true;
    if (!m_beamProgram.create("Spotlights beams", kBeamVS,
                              (std::string(kBeamFSHead) + BLOCKSMITH_BLOCKTEX_GLSL + BLOCKSMITH_VOXEL_TRACE_GLSL + BLOCKSMITH_SPOT_GLSL + kBeamFSMain).c_str()))
        return false;
    // (each texture it reads on its own unit from the start: strict drivers refuse draws where
    // two kinds of texture share one)
    m_beamProgram.use();
    m_beamProgram.setInt("textureArray", 0);
    useBlockPages(m_beamProgram);
    m_beamProgram.setInt("u_Voxels", 3);
    // A cone: the tip at the origin, opening along +Z to a circle of radius 1 at z = 1, closed
    // at the wide end. Wound so its outside faces out.
    std::vector<float> v;
    constexpr int kSeg = 32;
    for (int i = 0; i < kSeg; ++i) {
        const float a0 = 6.2831853f * i / kSeg, a1 = 6.2831853f * (i + 1) / kSeg;
        const glm::vec3 b0(std::cos(a0), std::sin(a0), 1.0f), b1(std::cos(a1), std::sin(a1), 1.0f);
        for (const glm::vec3& p : { glm::vec3(0.0f), b1, b0 }) v.insert(v.end(), { p.x, p.y, p.z });
        for (const glm::vec3& p : { glm::vec3(0.0f, 0.0f, 1.0f), b0, b1 }) v.insert(v.end(), { p.x, p.y, p.z });
    }
    m_coneVerts = static_cast<int>(v.size() / 3);
    m_cone.setLayout(3, { { 0, 3, 0 } });
    m_cone.setData(v.data(), v.size());
    return true;
}

void Spotlights::drawBeams(const glm::mat4& viewProj, const glm::vec3& camera, const VoxelVolume& voxels, float time,
                           unsigned int textureArray) {
    if (m_drawn.empty() || haze <= 0.0f) return;
    if (!initBeams()) return;
    m_beamProgram.use();
    const rhi::ProgramView view(m_beamProgram.nativeGL());
    // the same spot uniforms as the world shader
    upload(view, camera, time);
    voxels.bind(view, 3, tracing);
    m_beamProgram.setInt("u_BeamSamples", beamSamples);
    m_beamProgram.setInt("u_BeamTrace", beamTraceSteps);
    rhi::bindNativeTextureArray(0, textureArray);
    m_beamProgram.setInt("textureArray", 0); useBlockPages(m_beamProgram);
    m_beamProgram.setMat4("u_ViewProj", glm::value_ptr(viewProj));
    m_beamProgram.setVec3("u_CameraPos", camera.x, camera.y, camera.z);
    m_beamProgram.setFloat("u_Haze", haze);
    m_beamProgram.setVec3("u_HazeColor", hazeColor.r, hazeColor.g, hazeColor.b);

    const bool depthWas = rhi::depthTestEnabled(), cullWas = rhi::cullEnabled(), blendWas = rhi::blendEnabled();
    rhi::setDepthTest(false);       // (blocks in the way stop the march instead)
    rhi::setCull(false);
    rhi::setBlend(rhi::Blend::Additive);    // light adds up
    rhi::setDepthWrite(false);
    for (size_t i = 0; i < m_drawn.size(); ++i) {
        const SpotLight& s = m_spots[m_drawn[i] - 1];
        if (s.beam <= 0.0f) continue;
        const float half = glm::radians(std::clamp(s.angle, 1.0f, 170.0f) * 0.5f);
        // (very wide beams: the cone is capped at a reasonable width)
        const float r = s.range * std::min(std::tan(half), 4.0f);
        const glm::vec3 f = s.direction();
        const glm::vec3 refUp = std::fabs(f.y) > 0.95f ? glm::vec3(0, 0, 1) : glm::vec3(0, 1, 0);
        const glm::vec3 right = glm::normalize(glm::cross(f, refUp));
        const glm::vec3 up = glm::cross(f, right);       // (right, up, forward): a rotation, not a mirror
        glm::mat4 m(1.0f);
        m[0] = glm::vec4(right * r, 0.0f);
        m[1] = glm::vec4(up * r, 0.0f);
        m[2] = glm::vec4(f * s.range, 0.0f);
        m[3] = glm::vec4(s.position, 1.0f);
        m_beamProgram.setMat4("u_Model", glm::value_ptr(m));
        m_beamProgram.setInt("u_Spot", static_cast<int>(i));
        m_cone.drawTriangles();
    }
    rhi::setDepthWrite(true);
    rhi::setBlend(rhi::Blend::Alpha);
    if (depthWas) rhi::setDepthTest(true);
    if (cullWas) rhi::setCull(true);
    if (!blendWas) rhi::setBlend(rhi::Blend::None);
}
