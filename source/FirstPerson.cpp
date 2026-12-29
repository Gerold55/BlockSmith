// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#if defined(_WIN32) && !defined(NOMINMAX)
#define NOMINMAX   // (windows.h's min/max macros would break std::max and glm::max)
#endif
#include "BlockTextures.h"
#include "BlockShape.h"
#include "FirstPerson.h"
#include "Equipment.h"
#include "ItemGlint.h"
#include "ModelItem.h"
#include "Block.h"
#include "Model.h"
#include "Types.h"
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <cmath>
#include <cstddef>

namespace {

constexpr float kPi = 3.14159265f;
constexpr float kSwingSeconds = 0.3f;    // Minecraft: 6 ticks
constexpr float kEquipSeconds = 0.15f;

// The same corners and texture coordinates as chunk faces: 0 +X, 1 -X, 2 top, 3 bottom, 4 +Z, 5 -Z
void cubeFace(int f, float out[4][3]) {
    auto set = [&](int i, float x, float y, float z) { out[i][0] = x; out[i][1] = y; out[i][2] = z; };
    switch (f) {
    case 0: set(0, 1, 0, 1); set(1, 1, 0, 0); set(2, 1, 1, 0); set(3, 1, 1, 1); break;
    case 1: set(0, 0, 0, 0); set(1, 0, 0, 1); set(2, 0, 1, 1); set(3, 0, 1, 0); break;
    case 2: set(0, 0, 1, 1); set(1, 1, 1, 1); set(2, 1, 1, 0); set(3, 0, 1, 0); break;
    case 3: set(0, 0, 0, 0); set(1, 1, 0, 0); set(2, 1, 0, 1); set(3, 0, 0, 1); break;
    case 4: set(0, 0, 0, 1); set(1, 1, 0, 1); set(2, 1, 1, 1); set(3, 0, 1, 1); break;
    default: set(0, 1, 0, 0); set(1, 0, 0, 0); set(2, 0, 1, 0); set(3, 1, 1, 0); break;
    }
}
constexpr float kShade[6] = { 0.8f, 0.8f, 1.0f, 0.5f, 0.7f, 0.7f };

Vertex vert(float x, float y, float z, float u, float v, const glm::vec3& tint, float base, float overlay,
            bool tintBase, bool tintOverlay, float shade) {
    Vertex out{x, y, z, tint.r, tint.g, tint.b, u, v, base, overlay, tintBase ? 1.0f : 0.0f, tintOverlay ? 1.0f : 0.0f, shade};
    return out;
}

void pushQuad(std::vector<Vertex>& out, const Vertex (&q)[4]) {
    out.push_back(q[0]); out.push_back(q[1]); out.push_back(q[2]);
    out.push_back(q[0]); out.push_back(q[2]); out.push_back(q[3]);
}

// A box from `lo` to `hi`, all faces one colour (no texture) - the plain arm
void plainBox(std::vector<Vertex>& out, const glm::vec3& lo, const glm::vec3& hi, const glm::vec3& color) {
    for (int f = 0; f < 6; ++f) {
        float c[4][3];
        cubeFace(f, c);
        Vertex q[4];
        for (int i = 0; i < 4; ++i) {
            q[i] = vert(lo.x + c[i][0] * (hi.x - lo.x), lo.y + c[i][1] * (hi.y - lo.y), lo.z + c[i][2] * (hi.z - lo.z),
                        0, 0, color, -1.0f, -1.0f, false, false, kShade[f]);
        }
        pushQuad(out, q);
    }
}

// The block shader's inputs for a held block or the arm drawn with it (the same every time)
void setHandUniforms(const rhi::ProgramView& p, const glm::vec4& light) {
    p.setInt("u_IsGUI", 0);
    p.setInt("u_Unlit", 0);
    p.setInt("u_VoxelLight", 0);
    p.setVec4("u_FallbackLight", light.x, light.y, light.z, light.w);
    p.setFloat("u_ChunkFade", 1.0f);
    // The hand is placed near the world origin, not where the player is: without this the shader measured its distance from the camera
    // to the origin and, far from the origin, drew the held block as far-off land (averaged flat colour, washed out). Reset after the hand.
    p.setInt("u_Detached", 1);
}

} // namespace

