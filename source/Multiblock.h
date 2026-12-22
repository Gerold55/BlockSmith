// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#ifndef MULTIBLOCK_H
#define MULTIBLOCK_H
// Multi-part blocks (doors, beds, tall plants, double chests...): several cells that are
// placed together, break together and remember how they belong to each other.
//
// Like Minecraft's beds and doors, every part is an ordinary block. Which way the whole thing
// faces lives in each part's metadata (bits 0-1: 0 north -Z, 1 east +X, 2 south +Z, 3 west -X,
// the direction the placer looks), so nothing else has to be saved: the group is found again
// from any one part. Offsets are written in the group's own frame, turned by the facing:
//     right (to the placer's right), up, forward (the way the placer looks)
//
//   engine.register_multiblock("bed_red", { parts = {
//       { block = "bed_red_foot" },                       -- the first part is where you place it
//       { block = "bed_red_head", forward = 1 },          -- one cell ahead of the foot
//   } })
//   (place = false: the group is placed by a mod, not by holding the first block.)
//   A part can share its block with another (a door's halves): meta_mask / meta_value tell them
//   apart, e.g. { block = "door", up = 1, meta_mask = 8, meta_value = 8 }.
//
// World (World.cpp) removes the other parts when one is broken or replaced, and repairs
// leftovers (the partner's chunk wasn't loaded at the time) when a chunk loads.

#include "Types.h"
#include "Block.h"
#include <glm/glm.hpp>
#include <string>
#include <vector>
#include <unordered_map>

namespace multiblock {

struct Part {
    std::string block;
    BlockId id = 0;
    int right = 0, up = 0, forward = 0;   // from the first part, in the group's frame
    uint8_t mask = 0, value = 0;          // metadata bits (besides the facing) that identify this part
};

struct Group {
    std::string name;
    std::vector<Part> parts;
    bool autoPlace = true;   // holding the first part's block and right-clicking places the whole group
};

struct Entry { int group; int part; };

// The offset (right, up, forward) turned into a world offset for a facing
inline glm::ivec3 rotate(int right, int up, int forward, int facing) {
    switch (facing & 3) {
        case 0:  return { right, up, -forward };      // north: forward -Z, right +X
        case 1:  return { forward, up, right };       // east:  forward +X, right +Z
        case 2:  return { -right, up, forward };      // south: forward +Z, right -X
        default: return { -forward, up, -right };     // west:  forward -X, right -Z
    }
}

class Registry {
public:
    static Registry& get() { static Registry r; return r; }

    void reset() { m_groups.clear(); m_byBlock.clear(); m_byName.clear(); }
    bool any() const { return !m_groups.empty(); }

    // false (and `err` filled in) if a block is unknown or the group is malformed
    bool define(const std::string& name, std::vector<Part> parts, std::string* err, bool autoPlace = true) {
        if (parts.size() < 2) { if (err) *err = "a multi-part block needs at least two parts"; return false; }
        const BlockRegistry& reg = BlockRegistry::getInstance();
        const Part first = parts[0];
        for (Part& p : parts) {
            p.id = reg.getBlockId(p.block);
            if (p.id == 0) { if (err) *err = "unknown block '" + p.block + "' (register the blocks before the group)"; return false; }
            p.right -= first.right; p.up -= first.up; p.forward -= first.forward;   // the first part is the origin
        }
        for (size_t i = 0; i < parts.size(); ++i)
            for (size_t j = i + 1; j < parts.size(); ++j)
                if (parts[i].right == parts[j].right && parts[i].up == parts[j].up && parts[i].forward == parts[j].forward) {
                    if (err) *err = "two parts are in the same cell";
                    return false;
                }
        int gi;
        auto it = m_byName.find(name);
        if (it != m_byName.end()) { gi = it->second; unindex(gi); m_groups[gi].parts = std::move(parts); }
        else { gi = static_cast<int>(m_groups.size()); m_groups.push_back({ name, std::move(parts) }); m_byName[name] = gi; }
        m_groups[gi].autoPlace = autoPlace;
        index(gi);
        return true;
    }

    const Group* find(const std::string& name) const {
        auto it = m_byName.find(name);
        return it == m_byName.end() ? nullptr : &m_groups[it->second];
    }
    const Group& group(int i) const { return m_groups[i]; }

    // Is this block (with this metadata) a part of a group? Which one?
    bool identify(BlockId id, uint8_t meta, int& group, int& part) const {
        if (id >= m_byBlock.size()) return false;
        for (const Entry& e : m_byBlock[id]) {
            const Part& p = m_groups[e.group].parts[e.part];
            if ((meta & p.mask) == p.value) { group = e.group; part = e.part; return true; }
        }
        return false;
    }
    // The group that is placed by putting down this block (its first part), or -1
    int groupPlacedBy(BlockId id) const {
        for (size_t i = 0; i < m_groups.size(); ++i)
            if (m_groups[i].autoPlace && m_groups[i].parts[0].id == id) return static_cast<int>(i);
        return -1;
    }
    bool isPartBlock(BlockId id) const { return id < m_byBlock.size() && !m_byBlock[id].empty(); }

private:
    void index(int gi) {
        const Group& g = m_groups[gi];
        for (size_t pi = 0; pi < g.parts.size(); ++pi) {
            const BlockId id = g.parts[pi].id;
            if (id >= m_byBlock.size()) m_byBlock.resize(static_cast<size_t>(id) + 1);
            m_byBlock[id].push_back({ gi, static_cast<int>(pi) });
        }
    }
    void unindex(int gi) {
        for (auto& v : m_byBlock)
            for (size_t i = v.size(); i-- > 0;) if (v[i].group == gi) v.erase(v.begin() + i);
    }
    std::vector<Group> m_groups;
    std::vector<std::vector<Entry>> m_byBlock;   // by block id
    std::unordered_map<std::string, int> m_byName;
};

// Where part `part` of a group is for a facing, given where part `fromPart` is
inline glm::ivec3 partPos(const Group& g, int fromPart, const glm::ivec3& at, int part, int facing) {
    const Part& a = g.parts[fromPart];
    const Part& b = g.parts[part];
    return at + rotate(b.right - a.right, b.up - a.up, b.forward - a.forward, facing);
}

}  // namespace multiblock

#endif
