// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A game pack: one file holding a whole game folder, every file encrypted on its own (XChaCha20-Poly1305 from libsodium), with
// the list of names encrypted too. Used to ship a game (Craft & Ruin) as a single file beside the engine's exe, or fused onto
// the end of the exe, while the engine itself stays open source: this code holds no key. The key comes from the private build
// (see Vfs.h and tools/bspack).
//
//   Layout (offsets are from the start of the pack, so a pack can sit after other data, e.g. at the end of an .exe):
//     "BSPAK001" | u32 version | u32 0
//     file blobs  (ciphertext + 16 byte tag, back to back; the file's path is the authenticated "additional data", so a blob
//                  can't be swapped for another file's)
//     index blob  (encrypted: game id, then for each file: path, offset, cipher size, plain size, nonce)
//     footer, 48 bytes: "BSPAKEND" | u64 index offset | u64 index cipher size | 24 byte index nonce
//
//   gamepack::Writer w; w.add("games/craft_and_ruin/game.conf", bytes); w.write("out.bspak", key, "craft_and_ruin", err);
//   gamepack::Reader r; r.open("out.bspak", 0, 0, key, err); r.read("games/craft_and_ruin/game.conf", out);
//
// Wrong key, a changed byte anywhere, or a cut-off file: open() / read() fail (nothing is returned that doesn't verify).
// Not a copy protection against someone with the exe AND the key: it keeps the files from being browsed or copied.

#include <sodium.h>
#include <array>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <vector>

