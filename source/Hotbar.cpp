// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#if defined(_WIN32) && !defined(NOMINMAX)
#define NOMINMAX   // (windows.h's min/max macros would break std::max and glm::max)
#endif
#include "BlockTextures.h"
#include "BlockShape.h"
#include "Hotbar.h"
#include "ItemGlint.h"
#include "ItemTint.h"
#include "ModelItem.h"
#include "ItemCooldowns.h"
#include "Block.h"

#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <utility>
#include <iostream>
#include <string>
#include <vector>

namespace {

// Prints the bar rectangle and texture IDs about every 5 seconds at 60 FPS.
constexpr bool kHotbarDebug = false;

// Draws a solid red box top-left, to test the 2D path independently of the textures.
constexpr bool kDebugRedBox = false;

// Fallback atlas size, used only if the texture size query fails.
constexpr float kFallbackTexW = 182.0f;
constexpr float kFallbackTexH = 22.0f;

// Fallback selection frame size, used only if its texture size query fails.
constexpr float kFallbackSelW = 84.0f;
constexpr float kFallbackSelH = 84.0f;

// Slot layout inside the bar atlas, in atlas pixels. Estimated from hotbar_bg.png (668x78).
constexpr float kBarSlotPitch  = 74.0f;   // distance between slot origins
constexpr float kBarSlotOffset = 3.0f;    // offset of the first slot's inner area
constexpr float kBarSlotInner  = 71.0f;   // inner slot size

// Icon size as a fraction of the slot. The isometric cube's corners reach about
// 1.2x its scale, so this keeps the projected corners inside the slot.
constexpr float kIconScale = 0.50f;

// Extra pixels added to the icon size. Each unit is one screen pixel.
constexpr float kIconGrowPx = 1.0f;

constexpr float kBottomMargin   = 20.0f;  // pixels between the bar and the bottom edge

// ---------------------------------------------------------------------------
// 2D UI drawing: pixel coordinates with a top-left origin, one shader.
// ---------------------------------------------------------------------------

struct Vtx {
    float x, y;      // pixels
    float u, v;      // texture coordinates
    float r, g, b, a;
};

const char* kUiVS = R"(
#version 330 core
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUV;
layout(location = 2) in vec4 aColor;
uniform vec2 uScreen;
out vec2 vUV;
out vec4 vColor;
void main() {
    vec2 ndc = vec2(aPos.x / uScreen.x * 2.0 - 1.0,
                    1.0 - aPos.y / uScreen.y * 2.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
    vUV = aUV;
    vColor = aColor;
}
)";

const char* kUiFS = R"(
#version 330 core
in vec2 vUV;
in vec4 vColor;
uniform sampler2D uTex;
uniform int uTextured;
out vec4 fragColor;
void main() {
    if (uTextured == 1) {
        vec4 t = texture(uTex, vUV) * vColor;
        if (t.a < 0.01) discard;
        fragColor = t;
    } else {
        fragColor = vColor;
    }
}
)";

struct UiGL {
    rhi::Program prog;
    rhi::VertexBuffer vb;
    bool ready = false;
    bool failed = false;
};
UiGL g_ui;

// Builds the UI program and its vertex buffer once. Called from renderSlots, when a context exists.
bool ensureUiGL() {
    if (g_ui.ready) return true;
    if (g_ui.failed) return false;
    if (!g_ui.prog.create("Hotbar shader", kUiVS, kUiFS)) {
        g_ui.failed = true;
        std::cerr << "[Hotbar shader] UI shader failed to compile" << std::endl;
        return false;
    }
    g_ui.vb.setLayout(8, { {0, 2, 0}, {1, 2, 2}, {2, 4, 4} });   // Vtx: x, y, u, v, r, g, b, a
    g_ui.ready = true;
    std::cout << "[Hotbar shader] UI program ready" << std::endl;
    return true;
}

void addQuad(std::vector<Vtx>& o, float x0, float y0, float x1, float y1,
             float u0, float v0, float u1, float v1, const glm::vec4& c) {
    o.push_back({x0, y0, u0, v0, c.r, c.g, c.b, c.a});
    o.push_back({x1, y0, u1, v0, c.r, c.g, c.b, c.a});
    o.push_back({x1, y1, u1, v1, c.r, c.g, c.b, c.a});
    o.push_back({x0, y0, u0, v0, c.r, c.g, c.b, c.a});
    o.push_back({x1, y1, u1, v1, c.r, c.g, c.b, c.a});
    o.push_back({x0, y1, u0, v1, c.r, c.g, c.b, c.a});
}

