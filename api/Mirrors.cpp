// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Mirrors.h"
#include "MirrorShape.h"
#include "../source/rhi/Rhi.h"
#include "../source/BlockTextures.h"
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <map>
#include <utility>

Mirrors g_Mirrors;

namespace {

const char* kVert = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
layout (location = 1) in vec4 aUvLayer;   // u, v, the frame's layer, the joined sides
layout (location = 2) in vec4 aTintClarity;
layout (location = 3) in vec3 aGlass;
uniform mat4 u_ViewProj;
out vec3 UvLayer;
flat out int Joined;
flat out vec4 TintClarity;
flat out vec3 Glass;
void main() {
    TintClarity = aTintClarity;
    Glass = aGlass;
    UvLayer = aUvLayer.xyz;
    Joined = int(aUvLayer.w + 0.5);
    gl_Position = u_ViewProj * vec4(aPos, 1.0);
}
)";

// The glass: the reflection, where the frame's picture is see-through
const char* kFrag = R"(
#version 330 core
in vec3 UvLayer;
flat in int Joined;
flat in vec4 TintClarity;
flat in vec3 Glass;
out vec4 FragColor;
uniform sampler2DArray u_Frame;
#define BS_PAGE0 u_Frame
)" BLOCKSMITH_BLOCKTEX_GLSL R"(
uniform sampler2D u_Reflection;
uniform vec2 u_ScreenSize;
void main() {
    // (the frame: already drawn. Where another mirror carries on, the middle of the picture,
    // as the world shader does)
    vec2 uv = UvLayer.xy;
    if ((Joined & 1) != 0) uv.x = max(uv.x, 0.5);
    if ((Joined & 2) != 0) uv.x = min(uv.x, 0.5);
    if ((Joined & 4) != 0) uv.y = min(uv.y, 0.5);
    if ((Joined & 8) != 0) uv.y = max(uv.y, 0.5);
    if (UvLayer.z >= 0.0 && blockTex(uv, UvLayer.z).a >= 0.5) discard;
    vec3 c = texture(u_Reflection, gl_FragCoord.xy / u_ScreenSize).rgb;
    // a misted mirror (clarity under 1): the reflection fades toward the glass's own colour
    c = mix(Glass * 0.75, c, TintClarity.a);
    // silvered glass gives back a little less light, very slightly cool; then the mirror's tint
    FragColor = vec4(c * vec3(0.92, 0.95, 0.96) * TintClarity.rgb, 1.0);
}
)";

// The screen rectangle (pixels) a polygon (world points in order) covers; false when it's off
// screen (all of it beyond one edge of the view, or behind the camera).
bool screenRect(const glm::vec3* pts, int n, const glm::mat4& viewProj, int w, int h, glm::vec4& r) {
    glm::vec4 c[8];
    for (int i = 0; i < n; ++i) c[i] = viewProj * glm::vec4(pts[i], 1.0f);
    // outside one plane of the view entirely
    auto allOutside = [&](auto test) { for (int i = 0; i < n; ++i) if (!test(c[i])) return false; return true; };
    if (allOutside([](const glm::vec4& v) { return v.x < -v.w; }) || allOutside([](const glm::vec4& v) { return v.x > v.w; }) ||
        allOutside([](const glm::vec4& v) { return v.y < -v.w; }) || allOutside([](const glm::vec4& v) { return v.y > v.w; }) ||
        allOutside([](const glm::vec4& v) { return v.w <= 0.05f; }))
        return false;
    // the corners in front of the camera, and where the edges cross to behind it (the polygon cut
    // at the camera: a mirror beside you covers only its part of the screen)
    constexpr float kNear = 0.05f;
    glm::vec2 mn(1e9f), mx(-1e9f);
    auto add = [&](const glm::vec4& v) {
        const glm::vec2 ndc = glm::vec2(v) / v.w;
        mn = glm::min(mn, ndc);
        mx = glm::max(mx, ndc);
    };
    for (int i = 0; i < n; ++i) {
        const glm::vec4& a = c[i];
        const glm::vec4& b = c[(i + 1) % n];
        if (a.w > kNear) add(a);
        if ((a.w > kNear) != (b.w > kNear)) add(glm::mix(a, b, (kNear - a.w) / (b.w - a.w)));
    }
    mn = glm::clamp(mn, glm::vec2(-1.0f), glm::vec2(1.0f));
    mx = glm::clamp(mx, glm::vec2(-1.0f), glm::vec2(1.0f));
    r = glm::vec4((mn.x * 0.5f + 0.5f) * w, (mn.y * 0.5f + 0.5f) * h, (mx.x * 0.5f + 0.5f) * w, (mx.y * 0.5f + 0.5f) * h);
    return true;
}

