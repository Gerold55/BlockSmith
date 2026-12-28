// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// A .zip put in texturepacks/ is unpacked (pictures, sounds and language files) into a folder of the same name. For any game's packs.
#pragma once
#include "Vfs.h"   // v44: the game pack
#include "ModPackage.h"
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace texpacks {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

// texturepacks/<name>.zip -> texturepacks/<name>/ (pictures, sounds, languages and the pack's own notes), once.
inline void unpackZips(const fs::path& root) {
    std::error_code ec;
    std::vector<fs::path> zips;
    for (fs::directory_iterator d(root, ec), end; !ec && d != end; d.increment(ec)) {
        std::error_code e2;
        if (d->is_regular_file(e2) && modpkg::lower(d->path().extension().string()) == ".zip") zips.push_back(d->path());
    }
    for (const fs::path& zip : zips) {
        const fs::path to = root / zip.stem(), work = root / (zip.stem().string() + ".unpacking");
        if (zip.stem().empty() || fs::exists(to, ec)) continue;
        std::string bytes;
        if (!modpkg::readWholeFile(zip, bytes, 512u * 1024 * 1024)) { std::cerr << "[Texture] Can't read " << zip.string() << std::endl; continue; }
        const modpkg::Zip z = modpkg::openZip(bytes);
        if (!z.error.empty()) { std::cerr << "[Texture] " << zip.string() << ": " << z.error << std::endl; continue; }
        fs::remove_all(work, ec);
        size_t count = 0, total = 0;
        for (const modpkg::Entry& e : z.entries) {
            const std::string low = modpkg::lower(e.name);
            auto ends = [&low](const char* tail) { const size_t n = std::strlen(tail); return low.size() > n && low.compare(low.size() - n, n, tail) == 0; };
            const bool wanted = ends(".png") || ends(".ogg") || ends(".wav") || low.find("pack.mcmeta") != std::string::npos
                || (ends(".json") && (low.rfind("lang/", 0) == 0 || low.find("/lang/") != std::string::npos));
            if (!wanted || e.name.find("..") != std::string::npos || e.name[0] == '/' || e.name.find(':') != std::string::npos
                || e.name.find('\\') != std::string::npos || e.usize > 32u * 1024 * 1024) continue;
            total += e.usize;
            if (total > 1024u * 1024 * 1024 || ++count > 30000) break;
            try {
                const std::string data = modpkg::extractEntry(z, e);
                const fs::path out = work / fs::u8path(e.name);
                fs::create_directories(out.parent_path(), ec);
                std::ofstream o(out, std::ios::binary);
                o.write(data.data(), static_cast<std::streamsize>(data.size()));
            } catch (const std::exception& ex) { std::cerr << "[Texture] " << zip.string() << ": " << ex.what() << std::endl; }
        }
        if (fs::is_directory(work, ec)) {
            fs::rename(work, to, ec);
            if (!ec) std::cout << "[Texture] Unpacked " << zip.string() << std::endl;
        }
    }
}

}  // namespace texpacks
