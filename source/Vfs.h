// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The virtual file system: lets the engine read a game from a pack (GamePack.h) as if it were a folder on disk, without changing a
// single path it uses. Header-only.
//
//   * bsvfs::init(argv[0]) (first thing in main) looks for a pack: fused onto the end of the exe (tools/bspack fuse), else a
//     *.bspak next to the exe or in the working folder. No pack found = nothing changes: every call below goes straight to the disk.
//   * A pack holds paths like "games/craft_and_ruin/game.conf" (relative to the engine's working folder). Everything under
//     games/<packed game>/ comes ONLY from the pack (a loose file of the same name on disk is ignored: that is what locks the game).
//     Everything else (the engine's own mods/, fonts/, saves/, settings, logs) is the real disk, as always.
//   * vfsfs is std::filesystem with exists / is_directory / is_regular_file / file_size / directory iterators that also see the pack;
//     the engine files say `namespace fs = vfsfs;`. bsvfs::ifstream is std::ifstream that can read from the pack. Writes never go
//     to a pack.
//   * bsvfs::addMemory(path, bytes) puts a file in a memory-only layer (for media a server streams to a guest): never written to disk,
//     gone with clearMemory().
//
// KEYS: this file holds no key. A private build puts the key in the exe with `bspack fuse` (it patches g_keySlot below), or for
// development set BLOCKSMITH_PACK_KEY=<64 hex digits>. A public build has an empty slot and can't open an encrypted pack.

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <istream>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <sstream>
#include <streambuf>
#include <string>
#include <system_error>
#include <vector>
#include "GamePack.h"
#include "Product.h"

