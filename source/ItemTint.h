// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A stack that carries its own colour (its data "d.color=rrggbb", tools.with_data(meta, "color", "rrggbb")) is drawn in
// that colour when the item has a greyscale picture for it (tinted_image = "..."). Worn pictures take "#rrggbb" after their name.
#include <glm/glm.hpp>
#include <string>

namespace itemtint {
inline bool parseHex(const std::string& s, size_t at, glm::vec3& out) {
    if (at + 6 > s.size()) return false;
    int v[6];
    for (int i = 0; i < 6; ++i) {
        const char c = s[at + i];
        if (c >= '0' && c <= '9') v[i] = c - '0';
        else if (c >= 'a' && c <= 'f') v[i] = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') v[i] = c - 'A' + 10;
        else return false;
    }
    out = glm::vec3(v[0] * 16 + v[1], v[2] * 16 + v[3], v[4] * 16 + v[5]) / 255.0f;
    return true;
}
inline bool fromMeta(const std::string& meta, glm::vec3& out) {
    const size_t at = meta.find("d.color=");
    return at != std::string::npos && (at == 0 || meta[at - 1] == ',') && parseHex(meta, at + 8, out);
}
}