glm::mat4 FirstPersonView::cameraBob() const {
    const float ph = m_walkDist * kPi;
    glm::mat4 m = glm::translate(glm::mat4(1.0f), glm::vec3(std::sin(ph) * m_bob * 0.5f, -std::fabs(std::cos(ph) * m_bob), 0.0f));
    m = glm::rotate(m, glm::radians(std::sin(ph) * m_bob * 3.0f), glm::vec3(0, 0, 1));
    m = glm::rotate(m, glm::radians(std::fabs(std::cos(ph - 0.2f) * m_bob) * 5.0f), glm::vec3(1, 0, 0));
    return m;
}

// the held stack's own model, wearing its own picture if it has one (ModelItem.h)
bool FirstPersonView::drawHeldModel(const glm::mat4& unit, const glm::mat4& view, const glm::mat4& proj) const {
    modelitem::g_look = look;
    // seen from outside (a camera of its own) it is a thing in the world: what is in front of it hides it.
    // Only the first-person hand, drawn with no view matrix, is laid over everything.
    const bool was = modelitem::g_inWorld;
    modelitem::g_inWorld = view != glm::mat4(1.0f);
    const bool drawn = modelitem::g_draw && modelitem::g_draw(m_held, unit, view, proj);
    modelitem::g_inWorld = was;
    modelitem::g_look.clear();
    return drawn;
}

void FirstPersonView::update(float dt, BlockId held, int slot, float speed, bool onGround, float yaw, float pitch) {
    // Switching what's in the hand: it dips out of view and comes back up
    if (held != m_held || slot != m_slot) {
        if (m_slot != -1) m_equip = 0.0f;
        m_held = held;
        m_slot = slot;
    }
    m_equip = std::min(1.0f, m_equip + dt / kEquipSeconds);

    if (m_swing >= 0.0f) {
        m_swing += dt / kSwingSeconds;
        if (m_swing >= 1.0f) m_swing = -1.0f;
    }

    // Walking bob, Minecraft's way: the phase follows the distance walked (0.6 per block), the
    // strength eases towards min(0.1, speed per tick) on the ground and to 0 in the air
    const float perTick = speed / 20.0f;
    const float target = (onGround && bobEnabled) ? std::min(0.1f, perTick) : 0.0f;
    m_bob += (target - m_bob) * std::min(1.0f, dt * 8.0f);
    m_walkDist += speed * dt * 0.6f;

    // The hand trails behind the camera when you turn and catches up (Minecraft: halfway each tick)
    if (!m_lagInit) { m_lagYaw = yaw; m_lagPitch = pitch; m_lagInit = true; }
    float dYaw = yaw - m_lagYaw;
    while (dYaw > 180.0f) { dYaw -= 360.0f; m_lagYaw += 360.0f; }
    while (dYaw < -180.0f) { dYaw += 360.0f; m_lagYaw -= 360.0f; }
    const float follow = 1.0f - std::pow(0.5f, dt * 20.0f);
    m_lagYaw += (yaw - m_lagYaw) * follow;
    m_lagPitch += (pitch - m_lagPitch) * follow;
    m_yawLag = yaw - m_lagYaw;
    m_pitchLag = pitch - m_lagPitch;
}

void FirstPersonView::swing() { m_swing = 0.0f; }

