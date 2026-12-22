// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// APIs that mods offer each other, without a global-variable free-for-all:
//   engine.register_api("mymod", { ... }, "what it is")    -> true; the table is what other mods get
//   engine.get_api("mymod")                               -> that table, or nil if no such mod / API
//   engine.list_apis()                                    -> { "mymod", ... }
//   engine.api_doc("name")                                -> the description a function or API was given
// Luanti mods share code through globals named after the mod; here an API has a name that can be asked for
// (engine.get_api(...) is nil when the mod isn't there), is listed in lua_api.txt, and can't be overwritten by accident.
#include "ModApi.h"
#include <iostream>

MODAPI_MODULE(mod_apis, [](sol::table& engine, modapi::Host&) {
    engine["register_api"] = [](const std::string& name, sol::table api, sol::optional<std::string> doc, sol::this_state ts) {
        sol::state_view lv(ts);
        sol::object reg = lv["__mod_apis"];
        if (!reg.is<sol::table>()) { lv["__mod_apis"] = lv.create_table(); reg = lv["__mod_apis"]; }
        sol::table t = reg.as<sol::table>();
        if (t[name].valid() && t.get<sol::object>(name).get_type() != sol::type::lua_nil)
            std::cerr << "[ModApi] API '" << name << "' is registered twice - the later one is used" << std::endl;
        t[name] = api;
        modapi::describe("api:" + name, doc.value_or(""));
        return true;
    };
    engine["get_api"] = [](const std::string& name, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        sol::object reg = lv["__mod_apis"];
        if (!reg.is<sol::table>()) return sol::make_object(lv, sol::lua_nil);
        return reg.as<sol::table>().get<sol::object>(name);
    };
    engine["list_apis"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        sol::object reg = lv["__mod_apis"];
        if (reg.is<sol::table>()) { int i = 1; for (auto& kv : reg.as<sol::table>()) if (kv.first.is<std::string>()) out[i++] = kv.first.as<std::string>(); }
        return out;
    };
    engine["api_doc"] = [](const std::string& name) -> std::string {
        auto it = modapi::docs().find(name);
        if (it == modapi::docs().end()) it = modapi::docs().find("api:" + name);
        return it == modapi::docs().end() ? std::string() : it->second;
    };
});
