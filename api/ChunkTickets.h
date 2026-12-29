// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Chunk tickets: a mod asks for the chunks around a point to stay loaded (and so keep running: block ticks, fluids, ABMs, machines, mobs)
// with nobody near. For networks that span the world (an item/energy/storage network, a mail route) and things that travel (a courier bird):
//
//   chunks.force_load(key, x, z [, radius [, dimension]]) -> true   keeps the chunks within `radius` chunks (0..4, default 1) of block x, z loaded.
//                                                                  The same key again MOVES the ticket (a flying courier updates it as it goes).
//   chunks.release(key) -> true when there was one
//   chunks.list() -> { {key=, dimension=, x=, z=, radius=}, ... }
//   chunks.is_forced(x, z [, dimension]) -> true when some ticket covers that chunk
//
// Tickets are saved with the world (chunk_tickets.txt) and come back after a restart; the dimension they are in is kept loaded too. There is a
// limit (BS_MAX_TICKETS, default 256 tickets; radius 4) so one mod cannot load the whole world.
#include "World.h"
#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace chunktickets {

struct Ticket { std::string key, dim; int cx = 0, cz = 0, radius = 1; };

class Registry {
public:
    static Registry& get() { static Registry r; return r; }

    // Where tickets are saved; loads what is there. "" = not saved (a joined game).
    void setFile(const std::string& path) {
        m_file = path; m_tickets.clear();
        if (path.empty()) return;
        bsvfs::ifstream in(path);
        std::string line;
        while (std::getline(in, line)) {
            std::istringstream ss(line);
            Ticket t; std::string dim;
            if (!std::getline(ss, t.key, '\t') || !std::getline(ss, dim, '\t')) continue;
            if (!(ss >> t.cx >> t.cz >> t.radius)) continue;
            t.dim = dim == "-" ? std::string() : dim;
            t.radius = std::clamp(t.radius, 0, kMaxRadius);
            if (!t.key.empty()) m_tickets[t.key] = t;
        }
    }

    // x, z in blocks. false: refused (too many tickets, bad key)
    bool set(const std::string& key, const std::string& dimension, int x, int z, int radius) {
        if (key.empty() || key.size() > 120 || key.find_first_of("\t\r\n") != std::string::npos) return false;
        Ticket t;
        t.key = key; t.dim = norm(dimension);
        t.cx = fdiv(x); t.cz = fdiv(z);
        t.radius = std::clamp(radius, 0, kMaxRadius);
        const auto it = m_tickets.find(key);
        if (it == m_tickets.end() && static_cast<int>(m_tickets.size()) >= maxTickets()) return false;
        if (it != m_tickets.end() && it->second.dim == t.dim && it->second.cx == t.cx && it->second.cz == t.cz && it->second.radius == t.radius) return true;
        m_tickets[key] = t;
        save();
        return true;
    }
    bool release(const std::string& key) {
        const bool had = m_tickets.erase(key) > 0;
        if (had) save();
        return had;
    }
    std::vector<Ticket> list() const {
        std::vector<Ticket> out;
        for (const auto& [k, t] : m_tickets) out.push_back(t);
        return out;
    }
    bool empty() const { return m_tickets.empty(); }
    bool hasDimension(const std::string& dimension) const {
        const std::string d = norm(dimension);
        for (const auto& [k, t] : m_tickets) if (t.dim == d) return true;
        return false;
    }
    std::vector<std::string> dimensions() const {
        std::vector<std::string> out;
        for (const auto& [k, t] : m_tickets) if (std::find(out.begin(), out.end(), t.dim) == out.end()) out.push_back(t.dim);
        return out;
    }
    bool covers(const std::string& dimension, int cx, int cz) const {
        const std::string d = norm(dimension);
        for (const auto& [k, t] : m_tickets)
            if (t.dim == d && std::max(std::abs(cx - t.cx), std::abs(cz - t.cz)) <= t.radius) return true;
        return false;
    }
    // The tickets of a dimension as load centres for World::setExtraLoadCenters
    void appendCenters(const std::string& dimension, std::vector<World::LoadCenter>& out) const {
        const std::string d = norm(dimension);
        for (const auto& [k, t] : m_tickets) {
            if (t.dim != d) continue;
            out.push_back({glm::vec3(static_cast<float>(t.cx * CHUNK_WIDTH + CHUNK_WIDTH / 2), 0.0f,
                                     static_cast<float>(t.cz * CHUNK_WIDTH + CHUNK_WIDTH / 2)), t.radius});
        }
    }
    static std::string norm(const std::string& d) { return d == "overworld" ? std::string() : d; }
    static constexpr int kMaxRadius = 4;

private:
    static int fdiv(int a) { return a >= 0 ? a / CHUNK_WIDTH : -((-a + CHUNK_WIDTH - 1) / CHUNK_WIDTH); }
    static int maxTickets() {
        if (const char* e = std::getenv("BS_MAX_TICKETS")) { const int n = std::atoi(e); if (n > 0) return std::min(n, 4096); }
        return 256;
    }
    void save() const {
        if (m_file.empty()) return;
        std::error_code ec;
        std::filesystem::create_directories(std::filesystem::path(m_file).parent_path(), ec);
        std::ofstream out(m_file, std::ios::trunc);
        for (const auto& [k, t] : m_tickets) out << t.key << '\t' << (t.dim.empty() ? "-" : t.dim) << '\t' << t.cx << ' ' << t.cz << ' ' << t.radius << '\n';
    }
    std::map<std::string, Ticket> m_tickets;
    std::string m_file;
};

} // namespace chunktickets
