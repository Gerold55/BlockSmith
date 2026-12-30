// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Server-side mod events and functions, the same on the dedicated server (ServerMain.cpp) and
// in the game (main.cpp: singleplayer and hosting a LAN game).
//
// Events (globals a mod may define; chain them like any hook):
//   on_player_join(name, info)          info = { operator, mode, new_account }
//   on_player_hit(attacker, victim, info)   a player hit another (checked); info = { item, distance, dimension, attacker_pos, victim_pos }
//   on_player_leave(name, x, y, z)
//   on_player_chat(name, text) -> false to drop the line, or a string to replace it
//   on_chat_preview(name, text) -> how that line would look (shown to the typer before sending)
//   can_edit_block(name, x, y, z, old_block, new_block, old_meta, new_meta) -> false[, reason] to
//       refuse (asked when the block or its metadata changes)
//   on_block_broken(x, y, z, block, meta, player) / on_block_placed(x, y, z, block, player)
//   on_player_harvest(name, item, x, y, z)   a joined player used `item` (the scythe) on that
//       block: the server works out what it does, from its own world (engine.player_set_block)
//   on_server_start() / on_server_stop()
//   on_mod_message(name, channel, data)   a player's game sent this (engine.send_to_server):
//       text on a named channel, checked for size and flooding. Data only - never run it.
// Each call is time-limited (luasandbox::TimeLimit) and errors are printed once until they change.
//
// Functions (engine.*): get_online_players, get_player_info, message_player, kick_player,
// teleport_player, player_input (held keys + look of a player: riding), set_player_mode, get_player_mode, is_player_operator, get_server_info,
// player_set_block (a change made for a joined player, checked like their own edits),
// send_to_player / send_to_all (mod messages to players' games: on_server_message there).
// Kicks from mods wait until flush() (after the network update), so a mod can never remove a
// player while the server is still handling that player's packet.

#include "AttackCharge.h"
#include "PlayerMovement.h"
#include "GameModesLua.h"   // v43
#include "BlockRulesLua.h"
#include "ClientModSync.h"
#include "BlockCallbacks.h"
#include "LuaSandbox.h"
#include "Net.h"
#include "Dimensions.h"
#include "ChunkTickets.h"   // v66
#include "Block.h"
#include <glm/glm.hpp>
#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <cstdio>
#include <functional>
#include <iostream>
#include <map>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

class ServerLuaApi {
public:
    struct PlayerInfo {
        std::string name;
        std::string dimension;        // "" = the overworld
        glm::vec3 pos{0.0f};
        float yaw = -90.0f, pitch = 0.0f;   // where they look (degrees): yaw 0 = east (+X), -90 = north (-Z); pitch 90 = straight up
        std::string mode;
        bool op = false;
    };

    sol::state* lua = nullptr;
    GameServer* server = nullptr;
    double timeLimit = 5.0;   // seconds per event call (<= 0: none)
    bool dedicated = false;
    cmsync::Server clientMods;     // clientmods/ for the players who join (the dedicated server only)

    // Who is an operator (dedicated: ops.txt). Required.
    std::function<bool(const std::string&)> isOperator;
    // The local player (singleplayer / LAN host); not set on the dedicated server
    std::function<bool(PlayerInfo&)> localPlayer;
    std::function<void(const std::string&, const glm::vec3&)> localMessage;
    std::function<void(const glm::vec3&)> localTeleport;
    // The local player's held movement keys (MoveInput bits)
    std::function<uint8_t()> localKeys;
    // Dimensions: send a player to a dimension (the owner moves the local player, or asks the
    // server); make sure a dimension's world is loaded (dimensions.run_in)
    std::function<bool(const std::string& name, const std::string& dimension, const glm::vec3& pos)> changeDimension;
    std::function<bool(const std::string& dimension)> loadDimension;
    // Loads (or generates) the chunks within `radius` blocks of x, z in a dimension, now
    std::function<bool(const std::string& dimension, int x, int z, int radius)> loadArea;
    // A mod message for the local player's own game (its on_server_message). Returns whether
    // it was accepted (false: its queue is full, and the message is dropped).
    std::function<bool(const std::string& channel, const std::string& data)> localModMessage;
    // Dedicated server: remember a mode set by a mod (gamemodes.txt)
    std::function<void(const std::string&, const std::string&)> rememberMode;
    // engine.get_server_info() fields
    std::function<void(sol::table&)> fillServerInfo;
    // Hurt a player (their game decides: the survival mod's damage) / give them a push
    std::function<void(const std::string& name, float amount, const std::string& reason)> damagePlayer;
    std::function<bool(const std::string& name, const glm::vec3& velocity)> pushPlayer;
    std::function<bool(const std::string& name, float speed, float jump, float gravity, float swim, float lift, float maxFall)> setPhysics;
    std::function<bool(const std::string& name, float size, float step)> setBody;
    std::function<bool(const std::string& name, bool on)> setGliding;

