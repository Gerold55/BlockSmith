// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#ifndef BLOCK_H
#define BLOCK_H

#include "Types.h"
#include <vector>
#include <unordered_map>
#include <string>
#include <sol/sol.hpp>

// counts models measured after registration (setAutoSelectionBox): the voxel opacity table is rebuilt when it changes
inline int g_blockShapeRevision = 0;

class BlockRegistry {
public:
    static BlockRegistry& getInstance();

    void registerBlock(const BlockProperty& block);
    void registerBlockFromLua(BlockId id, const std::string& name, glm::vec3 tint, const sol::table& options);

    
    const BlockProperty& getBlock(BlockId id) const;

    BlockId getBlockId(const std::string& name) const;
    // A model block's measured box (ModelBlockBox.h): set once the model is loaded, unless the block has its own selection_box
    void setAutoSelectionBox(BlockId id, const glm::vec3& mn, const glm::vec3& mx);


    const std::vector<BlockProperty>& getAllBlocks() const { return blocks; }

    // Forgets every registered block (only air is left): the mods are being loaded again
    void reset();

private:
    BlockRegistry();
    ~BlockRegistry() = default;

    std::vector<BlockProperty> blocks;
    std::unordered_map<std::string, BlockId> nameToId;

};

#endif // BLOCK_H