bool screenPolygon(const glm::vec3* pts, int n, const glm::mat4& viewProj, int w, int h,
                   std::vector<glm::vec2>& polygon) {
    constexpr float kNear = 0.05f;
    std::vector<glm::vec4> clip;
    clip.reserve(n + 2);
    for (int i = 0; i < n; ++i) clip.push_back(viewProj * glm::vec4(pts[i], 1.0f));

    std::vector<glm::vec4> nearClipped;
    for (size_t i = 0; i < clip.size(); ++i) {
        const glm::vec4& a = clip[i];
        const glm::vec4& b = clip[(i + 1) % clip.size()];
        const bool aInside = a.w > kNear, bInside = b.w > kNear;
        if (aInside) nearClipped.push_back(a);
        if (aInside != bInside) nearClipped.push_back(glm::mix(a, b, (kNear - a.w) / (b.w - a.w)));
    }
    if (nearClipped.size() < 3) return false;

    polygon.clear();
    polygon.reserve(nearClipped.size() + 4);
    for (const glm::vec4& p : nearClipped) {
        const glm::vec2 ndc = glm::vec2(p) / p.w;
        polygon.emplace_back((ndc.x * 0.5f + 0.5f) * w, (ndc.y * 0.5f + 0.5f) * h);
    }
    for (int edge = 0; edge < 4; ++edge) {
        const std::vector<glm::vec2> input = polygon;
        polygon.clear();
        if (input.empty()) return false;
        auto inside = [&](const glm::vec2& p) {
            if (edge == 0) return p.x >= 0.0f;
            if (edge == 1) return p.x <= static_cast<float>(w);
            if (edge == 2) return p.y >= 0.0f;
            return p.y <= static_cast<float>(h);
        };
        auto intersect = [&](const glm::vec2& a, const glm::vec2& b) {
            if (edge < 2) {
                const float x = edge == 0 ? 0.0f : static_cast<float>(w);
                return glm::mix(a, b, (x - a.x) / (b.x - a.x));
            }
            const float y = edge == 2 ? 0.0f : static_cast<float>(h);
            return glm::mix(a, b, (y - a.y) / (b.y - a.y));
        };
        for (size_t i = 0; i < input.size(); ++i) {
            const glm::vec2& a = input[i];
            const glm::vec2& b = input[(i + 1) % input.size()];
            const bool aInside = inside(a), bInside = inside(b);
            if (aInside) polygon.push_back(a);
            if (aInside != bInside) polygon.push_back(intersect(a, b));
        }
    }
    return polygon.size() >= 3;
}

float polygonArea(const std::vector<glm::vec2>& polygon) {
    float twiceArea = 0.0f;
    for (size_t i = 0; i < polygon.size(); ++i) {
        const glm::vec2& a = polygon[i];
        const glm::vec2& b = polygon[(i + 1) % polygon.size()];
        twiceArea += a.x * b.y - a.y * b.x;
    }
    return std::abs(twiceArea) * 0.5f;
}

bool polygonContains(const std::vector<glm::vec2>& polygon, const glm::vec2& p) {
    bool inside = false;
    for (size_t i = 0; i < polygon.size(); ++i) {
        const glm::vec2& a = polygon[i];
        const glm::vec2& b = polygon[(i + 1) % polygon.size()];
        const glm::vec2 edge = b - a, toPoint = p - a;
        const float cross = edge.x * toPoint.y - edge.y * toPoint.x;
        if (std::abs(cross) < 0.001f && glm::dot(toPoint, p - b) <= 0.001f) return true;
        if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
            inside = !inside;
    }
    return inside;
}

} // namespace

