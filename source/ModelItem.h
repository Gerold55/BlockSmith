// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Blocks with a `model` (JSON / Bedrock / b3d) drawn as items: in the hand, on the hotbar, in the
// inventory. The engine (EngineCore.h) installs the drawing; the UI files only call it.
#include "Types.h"
#include <functional>
#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>

namespace modelitem {
// Draws block `id`'s model fitted into a unit box centred on the origin (y up, front -z), with `unit`
// applied to that box, seen through view/proj. Returns false when `id` has no usable model.
inline std::function<bool(BlockId, const glm::mat4& unit, const glm::mat4& view, const glm::mat4& proj)> g_draw;

// As a GUI icon: centred at (cx, cy), `size` pixels, turned like the isometric cubes. `ortho` is the
// screen projection (y down).
inline bool drawIcon(BlockId id, float cx, float cy, float size, const glm::mat4& ortho) {
    if (!g_draw) return false;
    glm::mat4 u(1.0f);
    u = glm::translate(u, glm::vec3(cx, cy, 0.0f));
    u = glm::scale(u, glm::vec3(size, -size, size));              // y down on screen, model y up
    u = glm::rotate(u, glm::radians(30.0f), glm::vec3(1, 0, 0));
    u = glm::rotate(u, glm::radians(135.0f), glm::vec3(0, 1, 0));   // the model's front (-z) towards the viewer
    return g_draw(id, u, glm::mat4(1.0f), ortho);
}
}
