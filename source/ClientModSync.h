// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Client mods a server provides. Put mods in the dedicated server's clientmods/ folder (the same layout as a
// player's own clientmods/: one folder per mod, with an init.lua) and every player who joins gets them for that
// session, with nothing to install. They run in the same sandbox as the player's own client mods, under the
// same rules the server sets for client mods (ClientModRules.h).
//
// How it travels: over the ordinary mod message channel (text), so there is no new network message.
//   player -> server   clientmods:hello          (once, when the player has joined)
//   server -> player   clientmods:manifest       "v1", then "f|<index>|<size>|<sha256>|<mod>/<path>" lines
//   player -> server   clientmods:get            "<index>,<index>,..." the files the player doesn't have
//   server -> player   clientmods:file           "<index>|<offset>|<total>|<base64 of up to 12 KB>"
// The player keeps what it downloaded in clientmods/_server/<server>/ and only fetches files that changed
// (compared by SHA-256). Every file is checked on both sides: allowed file types, plain relative paths, size
// limits and the hash. What the server offers is asked about first (see main.cpp: .servermods yes / no, and the
// setting server_client_mods = ask | always | never).

#include "Sha256.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace cmsync {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

constexpr size_t kMaxFiles      = 200;                    // the manifest has to fit in one message
constexpr size_t kMaxFileBytes  = 2u * 1024 * 1024;
constexpr size_t kMaxTotalBytes = 16u * 1024 * 1024;
constexpr size_t kChunkBytes    = 12 * 1024;              // raw bytes per file message (16 KB as base64)

inline double nowSeconds() {
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}

// ---- base64 ----
inline std::string b64encode(const std::string& in) {
    static const char* T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve((in.size() + 2) / 3 * 4);
    size_t i = 0;
    for (; i + 2 < in.size(); i += 3) {
        const uint32_t v = (uint8_t(in[i]) << 16) | (uint8_t(in[i + 1]) << 8) | uint8_t(in[i + 2]);
        out += T[v >> 18]; out += T[(v >> 12) & 63]; out += T[(v >> 6) & 63]; out += T[v & 63];
    }
    if (i + 1 == in.size()) {
        const uint32_t v = uint8_t(in[i]) << 16;
        out += T[v >> 18]; out += T[(v >> 12) & 63]; out += "==";
    } else if (i + 2 == in.size()) {
        const uint32_t v = (uint8_t(in[i]) << 16) | (uint8_t(in[i + 1]) << 8);
        out += T[v >> 18]; out += T[(v >> 12) & 63]; out += T[(v >> 6) & 63]; out += '=';
    }
    return out;
}
inline bool b64decode(const std::string& in, std::string& out) {
    out.clear();
    if (in.size() % 4 != 0) return false;
    auto val = [](char c) -> int {
        if (c >= 'A' && c <= 'Z') return c - 'A';
        if (c >= 'a' && c <= 'z') return c - 'a' + 26;
        if (c >= '0' && c <= '9') return c - '0' + 52;
        if (c == '+') return 62;
        if (c == '/') return 63;
        return -1;
    };
    for (size_t i = 0; i < in.size(); i += 4) {
        const int a = val(in[i]), b = val(in[i + 1]);
        const int c = in[i + 2] == '=' ? 0 : val(in[i + 2]);
        const int d = in[i + 3] == '=' ? 0 : val(in[i + 3]);
        if (a < 0 || b < 0 || c < 0 || d < 0) return false;
        const uint32_t v = (a << 18) | (b << 12) | (c << 6) | d;
        out += char(v >> 16);
        if (in[i + 2] != '=') out += char((v >> 8) & 255);
        if (in[i + 3] != '=') out += char(v & 255);
    }
    return true;
}