void addRect(std::vector<Vtx>& o, float x0, float y0, float x1, float y1, const glm::vec4& c) {
    addQuad(o, x0, y0, x1, y1, 0.0f, 0.0f, 0.0f, 0.0f, c);
}

void drawUi(const std::vector<Vtx>& verts, GLuint texture, bool textured, float W, float H) {
    if (verts.empty() || !ensureUiGL()) return;

    g_ui.prog.use();
    g_ui.prog.setVec2("uScreen", W, H);
    g_ui.prog.setInt("uTex", 0);
    g_ui.prog.setInt("uTextured", textured ? 1 : 0);
    rhi::bindNativeTexture(0, textured ? texture : 0);

    g_ui.vb.setData(reinterpret_cast<const float*>(verts.data()), verts.size() * (sizeof(Vtx) / sizeof(float)), true);
    g_ui.vb.drawTriangles();
}

// Reads the real pixel size of a 2D texture. Falls back to the given defaults.
void textureSize(GLuint tex, float& w, float& h, float fallbackW, float fallbackH) {
    w = fallbackW;
    h = fallbackH;
    int tw = 0, th = 0;
    if (rhi::nativeTextureSize(tex, tw, th)) { w = static_cast<float>(tw); h = static_cast<float>(th); }
}

// ---------------------------------------------------------------------------
// Layout. Every draw and every click uses these same functions.
// ---------------------------------------------------------------------------

float slotPixelSize(float cfg, float screenH) {
    const float px = cfg <= 1.5f ? cfg * screenH * 0.55f : cfg;
    return std::min(px, 60.0f);
}

float clampInside(float x, float w, float W) {
    if (w >= W) return 0.0f;
    return std::clamp(x, 0.0f, W - w);
}

struct BarLayout {
    bool textured = false;
    float s = 1.0f;                 // atlas pixel -> screen pixel scale (textured mode)
    float x = 0.0f, y = 0.0f;       // top-left of the bar
    float w = 0.0f, h = 0.0f;       // size of the bar
    float pitch = 0.0f;             // distance between slot origins
    float box = 0.0f;               // size of one slot's icon area
};

BarLayout computeBar(const Hotbar& hb, float W, float H) {
    BarLayout b;
    const float slotPx = slotPixelSize(hb.slotSize, H);
    const float n = static_cast<float>(hb.slotCount);
    const float centerX = W * 0.5f + hb.posX * 0.5f * W;
    const float bottom = H - (hb.posY + kBottomMargin);

    if (hb.customTextureID != 0) {
        b.textured = true;
        float texW = kFallbackTexW, texH = kFallbackTexH;
        textureSize(hb.customTextureID, texW, texH, kFallbackTexW, kFallbackTexH);

        b.s = (slotPx * 1.25f * hb.textureScale) / texH;
        b.w = texW * b.s;
        b.h = texH * b.s;
        b.x = std::round(clampInside(centerX - b.w * 0.5f, b.w, W));
        b.y = std::round(bottom - b.h);
        b.pitch = kBarSlotPitch * b.s;
        b.box = kBarSlotInner * b.s;
    } else {
        b.textured = false;
        b.pitch = slotPx + hb.padding;
        b.w = n * slotPx + (n - 1.0f) * hb.padding;
        b.h = slotPx;
        b.x = std::round(clampInside(centerX - b.w * 0.5f, b.w, W));
        b.y = std::round(bottom - slotPx);
        b.box = slotPx;
    }
    return b;
}

glm::vec2 slotOrigin(const BarLayout& b, int i) {
    if (i < 0) {
        // the offhand slot (slot -1): left of the bar, with a gap, level with the first slot
        if (b.textured) return { std::max(4.0f, b.x - b.box - 12.0f * b.s), b.y + kBarSlotOffset * b.s };
        return { std::max(4.0f, std::round(b.x - b.pitch - 10.0f)), b.y };
    }
    if (b.textured) {
        return { b.x + (kBarSlotOffset + kBarSlotPitch * i) * b.s,
                 b.y + kBarSlotOffset * b.s };
    }
    return { std::round(b.x + i * b.pitch), b.y };
}