    // ---- Events ----
    void playerJoined(const std::string& name, bool newAccount = false) {
        call("on_player_join", [](sol::protected_function_result&) {}, name, infoTable(name, newAccount));
    }
    void playerLeft(const std::string& name, const glm::vec3& pos) {
        call("on_player_leave", [](sol::protected_function_result&) {}, name, pos.x, pos.y, pos.z);
    }
    // false = drop the line; text may be replaced
    bool chat(const std::string& name, std::string& text) {
        bool keep = true;
        call("on_player_chat", [&](sol::protected_function_result& r) {
            if (r.return_count() < 1) return;
            const sol::object v = r.get<sol::object>(0);
            if (v.get_type() == sol::type::boolean && !v.as<bool>()) keep = false;
            else if (v.get_type() == sol::type::string) text = v.as<std::string>();
        }, name, text);
        return keep;
    }
    // Chat preview: on_chat_preview(name, text) -> how the line would look, or nothing
    bool previewsChat() {
        if (!lua) return false;
        return sol::state_view(*lua)["on_chat_preview"].get_type() == sol::type::function;
    }
    std::string chatPreview(const std::string& name, const std::string& text) {
        std::string look;
        call("on_chat_preview", [&](sol::protected_function_result& r) {
            if (r.return_count() < 1) return;
            const sol::object v = r.get<sol::object>(0);
            if (v.get_type() == sol::type::string) look = v.as<std::string>();
        }, name, text);
        return look;
    }
    // A player hit another player (the server checked it: same dimension, in reach, not too fast): on_player_hit(attacker,
    // victim, info), info = { item, distance, dimension, attacker_pos = {x,y,z}, victim_pos = {x,y,z} }. Without that function,
    // nothing happens: what a hit does (damage, knockback, teams, protection) is the game's rules (lualib/pvp.lua is one).
    void playerHit(const std::string& attacker, const std::string& victim, const std::string& item,
                   const glm::vec3& aPos, const glm::vec3& vPos, const std::string& dimension) {
        if (!lua) return;
        sol::state_view lv(*lua);
        sol::table info = lv.create_table();
        info["item"] = item;
        info["charge"] = attackcharge::current;
        info["dimension"] = dimension;
        info["distance"] = glm::distance(aPos, vPos);
        info["attacker_pos"] = lv.create_table_with("x", aPos.x, "y", aPos.y, "z", aPos.z);
        info["victim_pos"] = lv.create_table_with("x", vPos.x, "y", vPos.y, "z", vPos.z);
        call("on_player_hit", [](sol::protected_function_result&) {}, attacker, victim, info);
    }
    // "" = allowed; a reason (or GameServer::kSilentRefusal) = refused
    std::string canEdit(const std::string& name, const glm::ivec3& pos, BlockId oldId, uint8_t oldMeta,

                        BlockId newId, uint8_t newMeta) {

        std::string refusal;
        auto& reg = BlockRegistry::getInstance();
        // the block's own can_dig(pos, player): false refuses a break
        if (newId == 0 && oldId != 0 && lua && !blockcb::canDig(*lua, pos, blockName(reg, oldId), name)) return GameServer::kSilentRefusal;
        call("can_edit_block", [&](sol::protected_function_result& r) {
            if (r.return_count() < 1) return;
            const sol::object v = r.get<sol::object>(0);
            if (v.get_type() != sol::type::boolean || v.as<bool>()) return;   // nil / true: allowed
            refusal = GameServer::kSilentRefusal;
            if (r.return_count() >= 2 && r.get<sol::object>(1).get_type() == sol::type::string) {
                refusal = r.get<std::string>(1);
                if (refusal.empty()) refusal = GameServer::kSilentRefusal;
            }
        }, name, pos.x, pos.y, pos.z, blockName(reg, oldId), blockName(reg, newId),
           static_cast<int>(oldMeta), static_cast<int>(newMeta));
        return refusal;
    }
    // A change was made by `name` ("" = not a player): on_block_broken / on_block_placed
    void edited(const std::string& name, const glm::ivec3& pos, BlockId oldId, BlockId newId, uint8_t meta = 0) {

        auto& reg = BlockRegistry::getInstance();
        sol::object who = name.empty() ? sol::make_object(*lua, sol::lua_nil) : sol::make_object(*lua, name);
        // The block's own callbacks (BlockCallbacks.h). The server learns of a change after it is made, so on_destruct
        // runs together with after_destruct here (a block that must veto a dig uses can_dig, which canEdit asks first).
        if (newId == 0) {
            blockcb::onDestruct(*lua, pos, blockName(reg, oldId));
            blockcb::afterDestruct(*lua, pos, blockName(reg, oldId), static_cast<int>(meta));
        }
        if (newId == 0) call("on_block_broken", [](sol::protected_function_result&) {}, pos.x, pos.y, pos.z,
                             blockName(reg, oldId), static_cast<int>(meta), who);
        else {
            blockcb::onPlaced(*lua, pos, blockName(reg, newId), static_cast<int>(meta), name, !name.empty());
            call("on_block_placed", [](sol::protected_function_result&) {}, pos.x, pos.y, pos.z,
                 blockName(reg, newId), who);
        }
    }
    // A joined player used `item` on the block at pos (C_HARVEST): on_player_harvest
    void harvest(const std::string& name, const std::string& item, const glm::ivec3& pos) {
        call("on_player_harvest", [](sol::protected_function_result&) {}, name, item, pos.x, pos.y, pos.z);
    }
    // A player wrote on a block (a sign): can_edit_text(name, x, y, z, side, lines) -> false[,
    // reason] refuses, a table of lines replaces theirs, nothing allows it
    bool canEditText(const std::string& name, const glm::ivec3& pos, int side, std::vector<std::string>& lines,
                     std::string& refusal) {
        bool ok = true;
        sol::table t = lua->create_table();
        for (size_t i = 0; i < lines.size(); ++i) t[i + 1] = lines[i];
        call("can_edit_text", [&](sol::protected_function_result& r) {
            if (r.return_count() < 1) return;
            const sol::object v = r.get<sol::object>(0);
            if (v.get_type() == sol::type::boolean && !v.as<bool>()) {
                ok = false;
                if (r.return_count() >= 2 && r.get<sol::object>(1).get_type() == sol::type::string) refusal = r.get<std::string>(1);
            } else if (v.get_type() == sol::type::table) {
                sol::table nt = v.as<sol::table>();
                lines.clear();
                for (size_t i = 1; i <= BlockText::kMaxLines && i <= nt.size(); ++i) {
                    sol::object l = nt[i];
                    lines.push_back(l.get_type() == sol::type::string ? l.as<std::string>().substr(0, BlockText::kMaxLineBytes) : std::string());
                }
            }
        }, name, pos.x, pos.y, pos.z, std::string(side == 1 ? "back" : "front"), t);
        return ok;
    }
    // A player is now in another dimension: on_player_change_dimension(name, from, to)
    void dimensionChanged(const std::string& name, const std::string& from, const std::string& to) {
        dims::InDimension here(to);
        call("on_player_change_dimension", [](sol::protected_function_result&) {}, name,
             from.empty() ? std::string(dims::kOverworld) : from, to.empty() ? std::string(dims::kOverworld) : to);
    }
    // A player's game sent its server's mods a message (engine.send_to_server)
    void modMessage(const std::string& name, const std::string& channel, const std::string& data) {
        clientMods.enabled = dedicated;
        if (clientMods.handle(name, channel, data, [this, &name](const std::string& ch, const std::string& text) {
                return server && server->running() && server->sendModMessage(name, ch, text); })) return;   // clientmods:* is the engine's
        call("on_mod_message", [](sol::protected_function_result&) {}, name, channel, data);
    }
    void serverStarted() { call("on_server_start", [](sol::protected_function_result&) {}); }
    void serverStopping() { call("on_server_stop", [](sol::protected_function_result&) {}); }