void FirstPersonView::buildMesh(BlockId id) {

    m_meshFor = id;
    std::vector<Vertex> verts;
    auto& reg = BlockRegistry::getInstance();
    m_meshIsFlat = false;
    if (id != 0) {
        const BlockProperty& p = reg.getBlock(id);
        const bool flat = p.itemModelPath.empty() && (p.inventoryLayer >= 0 || p.pattern == "plantlike");
        if (flat) {
            // An item picture (stick, tool, door...) or a plant: a card, both sides
            m_meshIsFlat = true;
            int layer = pictureLayerOf(p);
            bool tint = false;
            if (layer < 0) {
                for (int f : { 0, 2, 4, 1, 5, 3 }) if (layer < 0 && p.faces[f].baseLayer >= 0) { layer = p.faces[f].baseLayer; tint = p.faces[f].tintBase; }
            }
            const glm::vec3 color = tint ? p.defaultTint : glm::vec3(1.0f);
            Vertex q[4] = {
                vert(-0.5f, -0.5f, 0, 0, 1, color, static_cast<float>(layer), -1, tint, false, 1.0f),
                vert( 0.5f, -0.5f, 0, 1, 1, color, static_cast<float>(layer), -1, tint, false, 1.0f),
                vert( 0.5f,  0.5f, 0, 1, 0, color, static_cast<float>(layer), -1, tint, false, 1.0f),
                vert(-0.5f,  0.5f, 0, 0, 0, color, static_cast<float>(layer), -1, tint, false, 1.0f),
            };
            // The two sides a hair apart (front facing +z, back facing -z): on the same plane they
            // fought over which one shows, and the item flickered as the hand moved
            constexpr float kSideGap = 0.004f;
            for (Vertex& v : q) v.posZ = kSideGap;
            pushQuad(verts, q);
            Vertex back[4] = { q[1], q[0], q[3], q[2] };
            for (Vertex& v : back) { v.faceShading = 0.8f; v.posZ = -kSideGap; }
            pushQuad(verts, back);
        } else {
            // A block: a little cube with its own textures - or a slab / stairs in its shape
            // (BlockShape.h: a bottom slab, stairs going up away from you), the pictures lined
            // up as in the world
            shape::Box bs[shape::kMaxBoxes];
            auto none = [](int, int, int, BlockId&, uint8_t&) { return false; };

            int nb = 1;
            bs[0] = { glm::vec3(0.0f), glm::vec3(1.0f) };
            if (shape::isPartial(p)) nb = shape::boxes(p, 1, none, bs);
            for (int bi = 0; bi < nb; ++bi)
            for (int f = 0; f < 6; ++f) {
                int tf = f;
                if (p.faces[tf].baseLayer < 0) for (int g : { 2, 4, 0, 1, 5, 3 }) if (p.faces[g].baseLayer >= 0) { tf = g; break; }
                const FaceDefinition& fd = p.faces[tf];
                float c[4][3];
                cubeFace(f, c);
                Vertex q[4];
                for (int i = 0; i < 4; ++i) {
                    const glm::vec3 pt = bs[bi].mn + glm::vec3(c[i][0], c[i][1], c[i][2]) * (bs[bi].mx - bs[bi].mn);
                    const glm::vec2 uv = shape::faceUV(f, pt);
                    q[i] = vert(pt.x - 0.5f, pt.y - 0.5f, pt.z - 0.5f, uv.x, uv.y, p.defaultTint,
                                static_cast<float>(fd.baseLayer), static_cast<float>(fd.overlayLayer),
                                fd.tintBase, fd.tintOverlay, kShade[f]);
                }
                pushQuad(verts, q);
            }
        }
    } else {
        // Empty hand without an arm in the player model: a plain arm, 4 x 12 x 4 pixels, hanging
        // down from the shoulder at (0, 0, 0)
        plainBox(verts, glm::vec3(-0.125f, -0.75f, -0.125f), glm::vec3(0.125f, 0.0f, 0.125f), skinColor);
    }
    if (!m_buffer.valid()) {
        using A = rhi::VertexAttributeRaw;
        const auto F = rhi::AttrType::Float;
        m_buffer.setLayoutBytes(sizeof(Vertex), {
            A{0, 3, F, false, offsetof(Vertex, posX)},      A{1, 3, F, false, offsetof(Vertex, tintR)},
            A{2, 2, F, false, offsetof(Vertex, texCoordX)}, A{3, 1, F, false, offsetof(Vertex, baseLayer)},
            A{4, 1, F, false, offsetof(Vertex, overlayLayer)}, A{5, 1, F, false, offsetof(Vertex, tintBase)},
            A{6, 1, F, false, offsetof(Vertex, tintOverlay)},  A{7, 1, F, false, offsetof(Vertex, faceShading)},
            A{8, 4, F, false, offsetof(Vertex, lightSky)} });
    }
    m_buffer.setDataBytes(verts.data(), verts.size() * sizeof(Vertex), true);
    m_vertexCount = static_cast<int>(verts.size());
}

void FirstPersonView::drawVertices(unsigned int shader, const glm::mat4& model, const glm::mat4& proj, const glm::mat4& view) {
    const rhi::ProgramView p(shader);
    p.use();
    p.setMat4("model", glm::value_ptr(model));
    p.setMat4("view", glm::value_ptr(view));
    p.setMat4("projection", glm::value_ptr(proj));
    itemglint::setUniforms(shader, glint);
    m_buffer.drawTriangles(0, m_vertexCount);
    itemglint::setUniforms(shader, false);
}

