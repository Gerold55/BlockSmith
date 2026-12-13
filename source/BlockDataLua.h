// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Block data for Lua: what a block remembers - a chest's slots, a furnace's fuel and progress, a mod's own settings for
// one block. Saved with the chunk, gone when the block is replaced, kept where the world runs (singleplayer, a hosted
// game, the dedicated server) and never sent to other players with the chunk.
//
//   engine.get_block_data(x, y, z) -> nil, or
//       { values = { key = "text", ... },
//         lists  = { name = { { item = "iron", count = 3, meta = "..." }, { item = "", count = 0 }, ... }, ... } }
//       (an empty slot is item = "" and count = 0)
//   engine.set_block_data(x, y, z, data or nil) -> true   replaces everything; nil (or an empty table) removes it.
//       Numbers and booleans in `values` are saved as text. Too much is cut: 24 values (keys 32 bytes, values 256),
//       6 lists of up to 64 slots, item names 64 bytes, a stack up to 4096, stack meta 128 bytes.
//
// The easy way to use it is lualib/containers.lua (require("containers")): handles with :get / :set / add / take.

#include "ChunkData.h"
#include "World.h"
#include <sol/sol.hpp>
#include <functional>
#include <string>

namespace blockdata {

inline sol::table toTable(sol::state_view lv, const BlockData& d) {
    sol::table o = lv.create_table();
    sol::table values = lv.create_table();
    for (const auto& [k, v] : d.values) values[k] = v;
    o["values"] = values;
    sol::table lists = lv.create_table();
    for (const auto& [name, slots] : d.lists) {
        sol::table l = lv.create_table();
        int i = 1;
        for (const BlockDataSlot& s : slots) {
            sol::table st = lv.create_table();
            st["item"] = s.empty() ? std::string() : s.item;
            st["count"] = s.empty() ? 0 : s.count;
            if (!s.meta.empty() && !s.empty()) st["meta"] = s.meta;
            l[i++] = st;
        }
        lists[name] = l;
    }
    o["lists"] = lists;
    return o;
}

inline std::string asText(const sol::object& o, bool& ok) {
    ok = true;
    if (o.is<std::string>()) return o.as<std::string>();
    if (o.is<bool>()) return o.as<bool>() ? "true" : "false";
    if (o.is<double>()) {
        const double d = o.as<double>();
        char buf[48];
        if (d == static_cast<double>(static_cast<long long>(d))) std::snprintf(buf, sizeof(buf), "%lld", static_cast<long long>(d));
        else std::snprintf(buf, sizeof(buf), "%.9g", d);
        return buf;
    }
    ok = false;
    return {};
}

inline BlockData fromTable(const sol::table& t) {
    BlockData d;
    sol::object values = t["values"];
    if (values.is<sol::table>()) {
        for (const auto& [k, v] : values.as<sol::table>()) {
            if (!k.is<std::string>() || d.values.size() >= BlockData::kMaxValues) continue;
            bool ok;
            const std::string text = asText(v, ok);
            if (!ok) continue;
            const std::string key = k.as<std::string>();
            if (key.empty()) continue;
            d.values[key.substr(0, BlockData::kMaxKey)] = text.substr(0, BlockData::kMaxValue);
        }
    }
    sol::object lists = t["lists"];
    if (lists.is<sol::table>()) {
        for (const auto& [k, v] : lists.as<sol::table>()) {
            if (!k.is<std::string>() || !v.is<sol::table>() || d.lists.size() >= BlockData::kMaxLists) continue;
            const std::string name = k.as<std::string>().substr(0, BlockData::kMaxKey);
            if (name.empty()) continue;
            sol::table l = v.as<sol::table>();
            std::vector<BlockDataSlot> slots;
            const size_t n = std::min<size_t>(l.size(), BlockData::kMaxSlots);
            for (size_t i = 1; i <= n; ++i) {
                BlockDataSlot s;
                sol::object so = l[i];
                if (so.is<sol::table>()) {
                    sol::table st = so.as<sol::table>();
                    s.item = st.get_or<std::string>("item", "").substr(0, BlockData::kMaxItem);
                    s.count = std::clamp(static_cast<int>(st.get_or("count", 0.0)), 0, BlockData::kMaxCount);
                    s.meta = st.get_or<std::string>("meta", "").substr(0, BlockData::kMaxMeta);
                    if (s.item.empty() || s.count <= 0) s = BlockDataSlot();
                }
                slots.push_back(std::move(s));
            }
            d.lists[name] = std::move(slots);
        }
    }
    return d;
}

// worldNow: the world code runs in (its dimension); authority: false where the world isn't decided (a joined game)
inline void install(sol::table engine, std::function<World*()> worldNow, std::function<bool()> authority) {
    engine["get_block_data"] = [worldNow](int x, int y, int z, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        World* w = worldNow ? worldNow() : nullptr;
        const BlockData* d = w ? w->getBlockDataAt({x, y, z}) : nullptr;
        if (!d) return sol::make_object(lv, sol::lua_nil);
        return sol::make_object(lv, toTable(lv, *d));
    };
    engine["set_block_data"] = [worldNow, authority](int x, int y, int z, sol::object data) {
        if (authority && !authority()) return false;
        World* w = worldNow ? worldNow() : nullptr;
        if (!w) return false;
        if (!data.is<sol::table>()) { w->clearBlockDataAt({x, y, z}); return true; }
        const BlockData d = fromTable(data.as<sol::table>());
        if (d.empty()) { w->clearBlockDataAt({x, y, z}); return true; }
        return w->setBlockDataAt({x, y, z}, d);
    };
}

} // namespace blockdata
