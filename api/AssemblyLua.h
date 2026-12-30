// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The Lua API of assemblies (Assembly.h): `assembly.*`, installed next to `structure.*` in every Lua state that has a world.
//
// Making one (only where the world runs: a server, a host, single player):
//   local a, why = assembly.lift({ x1, y1, z1 }, { x2, y2, z2 } [, { tag = "boat" }])     -- the blocks in a box leave the world and become one thing
//   local a, why = assembly.lift_cells({ {x, y, z}, ... } [, opts])                      -- only those cells (a glued structure: see lualib/glue.lua)
//   local a, why = assembly.create(structure, x, y, z [, opts])                          -- from a structure (structure.read / structure.load), at a place
// Finding them (also on a joined player's game, read only):
//   assembly.get(id)   assembly.list()   assembly.at(x, y, z) -> the assembly that has a block at that world point   assembly.count()
// An assembly `a`:
//   a:id()  a:valid()  a:tag()  a:set_tag(text)
//   a:position() -> x, y, z (its corner)   a:size() -> w, h, d   a:centre() -> x, y, z   a:turns() -> quarter turns since it was made
//   a:set_velocity(vx, vy, vz)  a:velocity()       it moves by itself each tick and stops on what it hits
//   a:move(dx, dy, dz) -> whole, mx, my, mz         one move now: `whole` is false if something stopped it; mx.. is how far it went
//   a:teleport(x, y, z) -> true | false, why        only to a place where it fits
//   a:rotation() -> yaw, pitch, roll             (v2, free rotation) how it is turned, degrees: yaw clockwise from above, then pitch about X, roll about Z
//   a:set_rotation(yaw, pitch, roll [, force]) -> true | false, why    turn it about its pivot; refuses if it would hit the world (force: turns anyway)
//   a:set_spin(ax, ay, az, deg_per_second)  a:spin() -> ax, ay, az, rate    keep turning about the world axis (ax,ay,az) through the pivot; rate 0 stops it.
//                                                it stops by itself (and `assembly.poll` says "blocked", axis "spin") when it hits something solid
//   a:pivot() -> x, y, z (body space)   a:set_pivot([x, y, z])   the point it turns about (no arguments: its centre again); the picture does not jump
//   a:rotate(quarter_turns) -> true | false, why    clockwise from above about its centre; stairs, doors and logs turn with it
//   a:block(lx, ly, lz) -> name, meta               a block of it (local cell; "air" outside)      a:count() -> blocks
//   a:set_block(lx, ly, lz, name [, meta]) -> true  change a block of it (a hatch opens, a wall is added); name "air" removes
//   a:cell_at(x, y, z) -> lx, ly, lz | nil          which of its blocks is at a world point
//   a:structure() -> structure                      a copy of its blocks (save it, measure it, make another)
//   a:dock([{ replace = false }]) -> true | false, why   set it down into the world at its rounded position; fails (and stays an assembly) if blocks are in the way
//   a:remove() -> true                              gone, blocks and all
// Things stand on it, bump into it and ride it: nothing to do. Everybody in the world sees it move.

#include "Assembly.h"
#include "World.h"
#include <sol/sol.hpp>
#include <algorithm>
#include <cmath>
#include <functional>
#include <string>
#include <tuple>

