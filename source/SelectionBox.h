// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A block's selection box (register_block / engine.override_block `selection_box`): the part of its cell that you can aim at
// and that the outline is drawn around - a flower is picked by its stem, not by the whole empty cell around it.
//
//   selection_box = { 0.25, 0.0, 0.25,  0.75, 0.7, 0.75 }      -- x1, y1, z1, x2, y2, z2 inside the cell (0 to 1)
//   selection_box = { type = "fixed", fixed = { -0.25, -0.5, -0.25,  0.25, 0.25, 0.25 } }   -- Luanti's form (-0.5 to 0.5)
//   selection_box = false                                       -- back to the whole cell
//   collision_box = true                                        -- collide with only that box too (a bed is 9/16 high)
//   collision_height = 1.5                                      -- (with collision_box) that tall to walk into: a fence you can't jump over
// Blocks with their own shape (slabs, stairs, doors, signs, mirrors) keep it.

#include "Types.h"
#include <sol/sol.hpp>
#include <algorithm>

inline void applySelectionBox(BlockProperty& b, const sol::table& props) {
    {   // collision_box = true: you walk into only the selection box (a bed), not the whole cell around it
        sol::object cb = props["collision_box"];
        if (cb.is<bool>()) b.collideBox = cb.as<bool>();
        sol::object ch = props["collision_height"];
        if (ch.is<double>()) b.collisionHeight = std::clamp(static_cast<float>(ch.as<double>()), 1.0f, 4.0f);
    }
    sol::object o = props["selection_box"];
    if (!o.valid() || o.get_type() == sol::type::lua_nil) return;
    if (o.is<bool>()) { if (!o.as<bool>()) b.hasSelectionBox = false; return; }
    if (!o.is<sol::table>()) return;
    sol::table t = o.as<sol::table>();
    sol::table box = t;
    bool luanti = false;
    sol::object fixed = t["fixed"];
    if (fixed.is<sol::table>()) { box = fixed.as<sol::table>(); luanti = true; }     // { type = "fixed", fixed = {...} }
    float v[6];
    for (int i = 0; i < 6; ++i) {
        sol::object n = box[i + 1];
        if (!n.is<double>()) return;                  // (not six numbers: ignored)
        v[i] = static_cast<float>(n.as<double>());
        if (v[i] < 0.0f) luanti = true;               // negative numbers: Luanti's -0.5..0.5 cell
    }
    if (luanti) for (float& f : v) f += 0.5f;
    glm::vec3 mn(std::min(v[0], v[3]), std::min(v[1], v[4]), std::min(v[2], v[5]));
    glm::vec3 mx(std::max(v[0], v[3]), std::max(v[1], v[4]), std::max(v[2], v[5]));
    mn = glm::clamp(mn, glm::vec3(0.0f), glm::vec3(1.0f));
    mx = glm::clamp(mx, glm::vec3(0.0f), glm::vec3(1.0f));
    if (mx.x - mn.x < 0.02f || mx.y - mn.y < 0.02f || mx.z - mn.z < 0.02f) return;
    b.hasSelectionBox = true;
    b.selMin = mn;
    b.selMax = mx;
}
