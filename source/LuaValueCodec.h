// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A Lua value as bytes, data only: nil, booleans, numbers, strings and tables of those. Functions and
// other things are left out. The server records what mods register (blocks...) this way and a game
// that takes the server's definitions instead of running its mods builds the same values again.

#include <sol/sol.hpp>
#include <cstdint>
#include <cstring>
#include <string>

namespace luacodec {

constexpr int kMaxDepth = 8;
constexpr size_t kMaxBytes = 512 * 1024;      // one value
constexpr size_t kMaxString = 65535;

inline void putU32(std::string& o, uint32_t v) { for (int i = 0; i < 4; ++i) o.push_back(static_cast<char>((v >> (8 * i)) & 0xFF)); }
inline bool getU32(const std::string& s, size_t& p, uint32_t& v) {
    if (p + 4 > s.size()) return false;
    v = 0;
    for (int i = 0; i < 4; ++i) v |= static_cast<uint32_t>(static_cast<unsigned char>(s[p + i])) << (8 * i);
    p += 4;
    return true;
}

inline void encode(const sol::object& o, std::string& out, int depth = 0) {
    switch (o.get_type()) {
    case sol::type::boolean: out.push_back(o.as<bool>() ? 'T' : 'F'); return;
    case sol::type::number: {
        const double d = o.as<double>();
        out.push_back('d');
        char b[8];
        std::memcpy(b, &d, 8);
        out.append(b, 8);
        return;
    }
    case sol::type::string: {
        std::string s = o.as<std::string>();
        if (s.size() > kMaxString) s.resize(kMaxString);
        out.push_back('s');
        putU32(out, static_cast<uint32_t>(s.size()));
        out += s;
        return;
    }
    case sol::type::table: {
        if (depth >= kMaxDepth) { out.push_back('N'); return; }
        const sol::table t = o.as<sol::table>();
        std::string body;
        uint32_t n = 0;
        for (const auto& kv : t) {
            const sol::object k = kv.first, v = kv.second;
            const sol::type kt = k.get_type(), vt = v.get_type();
            if (kt != sol::type::string && kt != sol::type::number) continue;
            if (vt != sol::type::boolean && vt != sol::type::number && vt != sol::type::string && vt != sol::type::table) continue;
            encode(k, body, depth + 1);
            encode(v, body, depth + 1);
            ++n;
            if (out.size() + body.size() > kMaxBytes) break;
        }
        out.push_back('t');
        putU32(out, n);
        out += body;
        return;
    }
    default: out.push_back('N'); return;
    }
}

inline sol::object decode(sol::state_view lua, const std::string& s, size_t& p, bool& ok, int depth = 0) {
    auto nil = [&] { return sol::make_object(lua, sol::lua_nil); };
    if (!ok || p >= s.size() || depth > kMaxDepth) { ok = false; return nil(); }
    const char tag = s[p++];
    switch (tag) {
    case 'N': return nil();
    case 'T': return sol::make_object(lua, true);
    case 'F': return sol::make_object(lua, false);
    case 'd': {
        if (p + 8 > s.size()) { ok = false; return nil(); }
        double d;
        std::memcpy(&d, s.data() + p, 8);
        p += 8;
        return sol::make_object(lua, d);
    }
    case 's': {
        uint32_t n = 0;
        if (!getU32(s, p, n) || n > kMaxString || p + n > s.size()) { ok = false; return nil(); }
        std::string v = s.substr(p, n);
        p += n;
        return sol::make_object(lua, v);
    }
    case 't': {
        uint32_t n = 0;
        if (!getU32(s, p, n) || n > 100000) { ok = false; return nil(); }
        sol::table t = lua.create_table();
        for (uint32_t i = 0; i < n && ok; ++i) {
            sol::object k = decode(lua, s, p, ok, depth + 1);
            sol::object v = decode(lua, s, p, ok, depth + 1);
            if (ok && (k.get_type() == sol::type::string || k.get_type() == sol::type::number)) t.set(k, v);
        }
        return t;
    }
    default: ok = false; return nil();
    }
}

} // namespace luacodec
