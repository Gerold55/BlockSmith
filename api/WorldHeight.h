// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// How tall the main world is. 0..255 unless a game says otherwise with world.set_height(min_y, max_y).
// Inside the range blocks are lit, collide, flow, tick and can be built on. (Storage was already unlimited:
// ChunkData's bands. Other dimensions keep 0..255.)
#include <algorithm>

namespace worldheight {
struct Range { int lo = 0; int hi = 255; };
inline Range& overworld() { static Range r; return r; }
inline void set(int lo, int hi) {   // within three bands of 256
    overworld().lo = std::clamp(lo, -256, 0);
    overworld().hi = std::clamp(hi, 255, 511);
}
inline void reset() { overworld() = Range{}; }
} // namespace worldheight