glm::vec2 slotCenter(const BarLayout& b, int i) {
    const glm::vec2 o = slotOrigin(b, i);
    return { o.x + b.box * 0.5f, o.y + b.box * 0.5f };
}

// ---------------------------------------------------------------------------
// 3D item icons (voxel shader). Vertex layout: 13 floats.
// ---------------------------------------------------------------------------

// Face order: -Z, +Z, +Y, -Y, -X, +X
const float kFaceVerts[6][18] = {
    { 0.5f,-0.5f,-0.5f, -0.5f,-0.5f,-0.5f, -0.5f, 0.5f,-0.5f,  -0.5f, 0.5f,-0.5f,  0.5f, 0.5f,-0.5f,  0.5f,-0.5f,-0.5f },
    {-0.5f,-0.5f, 0.5f,  0.5f,-0.5f, 0.5f,  0.5f, 0.5f, 0.5f,   0.5f, 0.5f, 0.5f, -0.5f, 0.5f, 0.5f, -0.5f,-0.5f, 0.5f },
    {-0.5f, 0.5f, 0.5f,  0.5f, 0.5f, 0.5f,  0.5f, 0.5f,-0.5f,   0.5f, 0.5f,-0.5f, -0.5f, 0.5f,-0.5f, -0.5f, 0.5f, 0.5f },
    {-0.5f,-0.5f,-0.5f,  0.5f,-0.5f,-0.5f,  0.5f,-0.5f, 0.5f,   0.5f,-0.5f, 0.5f, -0.5f,-0.5f, 0.5f, -0.5f,-0.5f,-0.5f },
    {-0.5f,-0.5f,-0.5f, -0.5f,-0.5f, 0.5f, -0.5f, 0.5f, 0.5f,  -0.5f, 0.5f, 0.5f, -0.5f, 0.5f,-0.5f, -0.5f,-0.5f,-0.5f },
    { 0.5f,-0.5f, 0.5f,  0.5f,-0.5f,-0.5f,  0.5f, 0.5f,-0.5f,   0.5f, 0.5f,-0.5f,  0.5f, 0.5f, 0.5f,  0.5f,-0.5f, 0.5f }
};

// Indexed by kFaceVerts order: -Z, +Z, +Y, -Y, -X, +X
// Visible faces after rotation: +Y (top), +Z (left), +X (right) - same as the creative inventory
const float kFaceShading[6] = { 0.6f, 0.8f, 1.0f, 0.5f, 0.8f, 0.6f };

// Maps kFaceVerts order -> BlockProperty::faces order (0:+X 1:-X 2:+Y 3:-Y 4:+Z 5:-Z)
const int kFaceToProp[6] = { 5, 4, 2, 3, 1, 0 };