// ---- what is allowed ----
// "<mod>/<file>" (or deeper): letters, digits, _ - . and /, no "..", no hidden or "_" mod folders
inline bool okPath(const std::string& p) {
    if (p.empty() || p.size() > 120 || p.front() == '/' || p.back() == '/') return false;
    for (char c : p) {
        const bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' || c == '/';
        if (!ok) return false;
    }
    if (p.find("..") != std::string::npos || p.find("//") != std::string::npos) return false;
    if (p.find('/') == std::string::npos) return false;                       // needs a mod folder
    size_t start = 0;
    while (start <= p.size()) {
        size_t e = p.find('/', start);
        if (e == std::string::npos) e = p.size();
        if (e == start) return false;
        if (p[start] == '.' || (start == 0 && p[0] == '_')) return false;     // hidden parts, "_server" style folders
        start = e + 1;
    }
    return true;
}
inline bool okExtension(const std::string& p) {
    const size_t dot = p.rfind('.');
    if (dot == std::string::npos) return false;
    std::string e = p.substr(dot + 1);
    std::transform(e.begin(), e.end(), e.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    static const std::set<std::string> ok = { "lua", "json", "txt", "conf", "png", "ogg", "wav" };
    return ok.count(e) != 0;
}
inline std::string modOf(const std::string& path) { return path.substr(0, path.find('/')); }
inline bool isHex64(const std::string& h) {
    if (h.size() != 64) return false;
    for (char c : h) if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
    return true;
}
inline std::vector<std::string> splitBar(const std::string& s, size_t maxParts) {
    std::vector<std::string> out;
    size_t start = 0;
    while (out.size() + 1 < maxParts) {
        const size_t e = s.find('|', start);
        if (e == std::string::npos) break;
        out.push_back(s.substr(start, e - start));
        start = e + 1;
    }
    out.push_back(s.substr(start));
    return out;
}
inline bool readFile(const fs::path& p, std::string& out) {
    bsvfs::ifstream in(p, std::ios::binary);
    if (!in) return false;
    std::ostringstream ss;
    ss << in.rdbuf();
    out = ss.str();
    return true;
}

// =====================================================================================================
// The server's side
// =====================================================================================================
class Server {
public:
    std::string folder = "clientmods";
    bool enabled = false;                       // set for the dedicated server only

    struct File { std::string path; uint64_t size = 0; std::string hash; fs::path full; };
    using Send = std::function<bool(const std::string& channel, const std::string& text)>;

    // true when `channel` was one of ours (the caller then keeps it away from the server's mods)
    bool handle(const std::string& player, const std::string& channel, const std::string& data, const Send& send) {
        if (channel.rfind("clientmods:", 0) != 0) return false;
        if (!enabled) return true;
        if (channel == "clientmods:hello") {
            rescan();
            send("clientmods:manifest", m_manifest);
        } else if (channel == "clientmods:get") {
            const double t = nowSeconds();
            double& last = m_lastGet[player];
            if (t - last < 1.0) return true;     // (once a second is plenty: it asks for everything it needs at once)
            last = t;
            rescan();
            size_t start = 0, count = 0;
            while (start < data.size() && count < kMaxFiles) {
                size_t e = data.find(',', start);
                if (e == std::string::npos) e = data.size();
                const std::string num = data.substr(start, e - start);
                start = e + 1;
                if (num.empty() || num.size() > 6 || num.find_first_not_of("0123456789") != std::string::npos) continue;
                const size_t idx = std::stoul(num);
                if (idx >= m_files.size()) continue;
                ++count;
                sendFile(idx, send);
            }
        }
        return true;
    }
    // names of the mods on offer (for logs)
    std::vector<std::string> mods() { rescan(); std::set<std::string> s; for (auto& f : m_files) s.insert(modOf(f.path)); return { s.begin(), s.end() }; }

private:
    std::vector<File> m_files;
    std::string m_manifest = "v1\n";
    double m_scanned = -1e9;
    std::map<std::string, double> m_lastGet;

    void rescan() {
        const double t = nowSeconds();
        if (t - m_scanned < 20.0) return;          // (edit the folder while the server runs: players get it within 20 seconds)
        m_scanned = t;
        m_files.clear();
        std::error_code ec;
        uint64_t total = 0;
        if (fs::is_directory(folder, ec)) {
            std::vector<fs::path> mods;
            for (const auto& e : fs::directory_iterator(folder, ec)) {
                if (!e.is_directory(ec)) continue;
                const std::string n = e.path().filename().string();
                if (n.empty() || n[0] == '_' || n[0] == '.') continue;
                if (!fs::exists(e.path() / "init.lua", ec)) continue;
                mods.push_back(e.path());
            }
            std::sort(mods.begin(), mods.end());
            for (const auto& dir : mods) {
                std::vector<fs::path> files;
                for (const auto& f : fs::recursive_directory_iterator(dir, ec)) if (f.is_regular_file(ec)) files.push_back(f.path());
                std::sort(files.begin(), files.end());
                for (const auto& full : files) {
                    if (m_files.size() >= kMaxFiles) break;
                    std::string rel = dir.filename().string() + "/" + fs::relative(full, dir, ec).generic_string();
                    if (!okPath(rel) || !okExtension(rel)) continue;
                    const uint64_t size = fs::file_size(full, ec);
                    if (ec || size > kMaxFileBytes || total + size > kMaxTotalBytes) continue;
                    std::string bytes;
                    if (!readFile(full, bytes)) continue;
                    File f;
                    f.path = rel; f.size = bytes.size(); f.hash = sha256Hex(bytes); f.full = full;
                    total += f.size;
                    m_files.push_back(std::move(f));
                }
            }
        }
        m_manifest = "v1\n";
        for (size_t i = 0; i < m_files.size(); ++i)
            m_manifest += "f|" + std::to_string(i) + "|" + std::to_string(m_files[i].size) + "|" + m_files[i].hash + "|" + m_files[i].path + "\n";
    }

    void sendFile(size_t idx, const Send& send) {
        const File& f = m_files[idx];
        std::string bytes;
        if (!readFile(f.full, bytes) || bytes.size() != f.size) return;     // changed since the scan: the player asks again
        size_t off = 0;
        do {
            const std::string part = bytes.substr(off, kChunkBytes);
            send("clientmods:file", std::to_string(idx) + "|" + std::to_string(off) + "|" + std::to_string(bytes.size()) + "|" + b64encode(part));
            off += kChunkBytes;
        } while (off < bytes.size());
    }
};

// =====================================================================================================
// The player's side
// =====================================================================================================
class Client {
public:
    std::string cacheRoot = "clientmods/_server";

    // To the server (set by main.cpp)
    std::function<bool(const std::string& channel, const std::string& text)> send;
    // What the server offers, once its list has arrived (the player decides; call accept() or decline())
    std::function<void(const std::vector<std::string>& mods, uint64_t totalBytes, uint64_t downloadBytes)> offer;
    // Everything is in place: the folder holding the server's mods (clientmods/_server/<server>)
    std::function<void(const std::string& folder)> ready;
    // A line for the player
    std::function<void(const std::string& text)> notify;

    enum class State { Idle, Asked, Offered, Downloading, Done };
    State state() const { return m_state; }

    // Joined a server (key: a file-name safe name for it)
    void begin(const std::string& serverKey) {
        end();
        m_dir = fs::path(cacheRoot) / serverKey;
        m_state = State::Asked;
        m_progress = nowSeconds();
        if (send) send("clientmods:hello", "");
    }
    // Left the server, or never joined one
    void end() {
        m_state = State::Idle;
        m_files.clear(); m_missing.clear(); m_partial.clear();
    }
    void accept() {
        if (m_state != State::Offered) return;
        m_state = State::Downloading;
        m_progress = nowSeconds();
        if (m_missing.empty()) { finish(); return; }
        std::string ids;
        for (size_t idx : m_missing) ids += (ids.empty() ? "" : ",") + std::to_string(idx);
        if (send) send("clientmods:get", ids);
    }
    void decline() { if (m_state == State::Offered) m_state = State::Idle; }

    // A message on a clientmods: channel
    void onMessage(const std::string& channel, const std::string& data) {
        if (channel == "clientmods:manifest" && m_state == State::Asked) onManifest(data);
        else if (channel == "clientmods:file" && m_state == State::Downloading) onFile(data);
    }
    // every frame: gives up when a download stalls
    void tick() {
        if (m_state == State::Downloading && nowSeconds() - m_progress > 45.0) {
            if (notify) notify("[Server mods] The download stalled, so this server's client mods are off.");
            end();
        }
    }

private:
    struct Entry { std::string path, hash; uint64_t size = 0; };
    State m_state = State::Idle;
    fs::path m_dir;
    std::vector<Entry> m_files;
    std::vector<size_t> m_missing;
    std::map<size_t, uint64_t> m_partial;       // file index -> bytes received so far
    double m_progress = 0;

    fs::path finalPath(const Entry& e) const { return m_dir / fs::path(e.path); }
    fs::path partPath(const Entry& e) const { return m_dir / fs::path(e.path + ".part"); }

    void onManifest(const std::string& text) {
        std::istringstream in(text);
        std::string line;
        std::getline(in, line);
        if (line != "v1") { m_state = State::Idle; return; }
        m_files.clear(); m_missing.clear(); m_partial.clear();
        uint64_t total = 0;
        std::set<std::string> mods;
        while (std::getline(in, line)) {
            if (line.empty()) continue;
            const auto p = splitBar(line, 5);
            if (p.size() != 5 || p[0] != "f") { m_files.clear(); m_state = State::Idle; return; }
            Entry e;
            if (p[1] != std::to_string(m_files.size())) { m_files.clear(); m_state = State::Idle; return; }
            if (p[2].empty() || p[2].size() > 9 || p[2].find_first_not_of("0123456789") != std::string::npos) { m_files.clear(); m_state = State::Idle; return; }
            e.size = std::stoull(p[2]); e.hash = p[3]; e.path = p[4];
            if (!isHex64(e.hash) || !okPath(e.path) || !okExtension(e.path) || e.size > kMaxFileBytes) { m_files.clear(); m_state = State::Idle; return; }
            total += e.size;
            if (total > kMaxTotalBytes || m_files.size() >= kMaxFiles) { m_files.clear(); m_state = State::Idle; return; }
            mods.insert(modOf(e.path));
            m_files.push_back(e);
        }
        if (m_files.empty()) { m_state = State::Idle; return; }
        uint64_t need = 0;
        for (size_t i = 0; i < m_files.size(); ++i) {
            std::string have;
            std::error_code ec;
            if (readFile(finalPath(m_files[i]), have) && have.size() == m_files[i].size && sha256Hex(have) == m_files[i].hash) continue;
            m_missing.push_back(i);
            need += m_files[i].size;
        }
        m_state = State::Offered;
        if (offer) offer({ mods.begin(), mods.end() }, total, need);
    }

    void onFile(const std::string& data) {
        const auto p = splitBar(data, 4);
        if (p.size() != 4) return;
        for (int i = 0; i < 3; ++i) if (p[i].empty() || p[i].size() > 9 || p[i].find_first_not_of("0123456789") != std::string::npos) return;
        const size_t idx = std::stoul(p[0]);
        const uint64_t off = std::stoull(p[1]), total = std::stoull(p[2]);
        if (idx >= m_files.size() || std::find(m_missing.begin(), m_missing.end(), idx) == m_missing.end()) return;
        const Entry& e = m_files[idx];
        if (total != e.size) return;
        uint64_t& got = m_partial[idx];
        if (off != got) return;                     // (messages arrive in order: anything else is not ours)
        std::string bytes;
        if (!b64decode(p[3], bytes) || got + bytes.size() > e.size) return;
        std::error_code ec;
        fs::create_directories(partPath(e).parent_path(), ec);
        {
            std::ofstream out(partPath(e), std::ios::binary | (off == 0 ? std::ios::trunc : std::ios::app));
            if (!out) return;
            out.write(bytes.data(), std::streamsize(bytes.size()));
        }
        got += bytes.size();
        m_progress = nowSeconds();
        if (got < e.size) return;
        // whole file: check it, then put it in place
        std::string all;
        readFile(partPath(e), all);
        if (sha256Hex(all) != e.hash) {
            fs::remove(partPath(e), ec);
            if (notify) notify("[Server mods] A file from the server did not match its checksum, so this server's client mods are off.");
            end();
            return;
        }
        fs::rename(partPath(e), finalPath(e), ec);
        if (ec) { fs::copy_file(partPath(e), finalPath(e), fs::copy_options::overwrite_existing, ec); fs::remove(partPath(e), ec); }
        m_missing.erase(std::remove(m_missing.begin(), m_missing.end(), idx), m_missing.end());
        if (m_missing.empty()) finish();
    }

    void finish() {
        // files the server no longer has go away
        std::set<std::string> keep;
        for (const auto& e : m_files) keep.insert(fs::path(e.path).generic_string());
        std::error_code ec;
        std::vector<fs::path> stale;
        if (fs::is_directory(m_dir, ec)) {
            for (const auto& f : fs::recursive_directory_iterator(m_dir, ec)) {
                if (!f.is_regular_file(ec)) continue;
                if (!keep.count(fs::relative(f.path(), m_dir, ec).generic_string())) stale.push_back(f.path());
            }
        }
        for (const auto& s : stale) fs::remove(s, ec);
        m_state = State::Done;
        if (ready) ready(m_dir.string());
    }
};

} // namespace cmsync
