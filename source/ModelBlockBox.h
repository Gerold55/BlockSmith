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
    if (p.rotation == 5 && meta > 3) return;      // (facing_all: up and down aren't turns)
    // (facing: only the low two bits turn it - the rest can be a part's own state)
    for (int k = 0; k < (meta & 3); ++k) {
        // a quarter turn about the cell's middle: (dx, dz) -> (-dz, dx)
        const float x0 = mn.x - 0.5f, x1 = mx.x - 0.5f, z0 = mn.z - 0.5f, z1 = mx.z - 0.5f;
        const float nx0 = -z1, nx1 = -z0, nz0 = x0, nz1 = x1;
        mn.x = nx0 + 0.5f; mx.x = nx1 + 0.5f; mn.z = nz0 + 0.5f; mx.z = nz1 + 0.5f;
    }
}

}   // namespace modelblock