bool Mirrors::choose(const std::vector<Cell>& cells, const glm::mat4& viewProj, const glm::vec3& eye, int fbw, int fbh) {
    m_chosen.clear();
    if (cells.empty() || fbw <= 0 || fbh <= 0 || m_failed) return false;
    // one surface: the way it faces, and how far along that its glass is (in 64ths)
    struct Surface {
        glm::vec4 plane;
        float nearest = 1e9f;
        glm::vec4 rect{ 1e9f, 1e9f, -1e9f, -1e9f };
        float area = 0.0f;
        bool coversCentre = false;
        std::vector<Cell> cells;
    };
    std::map<std::pair<int, int>, Surface> surfaces;
    const glm::vec2 screenCentre(fbw * 0.5f, fbh * 0.5f);
    for (const Cell& c : cells) {
        const glm::vec4 pl = mirror::plane(c.pos, c.meta);
        const float side = glm::dot(glm::vec3(pl), eye) + pl.w;
        if (side < 0.02f) continue;                       // (behind it, or edge on)
        glm::vec3 corners[4];
        mirror::frontCorners(c.pos, c.meta, corners);
        glm::vec4 r;
        if (!screenRect(corners, 4, viewProj, fbw, fbh, r)) continue;
        std::vector<glm::vec2> polygon;
        if (!screenPolygon(corners, 4, viewProj, fbw, fbh, polygon)) continue;
        const glm::vec3 centre = (corners[0] + corners[2]) * 0.5f;
        const float dist = glm::length(centre - eye);
        if (dist > kRange) continue;
        Surface& s = surfaces[{ c.meta & 3, static_cast<int>(std::lround(pl.w * 64.0f)) }];
        s.plane = pl;
        s.nearest = std::min(s.nearest, dist);
        s.rect = glm::vec4(std::min(s.rect.x, r.x), std::min(s.rect.y, r.y), std::max(s.rect.z, r.z), std::max(s.rect.w, r.w));
        s.area += polygonArea(polygon);
        s.coversCentre = s.coversCentre || polygonContains(polygon, screenCentre);
        s.cells.push_back(c);
    }
    // The one being looked at: under the middle of the screen first, then the one covering most of
    // the screen (a mirror at the edge of the view loses to the one in front of you)
    const Surface* best = nullptr;
    std::pair<int, int> bestKey{ 0, 0 };
    float bestScore = -1.0f;
    for (const auto& [key, s] : surfaces) {
        const float area = s.area / (static_cast<float>(fbw) * fbh);
        float score = area + (s.coversCentre ? 1.0f : 0.0f) + 0.001f / (1.0f + s.nearest);
        // (the mirror that was live stays live unless another clearly wins: no flicking between
        // two that score about the same while you move)
        if (m_hasLast && key == m_lastKey) score += 0.2f;
        if (score > bestScore) { bestScore = score; best = &s; bestKey = key; }
    }
    if (!best) { m_hasLast = false; return false; }
    m_lastKey = bestKey;
    m_hasLast = true;
    if (!ensureTarget(fbw, fbh) || !ensureProgram()) return false;
    m_plane = best->plane;
    m_chosen = best->cells;
    const int x0 = std::max(0, static_cast<int>(std::floor(best->rect.x)) - 2);
    const int y0 = std::max(0, static_cast<int>(std::floor(best->rect.y)) - 2);
    const int x1 = std::min(fbw, static_cast<int>(std::ceil(best->rect.z)) + 2);
    const int y1 = std::min(fbh, static_cast<int>(std::ceil(best->rect.w)) + 2);
    if (x1 <= x0 || y1 <= y0) { m_chosen.clear(); return false; }
    m_rect[0] = x0; m_rect[1] = y0; m_rect[2] = x1 - x0; m_rect[3] = y1 - y0;
    return true;
}

glm::mat4 Mirrors::reflection() const {
    const glm::vec3 n(m_plane);
    const float d = m_plane.w;
    glm::mat4 r(1.0f);
    for (int c = 0; c < 3; ++c)
        for (int row = 0; row < 3; ++row) r[c][row] -= 2.0f * n[c] * n[row];
    r[3] = glm::vec4(-2.0f * d * n, 1.0f);
    return r;
}

glm::vec3 Mirrors::reflect(const glm::vec3& p) const {
    const glm::vec3 n(m_plane);
    return p - 2.0f * (glm::dot(n, p) + m_plane.w) * n;
}

glm::vec4 Mirrors::clipPlane() const {
    // (a hair into the room, so the glass itself isn't in its own reflection)
    glm::vec4 p = m_plane;
    p.w -= 0.004f;
    return p;
}

// The GPU objects of the mirror pass. Heap-allocated and freed by release() (never by a static destructor: the game's graphics
// context is gone by the time statics are destroyed).
struct Mirrors::Gpu {
    rhi::Texture2D color, depth;
    rhi::RenderTarget target;
    rhi::Program program;
    rhi::VertexBuffer vb;
};

