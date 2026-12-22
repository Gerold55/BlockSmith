// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Include right after stb_image.h: makes stbi_load(path, ...) read from the game pack / memory layer when the file is there
// (Vfs.h), and from the disk otherwise. Nothing else changes: the same calls, the same results.
#include "Vfs.h"

inline unsigned char* bsvfs_stbi_load(const char* filename, int* x, int* y, int* comp, int req) {
    if (filename) {
        std::string bytes;
        if (bsvfs::virtualFile(std::filesystem::path(filename), &bytes))
            return stbi_load_from_memory(reinterpret_cast<const stbi_uc*>(bytes.data()), static_cast<int>(bytes.size()), x, y, comp, req);
        if (bsvfs::lockedPath(std::filesystem::path(filename))) return nullptr;   // in the packed game's folder only the pack counts
    }
    return stbi_load(filename, x, y, comp, req);
}

inline int bsvfs_stbi_info(const char* filename, int* x, int* y, int* comp) {
    if (filename) {
        std::string bytes;
        if (bsvfs::virtualFile(std::filesystem::path(filename), &bytes))
            return stbi_info_from_memory(reinterpret_cast<const stbi_uc*>(bytes.data()), static_cast<int>(bytes.size()), x, y, comp);
        if (bsvfs::lockedPath(std::filesystem::path(filename))) return 0;
    }
    return stbi_info(filename, x, y, comp);
}
#define stbi_load bsvfs_stbi_load
#define stbi_info bsvfs_stbi_info