void appendIcon(std::vector<float>& out, BlockId blockId, float cx, float cy, float box, const std::string& meta) {

    if (blockId == 0) return;
    const BlockProperty& prop = BlockRegistry::getInstance().getBlock(blockId);
    modelitem::beginIcon(blockId);
    if (prop.name.empty() || prop.name == "air") return;
    if (!prop.itemModelPath.empty() || (!prop.modelPath.empty() && prop.inventoryImage.empty())) return;   // a model block or item: drawn from its model (render3DIcons)

    const float scale = box * kIconScale + kIconGrowPx;
    const glm::vec3 tint = prop.defaultTint;

    // inventory_image: flat picture, drawn as-is (no tint, no overlay)
    if (prop.inventoryLayer >= 0) {
        const float h = scale * 0.6f;
        const float x0 = cx - h, x1 = cx + h, y0 = cy - h, y1 = cy + h;
        const float z = -5.0f;
        glm::vec3 own(1.0f);
        const bool dyed = prop.tintedLayer >= 0 && itemtint::fromMeta(meta, own);
        const float layer = static_cast<float>(dyed ? prop.tintedLayer : pictureLayerOf(prop));
        if (!dyed) own = glm::vec3(1.0f);

        auto pv = [&](float x, float y, float u, float v) {
            const float vtx[13] = { x, y, z, own.r, own.g, own.b, u, v,
                                    layer, -1.0f, dyed ? 1.0f : 0.0f, 0.0f, 1.0f };
            out.insert(out.end(), vtx, vtx + 13);
        };

        pv(x0, y1, 0.0f, 1.0f);
        pv(x1, y1, 1.0f, 1.0f);
        pv(x1, y0, 1.0f, 0.0f);
        pv(x0, y1, 0.0f, 1.0f);
        pv(x1, y0, 1.0f, 0.0f);
        pv(x0, y0, 0.0f, 0.0f);
        if (dyed && prop.tintedOverlayLayer >= 0) {          // the trim, over the coloured picture
            auto top = [&](float x, float y, float u, float v) {
                const float vtx[13] = { x, y, z, 1.0f, 1.0f, 1.0f, u, v,
                                        static_cast<float>(prop.tintedOverlayLayer), -1.0f, 0.0f, 0.0f, 1.0f };
                out.insert(out.end(), vtx, vtx + 13);
            };
            top(x0, y1, 0.0f, 1.0f); top(x1, y1, 1.0f, 1.0f); top(x1, y0, 1.0f, 0.0f);
            top(x0, y1, 0.0f, 1.0f); top(x1, y0, 1.0f, 0.0f); top(x0, y0, 0.0f, 0.0f);
        }
        return;
    }

    if (prop.pattern == "plantlike") {
        const float h = scale * 0.5f;
        const float x0 = cx - h, x1 = cx + h, y0 = cy - h, y1 = cy + h;
        const float z = -5.0f;
        const float layer = static_cast<float>(prop.faces[0].baseLayer >= 0
                                               ? prop.faces[0].baseLayer
                                               : prop.faces[2].baseLayer);
        const float overlay = prop.faces[0].overlayLayer >= 0
                                ? static_cast<float>(prop.faces[0].overlayLayer)
                                : -1.0f;
        const float tintBase = prop.faces[0].tintBase ? 1.0f : 0.0f;
        const float tintOverlay = prop.faces[0].tintOverlay ? 1.0f : 0.0f;

        auto pv = [&](float x, float y, float u, float v) {
            const float tail[10] = { tint.r, tint.g, tint.b, u, v,
                                     layer, overlay, tintBase, tintOverlay, 1.0f };
            out.push_back(x);
            out.push_back(y);
            out.push_back(z);
            out.insert(out.end(), tail, tail + 10);
        };

        pv(x0, y1, 0.0f, 1.0f);
        pv(x1, y1, 1.0f, 1.0f);
        pv(x1, y0, 1.0f, 0.0f);
        pv(x0, y1, 0.0f, 1.0f);
        pv(x1, y0, 1.0f, 0.0f);
        pv(x0, y0, 0.0f, 0.0f);
        return;
    }

    // Rotate -45 degrees around Y (so +Z faces left, +X faces right), then tilt the top toward the viewer.
    glm::mat4 xf = glm::rotate(glm::mat4(1.0f), glm::radians(35.264f), glm::vec3(1, 0, 0));
    xf = glm::rotate(xf, glm::radians(-45.0f + modelitem::g_drawingTurn), glm::vec3(0, 1, 0));
    xf = glm::scale(xf, glm::vec3(scale));

    // Slabs and stairs: their boxes (BlockShape.h), the base first and the step after it, so
    // without a depth buffer the step still ends up in front. A slab shows as a bottom slab,
    // stairs with the step at the back (the profile on the left face).
    shape::Box boxes[shape::kMaxBoxes];
    auto none = [](int, int, int, BlockId&, uint8_t&) { return false; };

    int boxCount = 1;
    boxes[0] = { glm::vec3(0.0f), glm::vec3(1.0f) };
    if (shape::isPartial(prop)) boxCount = shape::boxes(prop, 0, none, boxes);
    if (modelitem::g_drawingTurn != 0.0f)      // turned: draw from the bottom up and from the back to the front
        std::stable_sort(boxes, boxes + boxCount, [](const shape::Box& a, const shape::Box& b) {
            if (a.mn.y != b.mn.y) return a.mn.y < b.mn.y;
            const glm::vec3 ca = modelitem::turned((a.mn + a.mx) * 0.5f - 0.5f), cb = modelitem::turned((b.mn + b.mx) * 0.5f - 0.5f);
            return ca.x + ca.z < cb.x + cb.z;
        });

    for (int bi = 0; bi < boxCount; ++bi)
    for (int face = 0; face < 6; ++face) {
        const FaceDefinition& fd = prop.faces[kFaceToProp[face]];
        if (fd.baseLayer < 0) continue;

        // Only the three faces turned toward the viewer (top, left, right). The cube is
        // centred on 0, so a face is in front if its centre ends up with z > 0. Drawing just
        // these means the icons don't need the depth buffer, so nothing left in it from
        // drawing the world (or a driver that skips the depth clear) can cut pieces out.
        glm::vec3 centre(0.0f);
        for (int v = 0; v < 6; ++v) {
            centre += glm::vec3(kFaceVerts[face][v * 3 + 0], kFaceVerts[face][v * 3 + 1],
                                kFaceVerts[face][v * 3 + 2]);
        }
        if ((xf * glm::vec4(centre / 6.0f, 1.0f)).z <= 0.0f) continue;

        // Shaded by where the face ends up: the left side's shade, the right side's, or between them
        float shade = kFaceShading[face];
        if (modelitem::g_drawingTurn != 0.0f) {
            const glm::vec3 n = glm::normalize(centre);
            if (std::abs(n.y) < 0.5f) {
                const glm::vec3 nr = modelitem::turned(n);
                const float left = std::max(nr.z, 0.0f), right = std::max(nr.x, 0.0f);
                float onLeft = shade, onRight = shade;
                for (int other = 0; other < 6; ++other) {
                    glm::vec3 c(0.0f);
                    for (int v = 0; v < 6; ++v) c += glm::vec3(kFaceVerts[other][v * 3], kFaceVerts[other][v * 3 + 1], kFaceVerts[other][v * 3 + 2]);
                    if (c.z > 1.0f) onLeft = kFaceShading[other];
                    if (c.x > 1.0f) onRight = kFaceShading[other];
                }
                shade = (onLeft * left * left + onRight * right * right) / std::max(left * left + right * right, 0.001f);
            }
        }

        const float layer = static_cast<float>(fd.baseLayer);
        const float overlay = fd.overlayLayer >= 0 ? static_cast<float>(fd.overlayLayer) : -1.0f;
        // Which axis the texture's u and v run along on this face (from its first corners), so
        // a smaller box shows just its part of the picture
        const glm::vec3 c0(kFaceVerts[face][0], kFaceVerts[face][1], kFaceVerts[face][2]);
        const glm::vec3 c1(kFaceVerts[face][3], kFaceVerts[face][4], kFaceVerts[face][5]);
        const glm::vec3 c2(kFaceVerts[face][6], kFaceVerts[face][7], kFaceVerts[face][8]);
        int ua = 0, va = 0;
        for (int k = 0; k < 3; ++k) { if (c0[k] != c1[k]) ua = k; if (c1[k] != c2[k]) va = k; }
        const glm::vec3 bmn = boxes[bi].mn - glm::vec3(0.5f), bmx = boxes[bi].mx - glm::vec3(0.5f);

        for (int v = 0; v < 6; ++v) {
            const glm::vec3 unit(kFaceVerts[face][v * 3 + 0], kFaceVerts[face][v * 3 + 1], kFaceVerts[face][v * 3 + 2]);
            const glm::vec3 pos = bmn + (unit + glm::vec3(0.5f)) * (bmx - bmn);
            const float tu = (pos[ua] - c0[ua]) / (c1[ua] - c0[ua]);
            const float tv = (pos[va] - c1[va]) / (c2[va] - c1[va]);
            const glm::vec4 p = xf * glm::vec4(pos, 1.0f);
            // Screen Y points down, so flip Y to keep the cube's top on top.
            out.push_back(cx + p.x);
            out.push_back(cy - p.y);
            out.push_back(-5.0f);

            out.push_back(tint.r);
            out.push_back(tint.g);
            out.push_back(tint.b);
            // Flip V so side textures are the right way up
            out.push_back(tu);
            out.push_back(1.0f - tv);

            out.push_back(layer);
            out.push_back(overlay);
            out.push_back(fd.tintBase ? 1.0f : 0.0f);
            out.push_back(fd.tintOverlay ? 1.0f : 0.0f);
            out.push_back(shade);
        }
    }
}

} // namespace