bool Mirrors::ensureTarget(int w, int h) {
    if (m_gpu && m_w == w && m_h == h) return true;
    m_w = w; m_h = h;
    if (!m_gpu) m_gpu = new Gpu();
    m_gpu->color.allocate(w, h, rhi::Format::RGBA8, rhi::Filter::Linear);
    m_gpu->depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
    m_gpu->target.setColor(m_gpu->color);
    m_gpu->target.setDepth(m_gpu->depth);
    const bool ok = m_gpu->target.complete();
    if (!ok) {
        std::cerr << "[Mirrors] this graphics card can't draw into a picture: mirrors show plain glass" << std::endl;
        m_failed = true;
        release();
    }
    return ok;
}

bool Mirrors::ensureProgram() {
    if (!m_gpu) m_gpu = new Gpu();
    if (m_gpu->program.valid()) return true;
    if (!m_gpu->program.create("mirrors", kVert, kFrag)) { m_failed = true; return false; }
    m_gpu->vb.setLayout(14, { { 0, 3, 0 }, { 1, 4, 3 }, { 2, 4, 7 }, { 3, 3, 11 } });
    return true;
}

void Mirrors::begin(const glm::vec3& clearColor) {
    rhi::getViewport(m_prevViewport);
    m_gpu->target.bind();                      // (also sets the viewport to cover the picture)
    rhi::setScissor(true);
    rhi::setScissorRect(m_rect[0], m_rect[1], m_rect[2], m_rect[3]);
    rhi::setDepthWrite(true);
    rhi::clear(true, true, clearColor.r, clearColor.g, clearColor.b, 1.0f);
    // (a reflection turns every triangle the other way round)
    rhi::setFrontFaceClockwise(true);
}

void Mirrors::end() {
    rhi::setFrontFaceClockwise(false);
    rhi::setScissor(false);
    rhi::RenderTarget::bindScreen();
    rhi::setViewportRect(m_prevViewport[0], m_prevViewport[1], m_prevViewport[2], m_prevViewport[3]);
}

void Mirrors::composite(const glm::mat4& viewProj, unsigned int textureArray) {
    if (m_chosen.empty() || !m_gpu || !m_gpu->program.valid()) return;
    std::vector<float> v;
    v.reserve(m_chosen.size() * 6 * 14);
    const float uv[4][2] = { { 0, 1 }, { 1, 1 }, { 1, 0 }, { 0, 0 } };
    for (const Cell& c : m_chosen) {
        glm::vec3 p[4];
        mirror::frontCorners(c.pos, c.meta, p);
        // (laid a hair in front of the glass: drawn on the very same spot, the depth test could go
        // either way as you move - the reflection flickered, and up close it lost to the glass)
        const glm::vec3 lift = glm::vec3(mirror::normalOf(c.meta & 3)) * 0.003f;
        for (glm::vec3& q : p) q += lift;
        for (int i : { 0, 1, 2, 0, 2, 3 }) {
            v.insert(v.end(), { p[i].x, p[i].y, p[i].z, uv[i][0], uv[i][1], static_cast<float>(c.layer),
                                static_cast<float>(c.joined), c.tint.r, c.tint.g, c.tint.b, c.clarity,
                                c.glass.r, c.glass.g, c.glass.b });
        }
    }
    rhi::FullStateGuard guard;   // (puts the program, textures, blend, cull and depth state back when this returns)
    m_gpu->program.use();
    rhi::Program& p = m_gpu->program;
    p.setInt("u_Frame", 0);               // (each sampler type on its own unit: strict drivers refuse two types on one unit)
    p.setInt("u_Reflection", 7);
    p.setMat4("u_ViewProj", glm::value_ptr(viewProj));
    p.setVec2("u_ScreenSize", static_cast<float>(m_w), static_cast<float>(m_h));
    rhi::bindNativeTexture(7, m_gpu->color.nativeGL());
    rhi::bindNativeTextureArray(0, textureArray);
    useBlockPages(p);
    rhi::setBlend(rhi::Blend::None);
    rhi::setCull(false);
    rhi::setDepthTest(true);
    rhi::setDepthFuncLessEqual(true);
    rhi::setDepthWrite(true);
    m_gpu->vb.setData(v.data(), v.size(), true);
    m_gpu->vb.drawTriangles();
    rhi::bindNativeTexture(7, 0);
}

void Mirrors::release() {
    delete m_gpu;
    m_gpu = nullptr;
    m_w = m_h = 0;
    m_chosen.clear();
}