namespace assembly {

struct Handle {
    World* world = nullptr;
    uint32_t id = 0;
};

inline std::string nameOfBlock(BlockId id) {
    return id == 0 ? std::string("air") : BlockRegistry::getInstance().getBlock(id).name;
}

inline void install(sol::state_view lua, std::function<World*()> worldNow, std::function<bool()> authority) {
    sol::table api = lua.create_table();
    lua["assembly"] = api;
    api["max_cells"] = static_cast<double>(kMaxCells);
    api["max_speed"] = kMaxSpeed;

    auto world = [worldNow](const char* what) -> World* {
        World* w = worldNow ? worldNow() : nullptr;
        if (!w) throw sol::error(std::string(what) + ": not in a world");
        return w;
    };
    auto runs = [authority](const char* what) {
        if (authority && !authority())
            throw sol::error(std::string(what) + ": only where the world runs (a joined player's game can ask its server through a mod)");
    };
    auto body = [](const Handle& h, const char* what) -> Body& {
        Body* b = h.world ? of(h.world).get(h.id) : nullptr;
        if (!b) throw sol::error(std::string(what) + ": that assembly no longer exists");
        return *b;
    };
    auto num = [](double v, const char* what) {
        if (!std::isfinite(v)) throw sol::error(std::string(what) + ": a number is not finite");
        return static_cast<float>(v);
    };
    auto cellFrom = [](sol::object o, const char* what) -> glm::ivec3 {
        if (o.get_type() != sol::type::table) throw sol::error(std::string(what) + ": a cell is { x, y, z }");
        sol::table t = o.as<sol::table>();
        sol::optional<double> x = t["x"], y = t["y"], z = t["z"];
        if (!x) { x = t[1]; y = t[2]; z = t[3]; }
        if (!x || !y || !z || !std::isfinite(*x + *y + *z)) throw sol::error(std::string(what) + ": a cell is { x, y, z }");
        return glm::ivec3(static_cast<int>(std::floor(*x)), static_cast<int>(std::floor(*y)), static_cast<int>(std::floor(*z)));
    };

    // A game's rules for an assembly (Rules in Assembly.h): option names -> fields
    auto setOption = [](Rules& r, const std::string& name, const sol::object& v, const char* what) {
        auto flag = [&](bool& f) { if (v.get_type() != sol::type::boolean) throw sol::error(std::string(what) + ": " + name + " is true or false"); f = v.as<bool>(); };
        auto number = [&](float& f, float lo, float hi) {
            if (v.get_type() != sol::type::number) throw sol::error(std::string(what) + ": " + name + " is a number");
            const double d = v.as<double>();
            if (!std::isfinite(d)) throw sol::error(std::string(what) + ": " + name + " is not finite");
            f = static_cast<float>(std::clamp(d, static_cast<double>(lo), static_cast<double>(hi)));
        };
        if (name == "solid") flag(r.solid);
        else if (name == "carries") flag(r.carries);
        else if (name == "collides") flag(r.collides);
        else if (name == "pushes") flag(r.pushes);
        else if (name == "gravity") number(r.gravity, -200.0f, 200.0f);
        else if (name == "drag") number(r.drag, 0.0f, 100.0f);
        else if (name == "max_speed") number(r.maxSpeed, 0.0f, kMaxSpeed);
        else throw sol::error(std::string(what) + ": unknown option " + name + " (solid, carries, collides, pushes, gravity, drag, max_speed)");
    };
    auto optionOf = [](const Rules& r, const std::string& name, sol::state_view lv) -> sol::object {
        if (name == "solid") return sol::make_object(lv, r.solid);
        if (name == "carries") return sol::make_object(lv, r.carries);
        if (name == "collides") return sol::make_object(lv, r.collides);
        if (name == "pushes") return sol::make_object(lv, r.pushes);
        if (name == "gravity") return sol::make_object(lv, r.gravity);
        if (name == "drag") return sol::make_object(lv, r.drag);
        if (name == "max_speed") return sol::make_object(lv, r.maxSpeed);
        return sol::make_object(lv, sol::lua_nil);
    };
    static const char* const kOptionNames[] = { "solid", "carries", "collides", "pushes", "gravity", "drag", "max_speed" };
    // opts { tag, solid, carries, collides, gravity, drag, max_speed, data = { k = "v" } } of a new assembly
    auto applyOpts = [setOption](Body& b, sol::optional<sol::table> opts, const char* what) {
        if (!opts) return;
        for (const char* n : kOptionNames) { sol::object v = (*opts)[n]; if (v.valid() && v.get_type() != sol::type::lua_nil) setOption(b.rules, n, v, what); }
        const sol::object d = (*opts)["data"];
        if (d.get_type() == sol::type::table)
            for (const auto& kv : d.as<sol::table>())
                if (kv.first.is<std::string>() && kv.second.get_type() == sol::type::string && b.data.size() < 64)
                    b.data[kv.first.as<std::string>().substr(0, 64)] = kv.second.as<std::string>().substr(0, 4096);
    };

    lua.new_usertype<Handle>("Assembly", sol::no_constructor,
        "tilt", [body](const Handle& h) { const Body& b = body(h, "assembly:tilt"); return std::make_tuple(b.pitch, b.roll); },
        "set_tilt", [body, runs, num](const Handle& h, double pitch, double roll) {
            runs("assembly:set_tilt");
            of(h.world).tilt(body(h, "assembly:set_tilt"), num(pitch, "assembly:set_tilt"), num(roll, "assembly:set_tilt"));
        },
        "option", [body, optionOf](const Handle& h, const std::string& name, sol::this_state ts) { return optionOf(body(h, "assembly:option").rules, name, sol::state_view(ts)); },
        "rotation", [body](const Handle& h) { const Body& b = body(h, "assembly:rotation"); float y, p, r; anglesFromQuat(b.orient, y, p, r); return std::make_tuple(y, p, r); },
        "set_rotation", [body, runs, num](const Handle& h, double yaw, double pitch, double roll, sol::optional<bool> force, sol::this_state ts) {
            sol::state_view lv(ts);
            runs("assembly:set_rotation");
            Body& b = body(h, "assembly:set_rotation");
            const glm::quat q = quatFromAngles(num(yaw, "assembly:set_rotation"), num(pitch, "assembly:set_rotation"), num(roll, "assembly:set_rotation"));
            std::string why;
            if (of(h.world).setOrientation(*h.world, b, q, force.value_or(false), why))
                return std::make_tuple(sol::make_object(lv, true), sol::make_object(lv, sol::lua_nil));
            return std::make_tuple(sol::make_object(lv, false), sol::make_object(lv, why));
        },
        "spin", [body](const Handle& h) { const Body& b = body(h, "assembly:spin"); return std::make_tuple(b.spinAxis.x, b.spinAxis.y, b.spinAxis.z, b.spinRate); },
        "set_spin", [body, runs, num](const Handle& h, double ax, double ay, double az, double rate) {
            runs("assembly:set_spin");
            Body& b = body(h, "assembly:set_spin");
            of(h.world).setSpin(b, glm::vec3(num(ax, "assembly:set_spin"), num(ay, "assembly:set_spin"), num(az, "assembly:set_spin")), num(rate, "assembly:set_spin"));
        },
        "pivot", [body](const Handle& h) { const glm::vec3 p = body(h, "assembly:pivot").pivotLocal(); return std::make_tuple(p.x, p.y, p.z); },
        "set_pivot", [body, runs, num](const Handle& h, sol::optional<double> x, sol::optional<double> y, sol::optional<double> z) {
            runs("assembly:set_pivot");
            Body& b = body(h, "assembly:set_pivot");
            if (!x) { of(h.world).setPivot(b, nullptr); return; }
            const glm::vec3 p(num(*x, "assembly:set_pivot"), num(y.value_or(0.0), "assembly:set_pivot"), num(z.value_or(0.0), "assembly:set_pivot"));
            of(h.world).setPivot(b, &p);
        },
        "set_option", [body, runs, setOption](const Handle& h, const std::string& name, sol::object v) {
            runs("assembly:set_option");
            Body& b = body(h, "assembly:set_option");
            setOption(b.rules, name, v, "assembly:set_option");
            of(h.world).resend(b);
        },
        "data", [body](const Handle& h, const std::string& key, sol::this_state ts) -> sol::object {
            const Body& b = body(h, "assembly:data");
            const auto it = b.data.find(key);
            return it == b.data.end() ? sol::make_object(sol::state_view(ts), sol::lua_nil) : sol::make_object(sol::state_view(ts), it->second);
        },
        "set_data", [body, runs](const Handle& h, const std::string& key, sol::optional<std::string> value) {
            runs("assembly:set_data");
            Body& b = body(h, "assembly:set_data");
            if (!value) { b.data.erase(key); return; }
            if (key.empty() || key.size() > 64 || value->size() > 4096) throw sol::error("assembly:set_data: a key up to 64 characters, a value up to 4096");
            if (!b.data.count(key) && b.data.size() >= 64) throw sol::error("assembly:set_data: 64 notes at most");
            b.data[key] = *value;
        },
        "data_all", [body](const Handle& h, sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            for (const auto& [k, v] : body(h, "assembly:data_all").data) t[k] = v;
            return t;
        },
        "id", [](const Handle& h) { return h.id; },
        "valid", [](const Handle& h) { return h.world && of(h.world).get(h.id) != nullptr; },
        "tag", [body](const Handle& h) { return body(h, "assembly:tag").tag; },
        "set_tag", [body, runs](const Handle& h, const std::string& t) { runs("assembly:set_tag"); body(h, "assembly:set_tag").tag = t.substr(0, 64); },
        "position", [body](const Handle& h) { const Body& b = body(h, "assembly:position"); return std::make_tuple(b.pos.x, b.pos.y, b.pos.z); },
        "centre", [body](const Handle& h) { const glm::vec3 c = body(h, "assembly:centre").centre(); return std::make_tuple(c.x, c.y, c.z); },
        "size", [body](const Handle& h) { const Body& b = body(h, "assembly:size"); return std::make_tuple(b.region.size.x, b.region.size.y, b.region.size.z); },
        "turns", [body](const Handle& h) { return body(h, "assembly:turns").turns; },
        "count", [body](const Handle& h) { return body(h, "assembly:count").solidCells; },
        "velocity", [body](const Handle& h) { const Body& b = body(h, "assembly:velocity"); return std::make_tuple(b.vel.x, b.vel.y, b.vel.z); },
        "set_velocity", [body, runs, num](const Handle& h, double vx, double vy, double vz) {
            runs("assembly:set_velocity");
            Body& b = body(h, "assembly:set_velocity");
            glm::vec3 v(num(vx, "assembly:set_velocity"), num(vy, "assembly:set_velocity"), num(vz, "assembly:set_velocity"));
            const float len = glm::length(v);
            if (len > kMaxSpeed) v *= kMaxSpeed / len;
            b.vel = v;
        },
        "move", [body, runs, num](const Handle& h, double dx, double dy, double dz) {
            runs("assembly:move");
            Body& b = body(h, "assembly:move");
            glm::vec3 d(num(dx, "assembly:move"), num(dy, "assembly:move"), num(dz, "assembly:move"));
            const float len = glm::length(d);
            if (len > kMaxSpeed) d *= kMaxSpeed / len;
            const MoveResult r = of(h.world).move(*h.world, b, d);
            return std::make_tuple(!(r.blocked[0] || r.blocked[1] || r.blocked[2]), r.moved.x, r.moved.y, r.moved.z);
        },
        "teleport", [body, runs, num](const Handle& h, double x, double y, double z, sol::this_state ts) {
            sol::state_view lv(ts);
            runs("assembly:teleport");
            Body& b = body(h, "assembly:teleport");
            std::string why;
            if (of(h.world).teleport(*h.world, b, glm::vec3(num(x, "assembly:teleport"), num(y, "assembly:teleport"), num(z, "assembly:teleport")), why))
                return std::make_tuple(sol::make_object(lv, true), sol::make_object(lv, sol::lua_nil));
            return std::make_tuple(sol::make_object(lv, false), sol::make_object(lv, why));
        },
        "rotate", [body, runs](const Handle& h, int turns, sol::this_state ts) {
            sol::state_view lv(ts);
            runs("assembly:rotate");
            Body& b = body(h, "assembly:rotate");
            std::string why;
            if (of(h.world).rotate(*h.world, b, turns, why))
                return std::make_tuple(sol::make_object(lv, true), sol::make_object(lv, sol::lua_nil));
            return std::make_tuple(sol::make_object(lv, false), sol::make_object(lv, why));
        },
        "block", [body](const Handle& h, int x, int y, int z) {
            const Body& b = body(h, "assembly:block");
            if (!b.region.inside(x, y, z)) return std::make_tuple(std::string("air"), 0);
            const size_t i = b.region.index(x, y, z);
            return std::make_tuple(nameOfBlock(b.region.ids[i]), static_cast<int>(b.region.metas[i]));
        },
        "set_block", [body, runs](const Handle& h, int x, int y, int z, const std::string& name, sol::optional<int> meta) {
            runs("assembly:set_block");
            Body& b = body(h, "assembly:set_block");
            if (!b.region.inside(x, y, z)) throw sol::error("assembly:set_block: that cell is outside the assembly (" + std::to_string(b.region.size.x) + "x" +
                                                             std::to_string(b.region.size.y) + "x" + std::to_string(b.region.size.z) + ")");
            BlockId id = 0;
            if (name != "air") {
                id = BlockRegistry::getInstance().getBlockId(name);
                if (id == 0) throw sol::error("assembly:set_block: no block called " + name);
            }
            const size_t i = b.region.index(x, y, z);
            b.region.ids[i] = id;
            b.region.metas[i] = id ? static_cast<uint8_t>(std::clamp(meta.value_or(0), 0, 255)) : 0;
            b.region.texts.erase(static_cast<uint32_t>(i));
            of(h.world).touch(b);
            return true;
        },
        "cell_at", [body](const Handle& h, double x, double y, double z, sol::this_state ts) {
            sol::state_view lv(ts);
            const Body& b = body(h, "assembly:cell_at");
            glm::ivec3 c;
            if (!b.cellAt(static_cast<float>(x), static_cast<float>(y), static_cast<float>(z), c))
                return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil));
            return std::make_tuple(sol::make_object(lv, c.x), sol::make_object(lv, c.y), sol::make_object(lv, c.z));
        },
        "structure", [body](const Handle& h) { return Region(body(h, "assembly:structure").region); },
        "dock", [body, runs](const Handle& h, sol::optional<sol::table> opts, sol::this_state ts) {
            sol::state_view lv(ts);
            runs("assembly:dock");
            Body& b = body(h, "assembly:dock");
            World& w = *h.world;
            const bool replace = opts && (*opts)["replace"].get_or(false);
            auto fail = [&](const std::string& why) { return std::make_tuple(sol::make_object(lv, false), sol::make_object(lv, why)); };
            // free rotation (v2): a body turned level by whole quarter turns docks as those turns; any other turn is refused unless { snap = true } (nearest quarter turn, level)
            Region dockRegion = b.region;
            glm::vec3 dockPos = b.pos;
            if (b.turned()) {
                int q = 0;
                const bool snap = opts && (*opts)["snap"].get_or(false);
                if (!isQuarterTurns(b.orient, snap ? 45.0f : 0.5f, q)) {
                    if (!snap) return fail("it is turned freely: level it (set_rotation to a quarter turn) or dock with { snap = true }");
                    float yw, pt, rl; anglesFromQuat(b.orient, yw, pt, rl);
                    q = ((static_cast<int>(std::lround(yw / 90.0f)) % 4) + 4) % 4;
                }
                const glm::vec3 centreNow = b.toWorld(glm::vec3(b.region.size) * 0.5f);
                if (q != 0) dockRegion = b.region.rotated(q);
                dockPos = centreNow - glm::vec3(dockRegion.size) * 0.5f;
                dockPos.y = centreNow.y - static_cast<float>(dockRegion.size.y) * 0.5f;
            }
            const glm::ivec3 at(static_cast<int>(std::lround(dockPos.x)), static_cast<int>(std::lround(dockPos.y)), static_cast<int>(std::lround(dockPos.z)));
            if (!w.regionLoaded(at, at + dockRegion.size - glm::ivec3(1))) return fail("where it would land is not loaded");
            if (at.y < w.minY() || at.y + dockRegion.size.y > w.maxY() + 1) return fail("it would leave the world");
            if (!replace) {
                for (int x = 0; x < dockRegion.size.x; ++x)
                    for (int y = 0; y < dockRegion.size.y; ++y)
                        for (int z = 0; z < dockRegion.size.z; ++z) {
                            if (dockRegion.ids[dockRegion.index(x, y, z)] == 0) continue;
                            const glm::ivec3 p = at + glm::ivec3(x, y, z);
                            const BlockId there = w.getBlockAt(p);
                            if (there != 0 && !isFluidBlock(there)) return fail("a block is in the way at " + std::to_string(p.x) + ", " + std::to_string(p.y) + ", " + std::to_string(p.z));
                        }
            }
            bool complete = false;
            w.writeRegion(dockRegion, at, false, &complete);
            if (!complete) return fail("where it would land is not loaded");
            of(h.world).note("docked", h.id);
            of(h.world).remove(h.id);
            return std::make_tuple(sol::make_object(lv, true), sol::make_object(lv, sol::lua_nil));
        },
        "remove", [body, runs](const Handle& h) { runs("assembly:remove"); body(h, "assembly:remove"); return of(h.world).remove(h.id); });

    auto wrap = [](World* w, uint32_t id) { return Handle{ w, id }; };
    auto fail = [](sol::state_view lv, const std::string& why) {
        return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, why));
    };

    // The blocks of cells leave the world, kept in a region the size of their bounding box
    auto liftCells = [world, runs, wrap, fail, applyOpts](sol::state_view lv, const std::vector<glm::ivec3>& cells, const std::string& tag, sol::optional<sol::table> opts, const char* what) {
        World* w = world(what);
        runs(what);
        if (cells.empty()) return fail(lv, "no blocks to lift");
        if (cells.size() > kMaxCells) return fail(lv, "too big for an assembly (" + std::to_string(kMaxCells) + " blocks at most)");
        glm::ivec3 mn = cells[0], mx = cells[0];
        for (const auto& c : cells) { mn = glm::min(mn, c); mx = glm::max(mx, c); }
        const glm::ivec3 size = mx - mn + glm::ivec3(1);
        if (!Region::validSize(size) || static_cast<size_t>(size.x) * size.y * size.z > kMaxCells) return fail(lv, "that box is too big for an assembly");
        if (!w->regionLoaded(mn, mx)) return fail(lv, "those blocks are not loaded");
        Region whole;
        std::string why;
        if (!w->readRegion(mn, mx, whole, why)) return fail(lv, why);
        Region kept;
        kept.resize(size);
        size_t n = 0;
        for (const auto& c : cells) {
            const glm::ivec3 l = c - mn;
            const size_t i = whole.index(l.x, l.y, l.z);
            if (whole.ids[i] == 0 || kept.ids[i] != 0) continue;
            kept.ids[i] = whole.ids[i];
            kept.metas[i] = whole.metas[i];
            const auto t = whole.texts.find(static_cast<uint32_t>(i));
            if (t != whole.texts.end()) kept.texts[static_cast<uint32_t>(i)] = t->second;
            ++n;
        }
        if (n == 0) return fail(lv, "there are no blocks there to lift");
        std::string err;
        Body* b = of(w).create(std::move(kept), glm::vec3(mn), err);
        if (!b) return fail(lv, err);
        if (!tag.empty()) b->tag = tag.substr(0, 64);
        applyOpts(*b, opts, what);
        // they leave the world now (a body of the same blocks takes their place)
        for (const auto& c : cells) {
            if (w->getBlockAt(c) == 0) continue;
            w->setBlockWithMetaAt(c, 0, 0);
            if (w->getBlockTextAt(c)) w->clearBlockTextAt(c);
        }
        return std::make_tuple(sol::make_object(lv, wrap(w, b->id)), sol::make_object(lv, sol::lua_nil));
    };
    auto tagOf = [](sol::optional<sol::table> opts) { return opts ? (*opts)["tag"].get_or(std::string()) : std::string(); };

    api["lift"] = [liftCells, cellFrom, tagOf](sol::object a, sol::object b, sol::optional<sol::table> opts, sol::this_state ts) {
        sol::state_view lv(ts);
        const glm::ivec3 p = cellFrom(a, "assembly.lift"), q = cellFrom(b, "assembly.lift");
        const glm::ivec3 mn = glm::min(p, q), mx = glm::max(p, q);
        const glm::ivec3 size = mx - mn + glm::ivec3(1);
        if (static_cast<size_t>(size.x) * size.y * size.z > kMaxCells) return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, std::string("that box is too big for an assembly")));
        std::vector<glm::ivec3> cells;
        cells.reserve(static_cast<size_t>(size.x) * size.y * size.z);
        for (int x = mn.x; x <= mx.x; ++x)
            for (int y = mn.y; y <= mx.y; ++y)
                for (int z = mn.z; z <= mx.z; ++z) cells.emplace_back(x, y, z);
        return liftCells(lv, cells, tagOf(opts), opts, "assembly.lift");
    };
    api["lift_cells"] = [liftCells, cellFrom, tagOf](sol::table list, sol::optional<sol::table> opts, sol::this_state ts) {
        sol::state_view lv(ts);
        std::vector<glm::ivec3> cells;
        for (size_t i = 1; i <= list.size(); ++i) {
            cells.push_back(cellFrom(list[i], "assembly.lift_cells"));
            if (cells.size() > kMaxCells) break;
        }
        return liftCells(lv, cells, tagOf(opts), opts, "assembly.lift_cells");
    };
    api["create"] = [world, runs, wrap, fail, num, tagOf, applyOpts](sol::object st, double x, double y, double z, sol::optional<sol::table> opts, sol::this_state ts) {
        sol::state_view lv(ts);
        World* w = world("assembly.create");
        runs("assembly.create");
        if (!st.is<Region>()) throw sol::error("assembly.create(structure, x, y, z): the first argument is a structure (structure.read / structure.load)");
        std::string why;
        Body* b = of(w).create(Region(st.as<Region>()), glm::vec3(num(x, "assembly.create"), num(y, "assembly.create"), num(z, "assembly.create")), why);
        if (!b) return fail(lv, why);
        const std::string tag = tagOf(opts);
        if (!tag.empty()) b->tag = tag.substr(0, 64);
        applyOpts(*b, opts, "assembly.create");
        return std::make_tuple(sol::make_object(lv, wrap(w, b->id)), sol::make_object(lv, sol::lua_nil));
    };
    api["get"] = [worldNow, wrap](uint32_t id, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        World* w = worldNow ? worldNow() : nullptr;
        if (!w || !of(w).get(id)) return sol::make_object(lv, sol::lua_nil);
        return sol::make_object(lv, wrap(w, id));
    };
    api["list"] = [worldNow, wrap](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        World* w = worldNow ? worldNow() : nullptr;
        if (!w) return out;
        int i = 1;
        for (const auto& b : of(w).all()) out[i++] = wrap(w, b->id);
        return out;
    };
    // assembly.defaults({ gravity = 9.8, carries = false, ... }) what assemblies made from now on start with; assembly.defaults() reads them
    api["defaults"] = [world, runs, setOption, optionOf](sol::optional<sol::table> t, sol::this_state ts) {
        sol::state_view lv(ts);
        World* w = world("assembly.defaults");
        Set& set = of(w);
        if (t) {
            runs("assembly.defaults");
            for (const char* n : kOptionNames) { sol::object v = (*t)[n]; if (v.valid() && v.get_type() != sol::type::lua_nil) setOption(set.defaults, n, v, "assembly.defaults"); }
        }
        sol::table out = lv.create_table();
        for (const char* n : kOptionNames) out[n] = optionOf(set.defaults, n, lv);
        return out;
    };
    // assembly.poll() -> { { kind = "created"|"removed"|"docked"|"blocked", id = n, axis = "x"|"y"|"z" (blocked) }, ... } what happened since the last call
    // (lualib/assembly_events.lua turns them into events: events.on("assembly_blocked", fn))
    api["poll"] = [world, runs](sol::this_state ts) {
        sol::state_view lv(ts);
        World* w = world("assembly.poll");
        runs("assembly.poll");
        sol::table out = lv.create_table();
        int i = 1;
        for (const Event& e : of(w).takeEvents()) {
            sol::table t = lv.create_table();
            t["kind"] = e.kind;
            t["id"] = e.id;
            if (e.axis >= 3) t["axis"] = "spin"; else if (e.axis >= 0) t["axis"] = std::string(1, "xyz"[e.axis]);
            out[i++] = t;
        }
        return out;
    };
    api["count"] = [worldNow]() { World* w = worldNow ? worldNow() : nullptr; return w ? of(w).size() : size_t(0); };
    api["at"] = [worldNow, wrap](double x, double y, double z, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        World* w = worldNow ? worldNow() : nullptr;
        if (!w) return sol::make_object(lv, sol::lua_nil);
        glm::ivec3 c;
        for (const auto& b : of(w).all())
            if (b->cellAt(static_cast<float>(x), static_cast<float>(y), static_cast<float>(z), c)) return sol::make_object(lv, wrap(w, b->id));
        return sol::make_object(lv, sol::lua_nil);
    };
}

}  // namespace assembly
