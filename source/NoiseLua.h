// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// noise.* - seeded gradient noise for world generation and anything else that wants smooth random numbers.
// Safe on every thread (no shared state), the same numbers on every machine for the same seed.
//
//   local n = noise.new{ seed = 7, scale = 300, octaves = 4, persistence = 0.5, lacunarity = 2, offset = 0, amplitude = 1 }
//   n:get2d(x, z)        n:get3d(x, y, z)       -> offset + amplitude * (about -1 .. 1)
//   noise.hash(x, y, z, seed) -> 0 .. 1   (one repeatable random number for a position)
//   noise.hash_int(x, y, z, seed) -> 0 .. 2^31-1
//
// scale is the size in blocks of the biggest features (wavelength of the first octave); octaves add finer detail,
// each one `lacunarity` times finer and `persistence` times weaker. Several `seed` values give unrelated fields.
#include <sol/sol.hpp>
#include <algorithm>
#include <cmath>
#include <cstdint>

namespace noiselua {

inline float fade(float t) { return t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f); }
inline float lerpf(float t, float a, float b) { return a + t * (b - a); }
inline uint32_t hash3(int x, int y, int z, uint32_t seed) {
    uint32_t h = seed * 0x9E3779B1u + 0x7F4A7C15u;
    h ^= static_cast<uint32_t>(x) * 0x27D4EB2Du; h = (h ^ (h >> 15)) * 0x85EBCA6Bu;
    h ^= static_cast<uint32_t>(y) * 0x165667B1u; h = (h ^ (h >> 13)) * 0xC2B2AE35u;
    h ^= static_cast<uint32_t>(z) * 0x9E3779B1u; h = (h ^ (h >> 16)) * 0x85EBCA6Bu;
    return h ^ (h >> 13);
}
inline float grad(uint32_t hash, float x, float y, float z) {
    const uint32_t h = hash & 15u;
    const float u = h < 8 ? x : y;
    const float v = h < 4 ? y : (h == 12 || h == 14 ? x : z);
    return ((h & 1u) == 0 ? u : -u) + ((h & 2u) == 0 ? v : -v);
}
// about -1 .. 1
inline float perlin3(float x, float y, float z, uint32_t seed) {
    const int X = static_cast<int>(std::floor(x)), Y = static_cast<int>(std::floor(y)), Z = static_cast<int>(std::floor(z));
    const float fx = x - X, fy = y - Y, fz = z - Z;
    const float u = fade(fx), v = fade(fy), w = fade(fz);
    const float x00 = lerpf(u, grad(hash3(X, Y, Z, seed), fx, fy, fz), grad(hash3(X + 1, Y, Z, seed), fx - 1, fy, fz));
    const float x10 = lerpf(u, grad(hash3(X, Y + 1, Z, seed), fx, fy - 1, fz), grad(hash3(X + 1, Y + 1, Z, seed), fx - 1, fy - 1, fz));
    const float x01 = lerpf(u, grad(hash3(X, Y, Z + 1, seed), fx, fy, fz - 1), grad(hash3(X + 1, Y, Z + 1, seed), fx - 1, fy, fz - 1));
    const float x11 = lerpf(u, grad(hash3(X, Y + 1, Z + 1, seed), fx, fy - 1, fz - 1), grad(hash3(X + 1, Y + 1, Z + 1, seed), fx - 1, fy - 1, fz - 1));
    return lerpf(w, lerpf(v, x00, x10), lerpf(v, x01, x11));
}

struct Noise {
    uint32_t seed = 0;
    float scale = 100.0f, persistence = 0.5f, lacunarity = 2.0f, offset = 0.0f, amplitude = 1.0f;
    int octaves = 1;
    // fractal sum, scaled so that it stays about -1 .. 1 whatever the octave count
    float get(float x, float y, float z, bool flat) const {
        float sum = 0.0f, norm = 0.0f, amp = 1.0f, freq = 1.0f / scale;
        for (int i = 0; i < octaves; ++i) {
            const uint32_t s = seed + static_cast<uint32_t>(i) * 0x632BE5ABu;
            sum += amp * perlin3(x * freq, flat ? 0.5f : y * freq, z * freq, s) * 1.6f;   // *1.6: Perlin rarely reaches +-1
            norm += amp;
            amp *= persistence;
            freq *= lacunarity;
        }
        float v = sum / norm;
        if (v > 1.0f) v = 1.0f; else if (v < -1.0f) v = -1.0f;
        return offset + amplitude * v;
    }
};

inline void install(sol::state& lua) {
    sol::table t = lua.create_named_table("noise");
    lua.new_usertype<Noise>("NoiseField",
        sol::no_constructor,
        "get2d", [](const Noise& n, double x, double z) { return n.get(static_cast<float>(x), 0.0f, static_cast<float>(z), true); },
        "get3d", [](const Noise& n, double x, double y, double z) { return n.get(static_cast<float>(x), static_cast<float>(y), static_cast<float>(z), false); });
    t["new"] = [](sol::table d) {
        Noise n;
        n.seed = static_cast<uint32_t>(d.get_or("seed", 0.0));
        n.scale = std::max(0.001f, static_cast<float>(d.get_or("scale", 100.0)));
        n.octaves = std::clamp(static_cast<int>(d.get_or("octaves", 1.0)), 1, 12);
        n.persistence = static_cast<float>(d.get_or("persistence", 0.5));
        n.lacunarity = std::max(1.0f, static_cast<float>(d.get_or("lacunarity", 2.0)));
        n.offset = static_cast<float>(d.get_or("offset", 0.0));
        n.amplitude = static_cast<float>(d.get_or("amplitude", 1.0));
        return n;
    };
    t["hash_int"] = [](double x, double y, double z, sol::optional<double> seed) {
        return static_cast<double>(hash3(static_cast<int>(std::floor(x)), static_cast<int>(std::floor(y)), static_cast<int>(std::floor(z)),
                                         static_cast<uint32_t>(seed.value_or(0.0))) & 0x7fffffffu);
    };
    t["hash"] = [](double x, double y, double z, sol::optional<double> seed) {
        return static_cast<double>(hash3(static_cast<int>(std::floor(x)), static_cast<int>(std::floor(y)), static_cast<int>(std::floor(z)),
                                         static_cast<uint32_t>(seed.value_or(0.0))) & 0x7fffffffu) / 2147483647.0;
    };
}

}  // namespace noiselua