// ---------------------------------------------------------------------------
// Hotbar
// ---------------------------------------------------------------------------

Hotbar::Hotbar() {
    resize(9);
}

Hotbar::~Hotbar() = default;

void Hotbar::resize(int count) {
    if (count <= 0) count = 1;
    slotCount = count;
    slots.resize(slotCount);
    if (activeSlot >= slotCount) activeSlot = slotCount - 1;
}

void Hotbar::setSlot(int index, BlockId blockId, int count, const std::string* meta) {
    if (index >= 0 && index < slotCount) {
        const bool same = slots[index].blockId == blockId && blockId != 0 && count > 0;
        slots[index].blockId = blockId;
        slots[index].count = count;
        if (meta) slots[index].meta = (blockId != 0 && count > 0) ? *meta : std::string();
        else if (!same) slots[index].meta.clear();
    }
}

HotbarSlot Hotbar::getSlot(int index) const {
    if (index >= 0 && index < slotCount) return slots[index];
    return HotbarSlot{};
}

void Hotbar::setOffhand(BlockId blockId, int count, const std::string* meta) {
    if (count <= 0) { blockId = 0; count = 0; }
    const bool same = offhand.blockId == blockId && blockId != 0;
    offhand.blockId = blockId;
    offhand.count = count;
    if (meta) offhand.meta = blockId != 0 ? *meta : std::string();
    else if (!same) offhand.meta.clear();
}

