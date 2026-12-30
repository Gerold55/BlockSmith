// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// The Lua setup of the dedicated server, split out of ServerMain.cpp so that each half compiles in a lot less memory.

#include "ServerShared.h"
#include "AssemblyLua.h"
#include "BasicMapgen.h"
#include "Diagnostics.h"
#include "CaveLua.h"
#include "NoiseLua.h"
#include "BlockDefs.h"
#include "DimensionsLua.h"
#include "BlockTextLua.h"
#include "BlockDataLua.h"
#include "BlockStateLua.h"
#include "BlockSearch.h"
#include "ModApi.h"
#include "MultiblockLua.h"
#include "BlockUpdates.h"
#include "WorldFiles.h"
#include "TerrainPasses.h"

#include <sol/sol.hpp>
#include <cstdio>
#include <algorithm>
#include <atomic>
#include <cctype>
#include <memory>
#include <chrono>
#include <csignal>
#include <deque>
#include <filesystem>
#include <fstream>
#ifndef _WIN32
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <cerrno>
#include <cstring>
#endif
#include <iomanip>
#include <iostream>
#include <iterator>
#include <map>
#include <mutex>
#include <random>
#include <ctime>
#include <set>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace bssrv {

// ===========================================================================
// Lua for mods, without the parts that only make sense in a game window
// ===========================================================================
static const char* kNoopLua = R"(
local function noop_table()
    local t = {}
    return setmetatable(t, {
        __index = function(_, _) return noop_table() end,
        __call = function() return nil end,
    })
end
_server_noop = noop_table
for _, name in ipairs({ "ui", "hotbar", "sky", "clouds", "fog", "underwater", "menu", "sound", "remote" }) do
    _G[name] = noop_table()
end
-- The data-file reader is real on the server too (lang, trees and advancements read their .json files with it);
-- it must be set before the fallback below, which would otherwise answer it with a function that returns nothing.
if rawget(engine, "read_mod_file") == nil and structure and structure.read_mod_file then
    engine.read_mod_file = structure.read_mod_file
end
local function fallback(t)
    return setmetatable(t, { __index = function(_, _) return function() return nil end end })
end
fallback(engine)
fallback(world)
fallback(chat)
)";

// The folders a mod's Lua may read (LuaSandbox): the game's folder, the global mods folder(s)
// and the shared module folders (lualib/ next to mods/, and games/<game>/lualib/)
std::vector<fs::path> serverModRoots(const std::string& game) {
    std::vector<fs::path> modRoots;
    for (const std::string& p : {std::string("mods"), std::string("../mods"), std::string("../../mods"),
                                 "games/" + game + "/mods", "../../games/" + game + "/mods"}) {
        std::error_code ec;
        if (fs::is_directory(p, ec)) modRoots.push_back(p);
    }
    return modRoots;
}

void installSandbox(sol::state& lua, const std::string& game) {
    std::vector<fs::path> modRoots = serverModRoots(game), libs;
    for (const std::string& p : {std::string("lualib"), std::string("../lualib"), std::string("../../lualib"),
                                 "games/" + game + "/lualib", "../../games/" + game + "/lualib"}) {
        std::error_code ec;
        if (fs::is_directory(p, ec)) libs.push_back(p);
    }
    luasandbox::install(lua, { findFolder("games/" + game) }, modRoots, libs);
}

