// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Block updates for Lua: how a block finds out that something next to it changed, and how a block asks to be woken later.
// The primitives a power / pipe / "bud" mod is built from - the engine itself has no redstone.
//
// A block's definition may have (all optional, called with a pos table {x,y,z}):
//   on_neighbor_change = function(pos, info) end   a block next to it was placed, removed or replaced
//   on_state_change    = function(pos, info) end   the same, and also when only its state (metadata) changed - an observer
//   on_scheduled_tick  = function(pos) end         the tick it asked for with engine.schedule_tick
//     info = { from = {x,y,z}  the block that changed,   side = "west"|"east"|"down"|"up"|"north"|"south"  (on which side of
//              YOU it is),   old = "name",   new = "name",   old_meta = n,   meta = n }
//
// Order (fixed, so a mod can rely on it): every game tick (20 a second, see tick_control)
//   1. the scheduled ticks that are due: earliest first, then higher priority first, then in the order they were asked for
//   2. the changes made since, oldest first; for each, its six neighbours: west, east, down, up, north, south.
//      Changes a callback makes join the end of the line (they run in this tick while the budget lasts, else in the next).
// Loop guard: a block is told at most `loop_limit` times per tick (a clock that feeds itself waits for the next tick, with a
// warning), and one tick runs at most `per_tick` notifications; the rest wait. A queue past `queue_limit` drops the newest.
//
// Lua (engine.*):
//   schedule_tick(x, y, z, delay_ticks [, priority]) -> true / false (one is waiting there already). Saved with the world.
//   cancel_tick(x, y, z) -> true if there was one         scheduled_tick(x, y, z) -> ticks left, or nil
//   update_neighbors(x, y, z)       tell the six neighbours as if this block had been replaced (no change made)
//   notify_state_change(x, y, z)    tell them as if its state had changed (use it when you changed its block data)
//   set_block_data(x, y, z, data, true)   the third argument: also tell the neighbours (as notify_state_change; off by default,
//                                         a furnace writing its data every tick would otherwise wake everything around it)
//   Changes next to a chunk that is not loaded wait (newest per block, up to 20000, 5 minutes - update_limits{ wait_ticks })
//   and are delivered when it loads.
//   without_updates(fn) -> fn's results   edits made inside fn tell nobody (the "no update" flag of set_block)
//   tick_control{ rate = 20, frozen = bool, step = n }   debug: slow down, freeze, advance by hand
//   tick_info() -> { rate, frozen, tick, scheduled, queued, last_updates, throttled, limits }
//   update_limits{ per_tick = 4096, loop_limit = 64, queue_limit = 50000, wait_ticks = 6000 }
// They run where the world runs: singleplayer, a hosted game, the dedicated server.

#include "World.h"
#include "Block.h"
#include "BlockCallbacks.h"
#include "LuaSandbox.h"
#include <sol/sol.hpp>
#include <algorithm>
#include <chrono>
#include <deque>
#include <filesystem>
#include <fstream>
#include <climits>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <sstream>
#include <tuple>
#include <vector>

