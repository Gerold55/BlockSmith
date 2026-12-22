// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Chiseled blocks: a block whose shape is an 8 x 8 x 8 grid of small cubes ("bits"), each empty or made of some
// material (another block's name). Mods build tools like Chisel & Bits on this: a chisel removes bits, a bit adds one.
//
// A block gets this by being registered with  pattern = "chisel".  Its shape lives in the block's TEXT (the same
// storage signs use, so it is saved with the chunk, sent to players with the chunk and when it changes, and goes
// when the block there is replaced):
//
//   front.lines[0..7]  one line per layer from the bottom (y = 0..7): 64 characters, z * 8 + x, each one the bit's
//                      material: '0' empty, then '1'-'9', 'a'-'z', 'A'-'Z' (1..61) = a place in the palette
//   back.lines         the palette: block names separated by commas (as many lines as needed); the first name is
//                      material 1, the second 2...
//
// The Lua library `chisel` (lualib/chisel.lua) reads and writes this for you; nothing else needs to know the format.
//
// This header is the engine's side: reading it, and turning it into faces (the mesher) and boxes (collision, aiming).
// Shared by the mesher, PlayerMovement and entities (also on the server) and the raycast, so they always agree.

#include "ChunkData.h"
#include <cstdint>
#include <string>
#include <vector>
#include <glm/glm.hpp>

namespace chisel {

struct Box { glm::vec3 mn, mx; };      // (Box is this)

constexpr int N = 8;                 // bits along each edge
constexpr int kBits = N * N * N;     // 512
constexpr int kMaxMaterials = 61;

inline int bitIndex(int x, int y, int z) { return (y * N + z) * N + x; }

inline int decodeChar(char c) {
    if (c >= '1' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'z') return 10 + (c - 'a');
    if (c >= 'A' && c <= 'Z') return 36 + (c - 'A');
    return 0;
}
inline char encodeChar(int v) {
    if (v <= 0) return '0';
    if (v <= 9) return static_cast<char>('0' + v);
    if (v <= 35) return static_cast<char>('a' + (v - 10));
    if (v <= 61) return static_cast<char>('A' + (v - 36));
    return '0';
}

struct Grid {
    uint8_t m[kBits];                     // 0 = empty, else the palette place (1-based)
    std::vector<std::string> palette;     // palette[i] is material i + 1
    int filled = 0;
    Grid() { clear(); }
    void clear() { for (auto& v : m) v = 0; palette.clear(); filled = 0; }
    uint8_t at(int x, int y, int z) const {
        if (x < 0 || y < 0 || z < 0 || x >= N || y >= N || z >= N) return 0;
        return m[bitIndex(x, y, z)];
    }
};

// Reads the grid out of a block's text. false: no (usable) text - the block is then drawn and touched as a full cube.
inline bool parse(const BlockText* t, Grid& g) {
    g.clear();
    if (!t) return false;
    bool any = false;
    for (int y = 0; y < N && y < static_cast<int>(t->front.lines.size()); ++y) {
        const std::string& line = t->front.lines[y];
        for (int i = 0; i < N * N && i < static_cast<int>(line.size()); ++i) {
            const int v = decodeChar(line[i]);
            if (v) { g.m[y * N * N + i] = static_cast<uint8_t>(v); ++g.filled; }
            any = true;
        }
    }
    for (const std::string& line : t->back.lines) {
        size_t start = 0;
        while (start <= line.size()) {
            size_t comma = line.find(',', start);
            if (comma == std::string::npos) comma = line.size();
            if (comma > start) g.palette.push_back(line.substr(start, comma - start));
            start = comma + 1;
        }
    }
    return any;
}

// ---- faces for the mesher ----

struct Quad {
    int face;                // 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z
    glm::vec3 mn, mx;        // the face's rectangle in the cell (0..1), flat along its axis
    int material;            // palette place (1-based)
};

// The faces that show: a face between two bits is hidden when the bit next to it is solid (`opaque(material)`) or
// the same material; faces on the cell's edge are always listed (the mesher hides them against solid neighbours).
// Neighbouring faces of one material are merged into bigger rectangles.
template <class Opaque>
void quads(const Grid& g, Opaque&& opaque, std::vector<Quad>& out) {
    static const int axisOf[6] = { 0, 0, 1, 1, 2, 2 };
    static const int dir[6][3] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };
    const float s = 1.0f / N;
    for (int f = 0; f < 6; ++f) {
        const int a = axisOf[f];
        const int ua = a == 0 ? 2 : 0;           // the two axes along the face
        const int va = a == 1 ? 2 : 1;
        const bool positive = (f % 2) == 0;
        for (int k = 0; k < N; ++k) {
            uint8_t mask[N][N];                  // [v][u]
            for (int v = 0; v < N; ++v) for (int u = 0; u < N; ++u) {
                int c[3]; c[a] = k; c[ua] = u; c[va] = v;
                const uint8_t mat = g.at(c[0], c[1], c[2]);
                uint8_t show = 0;
                if (mat) {
                    const uint8_t nb = g.at(c[0] + dir[f][0], c[1] + dir[f][1], c[2] + dir[f][2]);
                    const bool hidden = nb && (nb == mat || opaque(nb));
                    if (!hidden) show = mat;
                }
                mask[v][u] = show;
            }
            for (int v = 0; v < N; ++v) for (int u = 0; u < N; ++u) {
                const uint8_t mat = mask[v][u];
                if (!mat) continue;
                int w = 1;
                while (u + w < N && mask[v][u + w] == mat) ++w;
                int h = 1;
                for (;;) {
                    if (v + h >= N) break;
                    bool ok = true;
                    for (int i = 0; i < w; ++i) if (mask[v + h][u + i] != mat) { ok = false; break; }
                    if (!ok) break;
                    ++h;
                }
                for (int dv = 0; dv < h; ++dv) for (int du = 0; du < w; ++du) mask[v + dv][u + du] = 0;
                float lo[3], hi[3];
                lo[a] = hi[a] = (k + (positive ? 1 : 0)) * s;
                lo[ua] = u * s; hi[ua] = (u + w) * s;
                lo[va] = v * s; hi[va] = (v + h) * s;
                out.push_back({ f, glm::vec3(lo[0], lo[1], lo[2]), glm::vec3(hi[0], hi[1], hi[2]), mat });
            }
        }
    }
}

