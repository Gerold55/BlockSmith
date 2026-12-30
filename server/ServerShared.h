// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// The types and functions the two halves of the dedicated server share (server/ServerMain.cpp and server/ServerLua.cpp).
#pragma once
#include "Vfs.h"   // v44: the game pack
#include "World.h"
#include "DimensionWorlds.h"
#include "Dimensions.h"
#include "DayTime.h"
#include "Net.h"
#include "UpdateCheck.h"
#include "ClientModRules.h"
#include "ServerLuaApi.h"

#include <sol/sol.hpp>
#include <filesystem>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

namespace voice { class Server; }
namespace bssrv {
namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

// ===========================================================================
// Games (any game made with the engine: games/<folder>/game.conf)
// ===========================================================================
struct GameInfo {
    std::string folder;
    std::string title;
    std::string description;
};

// ===========================================================================
// Settings (server.conf)
// ===========================================================================
struct ServerConfig {
    std::string name = "BlockSmith Server";
    std::string motd = "{gold}{b}A BlockSmith server{/b}{n}{gray}Running on a dedicated server";
    std::string icon = "server_icon.png";
    std::string game = "craft_and_ruin";
    std::string world = "world";
    std::string seed;
    int port = 30000;
    int maxPlayers = 50;
    int viewDistance = 8;
    int spawnX = 8, spawnZ = 8;
    std::string welcome = "{gold}Welcome to the server, {player}!";
    bool whitelist = false;
    bool requirePassword = false;
    std::string gameMode = "survival";   // mode for players who haven't been given another
    int generatorThreads = 0;   // 0 = automatic (CPU cores - 1)
    int spawnRadius = 6;        // chunks kept loaded around the world spawn for good (1..12)
    std::set<std::string> disabledMods;
    int tickRate = 30;
    int autosaveSeconds = 60;
    double dayLengthMinutes = 20.0;   // one whole day (DayTime.h); 'time' in the console
    int spawnProtection = 16;         // blocks around spawn only operators may change (0 = off)
    bool enforceSecureChat = false;   // refuse chat without a good signature
    int opLevel = 4;                  // the level 'op <name>' gives when no level is said (1-4)
    double luaTimeLimit = 5.0;   // seconds one mod event may run before it's stopped (0 = no limit)
    bool remoteContent = true;   // mods may download data (JSON, text, pictures, sounds) - never code
    bool sendMods = true;        // players' games take the mods this server runs (ModSync.h)
    std::string protectGame = "auto";   // true / false / auto (= on when the game comes from a pack): joiners get media only, never scripts
    bool thinClients = true;     // ... and a game that asks may take just the definitions and files, no scripts
    std::vector<std::string> remoteDomains;   // approved besides GitHub
    bool updateCheck = true;                  // look for a newer BlockSmith now and then (data only)
    std::string updateUrl = update::kDefaultUrl;
    ClientModRules clientMods;   // what players' own client mods may do here
};

struct ServerContext {
    World* world = nullptr;                   // the overworld
    DimensionWorlds* dims = nullptr;          // the other dimensions' worlds
    // The world of the dimension code is running in now (Dimensions.h: dims::current())
    World* here() const {
        const std::string& d = dims::current();
        if (d.empty() || !dims) return world;
        World* w = dims->get(d);
        return w ? w : world;
    }
    GameServer* server = nullptr;
    ServerConfig* config = nullptr;
    DayClock* clock = nullptr;                // the time of day (sky.get_time / set_time)
    GameInfo game;
    std::vector<std::string> sharedChanged;   // for on_shared_changed
    struct ModCommand { std::string name, usage, description; };
    std::vector<ModCommand> modCommands;      // chat.register_command (listed by help)
    // engine.get_storage / set_storage: the world's mod_storage.txt (same file as in the game)
    std::map<std::string, std::string> storage;
    std::map<std::string, std::string> generatorStorage;
    bool storageDirty = false;
    std::string worldDir;                      // the world's folder (engine.read_world_data)
    ServerLuaApi api;
};

inline fs::path findFolder(const std::string& rel) {
    for (const std::string& p : {rel, "../" + rel, "../../" + rel}) {
        std::error_code ec;
        if (fs::is_directory(p, ec)) return fs::path(p);
    }
    return fs::path(rel);
}

// (server/ServerLua.cpp)
std::vector<fs::path> serverModRoots(const std::string& game);
void installSandbox(sol::state& lua, const std::string& game);
// worker = true: a Lua state for a world generator thread. Same mods, but nothing in it may touch the world or the block list.
void setupLua(sol::state& lua, ServerContext& ctx, bool worker = false);

// Thin wrappers around the heaviest Lua-binding headers (server/ServerGlue.cpp), so ServerMain.cpp does not have to read them
std::shared_ptr<voice::Server> makeVoiceServer();
void installVoiceLua(sol::state& lua, voice::Server& vs, GameServer& net);
void voiceAttach(GameServer& net, voice::Server& vs);
void voiceTick(GameServer& net, voice::Server& vs, std::set<uint16_t>& known);
void installModInfo(sol::state& lua, const std::vector<fs::path>& modFiles, bool quiet);
void modInfoNotifyLoaded(sol::state& lua);
void installSimpleMapgenFor(sol::state& lua, bool main);

}  // namespace bssrv