namespace blockupdates {

using Key = std::tuple<int, int, int>;

struct Change { glm::ivec3 pos; BlockId oldId; uint8_t oldMeta; BlockId newId; uint8_t newMeta; };
struct Scheduled { int64_t due; int priority; uint64_t seq; BlockId block; };
struct Waiting { Change change; int64_t since; int dx, dy, dz; };

struct PerWorld {
    std::mutex mutex;
    std::deque<Change> queue;
    std::map<Key, Scheduled> scheduled;
    std::map<Key, Waiting> waiting;          // changes next to chunks that were not loaded yet
    std::map<Key, Scheduled> legacy;         // ticks from an old scheduled_ticks.txt (worlds saved before ticks went into the chunks): moved into their chunk when it loads
    int64_t tick = 0;
    uint64_t seq = 0;
    double carry = 0.0;
    int stepRequests = 0;
    std::string dir;
    bool dirty = false;
    double saveTimer = 0.0;
    int lastUpdates = 0;
    bool throttled = false;
    uint64_t dropped = 0;
    double warnTimer = 0.0;
};

struct State {
    sol::state* lua = nullptr;
    std::map<World*, std::unique_ptr<PerWorld>> worlds;
    double rate = 20.0;
    bool frozen = false;
    int perTick = 4096, loopLimit = 64, queueLimit = 50000;
    double timeLimit = 2.0;
    int64_t waitTicks = 6000;                // how long a change waits for an unloaded chunk (5 minutes)
    std::map<std::string, std::string> lastError;
    std::map<BlockId, std::pair<bool, bool>> hasCb;      // block -> (neighbor/state callback, scheduled tick callback)
    int cacheAge = 0;
};

inline State& state() { static State s; return s; }
inline int& suppress() { static thread_local int n = 0; return n; }

inline const char* sideName(int dx, int dy, int dz) {
    if (dx < 0) return "west"; if (dx > 0) return "east";
    if (dy < 0) return "down"; if (dy > 0) return "up";
    if (dz < 0) return "north"; return "south";
}

inline PerWorld& worldState(World& w) {
    State& s = state();
    auto& slot = s.worlds[&w];
    if (!slot) slot = std::make_unique<PerWorld>();
    return *slot;
}

// ---- saving ----
// Scheduled ticks are saved INSIDE their chunk (the chunk file has a "TICK" section: World.cpp), so they survive a restart, wait while the
// chunk is not loaded (their time stands still, like Minecraft's) and are copied with the chunk file. The old file scheduled_ticks.txt
// (one line per tick: x y z remaining priority block) is only read: its ticks move into their chunk as it loads, then the file is removed.
inline constexpr int kChunkW = CHUNK_WIDTH;
inline int chunkOf(int v) { return v >= 0 ? v / kChunkW : -((-v + kChunkW - 1) / kChunkW); }

inline void save(World& w, PerWorld& pw) {
    namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
    (void)w;
    if (pw.dir.empty()) return;
    std::error_code ec;
    const fs::path file = fs::path(pw.dir) / "scheduled_ticks.txt";
    if (pw.legacy.empty()) { fs::remove(file, ec); pw.dirty = false; return; }
    const fs::path tmp = fs::path(pw.dir) / "scheduled_ticks.txt.tmp";
    {
        std::ofstream f(tmp);
        if (!f) return;
        for (const auto& [k, t] : pw.legacy)
            f << std::get<0>(k) << ' ' << std::get<1>(k) << ' ' << std::get<2>(k) << ' ' << std::max<int64_t>(0, t.due) << ' '
              << t.priority << ' ' << BlockRegistry::getInstance().getBlock(t.block).name << '\n';
    }
    fs::rename(tmp, file, ec);
    if (ec) { fs::remove(file, ec); fs::rename(tmp, file, ec); }
    pw.dirty = false;
}
inline void load(PerWorld& pw) {
    pw.scheduled.clear();
    pw.legacy.clear();
    bsvfs::ifstream f(std::filesystem::path(pw.dir) / "scheduled_ticks.txt");
    std::string line;
    BlockRegistry& reg = BlockRegistry::getInstance();
    while (f && std::getline(f, line)) {
        std::istringstream ss(line);
        int x, y, z, prio; long long left; std::string name;
        if (!(ss >> x >> y >> z >> left >> prio >> name)) continue;
        const BlockId id = reg.getBlockId(name);
        if (id == 0) continue;
        pw.legacy[{ x, y, z }] = Scheduled{ left, prio, ++pw.seq, id };      // (due = the ticks that were left)
    }
}
// the hooks World calls (set in update() for each world)
inline void installChunkHooks(World& world, PerWorld* p) {
    BlockRegistry& reg = BlockRegistry::getInstance();
    world.onChunkSave = [p, &reg](int cx, int cz, const ChunkData& chunk) {
        chunk.pendingTicks.clear();
        for (auto it = p->scheduled.lower_bound({ cx * kChunkW, INT_MIN, INT_MIN }); it != p->scheduled.end(); ++it) {
            const int x = std::get<0>(it->first);
            if (x >= (cx + 1) * kChunkW) break;
            const int z = std::get<2>(it->first);
            if (z < cz * kChunkW || z >= (cz + 1) * kChunkW) continue;
            ChunkData::PendingTick t;
            t.x = x - cx * kChunkW; t.y = std::get<1>(it->first); t.z = z - cz * kChunkW;
            t.remaining = static_cast<uint32_t>(std::max<int64_t>(0, it->second.due - p->tick));
            t.priority = it->second.priority;
            t.block = reg.getBlock(it->second.block).name;
            chunk.pendingTicks.push_back(std::move(t));
        }
    };
    auto takeLoaded = [p, &reg, &world](int cx, int cz, ChunkData& chunk) {
        bool moved = false;
        for (const auto& t : chunk.pendingTicks) {
            const BlockId id = reg.getBlockId(t.block);
            if (id == 0) continue;
            const Key k{ cx * kChunkW + t.x, t.y, cz * kChunkW + t.z };
            if (p->scheduled.count(k)) continue;
            p->scheduled[k] = Scheduled{ p->tick + static_cast<int64_t>(t.remaining), t.priority, ++p->seq, id };
        }
        chunk.pendingTicks.clear();
        // ticks of an old scheduled_ticks.txt that lie in this chunk move into it
        for (auto it = p->legacy.begin(); it != p->legacy.end();) {
            const int x = std::get<0>(it->first), z = std::get<2>(it->first);
            if (chunkOf(x) == cx && chunkOf(z) == cz) {
                if (!p->scheduled.count(it->first)) p->scheduled[it->first] = Scheduled{ p->tick + it->second.due, it->second.priority, ++p->seq, it->second.block };
                it = p->legacy.erase(it);
                moved = true;
            } else ++it;
        }
        if (moved) { p->dirty = true; world.markChunkForSave({ cx * kChunkW, 0, cz * kChunkW }); }
    };
    world.onChunkLoaded = takeLoaded;
    // chunks that were read before this world was first looked at (the ones around the start) already hold their ticks
    for (auto& kv : world.chunks) if (kv.second) takeLoaded(kv.first.first, kv.first.second, *kv.second);
    world.onChunkUnloading = [p, &world](int cx, int cz) {
        for (auto it = p->scheduled.lower_bound({ cx * kChunkW, INT_MIN, INT_MIN }); it != p->scheduled.end(); ++it) {
            const int x = std::get<0>(it->first);
            if (x >= (cx + 1) * kChunkW) break;
            const int z = std::get<2>(it->first);
            if (z >= cz * kChunkW && z < (cz + 1) * kChunkW) { world.markChunkForSave({ cx * kChunkW, 0, cz * kChunkW }); break; }
        }
    };
    world.onBeforeSaveAll = [p, &world]() {
        for (const auto& kv : p->scheduled) world.markChunkForSave({ std::get<0>(kv.first), std::get<1>(kv.first), std::get<2>(kv.first) });
    };
    world.onChunkUnload = [p](int cx, int cz) {
        for (auto it = p->scheduled.lower_bound({ cx * kChunkW, INT_MIN, INT_MIN }); it != p->scheduled.end();) {
            const int x = std::get<0>(it->first);
            if (x >= (cx + 1) * kChunkW) break;
            const int z = std::get<2>(it->first);
            if (z >= cz * kChunkW && z < (cz + 1) * kChunkW) it = p->scheduled.erase(it); else ++it;
        }
    };
}
inline void clearChunkHooks(World& w) { w.onChunkSave = nullptr; w.onChunkLoaded = nullptr; w.onChunkUnloading = nullptr; w.onBeforeSaveAll = nullptr; w.onChunkUnload = nullptr; }

inline void saveAll() {
    for (auto& [w, pw] : state().worlds) if (pw->dirty) save(*w, *pw);
}

inline void reportError(const std::string& what, const std::string& msg) {
    std::string& last = state().lastError[what];
    if (last == msg) return;
    last = msg;
    std::cerr << "[Lua] " << what << ": " << msg << std::endl;
}

inline void callCb(const std::string& block, const char* cb, sol::object a, sol::object b) {
    State& s = state();
    sol::protected_function f = blockcb::find(*s.lua, block, cb);
    if (!f.valid()) return;
    luasandbox::TimeLimit limit(s.timeLimit, "block update");
    sol::protected_function_result r = b.valid() ? f(a, b) : f(a);
    if (!r.valid()) { sol::error err = r; reportError(block + "." + cb, err.what()); }
}

// Does this block define any of the callbacks? (looked up once, refreshed now and then)
inline std::pair<bool, bool> callbacksOf(BlockId id) {
    State& s = state();
    auto it = s.hasCb.find(id);
    if (it != s.hasCb.end()) return it->second;
    const std::string& name = BlockRegistry::getInstance().getBlock(id).name;
    std::pair<bool, bool> r{ blockcb::has(*s.lua, name, "on_neighbor_change") || blockcb::has(*s.lua, name, "on_state_change"),
                             blockcb::has(*s.lua, name, "on_scheduled_tick") };
    s.hasCb[id] = r;
    return r;
}

inline void warnThrottle(PerWorld& pw, const std::string& text) {
    if (pw.warnTimer > 0) return;
    pw.warnTimer = 10.0;
    std::cerr << "[Block updates] " << text << std::endl;
}

// The event bus (lualib/events.lua) listens through plain global functions: call one only if somebody defined it.
template <typename... Args>
inline void fireHook(const char* name, Args&&... args) {
    State& s = state();
    sol::protected_function f = (*s.lua)[name];
    if (!f.valid()) return;
    luasandbox::TimeLimit limit(s.timeLimit, name);
    sol::protected_function_result r = f(std::forward<Args>(args)...);
    if (!r.valid()) { sol::error err = r; reportError(name, err.what()); }
}

// A neighbour in a chunk that is not loaded: remember it (the newest change per block) until the chunk is there.
inline void defer(PerWorld& pw, const glm::ivec3& np, const Change& c, int dx, int dy, int dz) {
    constexpr size_t kMaxWaiting = 20000;
    const Key k{ np.x, np.y, np.z };
    auto it = pw.waiting.find(k);
    if (it == pw.waiting.end() && pw.waiting.size() >= kMaxWaiting) return;
    pw.waiting[k] = Waiting{ c, pw.tick, dx, dy, dz };
}

// Tell the block at np about change c (np = c.pos + (dx,dy,dz)): its on_state_change / on_neighbor_change, if it has them.
inline void deliver(World& world, PerWorld& pw, const glm::ivec3& np, const Change& c, int dx, int dy, int dz, int& used,
                    std::map<Key, int>& told, std::set<Key>& warned, const std::string& oldName, const std::string& newName) {
    State& s = state();
    BlockRegistry& reg = BlockRegistry::getInstance();
    const BlockId nid = world.getBlockAt(np);
    if (nid == 0) return;
    if (!callbacksOf(nid).first) return;
    const Key nk{ np.x, np.y, np.z };
    if (++told[nk] > s.loopLimit) {
        if (warned.insert(nk).second)
            warnThrottle(pw, "the block " + reg.getBlock(nid).name + " at " + std::to_string(np.x) + "," + std::to_string(np.y) + "," +
                             std::to_string(np.z) + " was told about changes more than " + std::to_string(s.loopLimit) +
                             " times in one tick - a loop? It is skipped until the next tick.");
        pw.throttled = true;
        return;
    }
    ++used;
    const std::string& nname = reg.getBlock(nid).name;
    sol::state_view lv(*s.lua);
    sol::table info = lv.create_table();
    info["from"] = blockcb::posTable(lv, c.pos);
    const bool diagonal = (dx != 0) + (dy != 0) + (dz != 0) > 1;
    info["side"] = diagonal ? "diagonal" : sideName(-dx, -dy, -dz);       // where the change is, seen from the notified block
    if (diagonal) info["diagonal"] = true;
    info["old"] = oldName; info["new"] = newName;
    info["old_meta"] = static_cast<int>(c.oldMeta); info["meta"] = static_cast<int>(c.newMeta);
    const sol::object posObj = sol::make_object(lv, blockcb::posTable(lv, np));
    callCb(nname, "on_state_change", posObj, sol::make_object(lv, info));
    if (c.oldId != c.newId) callCb(nname, "on_neighbor_change", posObj, sol::make_object(lv, info));
}

inline void runTick(World& world, PerWorld& pw) {
    State& s = state();
    BlockRegistry& reg = BlockRegistry::getInstance();
    ++pw.tick;
    if (++s.cacheAge > 1200) { s.hasCb.clear(); s.cacheAge = 0; }
    int used = 0;
    pw.throttled = false;

    // 1. scheduled ticks that are due
    std::vector<std::pair<Key, Scheduled>> due;
    for (const auto& [k, t] : pw.scheduled) if (t.due <= pw.tick) due.push_back({ k, t });
    std::sort(due.begin(), due.end(), [](const auto& a, const auto& b) {
        if (a.second.due != b.second.due) return a.second.due < b.second.due;
        if (a.second.priority != b.second.priority) return a.second.priority > b.second.priority;
        return a.second.seq < b.second.seq;
    });
    for (const auto& [k, t] : due) {
        if (used >= s.perTick) { pw.throttled = true; break; }
        const glm::ivec3 pos(std::get<0>(k), std::get<1>(k), std::get<2>(k));
        if (!world.isLoaded(pos)) { pw.scheduled[k].due = pw.tick + 20; continue; }     // wait for the chunk
        pw.scheduled.erase(k);
        pw.dirty = true;
        world.markChunkForSave(pos);                                                      // (the chunk file no longer holds this tick)
        const BlockId id = world.getBlockAt(pos);
        if (id != t.block) continue;                                                      // the block was replaced meanwhile
        ++used;
        callCb(reg.getBlock(id).name, "on_scheduled_tick", sol::make_object(*s.lua, blockcb::posTable(*s.lua, pos)), sol::object());
        fireHook("on_block_tick", pos.x, pos.y, pos.z, reg.getBlock(id).name);
    }

    // 2. what changed: neighbours, in the fixed order
    static const int off[6][3] = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, -1, 0 }, { 0, 1, 0 }, { 0, 0, -1 }, { 0, 0, 1 } };
    std::map<Key, int> told;
    std::set<Key> warned;
    while (true) {
        Change c;
        {
            std::lock_guard<std::mutex> lock(pw.mutex);
            if (pw.queue.empty()) break;
            if (used >= s.perTick) { pw.throttled = true; break; }
            c = pw.queue.front();
            pw.queue.pop_front();
        }
        const std::string oldName = c.oldId == 0 ? "air" : reg.getBlock(c.oldId).name;
        const std::string newName = c.newId == 0 ? "air" : reg.getBlock(c.newId).name;
        fireHook("on_block_changed", c.pos.x, c.pos.y, c.pos.z, oldName, newName, static_cast<int>(c.oldMeta), static_cast<int>(c.newMeta));
        for (const auto& o : off) {
            const glm::ivec3 np = c.pos + glm::ivec3(o[0], o[1], o[2]);
            if (!world.isLoaded(np)) { defer(pw, np, c, o[0], o[1], o[2]); continue; }
            deliver(world, pw, np, c, o[0], o[1], o[2], used, told, warned, oldName, newName);
        }
        // blocks with update_diagonals (a climbing wire) also hear about the 8 cells one step up / down on their sides
        static const int dg[8][3] = { { -1, 1, 0 }, { 1, 1, 0 }, { 0, 1, -1 }, { 0, 1, 1 }, { -1, -1, 0 }, { 1, -1, 0 }, { 0, -1, -1 }, { 0, -1, 1 } };
        for (const auto& o : dg) {
            const glm::ivec3 np = c.pos + glm::ivec3(o[0], o[1], o[2]);
            if (!world.isLoaded(np)) continue;
            const BlockId nid = world.getBlockAt(np);
            if (nid == 0 || !reg.getBlock(nid).updateDiagonals) continue;
            deliver(world, pw, np, c, o[0], o[1], o[2], used, told, warned, oldName, newName);
        }
    }
    // 3. neighbours that were in a chunk that was not loaded when the change happened: told once the chunk is there
    //    (looked at twice a second; a change waits at most `waitTicks`, and at most `kMaxWaiting` of them are kept)
    if (pw.tick % 10 == 0 && !pw.waiting.empty()) {
        for (auto it = pw.waiting.begin(); it != pw.waiting.end();) {
            const glm::ivec3 np(std::get<0>(it->first), std::get<1>(it->first), std::get<2>(it->first));
            if (pw.tick - it->second.since > s.waitTicks) { it = pw.waiting.erase(it); continue; }
            if (!world.isLoaded(np)) { ++it; continue; }
            if (used >= s.perTick) { pw.throttled = true; break; }
            const Waiting w = it->second;
            it = pw.waiting.erase(it);
            const Change& c = w.change;
            const std::string oldName = c.oldId == 0 ? "air" : reg.getBlock(c.oldId).name;
            const std::string newName = c.newId == 0 ? "air" : reg.getBlock(c.newId).name;
            deliver(world, pw, np, c, w.dx, w.dy, w.dz, used, told, warned, oldName, newName);
        }
    }
    pw.lastUpdates = used;
    if (pw.throttled) {
        size_t left;
        { std::lock_guard<std::mutex> lock(pw.mutex); left = pw.queue.size(); }
        if (left > 0) warnThrottle(pw, std::to_string(left) + " block updates are waiting; they run over the next ticks "
                                       "(a chain this long usually means a loop; engine.tick_info() and /ticks show more).");
    }
}

