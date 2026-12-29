// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// ModPackage.h - mod packages (.bsmod): the groundwork for sharing and installing mods.
//
// A package is an ordinary .zip file renamed .bsmod (any zip tool makes one). It holds ONE folder, and what kind of content it is
// follows from the config file inside: mod.conf = a mod (installs to mods/), pack.conf = a texture pack (texturepacks/),
// game.conf = a game (games/; its own mods live inside it). One folder, exactly one of the three. Example, a mod:
//
//     fancy_axes.bsmod
//       fancy_axes/mod.conf       <- required: title, version, author, license (see below)
//       fancy_axes/init.lua
//       fancy_axes/textures/axe.png
//
// The config keys used by packages (the same files the Mods / Textures / game screens already read):
//     title = Fancy Axes         (required)   version = 1.2.0     (required)
//     author = Someone           (required)   license = MIT       (required: SPDX id or a short name)
//     description = ...          depends = base >= 1.0, other_mod
//     engine = 1.0               the lowest engine version that runs it (checked against version.json when known)
//     homepage = https://...     icon = icon.png     image = preview.png
//
// Nothing here runs a mod's code. Reading a package never writes anything; installing extracts it to a staging
// folder first, checks every file (size, CRC-32), and only then moves it into mods/ - so a damaged or hostile
// package leaves mods/ exactly as it was. What is refused (all of it is reported by modpkg::inspect before anything
// is installed):
//   - paths that are not plain: "..", absolute paths, drive letters, backslashes, hidden parts (".x"), odd characters,
//     two files whose names differ only by case, symbolic links
//   - anything that is not data: only lua json txt md conf png jpg ogg wav bbmodel obj b3d are allowed (no
//     executables, scripts of other languages, libraries)
//   - more than one top-level folder, a folder name that is not a valid mod id, or one the game uses itself
//   - encrypted entries, zip64, multi-part zips, compression other than stored/deflate
//   - too much: 2000 files, 16 MB a file, 96 MB all together, 64 MB zip; sizes are checked while unpacking, so a
//     "zip bomb" is stopped at its declared size, and a declared size that does not match is an error
// Files that install are hashed: inspect() returns the SHA-256 of the whole package for a mod index to compare.
//
// Installed packages get a marker file mods/<id>/.bsmod (version, sha256). Only mods with the marker are touched
// by modpkg::uninstall and replaced by an update; a mod folder you made yourself is never overwritten.
//
// Docs: docs/guides/mod_packages.md.  Test: tests/modpkg_test.cpp (and tests/modpkg_test.py, which builds hostile zips).

#include "Sha256.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace modpkg {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

constexpr size_t kMaxFiles = 2000;
constexpr size_t kMaxFileBytes = 16u * 1024 * 1024;
constexpr size_t kMaxTotalBytes = 96u * 1024 * 1024;
constexpr size_t kMaxZipBytes = 64u * 1024 * 1024;

// ---------------------------------------------------------------------------
// CRC-32 and inflate (RFC 1951; the algorithm of zlib's "puff", with an output limit)
// ---------------------------------------------------------------------------
inline uint32_t crc32(const uint8_t* p, size_t n, uint32_t crc = 0) {
    static uint32_t table[256];
    static bool ready = false;
    if (!ready) {
        for (uint32_t i = 0; i < 256; ++i) {
            uint32_t c = i;
            for (int k = 0; k < 8; ++k) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[i] = c;
        }
        ready = true;
    }
    crc = ~crc;
    for (size_t i = 0; i < n; ++i) crc = table[(crc ^ p[i]) & 0xFF] ^ (crc >> 8);
    return ~crc;
}