// ---- boxes for collision and aiming ----

// Solid parts as boxes (in the cell, 0..1): merged runs of bits. If that would be more than `max` boxes, the
// shape is rounded up to 4 x 4 x 4 blocks of 2 bits (at most 64 boxes) - walking over a chiseled block never
// falls through, it just feels a little bulkier than it looks.
inline int boxes(const Grid& g, Box* out, int max) {
    auto build = [&](int res, auto&& filled, Box* dst, int cap) {
        const float s = 1.0f / res;
        bool used[kBits] = {};
        int n = 0;
        auto idx = [&](int x, int y, int z) { return (y * res + z) * res + x; };
        for (int y = 0; y < res; ++y) for (int z = 0; z < res; ++z) for (int x = 0; x < res; ++x) {
            if (used[idx(x, y, z)] || !filled(x, y, z)) continue;
            int w = 1;
            while (x + w < res && !used[idx(x + w, y, z)] && filled(x + w, y, z)) ++w;
            int d = 1;
            for (; z + d < res; ++d) {
                bool ok = true;
                for (int i = 0; i < w; ++i) if (used[idx(x + i, y, z + d)] || !filled(x + i, y, z + d)) { ok = false; break; }
                if (!ok) break;
            }
            int h = 1;
            for (; y + h < res; ++h) {
                bool ok = true;
                for (int k = 0; k < d && ok; ++k) for (int i = 0; i < w; ++i)
                    if (used[idx(x + i, y + h, z + k)] || !filled(x + i, y + h, z + k)) { ok = false; break; }
                if (!ok) break;
            }
            for (int yy = 0; yy < h; ++yy) for (int zz = 0; zz < d; ++zz) for (int xx = 0; xx < w; ++xx) used[idx(x + xx, y + yy, z + zz)] = true;
            if (n >= cap) return cap + 1;       // too many
            dst[n++] = { glm::vec3(x * s, y * s, z * s), glm::vec3((x + w) * s, (y + h) * s, (z + d) * s) };
        }
        return n;
    };
    if (g.filled <= 0) return 0;
    int n = build(N, [&](int x, int y, int z) { return g.m[bitIndex(x, y, z)] != 0; }, out, max);
    if (n <= max) return n;
    return build(N / 2, [&](int x, int y, int z) {
        for (int dy = 0; dy < 2; ++dy) for (int dz = 0; dz < 2; ++dz) for (int dx = 0; dx < 2; ++dx)
            if (g.m[bitIndex(x * 2 + dx, y * 2 + dy, z * 2 + dz)]) return true;
        return false;
    }, out, max);
}

// A block drawn as a plain full cube when it has no usable shape yet
inline int fullBox(Box* out) { out[0] = { glm::vec3(0.0f), glm::vec3(1.0f) }; return 1; }

// The solid boxes of the chiseled block at a spot (cell coordinates 0..1); `text` is its text or nullptr
inline int cellBoxes(const BlockText* text, Box* out, int max) {
    Grid g;
    if (!parse(text, g)) return fullBox(out);
    return boxes(g, out, max);
}

}   // namespace chisel
