// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Safe spawn: engine.set_safe_spawn / engine.get_safe_spawn (see api/SafeSpawn.h).
#include "ModApi.h"
#include "../SafeSpawn.h"

MODAPI_MODULE(safe_spawn, [](sol::table& engine, modapi::Host&) {
    engine["set_safe_spawn"] = [](bool on) { safespawn::enabled() = on; };
    engine["get_safe_spawn"] = []() { return safespawn::enabled(); };
});