namespace bsvfs {

namespace sfs = std::filesystem;

// ---- the key slot (patched into the exe by `bspack fuse`) ---------------------------------------------------------------
// 16 marker bytes, 1 "set" byte, 32 key bytes XORed with a mask, padding. The marker is stored plainly here, and ~marker in the code
// below, so the byte pattern the tool searches for appears exactly once in the exe.
#define BSVFS_M(c) static_cast<unsigned char>(c)
inline volatile unsigned char g_keySlot[64] = {
    BSVFS_M('B'), BSVFS_M('S'), BSVFS_M('K'), BSVFS_M('E'), BSVFS_M('Y'), BSVFS_M('S'), BSVFS_M('L'), BSVFS_M('O'),
    BSVFS_M('T'), BSVFS_M('-'), BSVFS_M('7'), BSVFS_M('d'), BSVFS_M('A'), BSVFS_M('3'), BSVFS_M('q'), BSVFS_M('Z'),
    0 };
inline volatile unsigned char kMarkerInverse[16] = {   // (volatile: so the compiler can't fold ~marker into a second plain copy of the marker)
    BSVFS_M(~'B'), BSVFS_M(~'S'), BSVFS_M(~'K'), BSVFS_M(~'E'), BSVFS_M(~'Y'), BSVFS_M(~'S'), BSVFS_M(~'L'), BSVFS_M(~'O'),
    BSVFS_M(~'T'), BSVFS_M(~'-'), BSVFS_M(~'7'), BSVFS_M(~'d'), BSVFS_M(~'A'), BSVFS_M(~'3'), BSVFS_M(~'q'), BSVFS_M(~'Z') };
#undef BSVFS_M

inline void keyMask(unsigned char* mask32) {   // the same function is in tools/bspack
    unsigned char marker[16];
    for (int i = 0; i < 16; ++i) marker[i] = static_cast<unsigned char>(~kMarkerInverse[i]);
    crypto_generichash(mask32, 32, marker, 16, nullptr, 0);
}

inline bool keyFromSlot(gamepack::Key& key) {
    if (g_keySlot[16] != 1) return false;
    for (int i = 0; i < 16; ++i) if (g_keySlot[i] != static_cast<unsigned char>(~kMarkerInverse[i])) return false;
    unsigned char mask[32]; keyMask(mask);
    for (int i = 0; i < 32; ++i) key[i] = static_cast<uint8_t>(g_keySlot[17 + i] ^ mask[i]);
    return true;
}

inline bool keyFromEnv(gamepack::Key& key) {
    const char* e = std::getenv("BLOCKSMITH_PACK_KEY");
    if (!e || std::string(e).size() != 64) return false;
    auto hex = [](char c) -> int { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; };
    for (int i = 0; i < 32; ++i) {
        const int a = hex(e[2 * i]), b = hex(e[2 * i + 1]);
        if (a < 0 || b < 0) return false;
        key[i] = static_cast<uint8_t>(a * 16 + b);
    }
    return true;
}

// ---- state ---------------------------------------------------------------------------------------------------------------
struct State {
    gamepack::Reader pack;
    bool active = false;
    std::string gameId, prefix;                 // "craft_and_ruin", "games/craft_and_ruin"
    std::set<std::string> roots;                // every folder the pack holds
    sfs::path root;                             // the working folder paths are relative to
    std::string status;                         // for the log / the menu
    std::mutex memMutex;
    std::map<std::string, std::string> memory;  // the memory-only layer (normalized path -> bytes)
    std::set<std::string> memoryDirs;
};
inline State& state() { static State s; return s; }

inline bool active() { return state().active; }
inline const std::string& packedGameId() { return state().gameId; }
inline const std::string& status() { return state().status; }

// The path as the pack names it: relative to the working folder, '/' separated, normalized. "" if it isn't under the folder.
inline std::string keyOf(const sfs::path& p) {
    State& s = state();
    std::string str = p.generic_string();
    if (str.empty()) return "";
    sfs::path pp = p;
    if (pp.is_absolute()) {
        const sfs::path rel = pp.lexically_relative(s.root);
        if (rel.empty() || *rel.begin() == "..") return "";
        str = rel.generic_string();
    }
    return gamepack::normalize(str);
}

// Under one of the folders the pack holds (games/<id>, and in a product mods/base, lualib ...)
inline bool underPrefix(const std::string& k) {
    const State& s = state();
    if (!s.active) return false;
    for (const std::string& r : s.roots)
        if (k == r || (k.size() > r.size() && k[r.size()] == '/' && k.compare(0, r.size(), r) == 0)) return true;
    return false;
}

inline bool memoryHas(const std::string& k) {
    State& s = state();
    if (s.memory.empty()) return false;
    std::lock_guard<std::mutex> l(s.memMutex);
    return s.memory.count(k) != 0;
}
inline bool memoryDir(const std::string& k) {
    State& s = state();
    if (s.memory.empty()) return false;
    std::lock_guard<std::mutex> l(s.memMutex);
    return s.memoryDirs.count(k) != 0;
}

// Is it a file the pack (or the memory layer) provides? Reads it into `out` if so (out may be null to only ask).
inline bool virtualFile(const sfs::path& p, std::string* out = nullptr) {
    State& s = state();
    if (!s.active && s.memory.empty()) return false;
    const std::string k = keyOf(p);
    if (k.empty()) return false;
    if (!s.memory.empty()) {
        std::lock_guard<std::mutex> l(s.memMutex);
        auto it = s.memory.find(k);
        if (it != s.memory.end()) { if (out) *out = it->second; return true; }
    }
    if (s.active && s.pack.has(k)) {
        if (!out) return true;
        return s.pack.read(k, *out);   // (a file that fails to verify counts as missing)
    }
    return false;
}
inline bool virtualDir(const sfs::path& p) {
    State& s = state();
    if (!s.active && s.memory.empty()) return false;
    const std::string k = keyOf(p);
    if (k.empty()) return false;
    if (memoryDir(k)) return true;
    return s.active && s.pack.isDir(k);
}
// Inside the packed game's folder nothing comes from the disk
inline bool lockedPath(const sfs::path& p) {
    State& s = state();
    if (!s.active) return false;
    const std::string k = keyOf(p);
    if (!k.empty()) return underPrefix(k) || product::sealedFolder(k.substr(0, k.find('/')));
    if (product::kBuild && p.is_relative())          // (a product also ignores "../mods" and the like)
        for (const auto& part : p)
            if (product::sealedFolder(part.string())) return true;
    return false;
}

// The names the pack / memory layer adds to a directory: { name, isDirectory }
inline std::vector<std::pair<std::string, bool>> virtualList(const sfs::path& dir) {
    State& s = state();
    std::vector<std::pair<std::string, bool>> out;
    if (!s.active && s.memory.empty()) return out;
    const std::string k = keyOf(dir);
    if (!s.memory.empty()) {
        std::lock_guard<std::mutex> l(s.memMutex);
        const std::string prefix = k.empty() ? "" : k + "/";
        std::set<std::string> seen;
        for (auto it = s.memory.lower_bound(prefix); it != s.memory.end() && it->first.compare(0, prefix.size(), prefix) == 0; ++it) {
            const std::string rest = it->first.substr(prefix.size());
            const size_t slash = rest.find('/');
            const std::string name = slash == std::string::npos ? rest : rest.substr(0, slash);
            if (seen.insert(name).second) out.push_back({ name, slash != std::string::npos });
        }
    }
    // (the pack lists only what it holds: inside its folders, and the way to them)
    if (s.active && (!k.empty() || dir.empty() || dir == ".")) {
        for (auto& e : s.pack.list(k)) {
            if (std::none_of(out.begin(), out.end(), [&](const auto& o) { return o.first == e.first; })) out.push_back(e);
        }
    }
    return out;
}

// ---- reading -------------------------------------------------------------------------------------------------------------
// Reads a whole file: from the pack / memory layer if it is there, else from the disk. False if neither has it.
inline bool readFile(const sfs::path& p, std::string& out) {
    if (virtualFile(p, &out)) return true;
    if (lockedPath(p)) return false;
    std::ifstream f(p, std::ios::binary);
    if (!f) return false;
    out.assign(std::istreambuf_iterator<char>(f), std::istreambuf_iterator<char>());
    return true;
}

inline void addMemory(const sfs::path& p, std::string bytes) {
    State& s = state();
    const std::string k = keyOf(p);
    if (k.empty()) return;
    std::lock_guard<std::mutex> l(s.memMutex);
    s.memory[k] = std::move(bytes);
    for (size_t i = k.find('/'); i != std::string::npos; i = k.find('/', i + 1)) s.memoryDirs.insert(k.substr(0, i));
}
inline void clearMemory() { State& s = state(); std::lock_guard<std::mutex> l(s.memMutex); s.memory.clear(); s.memoryDirs.clear(); }

// ---- finding the pack ----------------------------------------------------------------------------------------------------
inline sfs::path exePath(const char* argv0) {
    std::error_code ec;
#if !defined(_WIN32)
    const sfs::path self = sfs::read_symlink("/proc/self/exe", ec);
    if (!ec && !self.empty()) return self;
#endif
    sfs::path p = argv0 ? sfs::path(argv0) : sfs::path();
    if (p.empty()) return {};
    if (!sfs::exists(p, ec) && sfs::exists(sfs::path(p).concat(".exe"), ec)) p.concat(".exe");
    return sfs::absolute(p, ec);
}

inline bool openPack(const sfs::path& file, uint64_t off, uint64_t len, const gamepack::Key& key, std::string& err) {
    State& s = state();
    if (!s.pack.open(file.string(), off, len, key, err)) return false;
    s.active = true; s.gameId = s.pack.gameId(); s.prefix = "games/" + s.gameId;
    s.roots = { s.prefix };
    for (const std::string& path : s.pack.paths()) {         // games/<x>, mods/<x>: two parts; lualib, clientmods: one
        size_t cut = path.find('/');
        if (cut == std::string::npos) continue;
        const std::string top = path.substr(0, cut);
        if (top == "games" || top == "mods") cut = path.find('/', cut + 1);
        if (cut != std::string::npos) s.roots.insert(path.substr(0, cut));
    }
    return true;
}

// After the engine has moved into its project folder (ProjectRoot.h), paths are relative to that folder
inline void reroot() { std::error_code ec; state().root = sfs::current_path(ec); }

// Call first thing in main (then reroot() once the working folder is final). Safe to call twice.
inline void init(const char* argv0) {
    State& s = state();
    if (s.active) return;
    std::error_code ec;
    s.root = sfs::current_path(ec);
    const sfs::path exe = exePath(argv0);
    gamepack::Key key{};
    const bool haveKey = keyFromSlot(key) || (!product::kBuild && keyFromEnv(key));
    std::string err, where;
    // 1. fused onto the end of the exe: ... pack | "BSFUSE01" | u64 pack offset | u64 pack size
    if (!exe.empty()) {
        std::ifstream in(exe, std::ios::binary);
        if (in) {
            in.seekg(0, std::ios::end);
            const uint64_t size = static_cast<uint64_t>(in.tellg());
            if (size > 24) {
                char tail[24];
                in.seekg(static_cast<std::streamoff>(size - 24)); in.read(tail, 24);
                if (std::string(tail, 8) == "BSFUSE01") {
                    const uint64_t off = gamepack::detail::get(reinterpret_cast<const uint8_t*>(tail) + 8, 8);
                    const uint64_t len = gamepack::detail::get(reinterpret_cast<const uint8_t*>(tail) + 16, 8);
                    if (!haveKey) s.status = "this exe carries a game pack but has no key for it";
                    else if (off + len + 24 != size || !openPack(exe, off, len, key, err)) { if (s.status.empty()) s.status = "the game pack in this exe could not be opened: " + (err.empty() ? std::string("bad trailer") : err); }
                    else where = "fused into the exe";
                }
            }
        }
    }
    // 2. a *.bspak beside the exe, or in the working folder
    if (!s.active && haveKey && !product::kBuild) {      // (a product runs only the pack fused into it)
        for (const sfs::path& dir : { exe.empty() ? sfs::path() : exe.parent_path(), s.root }) {
            if (dir.empty()) continue;
            std::vector<sfs::path> found;
            for (auto it = sfs::directory_iterator(dir, ec); !ec && it != sfs::directory_iterator(); it.increment(ec))
                if (it->path().extension() == ".bspak") found.push_back(it->path());
            std::sort(found.begin(), found.end());
            for (const auto& f : found) {
                if (openPack(f, 0, 0, key, err)) { where = f.filename().string(); break; }
                s.status = f.filename().string() + ": " + err;
            }
            if (s.active) break;
        }
    }
    if (s.active) {
        s.status = "game pack '" + s.gameId + "' (" + std::to_string(s.pack.count()) + " files, " + where + ")";
        std::cout << "[Pack] " << s.status << std::endl;
    } else if (!s.status.empty()) {
        std::cerr << "[Pack] " << s.status << std::endl;
    }
}

// ---- std::ifstream that can read from the pack ----------------------------------------------------------------------------
class membuf : public std::streambuf {
public:
    explicit membuf(std::string data) : m_data(std::move(data)) { reset(); }
protected:
    pos_type seekoff(off_type off, std::ios_base::seekdir dir, std::ios_base::openmode) override {
        off_type base = dir == std::ios_base::beg ? 0 : dir == std::ios_base::cur ? static_cast<off_type>(gptr() - eback()) : static_cast<off_type>(m_data.size());
        const off_type to = base + off;
        if (to < 0 || to > static_cast<off_type>(m_data.size())) return pos_type(off_type(-1));
        setg(&m_data[0], &m_data[0] + to, &m_data[0] + m_data.size());
        return pos_type(to);
    }
    pos_type seekpos(pos_type pos, std::ios_base::openmode m) override { return seekoff(off_type(pos), std::ios_base::beg, m); }
private:
    void reset() { char* b = m_data.empty() ? &m_dummy : &m_data[0]; setg(b, b, b + m_data.size()); }
    std::string m_data;
    char m_dummy = 0;
};

class ifstream : public std::istream {
public:
    ifstream() : std::istream(nullptr) {}
    explicit ifstream(const sfs::path& p, std::ios_base::openmode mode = std::ios_base::in) : std::istream(nullptr) { open(p, mode); }
    explicit ifstream(const std::string& p, std::ios_base::openmode mode = std::ios_base::in) : std::istream(nullptr) { open(sfs::path(p), mode); }
    explicit ifstream(const char* p, std::ios_base::openmode mode = std::ios_base::in) : std::istream(nullptr) { open(sfs::path(p), mode); }
    ifstream(const ifstream&) = delete;
    ifstream& operator=(const ifstream&) = delete;
    ~ifstream() override { close(); }
    void open(const sfs::path& p, std::ios_base::openmode mode = std::ios_base::in) {
        close();
        std::string bytes;
        if (virtualFile(p, &bytes)) {
#if defined(_WIN32)
            if (!(mode & std::ios_base::binary)) {   // a text-mode read on Windows turns CRLF into LF: do the same for pack files
                std::string t; t.reserve(bytes.size());
                for (size_t i = 0; i < bytes.size(); ++i) if (!(bytes[i] == '\r' && i + 1 < bytes.size() && bytes[i + 1] == '\n')) t += bytes[i];
                bytes.swap(t);
            }
#endif
            m_mem.reset(new membuf(std::move(bytes)));
            init(m_mem.get()); clear(); m_open = true;
            if (mode & std::ios_base::ate) seekg(0, std::ios_base::end);
            return;
        }
        if (lockedPath(p)) { init(nullptr); setstate(std::ios_base::failbit); return; }
        m_file.reset(new std::filebuf());
        if (!m_file->open(p, mode | std::ios_base::in)) { m_file.reset(); init(nullptr); setstate(std::ios_base::failbit); return; }
        init(m_file.get()); clear(); m_open = true;
    }
    bool is_open() const { return m_open; }
    void close() { m_mem.reset(); if (m_file) m_file->close(); m_file.reset(); m_open = false; init(nullptr); }
    std::streambuf* rdbuf() const { return m_mem ? static_cast<std::streambuf*>(m_mem.get()) : static_cast<std::streambuf*>(m_file.get()); }
private:
    std::unique_ptr<membuf> m_mem;
    std::unique_ptr<std::filebuf> m_file;
    bool m_open = false;
};

}  // namespace bsvfs