    // Kicks asked for by mods: done here, outside the network code
    void flush() {
        if (!server) { m_pendingKicks.clear(); return; }
        auto kicks = std::move(m_pendingKicks);
        m_pendingKicks.clear();
        for (const auto& [name, reason] : kicks) server->kickPlayer(name, reason);
    }

    // Runs a global Lua function with the time limit; `use` sees its results. False if it
    // isn't defined or failed (the error is printed once until it changes).
    template <typename Use, typename... Args>
    bool call(const char* hook, Use&& use, Args&&... args) {
        if (!lua) return false;
        sol::protected_function fn = (*lua)[hook];
        if (!fn.valid()) return false;
        luasandbox::TimeLimit limit(timeLimit, hook);
        sol::protected_function_result r = fn(std::forward<Args>(args)...);
        if (!r.valid()) {
            sol::error err = r;
            report(hook, err.what());
            return false;
        }
        use(r);
        return true;
    }
    // A Lua error, printed once until the message for that hook changes
    void report(const std::string& hook, const std::string& message) {
        std::string& last = m_lastError[hook];
        if (last == message) return;
        last = message;
        std::cerr << "[Lua] " << hook << ": " << message << std::endl;
    }

    // Called with the encoded values after set/reset_player_params (the host / server sends them to joined players)
    std::function<void(const std::string&)> publishPhysicsParams;
    static sol::table playerParamsTable(lua_State* L) {
        sol::state_view lua(L);
        sol::table out = lua.create_table();
        for (const auto& f : playerPhysicsFields()) out[f.name] = g_PlayerPhysics.*f.member;
        return out;
    }

