// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Blocks with a `model` (JSON / Bedrock / b3d) drawn as items: in the hand, on the hotbar, in the
// inventory. The engine (EngineCore.h) installs the drawing; the UI files only call it.
#include "Types.h"
#include <cmath>
#include <cctype>
#include <functional>
#include <string>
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
// A stack may carry its own picture for its item_model (its data "d.look=<picture>", which may be made of others:
// "base.png+layer.png#rrggbb"). Whoever draws such a stack sets this around the draw.
inline std::string g_look;
inline std::string lookOf(const std::string& meta) {
    // (written by tools.with_data, which keeps other characters as %XX)
    const size_t at = meta.find("d.look=");
    if (at == std::string::npos || (at != 0 && meta[at - 1] != ',')) return "";
    const size_t end = meta.find(',', at);
    const std::string raw = meta.substr(at + 7, end == std::string::npos ? std::string::npos : end - at - 7);
    std::string v;
    auto hex = [](char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'A' && c <= 'F' ? c - 'A' + 10 : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; };
    for (size_t i = 0; i < raw.size(); ++i) {
        if (raw[i] == '%' && i + 2 < raw.size() && hex(raw[i + 1]) >= 0 && hex(raw[i + 2]) >= 0) {
            v += static_cast<char>(hex(raw[i + 1]) * 16 + hex(raw[i + 2])); i += 2;
        } else v += raw[i];
    }
    if (v.size() > 200 || v.find("..") != std::string::npos) return "";
    for (const char c : v)
        if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '.' || c == '/' || c == '-' || c == '#' || c == '+')) return "";
    return v;
}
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
