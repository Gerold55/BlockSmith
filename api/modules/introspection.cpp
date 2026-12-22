// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Asking the engine what it can do (so a mod can use a function when it is there, and say so when it is not).
//   engine.api_version               "2"
//   engine.api_modules()             -> { module_name = { "function", ... }, ... }  what each engine module added
//   engine.has_api("dig_block")      -> true if engine.dig_block exists (or a mod registered an API by that name)
#include "ModApi.h"

MODAPI_MODULE(introspection, [](sol::table& engine, modapi::Host&) {
    engine["api_version"] = "2";
    engine["api_modules"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        for (const auto& m : modapi::modules()) {
            sol::table fns = lv.create_table();
            int i = 1;
            for (const auto& f : m.functions) fns[i++] = f;
            out[m.name] = fns;
        }
        return out;
    };
    // (looks engine up each time: a function stored in the engine table must not hold a reference to the table itself,
    //  or closing the Lua state - a mod reload - crashes)
    engine["has_api"] = [](const std::string& name, sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table e = lv["engine"];
        sol::object o = e[name];
        if (o.valid() && o.get_type() != sol::type::lua_nil) return true;
        sol::object reg = lv["__mod_apis"];                      // an API a mod registered (engine.register_api)
        return reg.is<sol::table>() && reg.as<sol::table>().get<sol::object>(name).get_type() != sol::type::lua_nil;
    };
});