namespace detail {

struct Huff { uint16_t count[16]; uint16_t symbol[288]; };

struct InflateState {
    const uint8_t* in; size_t inLen, inPos = 0; uint32_t bitBuf = 0; int bitCnt = 0;
    std::string* out; size_t limit;
    uint32_t bits(int need) {
        uint32_t val = bitBuf;
        while (bitCnt < need) {
            if (inPos >= inLen) throw std::runtime_error("the compressed data ends too early");
            val |= static_cast<uint32_t>(in[inPos++]) << bitCnt;
            bitCnt += 8;
        }
        bitBuf = val >> need;
        bitCnt -= need;
        return val & ((1u << need) - 1);
    }
    void put(char c) {
        if (out->size() >= limit) throw std::runtime_error("the file is bigger than its declared size");
        out->push_back(c);
    }
};

inline int construct(Huff& h, const uint16_t* length, int n) {
    for (int len = 0; len <= 15; ++len) h.count[len] = 0;
    for (int s = 0; s < n; ++s) h.count[length[s]]++;
    if (h.count[0] == n) return 0;
    int left = 1;
    for (int len = 1; len <= 15; ++len) { left <<= 1; left -= h.count[len]; if (left < 0) return left; }
    uint16_t offs[16]; offs[1] = 0;
    for (int len = 1; len < 15; ++len) offs[len + 1] = offs[len] + h.count[len];
    for (int s = 0; s < n; ++s) if (length[s] != 0) h.symbol[offs[length[s]]++] = static_cast<uint16_t>(s);
    return left;
}

inline int decode(InflateState& s, const Huff& h) {
    int code = 0, first = 0, index = 0;
    for (int len = 1; len <= 15; ++len) {
        code |= static_cast<int>(s.bits(1));
        const int count = h.count[len];
        if (code - count < first) return h.symbol[index + (code - first)];
        index += count; first += count; first <<= 1; code <<= 1;
    }
    throw std::runtime_error("damaged compressed data");
}

inline void codes(InflateState& s, const Huff& lencode, const Huff& distcode) {
    static const uint16_t lens[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
    static const uint16_t lext[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
    static const uint16_t dists[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
    static const uint16_t dext[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
    for (;;) {
        int symbol = decode(s, lencode);
        if (symbol < 256) { s.put(static_cast<char>(symbol)); continue; }
        if (symbol == 256) return;
        symbol -= 257;
        if (symbol >= 29) throw std::runtime_error("damaged compressed data");
        const int len = lens[symbol] + static_cast<int>(s.bits(lext[symbol]));
        const int ds = decode(s, distcode);
        if (ds >= 30) throw std::runtime_error("damaged compressed data");
        const size_t dist = dists[ds] + s.bits(dext[ds]);
        if (dist > s.out->size()) throw std::runtime_error("damaged compressed data");
        for (int i = 0; i < len; ++i) s.put((*s.out)[s.out->size() - dist]);
    }
}

inline void inflateAll(InflateState& s) {
    static Huff fixedLen, fixedDist;
    static bool fixedReady = false;
    if (!fixedReady) {
        uint16_t lengths[288];
        int sym = 0;
        for (; sym < 144; ++sym) lengths[sym] = 8;
        for (; sym < 256; ++sym) lengths[sym] = 9;
        for (; sym < 280; ++sym) lengths[sym] = 7;
        for (; sym < 288; ++sym) lengths[sym] = 8;
        construct(fixedLen, lengths, 288);
        for (sym = 0; sym < 30; ++sym) lengths[sym] = 5;
        construct(fixedDist, lengths, 30);
        fixedReady = true;
    }
    int last;
    do {
        last = static_cast<int>(s.bits(1));
        const int type = static_cast<int>(s.bits(2));
        if (type == 0) {
            s.bitBuf = 0; s.bitCnt = 0;
            if (s.inPos + 4 > s.inLen) throw std::runtime_error("the compressed data ends too early");
            const unsigned len = s.in[s.inPos] | (s.in[s.inPos + 1] << 8);
            const unsigned nlen = s.in[s.inPos + 2] | (s.in[s.inPos + 3] << 8);
            s.inPos += 4;
            if (len != (~nlen & 0xFFFF)) throw std::runtime_error("damaged compressed data");
            if (s.inPos + len > s.inLen) throw std::runtime_error("the compressed data ends too early");
            for (unsigned i = 0; i < len; ++i) s.put(static_cast<char>(s.in[s.inPos++]));
        } else if (type == 1) {
            codes(s, fixedLen, fixedDist);
        } else if (type == 2) {
            static const uint8_t order[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
            uint16_t lengths[320];
            const int nlen = static_cast<int>(s.bits(5)) + 257;
            const int ndist = static_cast<int>(s.bits(5)) + 1;
            const int ncode = static_cast<int>(s.bits(4)) + 4;
            if (nlen > 286 || ndist > 30) throw std::runtime_error("damaged compressed data");
            int index = 0;
            for (; index < ncode; ++index) lengths[order[index]] = static_cast<uint16_t>(s.bits(3));
            for (; index < 19; ++index) lengths[order[index]] = 0;
            Huff lencode, distcode;
            if (construct(lencode, lengths, 19) != 0) throw std::runtime_error("damaged compressed data");
            index = 0;
            while (index < nlen + ndist) {
                int symbol = decode(s, lencode);
                if (symbol < 16) { lengths[index++] = static_cast<uint16_t>(symbol); continue; }
                uint16_t len = 0; int rep;
                if (symbol == 16) {
                    if (index == 0) throw std::runtime_error("damaged compressed data");
                    len = lengths[index - 1]; rep = 3 + static_cast<int>(s.bits(2));
                } else if (symbol == 17) rep = 3 + static_cast<int>(s.bits(3));
                else rep = 11 + static_cast<int>(s.bits(7));
                if (index + rep > nlen + ndist) throw std::runtime_error("damaged compressed data");
                while (rep--) lengths[index++] = len;
            }
            if (lengths[256] == 0) throw std::runtime_error("damaged compressed data");
            int err = construct(lencode, lengths, nlen);
            if (err && (err < 0 || nlen != lencode.count[0] + lencode.count[1])) throw std::runtime_error("damaged compressed data");
            err = construct(distcode, lengths + nlen, ndist);
            if (err && (err < 0 || ndist != distcode.count[0] + distcode.count[1])) throw std::runtime_error("damaged compressed data");
            codes(s, lencode, distcode);
        } else {
            throw std::runtime_error("damaged compressed data");
        }
    } while (!last);
}

}  // namespace detail

// Inflates raw deflate data into at most `limit` bytes (more is an error). Throws std::runtime_error.
inline std::string inflate(const uint8_t* data, size_t len, size_t limit) {
    std::string out;
    detail::InflateState s{ data, len, 0, 0, 0, &out, limit };
    detail::inflateAll(s);
    return out;
}

// ---------------------------------------------------------------------------
// The zip file
// ---------------------------------------------------------------------------
struct Entry {
    std::string name;
    uint16_t method = 0;
    uint32_t csize = 0, usize = 0, crc = 0, offset = 0;
};

struct Zip {
    std::string data;
    std::vector<Entry> entries;       // files only (folders are left out)
    std::string error;                // what is wrong with the zip itself ("" = readable)
};

inline uint16_t rd16(const std::string& d, size_t p) { return static_cast<uint16_t>(static_cast<uint8_t>(d[p]) | (static_cast<uint8_t>(d[p + 1]) << 8)); }
inline uint32_t rd32(const std::string& d, size_t p) { return rd16(d, p) | (static_cast<uint32_t>(rd16(d, p + 2)) << 16); }

inline bool readWholeFile(const fs::path& p, std::string& out, size_t maxBytes) {
    std::error_code ec;
    const auto size = fs::file_size(p, ec);
    if (ec || size > maxBytes) return false;
    bsvfs::ifstream in(p, std::ios::binary);
    if (!in) return false;
    out.assign(static_cast<size_t>(size), '\0');
    in.read(&out[0], static_cast<std::streamsize>(size));
    return static_cast<size_t>(in.gcount()) == size;
}

inline Zip openZip(const std::string& bytes) {
    Zip z;
    z.data = bytes;
    const std::string& d = z.data;
    if (d.size() < 22) { z.error = "this is not a zip file"; return z; }
    // the end-of-central-directory record: the last 22 bytes, or up to 64 KB before the end if there is a comment
    size_t eocd = std::string::npos;
    const size_t lowest = d.size() > 22 + 65535 ? d.size() - 22 - 65535 : 0;
    for (size_t p = d.size() - 22 + 1; p-- > lowest;) {
        if (rd32(d, p) == 0x06054b50) { eocd = p; break; }
    }
    if (eocd == std::string::npos) { z.error = "this is not a zip file"; return z; }
    const uint16_t disk = rd16(d, eocd + 4), cdDisk = rd16(d, eocd + 6), total = rd16(d, eocd + 10);
    const uint32_t cdSize = rd32(d, eocd + 12), cdOffset = rd32(d, eocd + 16);
    if (disk != 0 || cdDisk != 0) { z.error = "multi-part zips are not supported"; return z; }
    if (total == 0xFFFF || cdSize == 0xFFFFFFFFu || cdOffset == 0xFFFFFFFFu) { z.error = "zip64 files are not supported"; return z; }
    if (static_cast<uint64_t>(cdOffset) + cdSize > eocd) { z.error = "the zip's file list is damaged"; return z; }
    size_t p = cdOffset;
    for (unsigned i = 0; i < total; ++i) {
        if (p + 46 > d.size() || rd32(d, p) != 0x02014b50) { z.error = "the zip's file list is damaged"; return z; }
        const uint16_t madeBy = rd16(d, p + 4), flags = rd16(d, p + 8), method = rd16(d, p + 10);
        Entry e;
        e.crc = rd32(d, p + 16); e.csize = rd32(d, p + 20); e.usize = rd32(d, p + 24);
        const uint16_t nlen = rd16(d, p + 28), xlen = rd16(d, p + 30), clen = rd16(d, p + 32);
        const uint32_t attrs = rd32(d, p + 38);
        e.offset = rd32(d, p + 42);
        if (p + 46 + nlen + xlen + clen > d.size()) { z.error = "the zip's file list is damaged"; return z; }
        e.name = d.substr(p + 46, nlen);
        e.method = method;
        p += 46u + nlen + xlen + clen;
        if (flags & 1) { z.error = "encrypted zips are not supported"; return z; }
        const bool isDir = !e.name.empty() && e.name.back() == '/';
        const uint32_t unixMode = (madeBy >> 8) == 3 ? (attrs >> 16) : 0;
        if ((unixMode & 0xF000) == 0xA000) { z.error = "the zip contains a symbolic link (" + e.name + ")"; return z; }
        if (isDir) continue;
        if (e.csize == 0xFFFFFFFFu || e.usize == 0xFFFFFFFFu || e.offset == 0xFFFFFFFFu) { z.error = "zip64 files are not supported"; return z; }
        z.entries.push_back(e);
    }
    return z;
}

// The bytes of one entry, checked against its declared size and CRC. Throws std::runtime_error.
inline std::string extractEntry(const Zip& z, const Entry& e) {
    const std::string& d = z.data;
    if (static_cast<uint64_t>(e.offset) + 30 > d.size() || rd32(d, e.offset) != 0x04034b50) throw std::runtime_error("the zip is damaged (" + e.name + ")");
    const size_t nlen = rd16(d, e.offset + 26), xlen = rd16(d, e.offset + 28);
    const uint64_t start = static_cast<uint64_t>(e.offset) + 30 + nlen + xlen;
    if (start + e.csize > d.size()) throw std::runtime_error("the zip is damaged (" + e.name + ")");
    const uint8_t* src = reinterpret_cast<const uint8_t*>(d.data()) + start;
    std::string out;
    if (e.method == 0) {
        if (e.csize != e.usize) throw std::runtime_error("the zip is damaged (" + e.name + ")");
        out.assign(reinterpret_cast<const char*>(src), e.csize);
    } else if (e.method == 8) {
        out = inflate(src, e.csize, e.usize);
    } else {
        throw std::runtime_error("unsupported compression in " + e.name);
    }
    if (out.size() != e.usize) throw std::runtime_error("the size of " + e.name + " does not match the zip's list");
    if (crc32(reinterpret_cast<const uint8_t*>(out.data()), out.size()) != e.crc) throw std::runtime_error("the file " + e.name + " is damaged (checksum)");
    return out;
}

// ---------------------------------------------------------------------------
// What a package may contain
// ---------------------------------------------------------------------------
inline bool okIdChar(char c) { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'; }

// A mod id: lower case letters, digits and _, 2 to 32 characters, starting with a letter
inline bool validId(const std::string& id) {
    if (id.size() < 2 || id.size() > 32 || !(id[0] >= 'a' && id[0] <= 'z')) return false;
    for (char c : id) if (!okIdChar(c)) return false;
    return true;
}
// folders the game uses itself
inline bool reservedId(const std::string& id) {
    static const std::set<std::string> r = { "default", "base", "clientmods", "cache", "saves", "mods", "games", "lualib", "api", "server", "servers" };
    return r.count(id) != 0;
}
// "<id>/<file>" paths: letters, digits, _ - . and /, nothing hidden, no "..", no empty parts
inline bool plainPath(const std::string& p) {
    if (p.empty() || p.size() > 160 || p.front() == '/' || p.back() == '/') return false;
    for (char c : p) {
        const bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' || c == '/';
        if (!ok) return false;
    }
    size_t start = 0;
    while (start <= p.size()) {
        size_t e = p.find('/', start);
        if (e == std::string::npos) e = p.size();
        if (e == start) return false;
        if (p[start] == '.') return false;
        start = e + 1;
    }
    return true;
}
inline bool allowedFileType(const std::string& p) {
    const size_t dot = p.rfind('.');
    if (dot == std::string::npos) return false;
    std::string e = p.substr(dot + 1);
    std::transform(e.begin(), e.end(), e.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    static const std::set<std::string> ok = { "lua", "json", "txt", "md", "conf", "png", "jpg", "jpeg", "ogg", "wav", "bbmodel", "obj", "b3d" };
    return ok.count(e) != 0;
}
inline std::string lower(std::string s) { std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); }); return s; }

inline std::map<std::string, std::string> parseConf(const std::string& text) {
    std::map<std::string, std::string> out;
    std::istringstream in(text);
    std::string line;
    auto trim = [](std::string s) {
        s.erase(0, s.find_first_not_of(" \t\r"));
        const size_t e = s.find_last_not_of(" \t\r");
        s.erase(e == std::string::npos ? 0 : e + 1);
        return s;
    };
    while (std::getline(in, line)) {
        line = trim(line);
        if (line.empty() || line[0] == '#') continue;
        const size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        out[trim(line.substr(0, eq))] = trim(line.substr(eq + 1));
    }
    return out;
}

// "1.2.3" style: digits and dots, up to 4 numbers. Compares numerically: -1, 0, 1 (or 2 when one is not a version)
inline int compareVersions(const std::string& a, const std::string& b) {
    auto parse = [](const std::string& s, std::vector<long>& out) {
        std::string cur;
        for (size_t i = 0; i <= s.size(); ++i) {
            if (i == s.size() || s[i] == '.') {
                if (cur.empty() || cur.size() > 9) return false;
                out.push_back(std::stol(cur)); cur.clear();
            } else if (s[i] >= '0' && s[i] <= '9') cur += s[i];
            else return false;
        }
        return out.size() <= 4;
    };
    std::vector<long> x, y;
    if (!parse(a, x) || !parse(b, y)) return 2;
    while (x.size() < y.size()) x.push_back(0);
    while (y.size() < x.size()) y.push_back(0);
    for (size_t i = 0; i < x.size(); ++i) if (x[i] != y[i]) return x[i] < y[i] ? -1 : 1;
    return 0;
}

// ---------------------------------------------------------------------------
// Where each kind of package goes
// ---------------------------------------------------------------------------
struct Dirs {
    fs::path mods, packs, games;
    fs::path forKind(const std::string& kind) const { return kind == "texturepack" ? packs : kind == "game" ? games : mods; }
};
inline const char* confNameFor(const std::string& kind) { return kind == "texturepack" ? "pack.conf" : kind == "game" ? "game.conf" : "mod.conf"; }

// ---------------------------------------------------------------------------
// Looking inside a package
// ---------------------------------------------------------------------------
struct Info {
    std::string kind;                         // "mod", "texturepack" or "game" ("" if it could not be told)
    bool ok = false;                          // no problems: it can be installed
    std::string path, sha256;                 // the package file; SHA-256 of all of its bytes
    std::string id, title, author, version, license, description, depends, engine, homepage;
    std::vector<std::string> files;           // paths inside the mod folder, sorted
    size_t bytes = 0;                         // total size of the mod once unpacked
    std::vector<std::string> problems;        // why it can't be installed
    std::vector<std::string> warnings;        // worth a look: no description, Lua that touches the network...
    bool installed = false;                   // a mod with this id is in the mods folder
    bool installedFromPackage = false;        // ...and it came from a package (so an update may replace it)
    std::string installedVersion;
    std::string update;                       // "", "new", "update", "same" or "older" compared with what is installed
};

// Reads the package and judges it; nothing is written. `dirs` may be empty (then installed* stay false).
inline Info inspectBytes(const std::string& bytes, const Dirs& dirs = {}, const std::string& currentEngine = {}) {
    Info info;
    info.sha256 = sha256Hex(bytes);
    if (bytes.size() > kMaxZipBytes) { info.problems.push_back("the package is bigger than 64 MB"); return info; }
    Zip z = openZip(bytes);
    if (!z.error.empty()) { info.problems.push_back(z.error); return info; }
    if (z.entries.empty()) { info.problems.push_back("the package is empty"); return info; }
    if (z.entries.size() > kMaxFiles) info.problems.push_back("more than " + std::to_string(kMaxFiles) + " files");

    std::set<std::string> topFolders, seenLower;
    size_t total = 0;
    for (const Entry& e : z.entries) {
        if (!plainPath(e.name)) { info.problems.push_back("a file name is not allowed: " + e.name.substr(0, 60)); continue; }
        if (e.name.find('/') == std::string::npos) { info.problems.push_back("files must be inside the mod's folder: " + e.name); continue; }
        if (!allowedFileType(e.name)) { info.problems.push_back("a file type is not allowed: " + e.name); continue; }
        if (!seenLower.insert(lower(e.name)).second) { info.problems.push_back("a file appears twice: " + e.name); continue; }
        if (e.usize > kMaxFileBytes) { info.problems.push_back(e.name + " is bigger than 16 MB"); continue; }
        if (e.method != 0 && e.method != 8) { info.problems.push_back("unsupported compression in " + e.name); continue; }
        total += e.usize;
        topFolders.insert(e.name.substr(0, e.name.find('/')));
    }
    if (total > kMaxTotalBytes) info.problems.push_back("the unpacked mod is bigger than 96 MB");
    info.bytes = total;
    if (topFolders.size() != 1) {
        if (topFolders.size() > 1) info.problems.push_back("a package holds one mod folder, this one has " + std::to_string(topFolders.size()));
    } else {
        info.id = *topFolders.begin();
        if (!validId(info.id)) info.problems.push_back("the folder name '" + info.id + "' is not a valid mod id (lower case letters, digits and _, 2-32, starting with a letter)");
        else if (reservedId(info.id)) info.problems.push_back("'" + info.id + "' is a name the game uses itself");
    }
    if (!info.problems.empty()) return info;

    for (const Entry& e : z.entries) info.files.push_back(e.name.substr(info.id.size() + 1));
    std::sort(info.files.begin(), info.files.end());

    // every file is unpacked and checked (declared size, CRC-32) before anything is trusted; mod.conf and the Lua are kept to read
    std::string confText;
    bool haveConf = false;
    std::vector<std::pair<std::string, std::string>> luaTexts;
    for (const Entry& e : z.entries) {
        std::string data;
        try { data = extractEntry(z, e); }
        catch (const std::exception& ex) { info.problems.push_back(ex.what()); return info; }
        bool isConf = false;
        for (const char* kc : { "mod", "texturepack", "game" }) {
            if (e.name == info.id + "/" + confNameFor(kc)) {
                if (haveConf) { info.problems.push_back("a package is one thing: a mod, a texture pack or a game, not several (more than one of mod.conf, pack.conf, game.conf)"); return info; }
                confText = data; haveConf = true; info.kind = kc; isConf = true;
            }
        }
        if (isConf) {}
        else if (lower(e.name).size() > 4 && lower(e.name).substr(lower(e.name).size() - 4) == ".lua" && data.size() <= 2u * 1024 * 1024) luaTexts.emplace_back(e.name, std::move(data));
    }
    if (!haveConf) { info.problems.push_back("the package has no " + info.id + "/mod.conf, pack.conf or game.conf"); return info; }
    std::map<std::string, std::string> kv = parseConf(confText);
    auto get = [&](const char* k) { auto it = kv.find(k); return it == kv.end() ? std::string() : it->second; };
    info.title = get("title"); info.author = get("author"); info.version = get("version"); info.license = get("license");
    info.description = get("description"); info.depends = get("depends"); info.engine = get("engine"); info.homepage = get("homepage");
    const std::string confName = confNameFor(info.kind);
    if (info.title.empty()) info.problems.push_back(confName + " needs a title");
    if (info.author.empty()) info.problems.push_back(confName + " needs an author");
    if (info.license.empty()) info.problems.push_back(confName + " needs a license (for example MIT, LGPL-2.1-or-later, All Rights Reserved)");
    if (info.version.empty()) info.problems.push_back(confName + " needs a version (for example 1.0.0)");
    else if (compareVersions(info.version, info.version) == 2) info.problems.push_back("the version '" + info.version + "' must be numbers and dots, like 1.2.0");
    if (!info.engine.empty()) {
        if (compareVersions(info.engine, info.engine) == 2) info.problems.push_back("engine = '" + info.engine + "' must be numbers and dots");
        else if (!currentEngine.empty() && compareVersions(currentEngine, info.engine) == -1)
            info.problems.push_back("needs engine " + info.engine + " or newer (this is " + currentEngine + ")");
    }
    if (info.description.empty()) info.warnings.push_back("no description in " + confName);
    bool hasInit = false, hasPictures = false, hasMods = false;
    for (const std::string& f : info.files) {
        if (f == "init.lua") hasInit = true;
        if (f.size() > 4 && lower(f).substr(f.size() - 4) == ".png") hasPictures = true;
        if (f.rfind("mods/", 0) == 0) hasMods = true;
    }
    if (info.kind == "mod" && !hasInit) info.warnings.push_back("no init.lua: the mod will not do anything by itself");
    if (info.kind == "texturepack" && !hasPictures) info.warnings.push_back("no pictures (.png) in this texture pack");
    if (info.kind == "game" && !hasMods) info.warnings.push_back("no mods/ folder: this game has no content of its own");
    if (info.kind == "texturepack" && !luaTexts.empty()) info.problems.push_back("a texture pack holds pictures and settings, not Lua code");
    // a heads-up for the reader of the install screen: Lua that names the network or the file system
    for (const auto& lt : luaTexts) {
        for (const char* word : { "send_to_server", "http", "os.execute", "io.open", "loadstring", "debug." }) {
            if (lt.second.find(word) != std::string::npos) {
                const std::string w = std::string("the code mentions '") + word + "' (see " + lt.first + ")";
                if (std::find(info.warnings.begin(), info.warnings.end(), w) == info.warnings.end() && info.warnings.size() < 6) info.warnings.push_back(w);
            }
        }
    }
    if (!info.problems.empty()) return info;
    info.ok = true;

    const fs::path destRoot = dirs.forKind(info.kind);
    if (!destRoot.empty()) {
        std::error_code ec;
        const fs::path dir = destRoot / info.id;
        if (fs::is_directory(dir, ec)) {
            info.installed = true;
            std::string marker;
            if (readWholeFile(dir / ".bsmod", marker, 4096)) {
                info.installedFromPackage = true;
                info.installedVersion = parseConf(marker)["version"];
            } else {
                auto c = parseConf([&] { std::string t; readWholeFile(dir / confName, t, 65536); return t; }());
                info.installedVersion = c["version"];
            }
            const int cmp = compareVersions(info.version, info.installedVersion);
            info.update = info.installedVersion.empty() || cmp == 2 ? "update" : cmp > 0 ? "update" : cmp == 0 ? "same" : "older";
            if (!info.installedFromPackage) info.problems.push_back("a " + std::string(info.kind == "game" ? "game" : info.kind == "texturepack" ? "texture pack" : "mod") + " called '" + info.id + "' is already installed and was not installed from a package; it is left alone");
        } else {
            info.update = "new";
        }
        if (!info.problems.empty()) info.ok = false;
    }
    return info;
}

inline Info inspect(const fs::path& file, const Dirs& dirs = {}, const std::string& currentEngine = {}) {
    std::string bytes;
    Info info;
    info.path = file.string();
    if (!readWholeFile(file, bytes, kMaxZipBytes)) {
        std::error_code ec;
        info.problems.push_back(fs::exists(file, ec) ? "the file is bigger than 64 MB or can't be read" : "the file does not exist");
        return info;
    }
    Info r = inspectBytes(bytes, dirs, currentEngine);
    r.path = file.string();
    return r;
}

// ---------------------------------------------------------------------------
// Installing, updating, removing
// ---------------------------------------------------------------------------
inline std::string nowStamp() {
    using namespace std::chrono;
    return std::to_string(duration_cast<seconds>(system_clock::now().time_since_epoch()).count());
}

inline bool moveDir(const fs::path& from, const fs::path& to, std::error_code& ec) {
    fs::rename(from, to, ec);
    if (!ec) return true;
    ec.clear();                                           // another drive: copy, then remove
    fs::copy(from, to, fs::copy_options::recursive, ec);
    if (ec) { std::error_code ignore; fs::remove_all(to, ignore); return false; }
    fs::remove_all(from, ec);
    return true;
}

// Installs the package. `staging`: a folder for the half-way work (made if needed, cleaned up after).
// On success `info` is what inspect() said and it is in dirs.forKind(kind)/<id>. On failure `err` says why
// and nothing is changed. An older copy that came from a package is kept in staging/backup/<id>.
inline bool install(const fs::path& file, const Dirs& dirs, const fs::path& staging, Info& info, std::string& err,
                    const std::string& currentEngine = {}) {
    err.clear();
    std::string bytes;
    if (!readWholeFile(file, bytes, kMaxZipBytes)) { err = "the file can't be read (or is bigger than 64 MB)"; return false; }
    info = inspectBytes(bytes, dirs, currentEngine);
    info.path = file.string();
    if (!info.ok) { err = info.problems.empty() ? "not a usable package" : info.problems.front(); return false; }
    Zip z = openZip(bytes);
    std::error_code ec;
    const fs::path work = staging / ("incoming_" + info.id + "_" + nowStamp());
    fs::remove_all(work, ec);
    fs::create_directories(work / info.id, ec);
    if (ec) { err = "can't write to the staging folder: " + ec.message(); return false; }
    auto fail = [&](const std::string& why) { std::error_code e2; fs::remove_all(work, e2); err = why; return false; };
    try {
        for (const Entry& e : z.entries) {
            const std::string data = extractEntry(z, e);
            const fs::path target = work / fs::path(e.name);
            fs::create_directories(target.parent_path(), ec);
            if (ec) return fail("can't write " + e.name + ": " + ec.message());
            std::ofstream out(target, std::ios::binary);
            if (!out) return fail("can't write " + e.name);
            out.write(data.data(), static_cast<std::streamsize>(data.size()));
            if (!out) return fail("can't write " + e.name + " (disk full?)");
        }
    } catch (const std::exception& ex) { return fail(ex.what()); }
    {
        std::ofstream m(work / info.id / ".bsmod", std::ios::binary);
        m << "# installed from a package: do not edit (the game uses this to update or remove it)\n"
          << "kind = " << info.kind << "\nversion = " << info.version << "\nsha256 = " << info.sha256 << "\nsource = " << file.filename().string() << "\ninstalled = " << nowStamp() << "\n";
        if (!m) return fail("can't write the install marker");
    }
    const fs::path destRoot = dirs.forKind(info.kind);
    fs::create_directories(destRoot, ec);
    const fs::path dest = destRoot / info.id;
    fs::path backup;
    if (fs::exists(dest, ec)) {
        backup = staging / "backup" / (info.kind + "_" + info.id + "_" + nowStamp());
        fs::create_directories(backup.parent_path(), ec);
        if (!moveDir(dest, backup, ec)) return fail("can't replace the installed copy: " + ec.message());
    }
    if (!moveDir(work / info.id, dest, ec)) {
        if (!backup.empty()) { std::error_code e3; moveDir(backup, dest, e3); }   // put the old one back
        return fail("can't move the mod into place: " + ec.message());
    }
    fs::remove_all(work, ec);
    // keep only the newest backup of this id
    if (!backup.empty()) {
        std::vector<fs::path> olds;
        for (const auto& d : fs::directory_iterator(staging / "backup", ec)) {
            const std::string n = d.path().filename().string();
            if (n.rfind(info.kind + "_" + info.id + "_", 0) == 0 && d.path() != backup) olds.push_back(d.path());
        }
        for (const auto& o : olds) fs::remove_all(o, ec);
    }
    return true;
}

// The mods that came from packages: id -> version (from the markers)
inline std::map<std::string, std::string> installedPackages(const fs::path& folder) {
    std::map<std::string, std::string> out;
    std::error_code ec;
    for (const auto& d : fs::directory_iterator(folder, ec)) {
        if (!d.is_directory(ec)) continue;
        std::string marker;
        if (readWholeFile(d.path() / ".bsmod", marker, 4096)) out[d.path().filename().string()] = parseConf(marker)["version"];
    }
    return out;
}

// Removes a mod that was installed from a package (the marker must be there). Its folder is moved to
// staging/removed/<id>_<time> rather than deleted, so a mistake can be undone by moving it back.
inline bool uninstall(const Dirs& dirs, const fs::path& staging, const std::string& kind, const std::string& id, std::string& err) {
    err.clear();
    if (!validId(id) || reservedId(id)) { err = "not a mod id"; return false; }
    std::error_code ec;
    if (kind != "mod" && kind != "texturepack" && kind != "game") { err = "not a kind of package"; return false; }
    const fs::path dir = dirs.forKind(kind) / id;
    if (!fs::is_directory(dir, ec)) { err = "that is not installed"; return false; }
    if (!fs::exists(dir / ".bsmod", ec)) { err = "that was not installed from a package, so it is not removed here (delete its folder yourself)"; return false; }
    const fs::path to = staging / "removed" / (kind + "_" + id + "_" + nowStamp());
    fs::create_directories(to.parent_path(), ec);
    if (!moveDir(dir, to, ec)) { err = "can't move it away: " + ec.message(); return false; }
    return true;
}

// ---------------------------------------------------------------------------
// Making a package from a mod folder (for modders: engine.modpkg_pack, or the Mods screen)
// Files are stored without compression (a valid zip any tool opens; a mod is mostly small text and PNGs).
// ---------------------------------------------------------------------------
inline void put16(std::string& s, uint16_t v) { s.push_back(static_cast<char>(v & 0xFF)); s.push_back(static_cast<char>(v >> 8)); }
inline void put32(std::string& s, uint32_t v) { put16(s, static_cast<uint16_t>(v & 0xFFFF)); put16(s, static_cast<uint16_t>(v >> 16)); }

// Writes files (path inside the zip, bytes) as a stored zip, then reads it back like anyone else's package.
inline bool writeZip(const std::vector<std::pair<std::string, std::string>>& files, const fs::path& outFile, std::string& err) {
    err.clear();
    std::error_code ec;
    std::string zip, central;
    for (const auto& [rel, data] : files) {
        const uint32_t crc = crc32(reinterpret_cast<const uint8_t*>(data.data()), data.size());
        const uint32_t offset = static_cast<uint32_t>(zip.size());
        put32(zip, 0x04034b50); put16(zip, 20); put16(zip, 0x0800); put16(zip, 0); put16(zip, 0); put16(zip, 0x21);
        put32(zip, crc); put32(zip, static_cast<uint32_t>(data.size())); put32(zip, static_cast<uint32_t>(data.size()));
        put16(zip, static_cast<uint16_t>(rel.size())); put16(zip, 0); zip += rel; zip += data;
        put32(central, 0x02014b50); put16(central, 20); put16(central, 20); put16(central, 0x0800); put16(central, 0); put16(central, 0); put16(central, 0x21);
        put32(central, crc); put32(central, static_cast<uint32_t>(data.size())); put32(central, static_cast<uint32_t>(data.size()));
        put16(central, static_cast<uint16_t>(rel.size())); put16(central, 0); put16(central, 0); put16(central, 0); put16(central, 0);
        put32(central, 0); put32(central, offset); central += rel;
    }
    const uint32_t cdOffset = static_cast<uint32_t>(zip.size());
    zip += central;
    put32(zip, 0x06054b50); put16(zip, 0); put16(zip, 0); put16(zip, static_cast<uint16_t>(files.size())); put16(zip, static_cast<uint16_t>(files.size()));
    put32(zip, static_cast<uint32_t>(central.size())); put32(zip, cdOffset); put16(zip, 0);
    fs::create_directories(outFile.parent_path(), ec);
    {
        std::ofstream out(outFile, std::ios::binary | std::ios::trunc);
        if (!out) { err = "can't write " + outFile.string(); return false; }
        out.write(zip.data(), static_cast<std::streamsize>(zip.size()));
        out.close();
        if (!out) { err = "can't write " + outFile.string() + " (disk full?)"; return false; }
    }
    // the package is checked by reading it back, like anyone else's
    Info back = inspect(outFile);
    if (!back.ok) { err = "the package that was made is not valid: " + (back.problems.empty() ? std::string("?") : back.problems.front()); return false; }
    return true;
}

inline bool pack(const fs::path& modFolder, const fs::path& outFile, std::string& err) {
    err.clear();
    std::error_code ec;
    const std::string id = modFolder.filename().string();
    if (!fs::is_directory(modFolder, ec)) { err = "that folder does not exist"; return false; }
    if (!validId(id) || reservedId(id)) { err = "the folder name '" + id + "' is not a valid id (lower case letters, digits and _)"; return false; }
    std::vector<std::pair<std::string, fs::path>> files;
    for (auto it = fs::recursive_directory_iterator(modFolder, ec); it != fs::recursive_directory_iterator(); it.increment(ec)) {
        if (ec) { err = "can't read the mod folder: " + ec.message(); return false; }
        const std::string rel = fs::relative(it->path(), modFolder.parent_path(), ec).generic_string();
        const std::string name = it->path().filename().string();
        if (it->is_directory(ec)) { if (!name.empty() && name[0] == '.') it.disable_recursion_pending(); continue; }
        if (!name.empty() && name[0] == '.') continue;                       // .bsmod markers, editor files
        if (name.size() > 4 && name.compare(name.size() - 4, 4, ".bak") == 0) continue;
        if (!plainPath(rel) || !allowedFileType(rel)) { err = "this file can't go in a package: " + rel; return false; }
        files.emplace_back(rel, it->path());
    }
    std::sort(files.begin(), files.end());
    if (files.empty() || files.size() > kMaxFiles) { err = "a package holds 1 to 2000 files"; return false; }
    std::vector<std::pair<std::string, std::string>> loaded;
    size_t total = 0;
    for (const auto& [rel, path] : files) {
        std::string data;
        if (!readWholeFile(path, data, kMaxFileBytes)) { err = "can't read " + rel + " (or it is bigger than 16 MB)"; return false; }
        total += data.size();
        if (total > kMaxTotalBytes) { err = "the mod is bigger than 96 MB"; return false; }
        loaded.emplace_back(rel, std::move(data));
    }
    return writeZip(loaded, outFile, err);
}

// ---------------------------------------------------------------------------
// Turning an ordinary zip into a package (engine.modpkg_convert, tools/zip2bsmod.py)
// ---------------------------------------------------------------------------
// Most zips people share are not packages yet: a GitHub download wraps everything in "name-main/", a mod has no mod.conf, a
// resource pack has pack.mcmeta instead of pack.conf, names have spaces, there is a __MACOSX folder. convertZip() reads such a zip,
// finds the mod / texture pack / game inside, tidies the names, leaves out what a package may not hold (and says so), fills in
// the config file's missing lines (and says which it guessed), and writes <outDir>/<id>.bsmod. The result is read back and
// judged by inspect() like any other package, so what comes out can be installed. The zip it reads is never changed.
//
// How it decides what is inside (first match wins):
//   1. the shallowest mod.conf / pack.conf / game.conf (at most 3 folders deep): that folder is the package
//   2. pack.mcmeta (a Minecraft-style resource pack): a texture pack, its folder is the package
//   3. init.lua: a mod, its folder is the package
//   4. only pictures and no Lua: a texture pack
//   5. otherwise it cannot tell: the caller may give `kind`
// Everything outside that folder is left out. `opt` may force kind / id / title / author / version / license / description.
struct ConvertOptions {
    std::string kind;                         // "", "mod", "texturepack" or "game"
    std::string id, title, author, version, license, description;
};
struct ConvertResult {
    bool ok = false;
    std::string kind, id, out, error;
    std::vector<std::string> notes;           // what was left out, renamed or guessed
    size_t files = 0;
};

// "Cool Mod-1.2 (final)" -> "cool_mod_1_2_final": a valid id, or "" when nothing usable is left
inline std::string idFromName(const std::string& name) {
    std::string o;
    for (char ch : lower(name)) {
        const char c = okIdChar(ch) ? ch : '_';
        if (c == '_' && (o.empty() || o.back() == '_')) continue;
        o += c;
    }
    while (!o.empty() && o.back() == '_') o.pop_back();
    for (const char* suf : { "_main", "_master" }) {
        const std::string sf = suf;
        if (o.size() > sf.size() + 1 && o.compare(o.size() - sf.size(), sf.size(), sf) == 0) { o.erase(o.size() - sf.size()); break; }
    }
    while (!o.empty() && !(o[0] >= 'a' && o[0] <= 'z')) o.erase(0, 1);      // must start with a letter
    if (o.size() > 32) o.resize(32);
    while (!o.empty() && o.back() == '_') o.pop_back();
    return o.size() >= 2 ? o : std::string();
}

namespace detail {
inline std::string prettyTitle(const std::string& id) {
    std::string o; bool up = true;
    for (char c : id) { if (c == '_') { o += ' '; up = true; } else { o += up ? static_cast<char>(std::toupper(static_cast<unsigned char>(c))) : c; up = false; } }
    return o;
}
inline std::vector<std::string> splitPath(const std::string& p) {
    std::vector<std::string> out; std::string cur;
    for (char c : p) { if (c == '/') { out.push_back(cur); cur.clear(); } else cur += c; }
    out.push_back(cur);
    return out;
}
// the "description" of a pack.mcmeta when it is a plain string (formatting codes removed)
inline std::string mcmetaDescription(const std::string& text) {
    const size_t k = text.find("\"description\"");
    if (k == std::string::npos) return {};
    size_t q = text.find(':', k);
    if (q == std::string::npos) return {};
    q = text.find_first_not_of(" \t\r\n", q + 1);
    if (q == std::string::npos || text[q] != '"') return {};
    std::string out;
    for (size_t i = q + 1; i < text.size() && text[i] != '"'; ++i) {
        if (text[i] == '\\' && i + 1 < text.size()) { ++i; if (text[i] == 'n') out += ' ';
            else if (text[i] == 'u') { std::string code = text.substr(i + 1, 4); for (char& c : code) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c))); i += 4; if (code == "00a7") ++i; }   // "\u00a7a": a formatting code
            else out += text[i];
            continue; }
        if (static_cast<unsigned char>(text[i]) == 0xC2 && i + 1 < text.size() && static_cast<unsigned char>(text[i + 1]) == 0xA7) { i += 2; continue; }   // "§x"
        out += text[i];
    }
    while (!out.empty() && out.back() == ' ') out.pop_back();
    return out.size() > 200 ? out.substr(0, 200) : out;
}
// keeps the config text a creator wrote; replaces the lines in `set` and appends the keys that are missing
inline std::string mergeConf(const std::string& original, const std::vector<std::pair<std::string, std::string>>& set) {
    std::vector<std::pair<std::string, std::string>> todo = set;
    std::string out, line;
    std::istringstream in(original);
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        const size_t eq = line.find('=');
        bool replaced = false;
        if (eq != std::string::npos && line.find_first_not_of(" \t") != std::string::npos && line[line.find_first_not_of(" \t")] != '#') {
            std::string key = line.substr(0, eq);
            key.erase(0, key.find_first_not_of(" \t")); key.erase(key.find_last_not_of(" \t") + 1);
            for (auto it = todo.begin(); it != todo.end(); ++it) if (it->first == key) { out += key + " = " + it->second + "\n"; todo.erase(it); replaced = true; break; }
        }
        if (!replaced) out += line + "\n";
    }
    for (const auto& kv : todo) out += kv.first + " = " + kv.second + "\n";
    return out;
}
}  // namespace detail