    // ---- engine.* functions ----
    void addFunctions(sol::table engine) {
        // engine.damage_player(name, amount [, reason]) -> true if it was passed on: the player's game applies it
        // (the survival mod: armour, invulnerability, death screen). push_player(name, vx, vy, vz): knockback.
        engine["damage_player"] = [this](const std::string& name, float amount, sol::optional<std::string> reason) {
            if (!damagePlayer || !std::isfinite(amount) || amount <= 0.0f) return false;
            damagePlayer(name, std::min(amount, 1000.0f), reason ? *reason : std::string("was hurt"));
            return true;
        };
        engine["push_player"] = [this](const std::string& name, float x, float y, float z) {
            if (!pushPlayer || !std::isfinite(x + y + z)) return false;
            return pushPlayer(name, glm::vec3(std::clamp(x, -40.0f, 40.0f), std::clamp(y, -40.0f, 40.0f), std::clamp(z, -40.0f, 40.0f)));
        };
        // engine.set_player_physics(name, { speed = 1, jump = 1, gravity = 1, swim = 1 }): multipliers for how that player moves
        // (the effects library uses it). Missing fields are 1. Works for the host / single player and for joined players.
        engine["set_player_physics"] = [this](const std::string& name, sol::optional<sol::table> t) {
            if (!setPhysics) return false;
            auto get = [&](const char* k, float lo, float hi) {
                float v = 1.0f;
                if (t) { sol::optional<float> o = (*t)[k]; if (o && std::isfinite(*o)) v = *o; }
                return std::clamp(v, lo, hi);
            };
            float lift = 0.0f;
            if (t) { sol::optional<float> o = (*t)["lift"]; if (o && std::isfinite(*o)) lift = std::clamp(*o, 0.0f, 20.0f); }
            float maxFall = 0.0f;
            if (t) { sol::optional<float> o = (*t)["max_fall"]; if (o && std::isfinite(*o)) maxFall = std::clamp(*o, 0.0f, 100.0f); }
            return setPhysics(name, get("speed", 0.0f, 10.0f), get("jump", 0.0f, 4.0f), get("gravity", -2.0f, 4.0f), get("swim", 0.0f, 10.0f), lift, maxFall);
        };
        // engine.set_player_body(name, { size = 1, step = 0 }): how big a player is (hitbox, eyes, model; 0.1 to 4) and
        // how high a ledge they walk up (0 = the game's step_height). nil: back to normal. Apart from set_player_physics.
        engine["set_player_body"] = [this](const std::string& name, sol::optional<sol::table> t) {
            if (!setBody) return false;
            float size = 1.0f, step = 0.0f;
            if (t) {
                if (sol::optional<float> o = (*t)["size"]; o && std::isfinite(*o)) size = std::clamp(*o, 0.1f, 4.0f);
                if (sol::optional<float> o = (*t)["step"]; o && std::isfinite(*o)) step = std::clamp(*o, 0.0f, 4.0f);
            }
            return setBody(name, size, step);
        };
        // engine.set_attack_speed(item, hits_per_second): turns the attack cooldown on (AttackCharge.h). "" is an empty
        // hand and everything not listed; 0 takes an item off the list.
        engine["set_attack_speed"] = [](const std::string& item, float perSecond) {
            if (!std::isfinite(perSecond) || perSecond <= 0.0f) attackcharge::speeds.erase(item);
            else attackcharge::speeds[item] = std::clamp(perSecond, 0.05f, 100.0f);
        };
        // engine.set_player_gliding(name, on): gliding on wings (looking steers; ends on landing or in a fluid).
        // engine.get_player_state().gliding says whether this game's own player still is.
        engine["set_player_gliding"] = [this](const std::string& name, bool on) { return setGliding && setGliding(name, on); };
        // engine.set_player_params{ walk = 4.3, sprint = 7, sneak = 1.3, fly = 10.9, fly_sprint = 21.6, fly_vertical = 7.5,
        //   fly_glide = 12, jump = 8, gravity = 22, water_gravity = 4, water_drag = 0.85, swim_up = 4, swim_down = 3,
        //   surface_kick = 6.5, step_height = 0.6 }: the numbers behind how every player moves (PlayerMovement.h). Only the
        // fields you give change. Out-of-range values are cut to the allowed range. The server's values are sent to joined players,
        // so everybody moves the same way. Returns the values now in force. (mods/base/player_params.lua sets the game's defaults.)
        engine["set_player_params"] = [this](sol::table t) {
            PlayerPhysicsParams p = g_PlayerPhysics;
            for (const auto& f : playerPhysicsFields()) {
                sol::optional<float> o = t[f.name];
                if (o && std::isfinite(*o)) p.*f.member = *o;
            }
            p.sanitize();
            g_PlayerPhysics = p;
            if (publishPhysicsParams) publishPhysicsParams(p.encode());
            return playerParamsTable(t.lua_state());
        };
        // engine.get_player_params() -> table of the values in force
        engine["get_player_params"] = [this](sol::this_state ts) { return playerParamsTable(ts.L); };
        // engine.reset_player_params(): back to the engine's own numbers
        engine["reset_player_params"] = [this](sol::this_state ts) {
            g_PlayerPhysics = PlayerPhysicsParams{};
            if (publishPhysicsParams) publishPhysicsParams(g_PlayerPhysics.encode());
            return playerParamsTable(ts.L);
        };
        // engine.set_pvp{ reach = 4.5, min_interval = 0.25 }: how far a player can hit (blocks) and the least time between
        // one player's hits (seconds). Whether a hit does anything is on_player_hit's business.
        engine["set_pvp"] = [this](sol::table t) {
            if (!server) return false;
            if (sol::optional<float> r = t["reach"]) if (std::isfinite(*r)) server->pvpReach = std::clamp(*r, 1.0f, 8.0f);
            if (sol::optional<double> m = t["min_interval"]) if (std::isfinite(*m)) server->pvpMinInterval = std::clamp(*m, 0.0, 5.0);
            return true;
        };
        engine["get_online_players"] = [this](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table out = lv.create_table();
            int i = 1;
            for (const auto& p : players()) out[i++] = toTable(lv, p);
            return out;
        };
        engine["get_player_info"] = [this](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            PlayerInfo p;
            if (!findPlayer(name, p)) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, toTable(lv, p));
        };
        engine["message_player"] = [this](const std::string& name, const std::string& text, sol::optional<float> r,
                                          sol::optional<float> g, sol::optional<float> b) {
            const glm::vec3 color = colorOf(r, g, b);
            PlayerInfo local;
            if (localPlayer && localPlayer(local) && local.name == name) {
                if (localMessage) localMessage(text, color);
                return true;
            }
            return server && server->running() && server->messagePlayer(name, text, color);
        };
        // engine.send_to_player(name, channel, data) -> true if they're online: a message for that
        // player's game (its on_server_message(channel, data)). data is text; numbers are turned
        // into text. channel: letters, digits and _ : . - , your mod's name first ("hud").
        engine["send_to_player"] = [this](const std::string& name, const std::string& channel, sol::object data) {
            std::string text;
            if (!modText(data, text) || !net::validModChannel(channel) || text.size() > net::kMaxModMessage) return false;
            PlayerInfo local;
            if (localPlayer && localPlayer(local) && local.name == name) {
                return localModMessage && localModMessage(channel, text);
            }
            return server && server->running() && server->sendModMessage(name, channel, text);
        };
        // engine.send_to_all(channel, data) -> how many players got it (everyone online, the host too)
        engine["send_to_all"] = [this](const std::string& channel, sol::object data) {
            std::string text;
            if (!modText(data, text) || !net::validModChannel(channel) || text.size() > net::kMaxModMessage) return 0;
            int n = 0;
            PlayerInfo local;
            if (localPlayer && localPlayer(local) && localModMessage && localModMessage(channel, text)) ++n;
            if (server && server->running()) n += server->sendModMessageToAll(channel, text);
            return n;
        };
        // engine.get_player_dimension(name) -> "overworld" | "mod:name", or nil if they aren't online
        engine["get_player_dimension"] = [this](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            PlayerInfo p;
            if (!findPlayer(name, p)) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, p.dimension.empty() ? std::string(dims::kOverworld) : p.dimension);
        };
        // engine.set_player_dimension(name, dimension [, x, y, z]) -> true: they're now in that
        // dimension at x, y, z (its world is loaded first; no position: its `spawn`).
        // on_player_change_dimension runs.
        engine["set_player_dimension"] = [this](const std::string& name, const std::string& dimension,
                                                sol::optional<float> x, sol::optional<float> y, sol::optional<float> z) {
            if (!dims::Registry::get().has(dimension) || !changeDimension) return false;
            glm::vec3 at = dims::Registry::get().type(dimension).spawn;
            if (x && y && z) at = glm::vec3(*x, *y, *z);
            if (!std::isfinite(at.x) || !std::isfinite(at.y) || !std::isfinite(at.z)) return false;
            return changeDimension(name, dimension, at);
        };
        {
            sol::table dimensions = (*lua)["dimensions"].get_or_create<sol::table>();
            // dimensions.current() -> the dimension this code runs in ("overworld" or "mod:name"):
            // where the player, block or entity that started it is
            dimensions["current"] = []() {
                return dims::current().empty() ? std::string(dims::kOverworld) : dims::current();
            };
            // dimensions.load_area(dimension, x, z [, radius]) -> true: the chunks within radius
            // blocks (default 16, at most 64) of x, z are there now - loaded from disk or generated
            // - so blocks there can be read and changed straight away (building a portal there)
            dimensions["load_area"] = [this](const std::string& dimension, float x, float z, sol::optional<int> radius) {
                if (!dims::Registry::get().has(dimension) || !loadArea) return false;
                if (!std::isfinite(x) || !std::isfinite(z)) return false;
                return loadArea(dimension, static_cast<int>(std::floor(x)), static_cast<int>(std::floor(z)),
                                std::clamp(radius.value_or(16), 0, 64));
            };
            // chunks.force_load / release / list / is_forced: chunk tickets (api/ChunkTickets.h)
            {
                sol::table chunks = (*lua)["chunks"].get_or_create<sol::table>();
                chunks["force_load"] = [](const std::string& key, float x, float z, sol::optional<int> radius, sol::optional<std::string> dimension) {
                    if (!std::isfinite(x) || !std::isfinite(z) || std::fabs(x) > 1.0e7f || std::fabs(z) > 1.0e7f) return false;
                    const std::string dim = dimension ? *dimension : dims::current();
                    return chunktickets::Registry::get().set(key, dim.empty() ? std::string("overworld") : dim,
                                                             static_cast<int>(std::floor(x)), static_cast<int>(std::floor(z)), radius.value_or(1));
                };
                chunks["release"] = [](const std::string& key) { return chunktickets::Registry::get().release(key); };
                chunks["list"] = [](sol::this_state ts) {
                    sol::state_view lv(ts);
                    sol::table out = lv.create_table();
                    int i = 1;
                    for (const auto& t : chunktickets::Registry::get().list()) {
                        sol::table e = lv.create_table();
                        e["key"] = t.key; e["dimension"] = t.dim.empty() ? std::string("overworld") : t.dim;
                        e["x"] = t.cx * CHUNK_WIDTH; e["z"] = t.cz * CHUNK_WIDTH; e["radius"] = t.radius;
                        out[i++] = e;
                    }
                    return out;
                };
                chunks["is_forced"] = [](float x, float z, sol::optional<std::string> dimension) {
                    if (!std::isfinite(x) || !std::isfinite(z)) return false;
                    const std::string dim = dimension ? *dimension : dims::current();
                    const int cx = static_cast<int>(std::floor(x / static_cast<float>(CHUNK_WIDTH)));
                    const int cz = static_cast<int>(std::floor(z / static_cast<float>(CHUNK_WIDTH)));
                    return chunktickets::Registry::get().covers(dim.empty() ? std::string("overworld") : dim, cx, cz);
                };
            }
            // dimensions.run_in(dimension, fn, ...) -> fn's first result: runs fn with world
            // functions (engine.set_block, get_block...) acting in that dimension (loaded first)
            dimensions["run_in"] = [this](const std::string& dimension, sol::protected_function fn,
                                          sol::variadic_args args, sol::this_state ts) -> sol::object {
                sol::state_view lv(ts);
                if (!dims::Registry::get().has(dimension)) throw std::runtime_error("dimensions.run_in: no dimension '" + dimension + "'");
                if (loadDimension && !loadDimension(dimension)) return sol::make_object(lv, sol::lua_nil);
                dims::InDimension here(dimension);
                auto r = fn(args);
                if (!r.valid()) { sol::error err = r; throw std::runtime_error(err.what()); }
                if (r.return_count() < 1) return sol::make_object(lv, sol::lua_nil);
                return r.get<sol::object>(0);
            };
        }
        engine["kick_player"] = [this](const std::string& name, sol::optional<std::string> reason) {
            if (!server || !server->running()) return false;
            const auto names = server->playerNames();
            if (std::find(names.begin(), names.end(), name) == names.end()) return false;
            m_pendingKicks.emplace_back(name, reason.value_or("Kicked by the server"));
            return true;
        };
        engine["teleport_player"] = [this](const std::string& name, float x, float y, float z) {
            const glm::vec3 to(x, y, z);
            PlayerInfo local;
            if (localPlayer && localPlayer(local) && local.name == name) {
                if (localTeleport) localTeleport(to);
                return localTeleport != nullptr;
            }
            return server && server->running() && server->teleportPlayer(name, to);
        };
        // engine.player_input(name) -> { forward, back, left, right, jump, sneak, sprint, yaw, pitch } (booleans, degrees) or nil:
        // the keys that player holds now and where they look. Works for the local player and for joined players (riding uses it).
        engine["player_input"] = [this](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            uint8_t keys = 0; float yaw = 0.0f, pitch = 0.0f;
            PlayerInfo local;
            if (localPlayer && localPlayer(local) && local.name == name) {
                keys = localKeys ? localKeys() : 0; yaw = local.yaw; pitch = local.pitch;
            } else if (!(server && server->running() && server->playerInput(name, keys, yaw, pitch))) {
                return sol::make_object(lv, sol::lua_nil);
            }
            sol::table t = lv.create_table();
            t["forward"] = (keys & 1) != 0; t["back"] = (keys & 2) != 0; t["left"] = (keys & 4) != 0; t["right"] = (keys & 8) != 0;
            t["jump"] = (keys & 16) != 0; t["sneak"] = (keys & 32) != 0; t["sprint"] = (keys & 64) != 0;
            t["yaw"] = yaw; t["pitch"] = pitch;
            return t;
        };
        blockrules_lua::install(engine);   // the same block rules on the server (it checks digging)
        gamemodes_lua::install(engine);   // v43: engine.register_game_mode and the rest, on the server too
        engine["set_player_mode"] = [this](const std::string& name, const std::string& modeIn) {
            const std::string mode = gamemodes::exists(modeIn) ? modeIn : "";   // v43: any registered mode
            if (mode.empty() || !server || !server->running()) return false;
            const bool online = server->setPlayerMode(name, mode);
            if (online && rememberMode) rememberMode(name, mode);
            return online;
        };
        engine["get_player_mode"] = [this](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            PlayerInfo p;
            if (!findPlayer(name, p) || p.mode.empty()) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, p.mode);
        };
        // engine.set_player_operator(name, true|false) - let a joined player use operator commands, until they leave
        engine["set_player_operator"] = [this](const std::string& name, bool op) {
            return server && server->running() && server->setPlayerOperator(name, op);
        };
        engine["is_player_operator"] = [this](const std::string& name) {
            PlayerInfo p;
            return findPlayer(name, p) ? p.op : (isOperator && isOperator(name));
        };
        // engine.player_set_block(name, x, y, z, block [, meta]) -> true, or false[, reason to show them]:
        // changes a block for a joined player with exactly the checks their own edits get (within
        // reach - with a block of slack, for a 3x3 patch -, spawn protection, can_edit_block).
        // For server-side actions that must only reward what was really allowed: make the change
        // first, then give what it yields only when this returns true. It's false (no reason) when
        // the block and metadata are already exactly that: nothing changed, so nothing was earned.
        engine["player_set_block"] = [this](const std::string& name, int x, int y, int z, const std::string& block,
                                            sol::optional<int> meta, sol::this_state ts) {
            sol::state_view lv(ts);
            std::string why;
            const uint8_t m = static_cast<uint8_t>(std::clamp(meta.value_or(0), 0, 255));
            const bool ok = server && server->running() &&
                            server->playerSetBlock(name, glm::ivec3(x, y, z), block, &why, 2.0f, m);
            return std::make_tuple(ok, why.empty() ? sol::make_object(lv, sol::lua_nil) : sol::make_object(lv, why));
        };
        engine["get_server_info"] = [this](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            t["dedicated"] = dedicated;
            t["running"] = server && server->running();
            t["online"] = static_cast<int>(players().size());
            if (server) { t["game"] = server->game(); t["max_players"] = server->maxPlayers(); }
            if (fillServerInfo) fillServerInfo(t);
            return t;
        };
    }

