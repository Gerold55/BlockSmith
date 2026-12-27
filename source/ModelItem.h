// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Blocks with a `model` (JSON / Bedrock / b3d) drawn as items: in the hand, on the hotbar, in the
// inventory. The engine (EngineCore.h) installs the drawing; the UI files only call it.
#include "Types.h"
#include <cmath>
#include <functional>
#include <unordered_map>
#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>

namespace modelitem {
// How far block icons are turned about the up axis, in degrees (engine.set_icon_turn). 0 = the engine's own
// view: a block's +Z face on the left, +X on the right. 90 = the +Z face on the right.
inline float g_iconTurn = 0.0f;
// ...and more for single blocks (engine.set_icon_turn(turn, block)), e.g. a block whose front faces away
inline std::unordered_map<BlockId, float> g_blockTurns;
inline glm::vec3 g_light{1.0f};                      // how brightly the next model item is lit (items lying in the world)
inline bool g_inWorld = false;                     // drawn among the world's things: its depth is kept
inline float g_drawingTurn = 0.0f;                  // the whole turn of the icon being drawn
inline void beginIcon(BlockId id) {
    const auto it = g_blockTurns.find(id);
    g_drawingTurn = g_iconTurn + (it == g_blockTurns.end() ? 0.0f : it->second);
}

// A direction, or a point measured from the block's centre, turned by g_iconTurn
inline glm::vec3 turned(const glm::vec3& v) {
    const float a = glm::radians(g_drawingTurn), c = std::cos(a), s = std::sin(a);
    return glm::vec3(c * v.x + s * v.z, v.y, c * v.z - s * v.x);
}
// Draws block `id`'s model fitted into a unit box centred on the origin (y up, front -z), with `unit`
// applied to that box, seen through view/proj. Returns false when `id` has no usable model.
inline std::function<bool(BlockId, const glm::mat4& unit, const glm::mat4& view, const glm::mat4& proj)> g_draw;

// As a GUI icon: centred at (cx, cy), `size` pixels, turned like the isometric cubes. `ortho` is the
// screen projection (y down).
inline bool drawIcon(BlockId id, float cx, float cy, float size, const glm::mat4& ortho) {
    if (!g_draw) return false;
    beginIcon(id);
    glm::mat4 u(1.0f);
    u = glm::translate(u, glm::vec3(cx, cy, 0.0f));
    u = glm::scale(u, glm::vec3(size, -size, size));              // y down on screen, model y up
    u = glm::rotate(u, glm::radians(30.0f), glm::vec3(1, 0, 0));
    u = glm::rotate(u, glm::radians(135.0f + g_drawingTurn), glm::vec3(0, 1, 0));   // the model's front (-z) towards the viewer
    return g_draw(id, u, glm::mat4(1.0f), ortho);
}
}