// Every frame, on the authority, for every world that is running
inline void update(float dt, World& world) {
    State& s = state();
    if (!s.lua) return;
    PerWorld& pw = worldState(world);
    if (pw.dir != world.saveDirectory()) {            // a new world (or the first sight of this one)
        if (!pw.dir.empty() && pw.dirty) save(world, pw);
        pw.dir = world.saveDirectory();
        pw.tick = 0; pw.carry = 0; pw.queue.clear(); pw.waiting.clear();
        if (!pw.dir.empty()) load(pw);
        PerWorld* p = &pw;
        installChunkHooks(world, p);
        world.onBlockChanged = [p](const glm::ivec3& pos, BlockId oldId, uint8_t oldMeta, BlockId newId, uint8_t newMeta) {
            if (suppress() > 0) return;
            State& st = state();
            std::lock_guard<std::mutex> lock(p->mutex);
            if (static_cast<int>(p->queue.size()) >= st.queueLimit) { ++p->dropped; return; }
            p->queue.push_back(Change{ pos, oldId, oldMeta, newId, newMeta });
        };
    }
    pw.warnTimer = std::max(0.0, pw.warnTimer - dt);
    if (pw.dropped > 0) {
        warnThrottle(pw, std::to_string(pw.dropped) + " block updates were dropped: more than " + std::to_string(s.queueLimit) +
                         " waiting (a very large edit? wrap it in engine.without_updates)");
        pw.dropped = 0;
    }
    int ticks = 0;
    if (!s.frozen && s.rate > 0) {
        pw.carry += dt;
        const double step = 1.0 / s.rate;
        while (pw.carry >= step && ticks < 4) { pw.carry -= step; ++ticks; }
        if (pw.carry > step * 4) pw.carry = 0;
    }
    ticks += pw.stepRequests; pw.stepRequests = 0;
    for (int i = 0; i < ticks; ++i) runTick(world, pw);
    pw.saveTimer += dt;
    if (pw.dirty && pw.saveTimer > 5.0) { pw.saveTimer = 0; save(world, pw); }
}