private:
    std::vector<std::pair<std::string, std::string>> m_pendingKicks;
    std::map<std::string, std::string> m_lastError;

    static bool modText(const sol::object& o, std::string& out) {
        if (o.get_type() == sol::type::string) { out = o.as<std::string>(); return true; }
        if (o.get_type() == sol::type::number) {
            char buf[40];
            std::snprintf(buf, sizeof(buf), "%.14g", o.as<double>());
            out = buf;
            return true;
        }
        if (o.get_type() == sol::type::lua_nil || o.get_type() == sol::type::none) { out.clear(); return true; }
        return false;   // (tables, functions...: send text, e.g. made with a serializer)
    }
    static std::string blockName(BlockRegistry& reg, BlockId id) {

        return id == 0 ? std::string("air") : reg.getBlock(id).name;
    }
    static glm::vec3 colorOf(const sol::optional<float>& r, const sol::optional<float>& g, const sol::optional<float>& b) {
        glm::vec3 c(r.value_or(1.0f), g.value_or(1.0f), b.value_or(0.6f));
        if (c.r > 1.0f || c.g > 1.0f || c.b > 1.0f) c /= 255.0f;   // 0..255 works too
        return glm::clamp(c, glm::vec3(0.0f), glm::vec3(1.0f));
    }

    std::vector<PlayerInfo> players() const {
        std::vector<PlayerInfo> out;
        PlayerInfo local;
        if (localPlayer && localPlayer(local)) out.push_back(local);
        if (server && server->running()) {
            for (const auto& place : server->playerPlaces()) {
                const std::string& name = place.name;
                PlayerInfo p;
                p.name = name;
                p.pos = place.pos;
                p.yaw = place.yaw; p.pitch = place.pitch;
                p.dimension = place.dimension;
                p.mode = server->playerMode(name);
                if (p.mode.empty()) p.mode = server->defaultMode();
                p.op = place.op || (isOperator && isOperator(name));
                out.push_back(p);
            }
        }
        return out;
    }
    bool findPlayer(const std::string& name, PlayerInfo& out) const {
        for (const auto& p : players()) if (p.name == name) { out = p; return true; }
        return false;
    }
    sol::table toTable(sol::state_view& lv, const PlayerInfo& p) const {
        sol::table t = lv.create_table();
        t["name"] = p.name;
        t["x"] = p.pos.x; t["y"] = p.pos.y; t["z"] = p.pos.z;
        // Where they look: degrees, and the same as a unit vector (what a thrown thing flies along)
        t["yaw"] = p.yaw; t["pitch"] = p.pitch;
        {
            const float ya = glm::radians(p.yaw), pi = glm::radians(p.pitch);
            t["look"] = lv.create_table_with("x", std::cos(ya) * std::cos(pi), "y", std::sin(pi), "z", std::sin(ya) * std::cos(pi));
        }
        t["dimension"] = p.dimension.empty() ? std::string(dims::kOverworld) : p.dimension;
        t["mode"] = p.mode;
        t["operator"] = p.op;
        return t;
    }
    sol::table infoTable(const std::string& name, bool newAccount) {
        sol::table t = lua->create_table();
        PlayerInfo p;
        if (findPlayer(name, p)) { t["operator"] = p.op; t["mode"] = p.mode; }
        else t["operator"] = isOperator && isOperator(name);
        t["new_account"] = newAccount;
        return t;
    }
};