static glm::mat4 poseTurn(glm::mat4 m, const BlockProperty::HandDisplay& d) {
    m = glm::rotate(m, glm::radians(d.r[1]), glm::vec3(0, 1, 0));
    m = glm::rotate(m, glm::radians(d.r[0]), glm::vec3(1, 0, 0));
    return glm::rotate(m, glm::radians(d.r[2]), glm::vec3(0, 0, 1));
}

void FirstPersonView::render(unsigned int blockShader, unsigned int modelShader, unsigned int textureArray, int width, int height,
                             const glm::vec4& light, const std::shared_ptr<AnimatedModel>& playerModel, bool leftHanded) {
    if (!enabled || width <= 0 || height <= 0) return;

    // Its own projection (the hand doesn't stretch with the field of view setting) and depth
    const glm::mat4 proj = glm::perspective(glm::radians(70.0f), static_cast<float>(width) / height, 0.05f, 10.0f);
    if (!g_FirstPersonKeepsDepth) rhi::clearDepth();
    rhi::setDepthTest(true);
    rhi::setDepthFuncLessEqual(false);
    rhi::setDepthWrite(true);
    rhi::setCull(false);
    rhi::setBlend(rhi::Blend::Alpha);

    // Everything is placed for the right hand; left-handed players get the mirror image
    const glm::mat4 mirror = leftHanded ? glm::scale(glm::mat4(1.0f), glm::vec3(-1.0f, 1.0f, 1.0f)) : glm::mat4(1.0f);

    // Minecraft's swing curves (s = 0..1 over the 0.3 s swing)
    const bool sw = m_swing >= 0.0f;
    const float sP = std::max(m_swing, 0.0f);
    const float sq = std::sqrt(sP);
    const float fArc = sw ? std::sin(sq * kPi) : 0.0f;          // out and back
    const float fDip = sw ? std::sin(sP * sP * kPi) : 0.0f;     // late turn
    const float fUp  = sw ? std::sin(sq * 2.0f * kPi) : 0.0f;   // up, then down
    const float fFwd = sw ? std::sin(sP * kPi) : 0.0f;          // forward
    const float lower = (1.0f - m_equip) * 0.6f;                // dips when switching slots

    // Camera motion shared by everything in the hand: Minecraft's walking bob, then the lag
    // behind the camera when turning (a tenth of how far the hand is behind)
    const float ph = m_walkDist * kPi;
    glm::mat4 cam = glm::translate(glm::mat4(1.0f), glm::vec3(std::sin(ph) * m_bob * 0.5f, -std::fabs(std::cos(ph) * m_bob), 0.0f));
    cam = glm::rotate(cam, glm::radians(std::sin(ph) * m_bob * 3.0f), glm::vec3(0, 0, 1));
    cam = glm::rotate(cam, glm::radians(std::fabs(std::cos(ph - 0.2f) * m_bob) * 5.0f), glm::vec3(1, 0, 0));
    cam = glm::rotate(cam, glm::radians(-m_pitchLag * 0.1f), glm::vec3(1, 0, 0));
    cam = glm::rotate(cam, glm::radians(m_yawLag * 0.1f), glm::vec3(0, 1, 0));
    glm::mat4 base = cam * mirror;
    if (offset != glm::vec3(0.0f) || offsetTurn != glm::vec3(0.0f)) {   // a game's own pose (using an item, aiming...)
        const glm::vec3 rest(0.56f, -0.52f, -0.72f);
        base = glm::translate(base, offset + rest);
        base = glm::rotate(base, glm::radians(offsetTurn.y), glm::vec3(0, 1, 0));
        base = glm::rotate(base, glm::radians(offsetTurn.x), glm::vec3(1, 0, 0));
        base = glm::rotate(base, glm::radians(offsetTurn.z), glm::vec3(0, 0, 1));
        base = glm::translate(base, -rest);
    }

    {   // the held picture changes while a bow is drawn: rebuild the card when its stage changes
        int pl = -1;
        if (m_held != 0) pl = pictureLayerOf(BlockRegistry::getInstance().getBlock(m_held));
        if (m_meshFor != m_held || !m_buffer.valid() || pl != m_meshPicLayer) { buildMesh(m_held); m_meshPicLayer = pl; }
    }

    if (m_held != 0) {
        const rhi::ProgramView block(blockShader);
        block.use();
        rhi::bindNativeTextureArray(0, textureArray);
        block.setInt("textureArray", 0);
        useBlockPages(block);
        setHandUniforms(block, light);
        const rhi::Uniform fogLoc = block.find("u_FogEnabled");
        const int fogWas = block.getInt(fogLoc);
        if (fogLoc.valid()) fogLoc.setInt(0);

        // Where Minecraft holds things (measured against its screenshots): (0.56, -0.52, -0.72),
        // with its swing: out to the side and back, up then down, forward, while turning
        glm::mat4 m = base * glm::translate(glm::mat4(1.0f), glm::vec3(-0.4f * fArc, 0.2f * fUp, -0.2f * fFwd));
        m = glm::translate(m, glm::vec3(0.56f, -0.52f - lower, -0.72f));
        m = glm::rotate(m, glm::radians(45.0f - 20.0f * fDip), glm::vec3(0, 1, 0));
        m = glm::rotate(m, glm::radians(-20.0f * fArc), glm::vec3(0, 0, 1));
        m = glm::rotate(m, glm::radians(-80.0f * fArc), glm::vec3(1, 0, 0));
        if (m_meshIsFlat) {
            // Items and plants: a flat picture held up and tilted
            m = glm::rotate(m, glm::radians(-45.0f), glm::vec3(0, 1, 0));
            m = glm::translate(m, glm::vec3(0.0f, 0.17f, -0.03f));
            m = glm::rotate(m, glm::radians(-25.0f), glm::vec3(0, 1, 0));
            m = glm::rotate(m, glm::radians(15.0f), glm::vec3(0, 0, 1));
            m = glm::scale(m, glm::vec3(0.5f));
        } else {
            m = glm::scale(m, glm::vec3(0.4f));   // a block: turned 45 degrees (above), 0.4 big
        }
        bool modelDrawn = false;
        const BlockProperty& heldProp = BlockRegistry::getInstance().getBlock(m_held);
        if (!m_meshIsFlat && heldProp.displayFirst.set && modelitem::g_draw) {      // item_display: the item's own pose
            const BlockProperty::HandDisplay& d = heldProp.displayFirst;
            glm::mat4 own = base * glm::translate(glm::mat4(1.0f), glm::vec3(-0.4f * fArc, 0.2f * fUp, -0.2f * fFwd));
            own = glm::translate(own, glm::vec3(0.56f + d.t[0], -0.52f - lower + d.t[1], -0.72f + d.t[2]));
            own = glm::rotate(own, glm::radians(-20.0f * fArc), glm::vec3(0, 0, 1));
            own = glm::rotate(own, glm::radians(-60.0f * fArc), glm::vec3(1, 0, 0));
            own = poseTurn(own, d);
            modelDrawn = drawHeldModel( glm::scale(own, glm::vec3(d.s)), glm::mat4(1.0f), proj);
        }
        if (!modelDrawn && !m_meshIsFlat && (!heldProp.modelPath.empty() || !heldProp.itemModelPath.empty()))
            modelDrawn = modelitem::g_draw && drawHeldModel( glm::scale(glm::translate(m, glm::vec3(-0.45f, 0.55f, 0.0f)), glm::vec3(0.6f)), glm::mat4(1.0f), proj);   // raised: a model is no cube filling its box
        if (!modelDrawn) drawVertices(blockShader, m, proj);
        if (fogLoc.valid()) fogLoc.setInt(fogWas);
    } else if (showEmptyHand) {
        // Empty hand: the arm rising from the bottom corner with the hand end towards you, like
        // Minecraft's (fitted to its screenshots). The arm hangs from the shoulder at the origin.
        // Minecraft's arm swing: out and back, up then down, forward, turning 70 degrees
        glm::mat4 m = base * glm::translate(glm::mat4(1.0f), glm::vec3(-0.3f * fArc, 0.4f * fUp, -0.4f * fFwd));
        m = glm::translate(m, glm::vec3(0.570f, -0.903f - lower, -0.743f));
        m = glm::rotate(m, glm::radians(70.0f * fArc), glm::vec3(0, 1, 0));
        m = glm::rotate(m, glm::radians(-20.0f * fDip), glm::vec3(0, 0, 1));
        m = glm::rotate(m, glm::radians(74.1f), glm::vec3(0, 1, 0));
        m = glm::rotate(m, glm::radians(206.4f), glm::vec3(1, 0, 0));
        m = glm::rotate(m, glm::radians(56.0f), glm::vec3(0, 0, 1));
        m = glm::scale(m, glm::vec3(1.19f, 1.0f, 1.19f));   // a touch thicker, like Minecraft's

        bool drawn = false;
        if (playerModel && playerModel->loaded) {
            const rhi::ProgramView modelProgram(modelShader);
            modelProgram.use();
            modelProgram.setMat4("view", glm::value_ptr(glm::mat4(1.0f)));
            modelProgram.setMat4("projection", glm::value_ptr(proj));
            for (const std::string& bone : leftHanded ? leftArmBones : rightArmBones) {
                // The left arm is already the mirror of the right one: mirror it back
                glm::mat4 armM = leftHanded ? m * glm::scale(glm::mat4(1.0f), glm::vec3(-1, 1, 1)) : m;
                // The arm is drawn as the model has it (no extra roll about its long axis): the end of the hand faces you with its plain skin
                // and the finger marks sit on the side.
                if (playerModel->drawBone(modelShader, bone, armM)) {
                    drawn = true;
                    equip::drawSleeve(playerModel.get(), modelShader, bone, armM);      // the chestplate's sleeve and the glove over your arm
                    break;
                }
            }
        }
        if (!drawn) {
            const rhi::ProgramView block(blockShader);
            block.use();
            setHandUniforms(block, light);
            const rhi::Uniform fogLoc = block.find("u_FogEnabled");
            const int fogWas = block.getInt(fogLoc);
            if (fogLoc.valid()) fogLoc.setInt(0);
            drawVertices(blockShader, m, proj);
            if (fogLoc.valid()) fogLoc.setInt(fogWas);
        }
    }
    rhi::ProgramView(blockShader).setInt("u_Detached", 0);
    if (!g_FirstPersonKeepsDepth) rhi::clearDepth();   // the HUD draws on top without fighting the hand
}