inline ConvertResult convertZip(const fs::path& zipFile, const fs::path& outDir, const ConvertOptions& opt = {}) {
    ConvertResult R;
    auto fail = [&](const std::string& why) { R.ok = false; R.error = why; return R; };
    std::string bytes;
    {
        std::error_code ec;
        if (!fs::exists(zipFile, ec)) return fail("the file does not exist");
        if (!readWholeFile(zipFile, bytes, kMaxZipBytes)) return fail("the file is bigger than 64 MB or can't be read");
    }
    Zip z = openZip(bytes);
    if (!z.error.empty()) return fail(z.error);
    if (z.entries.empty()) return fail("the zip is empty");
    if (z.entries.size() > 20000) return fail("the zip holds too many files");

    // 1. clean names; leave out what is never wanted
    struct Item { std::string name; const Entry* e; };
    std::vector<Item> items;
    size_t junk = 0, unsafe = 0;
    for (const Entry& e : z.entries) {
        std::string n = e.name;
        for (char& c : n) if (c == '\\') c = '/';
        while (n.compare(0, 2, "./") == 0) n.erase(0, 2);
        while (!n.empty() && n[0] == '/') n.erase(0, 1);
        if (n.empty() || n.back() == '/') continue;
        bool skip = false, bad = false;
        for (const std::string& part : detail::splitPath(n)) {
            if (part.empty() || part == "..") bad = true;
            else if (part[0] == '.' || part == "__MACOSX" || part == "Thumbs.db" || part == "desktop.ini") skip = true;
        }
        if (bad) { ++unsafe; continue; }
        if (skip) { ++junk; continue; }
        items.push_back({ n, &e });
    }
    if (unsafe) R.notes.push_back(std::to_string(unsafe) + " file(s) with unsafe paths (..) were left out");
    if (junk) R.notes.push_back(std::to_string(junk) + " hidden or system file(s) (.git, __MACOSX, .DS_Store...) were left out");
    if (items.empty()) return fail("the zip holds nothing usable");

    // 2. find what is inside
    auto dirOf = [](const std::string& n) { const size_t s = n.rfind('/'); return s == std::string::npos ? std::string() : n.substr(0, s + 1); };
    auto baseOf = [](const std::string& n) { const size_t s = n.rfind('/'); return s == std::string::npos ? n : n.substr(s + 1); };
    auto depthOf = [](const std::string& d) { return static_cast<int>(std::count(d.begin(), d.end(), '/')); };
    std::string kind = opt.kind, root;
    bool rootFound = false, haveMcmeta = false, haveConf = false;
    std::string mcmetaText;
    {   // a config file
        int best = 99; std::set<std::string> bestDirs;
        for (const Item& it : items) {
            const std::string b = baseOf(it.name);
            if (b != "mod.conf" && b != "pack.conf" && b != "game.conf") continue;
            const std::string d = dirOf(it.name); const int dep = depthOf(d);
            if (dep > 3) continue;
            if (!opt.kind.empty() && std::string(confNameFor(opt.kind)) != b) continue;
            if (dep < best) { best = dep; bestDirs.clear(); }
            if (dep == best) bestDirs.insert(d);
        }
        if (bestDirs.size() > 1) return fail("this zip holds several packages (" + std::to_string(bestDirs.size()) + " config files side by side); convert them one at a time");
        if (bestDirs.size() == 1) {
            root = *bestDirs.begin(); rootFound = haveConf = true;
            for (const Item& it : items) if (it.name == root + "mod.conf") kind = "mod";
            for (const Item& it : items) if (it.name == root + "pack.conf") kind = "texturepack";
            for (const Item& it : items) if (it.name == root + "game.conf") kind = "game";
        }
    }
    auto shallowest = [&](const char* base) {
        std::string best; int bd = 99; bool found = false;
        for (const Item& it : items) {
            if (baseOf(it.name) != base) continue;
            const std::string d = dirOf(it.name); const int dep = depthOf(d);
            if (dep <= 2 && dep < bd) { bd = dep; best = d; found = true; }
        }
        return std::make_pair(found, best);
    };
    if (!rootFound && (opt.kind.empty() || opt.kind == "texturepack")) {
        auto m = shallowest("pack.mcmeta");
        if (m.first) { root = m.second; rootFound = haveMcmeta = true; kind = "texturepack"; }
    }
    if (!rootFound && (opt.kind.empty() || opt.kind == "mod")) {
        auto m = shallowest("init.lua");
        if (m.first) { root = m.second; rootFound = true; kind = "mod"; }
    }
    if (!rootFound) {
        bool anyLua = false, anyPng = false;
        for (const Item& it : items) { const std::string l = lower(it.name); if (l.size() > 4 && l.compare(l.size() - 4, 4, ".lua") == 0) anyLua = true; if (l.size() > 4 && l.compare(l.size() - 4, 4, ".png") == 0) anyPng = true; }
        if (kind.empty()) {
            if (anyPng && !anyLua) kind = "texturepack";
            else return fail("can't tell what this zip is (no mod.conf, pack.conf, game.conf, pack.mcmeta or init.lua); choose mod, texture pack or game");
        }
        // no marker: a single wrapper folder around everything (GitHub's "name-main/") is the package folder
        std::set<std::string> tops;
        for (const Item& it : items) tops.insert(it.name.find('/') == std::string::npos ? std::string() : it.name.substr(0, it.name.find('/') + 1));
        root = (tops.size() == 1 && !tops.begin()->empty()) ? *tops.begin() : std::string();
        rootFound = true;
    }
    if (!opt.kind.empty() && kind != opt.kind) return fail("this zip is not a " + opt.kind);
    R.kind = kind;
    if (kind == "texturepack" && !haveMcmeta) { auto m = shallowest("pack.mcmeta"); if (m.first && m.second == root) haveMcmeta = true; }

    // 3. the id
    std::string id = opt.id;
    if (!id.empty() && !validId(id)) return fail("'" + id + "' is not a valid id (lower case letters, digits and _, 2-32, starting with a letter)");
    if (id.empty()) {
        std::string src = root;
        if (!src.empty()) { src.pop_back(); const size_t s = src.rfind('/'); if (s != std::string::npos) src = src.substr(s + 1); }
        id = idFromName(src);
        if (id.empty()) id = idFromName(zipFile.stem().string());
        if (id.empty()) id = kind == "texturepack" ? "my_pack" : kind == "game" ? "my_game" : "my_mod";
        if (reservedId(id)) { R.notes.push_back("'" + id + "' is a name the game uses itself: it became '" + id + "_content'"); id += "_content"; }
        if (id.size() > 32) id.resize(32);
    } else if (reservedId(id)) return fail("'" + id + "' is a name the game uses itself");
    R.id = id;

    // 4. the files
    const std::string confName = confNameFor(kind);
    std::vector<std::pair<std::string, std::string>> out;
    std::set<std::string> seenLower;
    std::map<std::string, int> droppedTypes;
    size_t outside = 0, renamed = 0, tooBig = 0, dupes = 0, luaDropped = 0, badName = 0, total = 0;
    std::string confText;
    for (const Item& it : items) {
        if (it.name.compare(0, root.size(), root) != 0) { ++outside; continue; }
        std::string rel = it.name.substr(root.size());
        if (rel == "pack.mcmeta") {
            try { mcmetaText = extractEntry(z, *it.e); } catch (const std::exception&) {}
            continue;
        }
        if (rel == "mod.conf" || rel == "pack.conf" || rel == "game.conf") {
            if (rel != confName) continue;
            try { confText = extractEntry(z, *it.e); } catch (const std::exception& ex) { return fail(ex.what()); }
            continue;
        }
        std::string fixed;
        for (char c : rel) {
            const bool okc = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' || c == '/';
            fixed += okc ? c : '_';
        }
        if (fixed != rel) ++renamed;
        const std::string full = id + "/" + fixed;
        if (!plainPath(full)) { ++badName; continue; }
        if (!allowedFileType(fixed)) {
            const size_t dot = fixed.rfind('.');
            ++droppedTypes[dot == std::string::npos ? std::string("(none)") : lower(fixed.substr(dot))];
            continue;
        }
        if (kind == "texturepack" && lower(fixed).size() > 4 && lower(fixed).compare(lower(fixed).size() - 4, 4, ".lua") == 0) { ++luaDropped; continue; }
        if (it.e->usize > kMaxFileBytes) { ++tooBig; continue; }
        if (!seenLower.insert(lower(full)).second) { ++dupes; continue; }
        total += it.e->usize;
        if (total > kMaxTotalBytes) return fail("the content is bigger than 96 MB");
        if (out.size() >= kMaxFiles) return fail("more than " + std::to_string(kMaxFiles) + " files");
        std::string data;
        try { data = extractEntry(z, *it.e); } catch (const std::exception& ex) { return fail(ex.what()); }
        out.emplace_back(full, std::move(data));
    }
    if (outside) R.notes.push_back(std::to_string(outside) + " file(s) outside the " + (root.empty() ? std::string("package") : "'" + root.substr(0, root.size() - 1) + "'") + " folder were left out");
    if (!droppedTypes.empty()) {
        std::string list; int n = 0, shown = 0;
        for (const auto& kv : droppedTypes) { n += kv.second; if (shown++ < 6) list += (list.empty() ? "" : " ") + kv.first; }
        R.notes.push_back(std::to_string(n) + " file(s) of types a package may not hold were left out (" + list + (droppedTypes.size() > 6 ? " ..." : "") + ")");
    }
    if (luaDropped) R.notes.push_back(std::to_string(luaDropped) + " Lua file(s) were left out: a texture pack holds pictures and settings, not code");
    if (renamed) R.notes.push_back(std::to_string(renamed) + " file name(s) had odd characters, now '_' (a file the mod loads by its old name needs the new one)");
    if (badName) R.notes.push_back(std::to_string(badName) + " file(s) with names that can't be used were left out");
    if (tooBig) R.notes.push_back(std::to_string(tooBig) + " file(s) over 16 MB were left out");
    if (dupes) R.notes.push_back(std::to_string(dupes) + " file(s) whose names differ only by upper/lower case were left out");
    if (out.empty()) return fail("nothing is left after leaving out what a package may not hold");

    // 5. the config file: the creator's own, with what is missing filled in
    std::map<std::string, std::string> have = parseConf(confText);
    std::vector<std::pair<std::string, std::string>> set;
    auto fill = [&](const char* key, const std::string& forced, const std::string& fallback, const std::string& why) {
        const bool present = have.count(key) && !have[key].empty();
        if (!forced.empty()) { set.emplace_back(key, forced); return; }
        if (present) return;
        set.emplace_back(key, fallback);
        if (!why.empty()) R.notes.push_back(std::string(key) + " was not given: set to '" + fallback + "' (" + why + ")");
    };
    std::string mcDesc = haveMcmeta ? detail::mcmetaDescription(mcmetaText) : std::string();
    fill("title", opt.title, detail::prettyTitle(id), confText.empty() ? "" : "from the folder name");
    if (opt.version.empty() && have.count("version") && !have["version"].empty() && compareVersions(have["version"], have["version"]) == 2) {
        std::string v;
        for (char c : have["version"]) { if ((c >= '0' && c <= '9') || (c == '.' && !v.empty())) v += c; else break; }
        while (!v.empty() && v.back() == '.') v.pop_back();
        if (v.empty()) v = "1.0.0";
        R.notes.push_back("version '" + have["version"] + "' is not numbers and dots: now '" + v + "'");
        have["version"] = v; set.emplace_back("version", v);
    }
    fill("version", opt.version, "1.0.0", "edit it in " + confName);
    fill("author", opt.author, "Unknown", "edit it in " + confName);
    fill("license", opt.license, "Unknown", "ask the author; edit it in " + confName);
    if (!opt.description.empty()) set.emplace_back("description", opt.description);
    else if (!(have.count("description") && !have["description"].empty()) && !mcDesc.empty()) set.emplace_back("description", mcDesc);
    std::string conf;
    if (confText.empty()) {
        conf = "# " + confName + " made by the zip converter: please check these lines\n";
        R.notes.push_back(confName + " was missing: a new one was written; please check it");
    } else conf = confText;
    if (!conf.empty() && conf.back() != '\n') conf += '\n';
    out.emplace_back(id + "/" + confName, detail::mergeConf(conf, set));
    if (kind == "texturepack" && haveMcmeta) R.notes.push_back("a Minecraft-style resource pack: its pictures are kept as they are, in the folders they came in; they only show where BlockSmith looks for them");

    std::sort(out.begin(), out.end());
    R.files = out.size();
    const fs::path file = outDir / (id + ".bsmod");
    std::string err;
    if (!writeZip(out, file, err)) { std::error_code ec; fs::remove(file, ec); return fail(err); }
    R.out = file.string();
    R.ok = true;
    return R;
}

}  // namespace modpkg