void Hotbar::swapOffhand() {
    if (activeSlot < 0 || activeSlot >= slotCount) return;
    std::swap(slots[activeSlot], offhand);
}

void Hotbar::nextSlot() {
    if (isCreativeOpen) return;
    activeSlot = (activeSlot + 1) % slotCount;
}

void Hotbar::previousSlot() {
    if (isCreativeOpen) return;
    activeSlot = (activeSlot - 1 + slotCount) % slotCount;
}

BlockId Hotbar::getActiveBlockId() const {

    if (activeSlot >= 0 && activeSlot < static_cast<int>(slots.size())) {
        return slots[activeSlot].blockId;
    }
    return 0;
}

void Hotbar::toggleCreativeInventory() {
    isCreativeOpen = !isCreativeOpen;
    std::cout << "[Creative Inventory] " << (isCreativeOpen ? "Opened" : "Closed") << std::endl;
}

void Hotbar::handleMouseClick(double mouseX, double mouseY, int screenWidth, int screenHeight) {
    // Creative inventory clicks are handled by inventory.lua (via InventorySystem)
}

void Hotbar::updateBuffers(int screenWidth, int screenHeight) {
    const float W = static_cast<float>(screenWidth);
    const float H = static_cast<float>(screenHeight);
    const BarLayout bar = computeBar(*this, W, H);

    std::vector<float> iconVerts, glintVerts;

    for (int i = 0; i < slotCount; ++i) {
        const glm::vec2 c = slotCenter(bar, i);
        const bool shimmer = slots[i].blockId != 0 && itemglint::forSlot(i, slots[i].blockId);
        appendIcon(shimmer ? glintVerts : iconVerts, slots[i].blockId, c.x, c.y, bar.box, slots[i].meta);
    }

    if (offhand.blockId != 0 && offhand.count > 0) {          // the offhand slot (-1), left of the bar
        const glm::vec2 c = slotCenter(bar, -1);
        const bool shimmer = itemglint::has(BlockRegistry::getInstance().getBlock(offhand.blockId).name, offhand.meta);
        appendIcon(shimmer ? glintVerts : iconVerts, offhand.blockId, c.x, c.y, bar.box, offhand.meta);
    }

    // the shimmering ones: their own buffer, drawn with the glint switched on (render3DIcons)
    glintVertexCount = static_cast<unsigned int>(glintVerts.size() / 13);
    if (glintVertexCount > 0) {
        rhi::setVoxelIconLayout(m_glints);
        m_glints.setData(glintVerts.data(), glintVerts.size(), true);
    }

    iconVertexCount = static_cast<unsigned int>(iconVerts.size() / 13);
    if (iconVertexCount == 0) return;
    rhi::setVoxelIconLayout(m_icons);
    m_icons.setData(iconVerts.data(), iconVerts.size(), true);
}

