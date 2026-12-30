// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A world's seed is a 64-bit number. What a player types becomes one the way Java does it, so the same
// text means the same number everywhere: a whole number (negative too) is that number, any other text is
// its Java String.hashCode(). Noise that only takes 32 bits uses the low half.
#include <cstdint>
#include <cstdlib>
#include <cerrno>
#include <string>

namespace worldseed {

inline std::uint64_t fromText(const std::string& t) {        // (trimmed, not empty)
    const std::size_t digits = (t[0] == '-' || t[0] == '+') ? 1 : 0;
    if (t.size() > digits && t.find_first_not_of("0123456789", digits) == std::string::npos) {
        errno = 0;
        const long long v = std::strtoll(t.c_str(), nullptr, 10);
        if (errno != ERANGE) return static_cast<std::uint64_t>(v);
    }
    std::uint32_t h = 0;                                     // h = 31 * h + each UTF-16 unit
    auto add = [&h](std::uint32_t unit) { h = h * 31u + unit; };
    for (std::size_t i = 0; i < t.size();) {
        const unsigned char c = static_cast<unsigned char>(t[i]);
        const int more = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
        std::uint32_t code = more == 3 ? (c & 0x07u) : more == 2 ? (c & 0x0Fu) : more == 1 ? (c & 0x1Fu) : c;
        ++i;
        for (int k = 0; k < more && i < t.size(); ++k, ++i) code = (code << 6) | (static_cast<unsigned char>(t[i]) & 0x3Fu);
        if (code > 0xFFFFu) { code -= 0x10000u; add(0xD800u + (code >> 10)); add(0xDC00u + (code & 0x3FFu)); }
        else add(code);
    }
    return static_cast<std::uint64_t>(static_cast<std::int64_t>(static_cast<std::int32_t>(h)));
}

inline std::string toText(std::uint64_t seed) { return std::to_string(static_cast<long long>(seed)); }

}  // namespace worldseed