// worker = true: a Lua state for a world generator thread. Same mods, but nothing in it
// may touch the world or the block list (the main thread owns those), and it stays quiet.
void setupLua(sol::state& lua, ServerContext& ctx, bool worker) {
    lua.open_libraries(sol::lib::base, sol::lib::package, sol::lib::math, sol::lib::string, sol::lib::table,
                       sol::lib::coroutine, sol::lib::utf8);
    // every Lua error the server catches: with its Lua stack (world-generator threads: once their
    // mods have loaded - see the generator below)
    if (!worker) diag::installLuaTraceback(lua.lua_state());
    installSandbox(lua, ctx.config->game);        // require / dofile only inside mods and lualib
    luasandbox::installTimeLimitHook(lua);
    if (worker) lua["print"] = [](sol::variadic_args) {};
    else {
        // print() through std::cout, so it shows above the console prompt instead of through it
        lua["print"] = [](sol::variadic_args va, sol::this_state ts) {
            sol::state_view lv(ts);
            sol::protected_function tostr = lv["tostring"];
            std::string line;
            for (auto v : va) {
                if (!line.empty()) line += "\t";
                auto r = tostr(v.get<sol::object>());
                line += r.valid() ? r.get<std::string>() : std::string("?");
            }
            std::cout << line << std::endl;
        };
    }

    lua.new_usertype<ChunkData>("Chunk",
        "set_block", &ChunkData::setBlock, "setBlock", &ChunkData::setBlock,
        "get_block", &ChunkData::getLocalBlock, "getBlock", &ChunkData::getLocalBlock,
        "set_block_with_meta", &ChunkData::setBlockWithMeta, "keep_caves_out", &ChunkData::keepCavesOut, "keep", &ChunkData::keep,
        "skip_terrain_passes", &ChunkData::skipPasses, "set_terrain_tag", &ChunkData::setTerrainTag, "set_terrain_ore_scale", &ChunkData::setOreScale,
        "set_metadata", &ChunkData::setMetadata, "get_metadata", &ChunkData::getLocalMetadata,
            // chunk:set_tint(x, z, r, g, b [, "grass" | "foliage"]) - biome colour (0..255 or 0..1)
            "set_tint", [](ChunkData& c, int x, int z, float r, float g, float b, sol::optional<std::string> channel) {
                const bool bytes = r > 1.0f || g > 1.0f || b > 1.0f;
                auto to8 = [bytes](float v) { return static_cast<uint32_t>(std::clamp(bytes ? v : v * 255.0f, 0.0f, 255.0f)); };
                c.setColumnTint(x, z, (to8(r) << 16) | (to8(g) << 8) | to8(b), channel && *channel == "foliage" ? 1 : 0);
            }
    );

    auto engine = lua.create_named_table("engine");
    // engine.clock(): seconds since start, monotonic. Mods have no `os`, so this is their stopwatch (same call as in the game).
    engine["clock"] = []() {
        static const auto t0 = std::chrono::steady_clock::now();
        return std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    };
    if (worker) {
        engine["register_block"] = [](sol::variadic_args) {};   // already registered by the main thread
    } else {
        engine["register_block"] = [](const std::string& name, float r, float g, float b, sol::object tex,
                                      sol::object overlay, sol::optional<sol::table> props) {
            registerBlockDefinition(name, r, g, b, tex, overlay, props, [](const std::string&) { return -1; });
        };
    }
    engine["get_block_id"] = [](const std::string& name) { return BlockRegistry::getInstance().getBlockId(name); };
    // engine.is_placeable(name): a block (not a tool or other flat item) that can be put down in the world. A machine (a dispenser) asks it.
    engine["is_placeable"] = [](const std::string& name) {
        auto& reg = BlockRegistry::getInstance();
        const BlockId id = reg.getBlockId(name);
        if (id == 0) return false;
        const BlockProperty& b = reg.getBlock(id);
        return b.inventoryImage.empty() || b.placeable;
    };
    // engine.list_blocks() -> { "stone", "dirt", ... } every registered block (and item): the same list the game gives
    engine["list_blocks"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table t = lv.create_table();
        auto& reg = BlockRegistry::getInstance();
        int n = 1;
        for (size_t id = 1; id < reg.getAllBlocks().size(); ++id) {
            const auto& b = reg.getBlock(static_cast<BlockId>(id));
            if (!b.name.empty() && b.name != "air" && reg.getBlockId(b.name) == id) t[n++] = b.name;
        }
        return t;
    };
    // The engine modules that need no window (mod APIs, model helpers): mods that run here see the same
    // engine.register_api / get_api / has_api as in the game. (Models are drawn by the client: nothing to do for them here.)
    engine["register_model"] = [](sol::variadic_args) { return true; };
    engine["start_block_timer"] = [](sol::variadic_args) {};      // node timers run where the world is played
    engine["call_block_callback"] = [](sol::variadic_args) {};
    if (!worker) {
        modapi::Host& mh = modapi::host();
        mh.lua = &lua;
        mh.world = []() -> World* { return nullptr; };
        mh.player = []() -> Player* { return nullptr; };
        mh.hotbar = []() -> Hotbar* { return nullptr; };
        mh.registerKeybind = [](const std::string&, const std::string&, int) { return false; };
        mh.isKeybindDown = [](const std::string&) { return false; };
        modapi::installAll(engine);
    } else {
        engine["register_api"] = [](sol::variadic_args) { return true; };
        engine["translate_block_model"] = [](sol::optional<sol::table> t, sol::this_state ts) { return t ? *t : sol::state_view(ts).create_table(); };
    }
    if (worker) {
        engine["set_block"] = [](sol::variadic_args) {};
        engine["get_block_name"] = [](sol::variadic_args) { return std::string("air"); };
        engine["get_metadata"] = [](sol::variadic_args) { return 0; };
        engine["set_block_meta"] = [](sol::variadic_args) {};
        for (const char* n : { "register_multiblock", "place_multiblock", "can_place_multiblock", "multiblock_info" })
            engine[n] = [](sol::variadic_args) { return sol::lua_nil; };   // (the main state does these)
        engine["facing_from_yaw"] = [](double) { return 0; };
    } else {
        engine["get_metadata"] = [&ctx](int x, int y, int z) -> int {
            return ctx.here()->getMetadataAt(glm::ivec3(x, y, z));
        };
        engine["set_block_meta"] = [&ctx](int x, int y, int z, const std::string& name, int meta) {
            ctx.here()->setBlockWithMetaAt(glm::ivec3(x, y, z), BlockRegistry::getInstance().getBlockId(name),
                                          static_cast<uint8_t>(meta & 0xFF));
        };
        engine["is_opaque"] = [&ctx](int x, int y, int z) {      // (see the game's engine.is_opaque)
            const BlockId id = ctx.here()->getBlockAt(glm::ivec3(x, y, z));

            if (id == 0 || FluidRegistry::get().forBlock(id)) return false;
            const auto& b = BlockRegistry::getInstance().getBlock(id);
            return b.isWalkable && !b.isTransparent && !b.isCutout;
        };
        multiblock::install(engine, [&ctx]() { return ctx.here(); });   // multi-part blocks (MultiblockLua.h)
        engine["is_replaceable"] = [&ctx](int x, int y, int z) {
            const BlockId id = ctx.here()->getBlockAt(glm::ivec3(x, y, z));

            if (id == 0) return true;
            const auto& prop = BlockRegistry::getInstance().getBlock(id);
            return FluidRegistry::get().forBlock(id) != nullptr || prop.pattern == "plantlike";
        };
        engine["set_block"] = [&ctx](int x, int y, int z, const std::string& name) {
            ctx.here()->setBlockAt(glm::ivec3(x, y, z), BlockRegistry::getInstance().getBlockId(name));
        };
        // engine.find_blocks(x1, y1, z1, x2, y2, z2, name [, max]) -> { {x,y,z}, ... }: the same search as in the game (BlockSearch.h)
        engine["find_blocks"] = [&ctx](int x1, int y1, int z1, int x2, int y2, int z2, const std::string& name,
                                       sol::optional<int> maxCount, sol::this_state ts) {
            return blocksearch::findInBox(sol::state_view(ts), ctx.here(), x1, y1, z1, x2, y2, z2, name, maxCount.value_or(4096));
        };
        engine["find_block"] = [&ctx](sol::table names, int x, int y, int z, int radius, sol::this_state ts) {
            sol::variadic_results out;
            std::vector<BlockId> ids;
            for (const auto& kv : names) {
                if (!kv.second.is<std::string>()) continue;
                const BlockId id = BlockRegistry::getInstance().getBlockId(kv.second.as<std::string>());
                if (id != 0) ids.push_back(id);
            }
            glm::ivec3 at;
            if (ctx.here()->findNearestBlock(ids, glm::ivec3(x, y, z), radius, at))
                for (const int v : {at.x, at.y, at.z}) out.push_back({ts, sol::in_place, v});
            return out;
        };
        engine["get_block_name"] = [&ctx](int x, int y, int z) -> std::string {
            const BlockId id = ctx.here()->getBlockAt(glm::ivec3(x, y, z));

            return id == 0 ? std::string("air") : BlockRegistry::getInstance().getBlock(id).name;
        };
    }
    engine["is_server"] = []() { return true; };
    engine["get_date"] = [](sol::this_state ts) {                 // (this computer's local date)
        const std::time_t now = std::time(nullptr);
        std::tm tm{};
#if defined(_WIN32)
        localtime_s(&tm, &now);
#else
        localtime_r(&now, &tm);
#endif
        sol::state_view lv(ts);
        return lv.create_table_with("year", tm.tm_year + 1900, "month", tm.tm_mon + 1, "day", tm.tm_mday, "hour", tm.tm_hour);
    };
    if (!worker) {
        // Mod storage, saved with the world (like engine.get_storage in singleplayer)
        engine["get_storage"] = [&ctx](const std::string& key, sol::this_state ts) -> sol::object {
            const auto it = ctx.storage.find(key);
            if (it == ctx.storage.end()) return sol::make_object(ts, sol::lua_nil);
            return sol::make_object(ts, it->second);
        };
        engine["set_storage"] = [&ctx](const std::string& key, sol::optional<std::string> value) {
            if (value) ctx.storage[key] = *value; else ctx.storage.erase(key);
            ctx.storageDirty = true;
        };
        ctx.api.addFunctions(engine);             // players: get_online_players, kick_player...
        worldfiles::install(engine, [&ctx]() { return ctx.worldDir; });
        // block text (signs): get / set where the world runs; the server has no player of its own
        blocktext::install(engine, [&ctx]() { return ctx.here(); }, []() { return true; }, nullptr);
        blockstate::install(engine, [&ctx]() { return ctx.here(); });   // BlockStateLua.h
        blockdata::install(engine, [&ctx]() { return ctx.here(); }, []() { return true; });   // BlockDataLua.h
        noiselua::install(lua);
        blockupdates::install(engine, [&ctx]() { return ctx.here(); }, lua);   // BlockUpdates.h
    } else {
        engine["get_storage"] = [&ctx](const std::string& key, sol::this_state ts) -> sol::object {
            const auto it = ctx.generatorStorage.find(key);
            if (it == ctx.generatorStorage.end()) return sol::make_object(ts, sol::lua_nil);
            return sol::make_object(ts, it->second);
        };
        engine["set_storage"] = [](sol::variadic_args) {};
        // generators may read the world's own files (read only), as they can in the game
        worldfiles::install(engine, [&ctx]() { return ctx.worldDir; });
        engine["get_active_world"] = [&ctx]() { return std::filesystem::path(ctx.worldDir).filename().string(); };
        engine["world_session"] = []() { return 1; };     // (a server opens one world, once)
    }
    engine["get_player_name"] = [&ctx]() { return ctx.config->name; };
    engine["send_chat"] = [&ctx](const std::string& text) {
        ctx.server->broadcastMessage("[Server] " + text, glm::vec3(1.0f));
        return true;
    };
    engine["get_game_info"] = [&ctx, &lua]() {
        sol::table t = lua.create_table();
        t["selected"] = ctx.game.folder;
        t["loaded"] = ctx.game.folder;
        t["title"] = ctx.game.title;
        t["can_play"] = true;
        return t;
    };

    auto world = lua.create_named_table("world");
    // Editing in boxes: copying, filling, moving builds (StructureAPI.h)
    structure::install(lua, [&ctx]() { return ctx.here(); }, []() { return true; },
                       [&ctx]() { return fs::path("schematics") / ctx.game.folder; });   // (every world of this game)
    assembly::install(lua, [&ctx]() { return ctx.here(); }, []() { return true; });   // blocks that move as one thing (AssemblyLua.h)
    world["get_falling_blocks"] = [&ctx](sol::this_state ts) {
        // world.get_falling_blocks() -> { { name, x, y, z }, ... }: sand, gravel... in the air now.
        // x, y, z: the block's bottom corner (y has a fraction while it falls)
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        if (ctx.world) {
            int i = 1;
            for (const auto& f : ctx.here()->fallingBlocks()) {
                sol::table t = lv.create_table();
                t["name"] = BlockRegistry::getInstance().getBlock(f.id).name;
                t["x"] = f.pos.x; t["y"] = f.pos.y; t["z"] = f.pos.z;
                out[i++] = t;
            }
        }
        return out;
    };
    world["set_render_distance"] = [](int) {};
    world["get_render_distance"] = [&ctx]() { return ctx.config->viewDistance; };
    world["set_load_budget"] = [&ctx](float ms) { ctx.world->setLoadBudgetMs(ms); };
    world["set_mesh_budget"] = [](float) {};
    world["get_loaded_chunks"] = [&ctx]() { return static_cast<int>(ctx.world->loadedChunkCount()); };
    world["get_pending_chunks"] = [&ctx]() { return static_cast<int>(ctx.world->pendingLoadCount()); };
    world["get_caves_enabled"] = []() { return CaveGenerator::isEnabled(); };
    world["set_caves_enabled"] = [](bool on) { CaveGenerator::setEnabled(on); };
    // Mods also run on the world generator threads: only the main copy changes the settings
    if (worker) world["set_cave_settings"] = [](sol::variadic_args) {};
    else world["set_cave_settings"] = [](sol::table t) { applyCaveSettings(t); };
    // world.set_height / world.set_terrain (api/TerrainPasses.h): the main state sets them, generator states only read
    if (worker) { world["set_height"] = [](sol::variadic_args) {}; world["set_terrain"] = [](sol::variadic_args) {}; }
    else { world["set_height"] = [](int lo, int hi) { worldheight::set(lo, hi); }; world["set_terrain"] = [](sol::table t) { terrain::set(t); }; }
    world["get_height"] = []() { return std::make_tuple(worldheight::overworld().lo, worldheight::overworld().hi); };
    world["get_old_terrain"] = [](int cx, int cz, sol::this_state ts) { return terrain::oldTerrain(cx, cz, ts); };
    world["get_cave_settings"] = [](sol::this_state ts) { return caveSettingsTable(ts); };

    auto chat = lua.create_named_table("chat");
    chat["register_command"] = [&ctx](const std::string& name, sol::optional<std::string> usage,
                                      sol::optional<std::string> description) {
        for (const auto& c : ctx.modCommands) if (c.name == name) return;
        ctx.modCommands.push_back({name, usage.value_or("/" + name), description.value_or("")});
    };
    chat["send"] = [&ctx](const std::string& text, sol::optional<float> r, sol::optional<float> g,
                          sol::optional<float> b) {
        ctx.server->broadcastMessage(text, glm::vec3(r.value_or(1.0f), g.value_or(1.0f), b.value_or(0.6f)));
    };

    // Fluids: engine.register_fluid etc. Not on generator threads: the fluid registry is
    // shared, and the main state already registered everything.
    if (!worker) addFluidLuaApi(lua, engine, [&ctx]() { return ctx.here(); });

    // Shared values: the server decides (e.g. the weather) and every player gets them
    engine["is_authority"] = []() { return true; };
    engine["set_shared"] = [&ctx](const std::string& key, const std::string& value) {
        if (key.empty() || !ctx.server) return false;
        const auto& now = ctx.server->shared();
        const auto it = now.find(key);
        if (it != now.end() && it->second == value) return true;
        ctx.server->setShared(key, value);
        ctx.sharedChanged.push_back(key);
        return true;
    };
    engine["get_shared"] = [&ctx](const std::string& key) -> std::string {
        if (!ctx.server) return "";
        const auto it = ctx.server->shared().find(key);
        return it == ctx.server->shared().end() ? std::string() : it->second;
    };
    engine["is_outdoors"] = [&ctx](int x, int y, int z) {
        return ctx.world && ctx.here()->hasSkyAbove(glm::ivec3(x, y, z));
    };

    if (worker) {
        // Generator threads must not touch the network either (only the main thread may)
        engine["send_chat"] = [](sol::variadic_args) { return false; };
        chat["send"] = [](sol::variadic_args) {};
        world["get_falling_blocks"] = [](sol::this_state ts) { return sol::state_view(ts).create_table(); };
    }
    dims::installLua(lua);   // dimensions.register / get / list (before the noop fallbacks)
    lua.script(kNoopLua);
    if (!worker) {
        // The time of day is the server's: sky.get_time / set_time and friends work here (the
        // rest of sky.* is the game's drawing, and does nothing on a server)
        sol::table sky = lua["sky"];
        sky["get_time"] = [&ctx]() { return ctx.clock ? ctx.clock->time() : 0.75; };
        sky["set_time"] = [&ctx](double t, sol::optional<bool> forward) {
            if (ctx.clock && std::isfinite(t)) ctx.clock->setTimeOfDay(t, forward.value_or(false));
        };
        sky["add_time"] = [&ctx](double hours) {
            if (ctx.clock && std::isfinite(hours)) ctx.clock->total = std::max(0.0, ctx.clock->total + hours / 24.0);
        };
        sky["get_day"] = [&ctx]() { return ctx.clock ? static_cast<double>(ctx.clock->day()) : 0.0; };
        sky["get_clock"] = [&ctx]() { return ctx.clock ? ctx.clock->clock() : std::string("12:00"); };
        sky["set_time_speed"] = [&ctx](double v) { if (ctx.clock && std::isfinite(v)) ctx.clock->speed = std::clamp(v, 0.0, 1000.0); };
        sky["get_time_speed"] = [&ctx]() { return ctx.clock ? ctx.clock->speed : 1.0; };
        sky["set_day_length"] = [&ctx](double sec) { if (ctx.clock && std::isfinite(sec)) ctx.clock->secondsPerDay = std::clamp(sec, 10.0, 1.0e7); };
        sky["get_day_length"] = [&ctx]() { return ctx.clock ? ctx.clock->secondsPerDay : 1200.0; };
    }
    // engine.get_block_def(name): the same table the game gives (hardness, tool, needs_tool, drops...). The server needs it to decide
    // what a broken block gives a player whose inventory it keeps (lualib/pinv.lua). Set last, so nothing earlier replaces it.
    engine["get_block_def"] = [](const std::string& name, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        auto& reg = BlockRegistry::getInstance();
        const BlockId id = reg.getBlockId(name);
        if (id == 0) return sol::make_object(lv, sol::lua_nil);
        const BlockProperty& b = reg.getBlock(id);
        sol::table t = lv.create_table();
        t["name"] = b.name;
        t["hardness"] = blockHardness(b);
        t["tool"] = blockTool(b);
        t["needs_tool"] = blockNeedsTool(b);
        t["drops"] = b.dropsSet ? b.drops : b.name;
        t["pick"] = b.pick.empty() ? b.name : b.pick;
        t["tool_type"] = b.toolType;
        t["tool_speed"] = b.toolSpeed;
        t["solid"] = b.isWalkable;
        t["item"] = !b.inventoryImage.empty();
        t["placeable"] = b.inventoryImage.empty() || b.placeable;
        return t;
    };
    basic_mapgen::installLuaApi(lua);
}

}  // namespace bssrv