inline void install(sol::table engine, std::function<World*()> worldNow, sol::state& lua) {
    State& s = state();
    // The worlds in the map may be GONE by now (a world that was closed, a dimension that was unloaded): never touch one through its
    // pointer, except the one that is running right now. Every other live world gets fresh hooks from update() (its new state has no
    // folder yet), which replaces the old ones. The old states are kept (never freed) so a hook still pointing at one stays safe.
    World* current = worldNow();
    static std::vector<std::unique_ptr<PerWorld>> retired;
    for (auto& [w, pw] : s.worlds) {
        if (pw->dirty && !pw->dir.empty()) { try { save(*w, *pw); } catch (...) {} }   // (save() only reads the state, never the world)
        if (w == current && current) { current->onBlockChanged = nullptr; clearChunkHooks(*current); }
        retired.push_back(std::move(pw));
    }
    s.worlds.clear();
    s.hasCb.clear();
    s.lua = &lua;

    engine["schedule_tick"] = [worldNow](int x, int y, int z, double delay, sol::optional<int> priority) -> bool {
        World* w = worldNow();
        if (!w || !w->isLoaded({ x, y, z })) return false;
        PerWorld& pw = worldState(*w);
        const BlockId id = w->getBlockAt({ x, y, z });
        if (id == 0) return false;
        if (pw.scheduled.count({ x, y, z })) return false;
        pw.scheduled[{ x, y, z }] = Scheduled{ pw.tick + std::max<int64_t>(1, static_cast<int64_t>(delay)), priority.value_or(0), ++pw.seq, id };
        pw.dirty = true;
        w->markChunkForSave({ x, y, z });
        return true;
    };
    engine["cancel_tick"] = [worldNow](int x, int y, int z) -> bool {
        World* w = worldNow();
        if (!w) return false;
        PerWorld& pw = worldState(*w);
        const bool had = pw.scheduled.erase({ x, y, z }) > 0;
        if (had) { pw.dirty = true; w->markChunkForSave({ x, y, z }); }
        return had;
    };
    engine["scheduled_tick"] = [worldNow](int x, int y, int z, sol::this_state ts) -> sol::object {
        World* w = worldNow();
        if (!w) return sol::make_object(ts, sol::lua_nil);
        PerWorld& pw = worldState(*w);
        auto it = pw.scheduled.find({ x, y, z });
        if (it == pw.scheduled.end()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, static_cast<double>(std::max<int64_t>(0, it->second.due - pw.tick)));
    };
    auto notify = [worldNow](int x, int y, int z, bool idChange) {
        World* w = worldNow();
        if (!w) return;
        PerWorld& pw = worldState(*w);
        const BlockId id = w->getBlockAt({ x, y, z });
        const uint8_t meta = w->getMetadataAt({ x, y, z });
        std::lock_guard<std::mutex> lock(pw.mutex);
        if (static_cast<int>(pw.queue.size()) < state().queueLimit)
            pw.queue.push_back(Change{ { x, y, z }, idChange ? static_cast<BlockId>(id == 0 ? 1 : 0) : id, meta, id, meta });
    };
    // engine.set_block_data(x, y, z, data [, notify]): with notify = true the neighbours hear about it like a state change
    // (the block data's own function is wrapped here; blockdata::install runs first)
    {
        sol::protected_function inner = engine["set_block_data"];
        if (inner.valid()) {
            engine["set_block_data"] = [inner, notify](int x, int y, int z, sol::object data, sol::optional<bool> note, sol::this_state ts) -> sol::object {
                auto r = inner(x, y, z, data);
                const bool ok = r.valid() && r.get_type() == sol::type::boolean && r.get<bool>();
                if (ok && note.value_or(false) && suppress() == 0) notify(x, y, z, false);
                return sol::make_object(ts, ok);
            };
        }
    }
    engine["update_neighbors"] = [notify](int x, int y, int z) { notify(x, y, z, true); };
    engine["notify_state_change"] = [notify](int x, int y, int z) { notify(x, y, z, false); };
    engine["without_updates"] = [](sol::protected_function fn, sol::variadic_args args, sol::this_state ts) -> sol::object {
        ++suppress();
        sol::protected_function_result r = fn(args);
        --suppress();
        if (!r.valid()) { sol::error err = r; throw std::runtime_error(err.what()); }
        return r.get_type() == sol::type::none ? sol::make_object(ts, sol::lua_nil) : r.get<sol::object>();
    };
    engine["tick_control"] = [worldNow](sol::table t) {
        State& st = state();
        if (t["rate"].valid()) st.rate = std::max(0.0, std::min(200.0, t.get<double>("rate")));
        if (t["frozen"].valid()) st.frozen = t.get<bool>("frozen");
        if (t["step"].valid()) {
            World* w = worldNow();
            if (w) worldState(*w).stepRequests += std::max(0, std::min(1000, t.get<int>("step")));
        }
    };
    engine["tick_info"] = [worldNow](sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        State& st = state();
        sol::table t = lv.create_table();
        t["rate"] = st.rate; t["frozen"] = st.frozen;
        World* w = worldNow();
        if (w) {
            PerWorld& pw = worldState(*w);
            std::lock_guard<std::mutex> lock(pw.mutex);
            t["tick"] = static_cast<double>(pw.tick);
            t["scheduled"] = static_cast<double>(pw.scheduled.size());
            t["queued"] = static_cast<double>(pw.queue.size());
            t["last_updates"] = pw.lastUpdates;
            t["throttled"] = pw.throttled;
        }
        sol::table lim = lv.create_table();
        lim["per_tick"] = st.perTick; lim["loop_limit"] = st.loopLimit; lim["queue_limit"] = st.queueLimit;
        t["limits"] = lim;
        return sol::make_object(ts, t);
    };
    engine["update_limits"] = [](sol::table t) {
        State& st = state();
        if (t["per_tick"].valid()) st.perTick = std::max(16, std::min(1000000, t.get<int>("per_tick")));
        if (t["loop_limit"].valid()) st.loopLimit = std::max(2, std::min(100000, t.get<int>("loop_limit")));
        if (t["queue_limit"].valid()) st.queueLimit = std::max(100, std::min(10000000, t.get<int>("queue_limit")));
        if (t["wait_ticks"].valid()) st.waitTicks = std::max(0, std::min(1000000, t.get<int>("wait_ticks")));
    };
}

}   // namespace blockupdates
