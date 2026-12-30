// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// engine.save_report(name, text) -> path or nil: a text file in reports/ beside the game, for a mod's profiling or
// diagnostic output. The name is a plain word (letters, digits, _ and -): a mod can't choose a folder.
#include <sol/sol.hpp>
#include <cctype>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <string>

namespace reports {
inline sol::object save(const std::string& name, const std::string& text, sol::this_state ts) {
    sol::state_view lua(ts);
    std::string clean;
    for (char c : name) if (std::isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '-') clean += c;
    if (clean.empty() || clean.size() > 32 || text.size() > 4u * 1024u * 1024u) return sol::make_object(lua, sol::lua_nil);
    std::error_code ec;
    std::filesystem::create_directories("reports", ec);
    const std::time_t now = std::time(nullptr);
    char stamp[32] = "";
    if (const std::tm* t = std::localtime(&now)) std::strftime(stamp, sizeof(stamp), "%Y%m%d-%H%M%S", t);
    const std::string path = "reports/" + clean + "-" + stamp + ".txt";
    std::ofstream f(path, std::ios::binary);
    if (!f || !(f << text)) return sol::make_object(lua, sol::lua_nil);
    return sol::make_object(lua, path);
}
} // namespace reports
