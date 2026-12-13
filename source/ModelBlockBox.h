// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Blocks drawn from a model (register_block `model`): the part of the cell the model fills is what you aim at and what
// the outline is drawn around. The engine measures the model the first time it is drawn; a `selection_box` set by the
// mod wins. Blocks with rotation = "facing" / "facing_all" turn the box with the model.
#include "Types.h"
#include <glm/glm.hpp>
#include <algorithm>

namespace modelblock {

// The box of a model block for the way it faces (meta & 3 quarter turns, as the model is drawn)
inline void box(const BlockProperty& p, uint8_t meta, glm::vec3& mn, glm::vec3& mx) {
    mn = p.selMin; mx = p.selMax;
    if (p.modelPath.empty() || (p.rotation != 4 && p.rotation != 5)) return;
    if (p.rotation == 5 && meta > 3) {            // facing_all: 4 = looks up, 5 = looks down (the same tip the model is drawn with)
        if (meta > 5) return;
        const float y0 = mn.y - 0.5f, y1 = mx.y - 0.5f, z0 = mn.z - 0.5f, z1 = mx.z - 0.5f;
        if (meta == 4) { mn.y = -z1 + 0.5f; mx.y = -z0 + 0.5f; mn.z = y0 + 0.5f; mx.z = y1 + 0.5f; }
        else           { mn.y = z0 + 0.5f;  mx.y = z1 + 0.5f;  mn.z = -y1 + 0.5f; mx.z = -y0 + 0.5f; }
        return;
    }
    // (facing: only the low two bits turn it - the rest can be a part's own state)
    for (int k = 0; k < (meta & 3); ++k) {
        // a quarter turn about the cell's middle: (dx, dz) -> (-dz, dx)
        const float x0 = mn.x - 0.5f, x1 = mx.x - 0.5f, z0 = mn.z - 0.5f, z1 = mx.z - 0.5f;
        const float nx0 = -z1, nx1 = -z0, nz0 = x0, nz1 = x1;
        mn.x = nx0 + 0.5f; mx.x = nx1 + 0.5f; mn.z = nz0 + 0.5f; mx.z = nz1 + 0.5f;
    }
}

}   // namespace modelblock
