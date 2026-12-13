// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// LuaJson.h: a Lua table as JSON text. Models written in a mod's code (a block's `model = { ... }`,
// engine.register_model) are turned into the same JSON a model file holds, so one loader reads both.
#include <nlohmann/json.hpp>
#include <sol/sol.hpp>
#include <string>

namespace luajson {

inline nlohmann::json toJson(const sol::object& o, int depth = 0) {
    using json = nlohmann::json;
    if (depth > 32) return json();
    switch (o.get_type()) {
        case sol::type::boolean: return o.as<bool>();
        case sol::type::number: {
            const double d = o.as<double>();
            if (d == static_cast<double>(static_cast<long long>(d)) && d > -1e15 && d < 1e15) return static_cast<long long>(d);
            return d;
        }
        case sol::type::string: return o.as<std::string>();
        case sol::type::table: {
            sol::table t = o.as<sol::table>();
            size_t n = 0, arrayLen = t.size();
            for (auto& kv : t) { (void)kv; ++n; }
            if (n == 0) return json::array();
            if (n == arrayLen) {                              // 1..n only: a JSON array
                json a = json::array();
                for (size_t i = 1; i <= arrayLen; ++i) a.push_back(toJson(t[i], depth + 1));
                return a;
            }
            json obj = json::object();
            for (auto& kv : t) {
                std::string key;
                if (kv.first.is<std::string>()) key = kv.first.as<std::string>();
                else if (kv.first.is<double>()) key = std::to_string(static_cast<long long>(kv.first.as<double>()));
                else continue;
                obj[key] = toJson(kv.second, depth + 1);
            }
            return obj;
        }
        default: return json();
    }
}

}   // namespace luajson
