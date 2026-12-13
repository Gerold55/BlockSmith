// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Controls of your own, in Settings > Controls ("Other").
//   engine.register_keybind(id, label, default_key) -> true   id: a-z, 0-9, _ (up to 32); default_key: a GLFW key code
//                                                             (96 = `, 82 = R); calling it again changes the label
//   engine.is_keybind_down(id)                      -> true while it is held (follows the player's own choice of key)
#include "ModApi.h"

MODAPI_MODULE(keybinds, [](sol::table& engine, modapi::Host& host) {
    engine["register_keybind"] = [&host](const std::string& id, const std::string& label, int key) {
        return host.registerKeybind && host.registerKeybind(id, label, key);
    };
    engine["is_keybind_down"] = [&host](const std::string& id) { return host.isKeybindDown && host.isKeybindDown(id); };
});