void Hotbar::renderSlots(GLuint /*uiShader*/, GLuint /*texturedUIShader*/) {
    int vp[4];
    rhi::getViewport(vp);
    const float W = static_cast<float>(vp[2]);
    const float H = static_cast<float>(vp[3]);

    const bool cullWasOn = rhi::cullEnabled();
    const bool depthWasOn = rhi::depthTestEnabled();

    rhi::setDepthTest(false);
    rhi::setCull(false);
    rhi::setBlend(rhi::Blend::Alpha);

    if (!ensureUiGL()) {
        if (cullWasOn) rhi::setCull(true);
        if (depthWasOn) rhi::setDepthTest(true);
        return;
    }

    if (kDebugRedBox) {
        std::vector<Vtx> dbg;
        addRect(dbg, 20.0f, 20.0f, 220.0f, 80.0f, glm::vec4(1.0f, 0.0f, 0.0f, 1.0f));
        drawUi(dbg, 0, false, W, H);
    }

    const BarLayout bar = computeBar(*this, W, H);
    const glm::vec4 white(1.0f);

    // 1. Fallback slot boxes, only when there is no bar texture.
    if (!bar.textured) {
        std::vector<Vtx> v;
        for (int i = 0; i < slotCount; ++i) {
            const glm::vec2 o = slotOrigin(bar, i);
            const glm::vec4 border = (i == activeSlot)
                ? glm::vec4(1.0f, 0.85f, 0.1f, 1.0f)
                : glm::vec4(0.25f, 0.25f, 0.25f, 0.8f);
            addRect(v, o.x - 3.0f, o.y - 3.0f, o.x + bar.box + 3.0f, o.y + bar.box + 3.0f, border);
            addRect(v, o.x, o.y, o.x + bar.box, o.y + bar.box, glm::vec4(0.12f, 0.12f, 0.12f, 0.75f));
        }
        drawUi(v, 0, false, W, H);
    }

    // 1b. The offhand slot: only while something is in it (like Minecraft), in a frame of the bar's own size
    if (offhand.blockId != 0 && offhand.count > 0) {
        const glm::vec2 o = slotOrigin(bar, -1);
        const float e = std::max(2.0f, bar.box * 0.06f);
        std::vector<Vtx> v;
        addRect(v, o.x - e, o.y - e, o.x + bar.box + e, o.y + bar.box + e, glm::vec4(0.55f, 0.58f, 0.64f, 0.9f));
        addRect(v, o.x, o.y, o.x + bar.box, o.y + bar.box, glm::vec4(0.10f, 0.11f, 0.13f, 0.82f));
        drawUi(v, 0, false, W, H);
    }

    // 2. Bar texture.
    if (bar.textured) {
        std::vector<Vtx> v;
        addQuad(v, bar.x, bar.y, bar.x + bar.w, bar.y + bar.h, 0.0f, 0.0f, 1.0f, 1.0f, white);
        drawUi(v, customTextureID, true, W, H);
    }

    // 3. Selection frame, centered on the active slot.
    if (bar.textured && selectedTextureID != 0) {
        float selW = kFallbackSelW, selH = kFallbackSelH;
        textureSize(selectedTextureID, selW, selH, kFallbackSelW, kFallbackSelH);

        const glm::vec2 c = slotCenter(bar, activeSlot);
        const float halfW = selW * bar.s * 0.5f;
        const float halfH = selH * bar.s * 0.5f;
        std::vector<Vtx> v;
        addQuad(v, c.x - halfW, c.y - halfH, c.x + halfW, c.y + halfH,
                0.0f, 0.0f, 1.0f, 1.0f, white);
        drawUi(v, selectedTextureID, true, W, H);
    }

    if (cullWasOn) rhi::setCull(true);
    if (depthWasOn) rhi::setDepthTest(true);
}

