// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Running a Lua file that may live in the game pack: the same as sol's script_file / safe_script_file for a file on disk, and for a
// file in the pack (Vfs.h) the same chunk name ("@games/<game>/mods/x/init.lua"), so error messages, require() and callerFolder work
// exactly as they do for a loose file.
#include <sol/sol.hpp>
#include <string>
#include "Vfs.h"

namespace bsvfs {

template <class L>
inline sol::protected_function_result scriptFile(L& lua, const std::string& file) {
    std::string code;
    if (virtualFile(std::filesystem::path(file), &code)) return lua.script(code, "@" + file);
    return lua.script_file(file);
}

template <class L>
inline sol::protected_function_result safeScriptFile(L& lua, const std::string& file) {
    std::string code;
    if (virtualFile(std::filesystem::path(file), &code)) return lua.safe_script(code, sol::script_pass_on_error, "@" + file);
    return lua.safe_script_file(file, sol::script_pass_on_error);
}

}  // namespace bsvfs