void FirstPersonView::renderThirdPerson(unsigned int blockShader, unsigned int textureArray, const glm::mat4& view,
                                        const glm::mat4& proj, const glm::vec4& light,
                                        const std::shared_ptr<AnimatedModel>& playerModel,
                                        const glm::mat4& modelWorld, bool leftHanded) {
    if (!showInThirdPerson || m_held == 0 || !playerModel || !playerModel->loaded) return;

    // The hand: the bottom middle of the forearm's cubes (the bone's own pivot if it has none),
    // moved with the bone as the animations pose it
    glm::mat4 arm(1.0f);
    std::shared_ptr<Bone> bone;
    for (const std::string& name : leftHanded ? leftHandBones : rightHandBones) {
        if (playerModel->boneMatrix(name, modelWorld, arm)) { bone = playerModel->getBone(name); break; }
    }
    if (!bone) return;
    glm::vec3 hand = bone->pivot;
    if (bone->hasBounds) {
        const glm::vec3 c = (bone->boundsMin + bone->boundsMax) * 0.5f;
        hand = glm::vec3(c.x, bone->boundsMin.y, c.z);
    }

    {   // the held picture changes while a bow is drawn: rebuild the card when its stage changes
        int pl = -1;
        if (m_held != 0) pl = pictureLayerOf(BlockRegistry::getInstance().getBlock(m_held));
        if (m_meshFor != m_held || !m_buffer.valid() || pl != m_meshPicLayer) { buildMesh(m_held); m_meshPicLayer = pl; }
    }

    // In the arm's own frame: down the arm is -Y and the model's front is -Z, as it hangs at rest
    glm::mat4 m = arm * glm::translate(glm::mat4(1.0f), hand);
    {   // item_display: the item's own pose (+X = the player's right, +Y up, -Z forward; mirrored for the left hand)
        const BlockProperty& dp = BlockRegistry::getInstance().getBlock(m_held);
        const BlockProperty::HandDisplay& d = raised && dp.displayRaised.set ? dp.displayRaised : dp.displayThird;
        if (d.set && !m_meshIsFlat && modelitem::g_draw) {
            BlockProperty::HandDisplay side = d;
            if (leftHanded) { side.t[0] = -d.t[0]; side.r[1] = -d.r[1]; side.r[2] = -d.r[2]; }
            glm::mat4 own = glm::scale(m, glm::vec3(-1.0f, 1.0f, 1.0f));
            own = poseTurn(glm::translate(own, glm::vec3(side.t[0], side.t[1], side.t[2])), side);
            if (drawHeldModel( glm::scale(own, glm::vec3(d.s)), view, proj)) return;
        }
    }
    const bool isTool = !BlockRegistry::getInstance().getBlock(m_held).toolType.empty();
    if (m_meshIsFlat) {
        // Like Minecraft: the picture stands on its edge beside the hand, the handle in the fist
        // and the tip pointing forward and a little up
        // The hand bone's frame is mirrored (Bedrock models are stored mirrored on X): its X is the model's -X, its Z points to the
        // back. Mirror it back first, so that -Z is forward, +Y up and +X outward (to the player's right), a proper right-handed frame.
        m = glm::scale(m, glm::vec3(-1.0f, 1.0f, 1.0f));
        const BlockProperty& hp = BlockRegistry::getInstance().getBlock(m_held);
        if (gripMiddle) m = glm::translate(m, glm::vec3(0.0f, 0.09f, 0.0f));   // (a little up the arm, so the fingers close round it)
        else m = glm::translate(m, glm::vec3(0.0f, hp.handAim ? 0.0f : -0.0625f, hp.handAim ? 0.0f : -0.06f));
        if (hp.handAim) {
            // picture x -> down the arm (-Y: forward when the arm is raised to aim), picture y -> -Z (up then)
            glm::mat4 along(1.0f);
            along[0] = glm::vec4(0.0f, -1.0f, 0.0f, 0.0f);
            along[1] = glm::vec4(0.0f, 0.0f, -1.0f, 0.0f);
            along[2] = glm::vec4(1.0f, 0.0f, 0.0f, 0.0f);
            m = m * along;
            m = glm::rotate(m, glm::radians(hp.handTurn), glm::vec3(0, 0, 1));
            m = glm::scale(m, glm::vec3(hp.handSize));
            m = glm::translate(m, glm::vec3(-hp.handGripX, -hp.handGripY, 0.0f));
        } else if (isTool) {
            // A tool (Minecraft's "handheld"): the picture stands in the vertical plane that faces outward (its right edge forward,
            // its top edge up), so its handle-to-tip diagonal points forward and up at 45 degrees:
            // picture x -> forward (-Z), picture y -> up (+Y), picture normal -> outward (+X) = a quarter turn about Y.
            m = glm::rotate(m, glm::radians(90.0f), glm::vec3(0, 1, 0));
        } else {
            // Any other flat item (food, a bucket, a stick...): lies flat in the fist, its face up, its top edge pointing forward -
            // picture y -> forward (-Z), picture normal -> up (+Y) = a quarter turn about X; shifted so its bottom edge is in the hand
            m = glm::rotate(m, glm::radians(-90.0f), glm::vec3(1, 0, 0));
            if (!gripMiddle) m = glm::translate(m, glm::vec3(0.0f, 0.3f, 0.0f));
        }
        if (!hp.handAim) m = glm::scale(m, glm::vec3(0.55f));
        if (isTool && !hp.handAim) m = glm::translate(m, glm::vec3(0.25f, 0.25f, 0.0f));   // the handle end in the hand
    } else {
        // A block: a small cube held in the fist, turned a little
        m = glm::translate(m, glm::vec3(0.0f, -0.09f, -0.06f));
        m = glm::rotate(m, glm::radians(45.0f), glm::vec3(0, 1, 0));
        m = glm::scale(m, glm::vec3(0.3f));
    }

    if (!m_meshIsFlat && (!BlockRegistry::getInstance().getBlock(m_held).modelPath.empty() || !BlockRegistry::getInstance().getBlock(m_held).itemModelPath.empty()) && modelitem::g_draw &&
        drawHeldModel( m, view, proj)) return;

    const rhi::ProgramView block(blockShader);
    block.use();
    rhi::bindNativeTextureArray(0, textureArray);
    block.setInt("textureArray", 0);
    useBlockPages(block);
    setHandUniforms(block, light);
    const bool cullWas = rhi::cullEnabled();
    rhi::setCull(false);
    rhi::setDepthTest(true);
    drawVertices(blockShader, m, proj, view);
    if (cullWas) rhi::setCull(true);
}