void Hotbar::render3DIcons(GLuint voxelShader, GLuint textureArrayID) {
    int vp[4];
    rhi::getViewport(vp);
    const float width = static_cast<float>(vp[2]);
    const float height = static_cast<float>(vp[3]);
    const glm::mat4 orthoProj = glm::ortho(0.0f, width, height, 0.0f, -100.0f, 100.0f);

    // Item cooldowns: a grey sweep over a slot, from the top down to nothing (drawn after the icons, so it lies on them)
    struct CooldownSweep {
        Hotbar& hb; float W, H;
        ~CooldownSweep() {
            if (!itemcd::table().size()) return;
            const BarLayout bar = computeBar(hb, W, H);
            std::vector<Vtx> v;
            for (int i = -1; i < hb.slotCount; ++i) {
                const BlockId id = i < 0 ? hb.getOffhandBlockId() : hb.slots[i].blockId;
                if (id == 0) continue;
                const float f = itemcd::fraction(BlockRegistry::getInstance().getBlock(id).name);
                if (f <= 0.0f) continue;
                const glm::vec2 o = slotOrigin(bar, i);
                addRect(v, o.x, o.y + bar.box * (1.0f - f), o.x + bar.box, o.y + bar.box, glm::vec4(0.9f, 0.9f, 0.9f, 0.45f));
            }
            if (v.empty()) return;
            rhi::setDepthTest(false); rhi::setCull(false); rhi::setBlend(rhi::Blend::Alpha);
            drawUi(v, 0, false, W, H);
        }
    } cooldownSweep{ *this, width, height };

    // Model blocks: their model, turned like the cubes (after the flat icons below, so it's called at the end)
    struct ModelIcons {
        Hotbar& hb; float W, H; glm::mat4 ortho;
        ~ModelIcons() {
            const BarLayout bar = computeBar(hb, W, H);
            for (int i = -1; i < hb.slotCount; ++i) {
                const BlockId id = i < 0 ? hb.getOffhandBlockId() : hb.slots[i].blockId;
                if (id == 0) continue;
                const BlockProperty& p = BlockRegistry::getInstance().getBlock(id);
                if (p.itemModelPath.empty() && (p.modelPath.empty() || !p.inventoryImage.empty())) continue;
                const glm::vec2 c = slotCenter(bar, i);
                modelitem::g_look = modelitem::lookOf(i < 0 ? hb.offhand.meta : hb.slots[i].meta);
                modelitem::drawIcon(id, c.x, c.y, bar.box * 0.62f, ortho);
                modelitem::g_look.clear();
            }
        }
    } modelIcons{ *this, width, height, orthoProj };

    if (iconVertexCount == 0 && glintVertexCount == 0) return;
    const glm::mat4 identity(1.0f);

    // Icons only contain their front faces (see appendIcon), so no depth test is needed.
    // Don't rely on whatever state drawing the world or the previous UI left behind.
    const bool depthWasOn = rhi::depthTestEnabled();
    rhi::setDepthTest(false);
    rhi::setCull(false);
    rhi::setScissor(false);
    rhi::setStencil(false);
    rhi::setBlend(rhi::Blend::Alpha);

    const rhi::ProgramView voxel(voxelShader);
    voxel.use();
    voxel.setInt("u_IsGUI", 1);
    voxel.setInt("u_Unlit", 1);

    rhi::bindNativeTextureArray(0, textureArrayID);
    voxel.setInt("textureArray", 0);
    useBlockPages(voxel);

    voxel.setMat4("model", glm::value_ptr(identity));
    voxel.setMat4("view", glm::value_ptr(identity));
    voxel.setMat4("projection", glm::value_ptr(orthoProj));

    if (iconVertexCount > 0) m_icons.drawTriangles(0, static_cast<int>(iconVertexCount));
    if (glintVertexCount > 0) {
        itemglint::setUniforms(voxelShader, true);
        m_glints.drawTriangles(0, static_cast<int>(glintVertexCount));
        itemglint::setUniforms(voxelShader, false);
    }

    voxel.setInt("u_IsGUI", 0);
    voxel.setInt("u_Unlit", 0);
    if (depthWasOn) rhi::setDepthTest(true);
}

// Where the bar is on screen, in pixels (top-left x, y and size), for mods drawing HUD
// pieces next to it (hearts, hunger): Lua hotbar.get_rect(W, H).
void hotbarScreenRect(const Hotbar& hb, float W, float H, float& x, float& y, float& w, float& h) {
    const BarLayout b = computeBar(hb, W, H);
    x = b.x; y = b.y; w = b.w; h = b.h;
}

// Where slot i's icon area is on screen (pixels, top-left x, y and size): the engine draws
// stack counts there, and mods can use it for their own overlays.
void hotbarSlotRect(const Hotbar& hb, int i, float W, float H, float& x, float& y, float& size) {
    const BarLayout b = computeBar(hb, W, H);
    const glm::vec2 o = slotOrigin(b, i);
    x = o.x; y = o.y; size = b.box;
}
