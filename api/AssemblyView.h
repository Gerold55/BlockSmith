// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Assemblies as the renderer sees them: the same "moving build" views the world's moving regions give (World::MoveView), so the client
// draws an assembly with the code that draws structure.move: meshed once by the real chunk mesher, slid to where it is each frame.
// The view's id carries the assembly's id and its revision, so a changed assembly is meshed again and the old mesh dropped.

#include "Assembly.h"
#include "World.h"
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/quaternion.hpp>
#include <unordered_map>

namespace assembly {

constexpr uint32_t kViewFlag = 0x80000000u;

// view id -> how the drawing turns it: the tilt (pitch, roll degrees) and the free rotation (orientation about a pivot)
struct ViewPose { float pitch = 0.0f, roll = 0.0f; glm::quat q{ 1.0f, 0.0f, 0.0f, 0.0f }; glm::vec3 pivot{ 0.0f }; bool turned = false; };
inline std::unordered_map<uint32_t, ViewPose>& tilts() { static std::unordered_map<uint32_t, ViewPose> t; return t; }

// Where a piece of a view is drawn: just slid to its corner, or (an assembly that is tipped or turned) turned about its centre / pivot first
inline glm::mat4 modelFor(const World::MoveView& m, const glm::ivec3& pieceAt) {
    const glm::vec3 slide = m.corner + glm::vec3(pieceAt) - glm::vec3(0.0f, static_cast<float>(m.from.y), 0.0f);
    if ((m.id & kViewFlag) == 0) return glm::translate(glm::mat4(1.0f), slide);
    const auto it = tilts().find(m.id);
    if (it == tilts().end()) return glm::translate(glm::mat4(1.0f), slide);
    const ViewPose& v = it->second;
    if (!v.turned && v.pitch == 0.0f && v.roll == 0.0f) return glm::translate(glm::mat4(1.0f), slide);
    const glm::vec3 half = glm::vec3(m.region->size) * 0.5f;
    const glm::vec3 pa = glm::vec3(pieceAt) - glm::vec3(0.0f, static_cast<float>(m.from.y), 0.0f);
    glm::mat4 own = v.turned ? glm::translate(glm::mat4(1.0f), m.corner + v.pivot) * glm::mat4_cast(v.q) * glm::translate(glm::mat4(1.0f), pa - v.pivot)
                             : glm::translate(glm::mat4(1.0f), m.corner + pa);
    if (v.pitch == 0.0f && v.roll == 0.0f) return own;
    glm::mat4 tilt = glm::translate(glm::mat4(1.0f), m.corner + half);
    tilt = glm::rotate(tilt, glm::radians(v.roll), glm::vec3(0.0f, 0.0f, 1.0f));       // roll
    tilt = glm::rotate(tilt, glm::radians(v.pitch), glm::vec3(1.0f, 0.0f, 0.0f));      // pitch
    tilt = glm::translate(tilt, -(m.corner + half));
    return tilt * own;
}

inline void appendViews(const World& world, std::vector<World::MoveView>& out) {
    tilts().clear();
    const Set* set = peek(&world);
    if (!set) return;
    for (const auto& b : set->all())
    {
        ViewPose vp;
        vp.pitch = b->pitch; vp.roll = b->roll; vp.q = b->orient; vp.pivot = b->pivotLocal(); vp.turned = b->turned();
        tilts()[kViewFlag | ((b->id & 0x7FFFu) << 16) | (b->revision & 0xFFFFu)] = vp;
    }
    for (const auto& b : set->all())
        out.push_back(World::MoveView{ kViewFlag | ((b->id & 0x7FFFu) << 16) | (b->revision & 0xFFFFu), b->pos,
                                       glm::ivec3(b->anchor.x, 0, b->anchor.y), &b->region, &b->light });
}

}  // namespace assembly