namespace gamepack {

using Key = std::array<uint8_t, 32>;
constexpr uint32_t kVersion = 1;
constexpr uint64_t kMaxFile = 512ull * 1024 * 1024;
constexpr size_t kFooter = 48;

inline bool initCrypto() { static const bool ok = sodium_init() >= 0; return ok; }

// "games/x/../y//z" -> "games/y/z" (forward slashes, no leading ./ or /, no ..); "" if it climbs out
inline std::string normalize(std::string p) {
    for (auto& c : p) if (c == '\\') c = '/';
    std::vector<std::string> parts; size_t i = 0;
    while (i <= p.size()) {
        size_t j = p.find('/', i); if (j == std::string::npos) j = p.size();
        const std::string part = p.substr(i, j - i);
        if (part == "..") { if (parts.empty()) return ""; parts.pop_back(); }
        else if (!part.empty() && part != ".") parts.push_back(part);
        i = j + 1;
    }
    std::string out;
    for (size_t k = 0; k < parts.size(); ++k) { if (k) out += '/'; out += parts[k]; }
    return out;
}

struct Entry {
    std::string path;
    uint64_t offset = 0, cipherSize = 0, size = 0;
    std::array<uint8_t, crypto_aead_xchacha20poly1305_ietf_NPUBBYTES> nonce{};
};

namespace detail {
inline void put32(std::string& s, uint32_t v) { for (int i = 0; i < 4; ++i) s += static_cast<char>((v >> (8 * i)) & 255); }
inline void put64(std::string& s, uint64_t v) { for (int i = 0; i < 8; ++i) s += static_cast<char>((v >> (8 * i)) & 255); }
inline uint64_t get(const uint8_t* p, int n) { uint64_t v = 0; for (int i = 0; i < n; ++i) v |= static_cast<uint64_t>(p[i]) << (8 * i); return v; }
inline bool encrypt(const Key& key, const std::string& ad, const std::string& plain, uint8_t* nonce, std::string& out) {
    randombytes_buf(nonce, crypto_aead_xchacha20poly1305_ietf_NPUBBYTES);
    out.assign(plain.size() + crypto_aead_xchacha20poly1305_ietf_ABYTES, '\0');
    unsigned long long n = 0;
    crypto_aead_xchacha20poly1305_ietf_encrypt(reinterpret_cast<unsigned char*>(&out[0]), &n,
        reinterpret_cast<const unsigned char*>(plain.data()), plain.size(),
        reinterpret_cast<const unsigned char*>(ad.data()), ad.size(), nullptr, nonce, key.data());
    out.resize(static_cast<size_t>(n));
    return true;
}
inline bool decrypt(const Key& key, const std::string& ad, const std::string& cipher, const uint8_t* nonce, std::string& out) {
    if (cipher.size() < crypto_aead_xchacha20poly1305_ietf_ABYTES) return false;
    out.assign(cipher.size() - crypto_aead_xchacha20poly1305_ietf_ABYTES, '\0');
    unsigned long long n = 0;
    if (crypto_aead_xchacha20poly1305_ietf_decrypt(reinterpret_cast<unsigned char*>(&out[0]), &n, nullptr,
            reinterpret_cast<const unsigned char*>(cipher.data()), cipher.size(),
            reinterpret_cast<const unsigned char*>(ad.data()), ad.size(), nonce, key.data()) != 0) { out.clear(); return false; }
    out.resize(static_cast<size_t>(n));
    return true;
}
}  // namespace detail

class Writer {
public:
    // Adds (or replaces) a file. `path` is the path the engine will ask for ("games/craft_and_ruin/mods/x/init.lua").
    bool add(const std::string& path, std::string bytes) {
        const std::string p = normalize(path);
        if (p.empty() || bytes.size() > kMaxFile) return false;
        m_files[p] = std::move(bytes);
        return true;
    }
    size_t count() const { return m_files.size(); }
    bool write(const std::string& file, const Key& key, const std::string& gameId, std::string& err) const {
        if (!initCrypto()) { err = "libsodium did not start"; return false; }
        std::ofstream out(file, std::ios::binary | std::ios::trunc);
        if (!out) { err = "cannot write " + file; return false; }
        std::string head = "BSPAK001"; detail::put32(head, kVersion); detail::put32(head, 0);
        out.write(head.data(), static_cast<std::streamsize>(head.size()));
        uint64_t pos = head.size();
        std::string index;
        detail::put32(index, 0);   // (room for later fields)
        detail::put32(index, static_cast<uint32_t>(gameId.size())); index += gameId;
        detail::put32(index, static_cast<uint32_t>(m_files.size()));
        for (const auto& [path, bytes] : m_files) {
            uint8_t nonce[crypto_aead_xchacha20poly1305_ietf_NPUBBYTES];
            std::string cipher;
            detail::encrypt(key, path, bytes, nonce, cipher);
            out.write(cipher.data(), static_cast<std::streamsize>(cipher.size()));
            detail::put32(index, static_cast<uint32_t>(path.size())); index += path;
            detail::put64(index, pos); detail::put64(index, cipher.size()); detail::put64(index, bytes.size());
            index.append(reinterpret_cast<const char*>(nonce), sizeof nonce);
            pos += cipher.size();
        }
        uint8_t inonce[crypto_aead_xchacha20poly1305_ietf_NPUBBYTES];
        std::string icipher;
        detail::encrypt(key, "index", index, inonce, icipher);
        out.write(icipher.data(), static_cast<std::streamsize>(icipher.size()));
        std::string foot = "BSPAKEND";
        detail::put64(foot, pos); detail::put64(foot, icipher.size());
        foot.append(reinterpret_cast<const char*>(inonce), sizeof inonce);
        out.write(foot.data(), static_cast<std::streamsize>(foot.size()));
        out.flush();
        if (!out) { err = "write failed (disk full?)"; return false; }
        return true;
    }
private:
    std::map<std::string, std::string> m_files;
};

class Reader {
public:
    // Opens the pack that starts at `offset` in `file` and is `length` bytes long (0 = to the end of the file).
    bool open(const std::string& file, uint64_t offset, uint64_t length, const Key& key, std::string& err) {
        if (!initCrypto()) { err = "libsodium did not start"; return false; }
        std::lock_guard<std::mutex> lock(m_mutex);
        m_in.close(); m_in.clear(); m_entries.clear(); m_dirs.clear();
        m_in.open(file, std::ios::binary);
        if (!m_in) { err = "cannot open " + file; return false; }
        m_in.seekg(0, std::ios::end);
        const uint64_t fileSize = static_cast<uint64_t>(m_in.tellg());
        if (offset > fileSize) { err = "bad offset"; return false; }
        if (length == 0) length = fileSize - offset;
        if (length < 16 + kFooter || offset + length > fileSize) { err = "not a game pack (too short)"; return false; }
        std::string head(16, '\0');
        m_in.seekg(static_cast<std::streamoff>(offset)); m_in.read(&head[0], 16);
        if (head.compare(0, 8, "BSPAK001") != 0) { err = "not a game pack"; return false; }
        if (detail::get(reinterpret_cast<const uint8_t*>(head.data()) + 8, 4) != kVersion) { err = "a newer game pack format"; return false; }
        std::string foot(kFooter, '\0');
        m_in.seekg(static_cast<std::streamoff>(offset + length - kFooter)); m_in.read(&foot[0], kFooter);
        if (foot.compare(0, 8, "BSPAKEND") != 0) { err = "the game pack is cut short"; return false; }
        const uint8_t* f = reinterpret_cast<const uint8_t*>(foot.data());
        const uint64_t iOff = detail::get(f + 8, 8), iSize = detail::get(f + 16, 8);
        if (iOff < 16 || iOff + iSize + kFooter != length || iSize > (1ull << 31)) { err = "the game pack index is damaged"; return false; }
        std::string icipher(static_cast<size_t>(iSize), '\0');
        m_in.seekg(static_cast<std::streamoff>(offset + iOff)); m_in.read(&icipher[0], static_cast<std::streamsize>(iSize));
        if (!m_in) { err = "cannot read the game pack"; return false; }
        std::string index;
        if (!detail::decrypt(key, "index", icipher, f + 24, index)) { err = "wrong key or damaged game pack"; return false; }
        const uint8_t* p = reinterpret_cast<const uint8_t*>(index.data());
        size_t at = 0; const size_t end = index.size();
        auto need = [&](size_t n) { return at + n <= end; };
        if (!need(8)) { err = "the game pack index is damaged"; return false; }
        at += 4; const uint32_t idLen = static_cast<uint32_t>(detail::get(p + at, 4)); at += 4;
        if (!need(idLen + 4)) { err = "the game pack index is damaged"; return false; }
        m_gameId.assign(index, at, idLen); at += idLen;
        const uint32_t count = static_cast<uint32_t>(detail::get(p + at, 4)); at += 4;
        for (uint32_t i = 0; i < count; ++i) {
            if (!need(4)) { err = "the game pack index is damaged"; m_entries.clear(); return false; }
            const uint32_t pl = static_cast<uint32_t>(detail::get(p + at, 4)); at += 4;
            if (!need(pl + 24 + crypto_aead_xchacha20poly1305_ietf_NPUBBYTES)) { err = "the game pack index is damaged"; m_entries.clear(); return false; }
            Entry e; e.path.assign(index, at, pl); at += pl;
            e.offset = detail::get(p + at, 8); at += 8; e.cipherSize = detail::get(p + at, 8); at += 8; e.size = detail::get(p + at, 8); at += 8;
            std::memcpy(e.nonce.data(), p + at, e.nonce.size()); at += e.nonce.size();
            if (e.offset < 16 || e.offset + e.cipherSize > iOff || e.size > kMaxFile || e.path != normalize(e.path) || e.path.empty()) {
                err = "the game pack index is damaged"; m_entries.clear(); return false;
            }
            addDirs(e.path);
            m_entries[e.path] = std::move(e);
        }
        m_file = file; m_base = offset; m_key = key; m_open = true;
        return true;
    }
    bool isOpen() const { return m_open; }
    const std::string& gameId() const { return m_gameId; }
    size_t count() const { return m_entries.size(); }
    bool has(const std::string& path) const { return m_entries.count(normalize(path)) != 0; }
    bool isDir(const std::string& path) const { const std::string p = normalize(path); return p.empty() || m_dirs.count(p) != 0; }
    // The size of the file once read (no decrypting)
    bool size(const std::string& path, uint64_t& out) const {
        auto it = m_entries.find(normalize(path)); if (it == m_entries.end()) return false; out = it->second.size; return true;
    }
    // The names directly inside a directory ("" = the top): { name, isDirectory }
    std::vector<std::pair<std::string, bool>> list(const std::string& dir) const {
        std::vector<std::pair<std::string, bool>> out;
        const std::string d = normalize(dir), prefix = d.empty() ? "" : d + "/";
        std::set<std::string> seen;
        for (auto it = m_entries.lower_bound(prefix); it != m_entries.end() && it->first.compare(0, prefix.size(), prefix) == 0; ++it) {
            const std::string rest = it->first.substr(prefix.size());
            const size_t slash = rest.find('/');
            const std::string name = slash == std::string::npos ? rest : rest.substr(0, slash);
            if (seen.insert(name).second) out.push_back({ name, slash != std::string::npos });
        }
        return out;
    }
    std::vector<std::string> paths() const { std::vector<std::string> v; for (const auto& [k, e] : m_entries) v.push_back(k); return v; }
    // Reads and verifies one file. False if it isn't there or doesn't verify.
    bool read(const std::string& path, std::string& out) const {
        auto it = m_entries.find(normalize(path));
        if (it == m_entries.end()) return false;
        const Entry& e = it->second;
        std::string cipher(static_cast<size_t>(e.cipherSize), '\0');
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            if (!m_open) return false;
            m_in.clear();
            m_in.seekg(static_cast<std::streamoff>(m_base + e.offset));
            m_in.read(&cipher[0], static_cast<std::streamsize>(e.cipherSize));
            if (!m_in) { m_in.clear(); return false; }
        }
        if (!detail::decrypt(m_key, e.path, cipher, e.nonce.data(), out)) return false;
        return out.size() == e.size;
    }
private:
    void addDirs(const std::string& path) {
        for (size_t i = path.find('/'); i != std::string::npos; i = path.find('/', i + 1)) m_dirs.insert(path.substr(0, i));
    }
    mutable std::mutex m_mutex;
    mutable std::ifstream m_in;
    std::string m_file, m_gameId;
    uint64_t m_base = 0;
    Key m_key{};
    bool m_open = false;
    std::map<std::string, Entry> m_entries;
    std::set<std::string> m_dirs;
};

}  // namespace gamepack
