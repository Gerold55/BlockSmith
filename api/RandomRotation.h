// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Random texture rotation (what Minecraft does to grass and dirt so a field does not show a grid): a block's picture is turned by a
// quarter turn chosen from the block's position, so every cell looks the same kind but no two neighbours line up.
//
//   engine.register_block(name, ..., { random_rotation = true })        top faces only (the usual choice)
//   random_rotation = "top" | "bottom" | "sides" | "top_bottom" | "all" | "none" | true | false
//   engine.override_block(name, { random_rotation = "all" })            change a block another mod registered
//   engine.get_random_rotation(name) -> mode string
//   engine.get_texture_turn(x, y, z, face) -> 0..3   quarter turns this face is drawn with (face: "top" "bottom" "north" "east" "south" "west")
//
// The turn is a function of the position only (never of the seed or the clock): the same on a server, every client, and after every reload.
// It changes the picture's corners, not a shader, so it works the same in OpenGL and Vulkan. Faces that are turned are not merged into big
// quads by the greedy mesher (a plain face still is). Only whole-cube blocks; models, plants and liquids are not touched.

#include <sol/sol.hpp>
#include <cstdint>
#include <string>

namespace randrot {

enum : uint8_t { kTop = 1, kBottom = 2, kSides = 4 };

inline uint8_t parse(const sol::object& o) {
    if (o.is<bool>()) return o.as<bool>() ? kTop : 0;
    if (!o.is<std::string>()) return 0;
    const std::string s = o.as<std::string>();
    if (s == "top" || s == "true") return kTop;
    if (s == "bottom") return kBottom;
    if (s == "sides") return kSides;
    if (s == "top_bottom") return kTop | kBottom;
    if (s == "all") return kTop | kBottom | kSides;
    return 0;
}
inline const char* name(uint8_t m) {
    switch (m) { case 0: return "none"; case kTop: return "top"; case kBottom: return "bottom"; case kSides: return "sides";
                 case kTop | kBottom: return "top_bottom"; default: return "all"; }
}
// face: 0 +x(east) 1 -x(west) 2 +y(top) 3 -y(bottom) 4 +z(south) 5 -z(north)  (the mesher's numbering)
inline bool applies(uint8_t mode, int face) { return face == 2 ? (mode & kTop) : face == 3 ? (mode & kBottom) : (mode & kSides); }
// quarter turns 0..3 for the face of the block at world x, y, z
inline int turn(int x, int y, int z, int face) {
    uint64_t h = static_cast<uint64_t>(static_cast<uint32_t>(x)) * 0x9E3779B97F4A7C15ull;
    h ^= (static_cast<uint64_t>(static_cast<uint32_t>(z)) + 0x7F4A7C15ull) * 0xC2B2AE3D27D4EB4Full;
    h ^= (static_cast<uint64_t>(static_cast<uint32_t>(y)) + 0x165667B1ull) * 0x165667B19E3779F9ull;
    h ^= static_cast<uint64_t>(face + 1) * 0xD6E8FEB86659FD93ull;
    h ^= h >> 32; h *= 0xD6E8FEB86659FD93ull; h ^= h >> 29;
    return static_cast<int>((h >> 7) & 3u);
}
// rotate a face's four corner pictures by `t` quarter turns (u, v of corner i come from corner i + t)
inline void rotateUV(float (&u)[4], float (&v)[4], int t) {
    float ou[4], ov[4];
    for (int i = 0; i < 4; ++i) { ou[i] = u[i]; ov[i] = v[i]; }
    for (int i = 0; i < 4; ++i) { u[i] = ou[(i + t) & 3]; v[i] = ov[(i + t) & 3]; }
}

}  // namespace randrot
