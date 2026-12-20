// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Animated block models: engine.set_block_spin / clear_block_spin / clear_block_spins / get_block_spin (see api/BlockSpin.h).
#include "ModApi.h"
#include "../BlockSpin.h"

MODAPI_MODULE(block_spin, [](sol::table& engine, modapi::Host&) {
    blockspin::install(engine);
});