// ---- std::filesystem that also sees the pack ---------------------------------------------------------------------------------
namespace vfsfs {

using std::filesystem::path;
using std::filesystem::file_status;
using std::filesystem::file_type;
using std::filesystem::perms;
using std::filesystem::perm_options;
using std::filesystem::copy_options;
using std::filesystem::directory_options;
using std::filesystem::file_time_type;
using std::filesystem::filesystem_error;
using std::filesystem::space_info;
using std::filesystem::u8path;
using std::filesystem::absolute;
using std::filesystem::canonical;
using std::filesystem::weakly_canonical;
using std::filesystem::relative;
using std::filesystem::proximate;
using std::filesystem::current_path;
using std::filesystem::temp_directory_path;
using std::filesystem::create_directories;
using std::filesystem::create_directory;
using std::filesystem::remove;
using std::filesystem::remove_all;
using std::filesystem::rename;
using std::filesystem::copy;
using std::filesystem::copy_file;
using std::filesystem::permissions;
using std::filesystem::read_symlink;
using std::filesystem::is_symlink;
using std::filesystem::equivalent;
using std::filesystem::is_empty;
using std::filesystem::status;
using std::filesystem::symlink_status;
using std::filesystem::space;
using std::filesystem::resize_file;
inline bool exists(file_status s) noexcept { return std::filesystem::exists(s); }     // (the path overloads are below)
inline bool is_directory(file_status s) noexcept { return std::filesystem::is_directory(s); }
inline bool is_regular_file(file_status s) noexcept { return std::filesystem::is_regular_file(s); }

inline bool exists(const path& p) { return bsvfs::virtualFile(p) || bsvfs::virtualDir(p) || (!bsvfs::lockedPath(p) && std::filesystem::exists(p)); }
inline bool exists(const path& p, std::error_code& ec) noexcept {
    ec.clear();
    try { if (bsvfs::virtualFile(p) || bsvfs::virtualDir(p)) return true; } catch (...) {}
    if (bsvfs::lockedPath(p)) return false;
    return std::filesystem::exists(p, ec);
}
inline bool is_directory(const path& p) { return bsvfs::virtualDir(p) || (!bsvfs::lockedPath(p) && std::filesystem::is_directory(p)); }
inline bool is_directory(const path& p, std::error_code& ec) noexcept {
    ec.clear();
    try { if (bsvfs::virtualDir(p)) return true; } catch (...) {}
    if (bsvfs::lockedPath(p)) return false;
    return std::filesystem::is_directory(p, ec);
}
inline bool is_regular_file(const path& p) { return bsvfs::virtualFile(p) || (!bsvfs::lockedPath(p) && std::filesystem::is_regular_file(p)); }
inline bool is_regular_file(const path& p, std::error_code& ec) noexcept {
    ec.clear();
    try { if (bsvfs::virtualFile(p)) return true; } catch (...) {}
    if (bsvfs::lockedPath(p)) return false;
    return std::filesystem::is_regular_file(p, ec);
}
inline std::uintmax_t file_size(const path& p, std::error_code& ec) noexcept {
    ec.clear();
    try {
        std::string bytes;
        if (bsvfs::virtualFile(p, &bytes)) return bytes.size();
    } catch (...) {}
    if (bsvfs::lockedPath(p)) { ec = std::make_error_code(std::errc::no_such_file_or_directory); return static_cast<std::uintmax_t>(-1); }
    return std::filesystem::file_size(p, ec);
}
inline std::uintmax_t file_size(const path& p) {
    std::error_code ec; const auto n = vfsfs::file_size(p, ec);
    if (ec) throw std::filesystem::filesystem_error("file_size", p, ec);
    return n;
}
inline file_time_type last_write_time(const path& p, std::error_code& ec) noexcept {
    ec.clear();
    if (bsvfs::virtualFile(p) || bsvfs::virtualDir(p)) return file_time_type::clock::now();
    if (bsvfs::lockedPath(p)) { ec = std::make_error_code(std::errc::no_such_file_or_directory); return file_time_type::min(); }
    return std::filesystem::last_write_time(p, ec);
}
inline file_time_type last_write_time(const path& p) {
    std::error_code ec; const auto t = vfsfs::last_write_time(p, ec);
    if (ec) throw std::filesystem::filesystem_error("last_write_time", p, ec);
    return t;
}

class directory_entry {
public:
    directory_entry() = default;
    explicit directory_entry(const std::filesystem::path& p) : m_path(p) { m_disk = std::filesystem::directory_entry(p); m_hasDisk = true; }
    directory_entry(const std::filesystem::directory_entry& d) : m_path(d.path()), m_disk(d), m_hasDisk(true) {}
    static directory_entry makeVirtual(const std::filesystem::path& p, bool dir) { directory_entry e; e.m_path = p; e.m_virtualDir = dir; e.m_virtual = true; return e; }
    const std::filesystem::path& path() const noexcept { return m_path; }
    operator const std::filesystem::path&() const noexcept { return m_path; }
    bool is_directory() const { return m_virtual ? m_virtualDir : (m_hasDisk && m_disk.is_directory()); }
    bool is_directory(std::error_code& ec) const noexcept { ec.clear(); return m_virtual ? m_virtualDir : (m_hasDisk && m_disk.is_directory(ec)); }
    bool is_regular_file() const { return m_virtual ? !m_virtualDir : (m_hasDisk && m_disk.is_regular_file()); }
    bool is_regular_file(std::error_code& ec) const noexcept { ec.clear(); return m_virtual ? !m_virtualDir : (m_hasDisk && m_disk.is_regular_file(ec)); }
    bool is_symlink(std::error_code& ec) const noexcept { ec.clear(); return !m_virtual && m_hasDisk && m_disk.is_symlink(ec); }
    bool is_symlink() const { return !m_virtual && m_hasDisk && m_disk.is_symlink(); }
    bool exists() const { return m_virtual || (m_hasDisk && m_disk.exists()); }
    bool exists(std::error_code& ec) const noexcept { ec.clear(); return m_virtual || (m_hasDisk && m_disk.exists(ec)); }
    std::uintmax_t file_size() const { return vfsfs::file_size(m_path); }
    std::uintmax_t file_size(std::error_code& ec) const noexcept { return vfsfs::file_size(m_path, ec); }
    file_time_type last_write_time() const { return vfsfs::last_write_time(m_path); }
    file_time_type last_write_time(std::error_code& ec) const noexcept { return vfsfs::last_write_time(m_path, ec); }
    bool operator==(const directory_entry& o) const { return m_path == o.m_path; }
    bool operator!=(const directory_entry& o) const { return m_path != o.m_path; }
private:
    std::filesystem::path m_path;
    std::filesystem::directory_entry m_disk;
    bool m_hasDisk = false, m_virtual = false, m_virtualDir = false;
};

// The entries of one directory: the disk's, plus the pack's / memory layer's. Inside the packed game's folder only the pack's.
inline std::vector<directory_entry> listDir(const std::filesystem::path& dir, std::error_code& ec) {
    ec.clear();
    std::vector<directory_entry> out;
    std::set<std::string> names;
    const auto virt = bsvfs::virtualList(dir);
    for (const auto& [name, isDir] : virt) { out.push_back(directory_entry::makeVirtual(dir / name, isDir)); names.insert(name); }
    if (bsvfs::lockedPath(dir)) {
        if (virt.empty() && !bsvfs::virtualDir(dir)) ec = std::make_error_code(std::errc::no_such_file_or_directory);
        return out;
    }
    std::error_code dec;
    bool any = false;
    for (std::filesystem::directory_iterator it(dir, dec); !dec && it != std::filesystem::directory_iterator(); it.increment(dec)) {
        any = true;
        if (names.count(it->path().filename().string())) continue;   // the pack's entry wins
        out.emplace_back(*it);
    }
    if (dec && virt.empty()) ec = dec;
    (void)any;
    return out;
}

class directory_iterator {
public:
    directory_iterator() noexcept = default;
    explicit directory_iterator(const std::filesystem::path& p) { open(p, true); }
    directory_iterator(const std::filesystem::path& p, directory_options) { open(p, true); }
    directory_iterator(const std::filesystem::path& p, std::error_code& ec) noexcept { ec = open(p, false); }
    directory_iterator(const std::filesystem::path& p, directory_options, std::error_code& ec) noexcept { ec = open(p, false); }
    const directory_entry& operator*() const { return (*m_list)[m_i]; }
    const directory_entry* operator->() const { return &(*m_list)[m_i]; }
    directory_iterator& operator++() { ++m_i; if (!m_list || m_i >= m_list->size()) { m_list.reset(); m_i = 0; } return *this; }
    directory_iterator& increment(std::error_code& ec) noexcept { ec.clear(); return ++*this; }
    bool operator==(const directory_iterator& o) const noexcept { return m_list == o.m_list && (m_list == nullptr || m_i == o.m_i); }
    bool operator!=(const directory_iterator& o) const noexcept { return !(*this == o); }
    friend directory_iterator begin(directory_iterator it) noexcept { return it; }
    friend directory_iterator end(const directory_iterator&) noexcept { return directory_iterator(); }
private:
    std::error_code open(const std::filesystem::path& p, bool throwing) {
        std::error_code ec;
        auto list = std::make_shared<std::vector<directory_entry>>(listDir(p, ec));
        if (ec) { if (throwing) throw std::filesystem::filesystem_error("directory_iterator", p, ec); return ec; }
        if (!list->empty()) m_list = std::move(list);
        return ec;
    }
    std::shared_ptr<std::vector<directory_entry>> m_list;
    size_t m_i = 0;
};

class recursive_directory_iterator {
public:
    recursive_directory_iterator() noexcept = default;
    explicit recursive_directory_iterator(const std::filesystem::path& p) { open(p, directory_options::none, true); }
    recursive_directory_iterator(const std::filesystem::path& p, directory_options o) { open(p, o, true); }
    recursive_directory_iterator(const std::filesystem::path& p, std::error_code& ec) noexcept { ec = open(p, directory_options::none, false); }
    recursive_directory_iterator(const std::filesystem::path& p, directory_options o, std::error_code& ec) noexcept { ec = open(p, o, false); }
    const directory_entry& operator*() const { return (*m_stack.back().list)[m_stack.back().i]; }
    const directory_entry* operator->() const { return &**this; }
    recursive_directory_iterator& operator++() { advance(); return *this; }
    recursive_directory_iterator& increment(std::error_code& ec) noexcept { ec.clear(); advance(); return *this; }
    int depth() const { return static_cast<int>(m_stack.size()) - 1; }
    void disable_recursion_pending() noexcept { m_noRecurse = true; }
    bool recursion_pending() const noexcept { return !m_noRecurse; }
    void pop() { if (!m_stack.empty()) { m_stack.pop_back(); if (!m_stack.empty()) next(); } m_noRecurse = false; }
    bool operator==(const recursive_directory_iterator& o) const noexcept {
        if (m_stack.empty() || o.m_stack.empty()) return m_stack.empty() && o.m_stack.empty();
        return m_stack.size() == o.m_stack.size() && m_stack.back().i == o.m_stack.back().i && m_stack.back().list == o.m_stack.back().list;
    }
    bool operator!=(const recursive_directory_iterator& o) const noexcept { return !(*this == o); }
    friend recursive_directory_iterator begin(recursive_directory_iterator it) noexcept { return it; }
    friend recursive_directory_iterator end(const recursive_directory_iterator&) noexcept { return recursive_directory_iterator(); }
private:
    struct Level { std::shared_ptr<std::vector<directory_entry>> list; size_t i = 0; };
    std::error_code open(const std::filesystem::path& p, directory_options o, bool throwing) {
        m_opt = o;
        std::error_code ec;
        auto list = std::make_shared<std::vector<directory_entry>>(listDir(p, ec));
        if (ec) { if (throwing) throw std::filesystem::filesystem_error("recursive_directory_iterator", p, ec); return ec; }
        if (!list->empty()) m_stack.push_back({ std::move(list), 0 });
        return ec;
    }
    void next() {   // step to the next entry at this level, climbing out of finished directories
        while (!m_stack.empty()) {
            ++m_stack.back().i;
            if (m_stack.back().i < m_stack.back().list->size()) return;
            m_stack.pop_back();
        }
    }
    void advance() {
        if (m_stack.empty()) return;
        const directory_entry& cur = **this;
        const bool follow = (m_opt & directory_options::follow_directory_symlink) != directory_options::none;
        if (!m_noRecurse && cur.is_directory() && (follow || !cur.is_symlink())) {
            std::error_code ec;
            auto list = std::make_shared<std::vector<directory_entry>>(listDir(cur.path(), ec));
            if (!ec && !list->empty()) { m_stack.push_back({ std::move(list), 0 }); m_noRecurse = false; return; }
        }
        m_noRecurse = false;
        next();
    }
    std::vector<Level> m_stack;
    directory_options m_opt = directory_options::none;
    bool m_noRecurse = false;
};

}  // namespace vfsfs
