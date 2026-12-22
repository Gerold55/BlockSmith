// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Moving textures on model blocks: engine.set_block_frames / clear_block_frames / clear_all_block_frames / get_block_frames (see api/BlockFrames.h).
#include "ModApi.h"
#include "../BlockFrames.h"

MODAPI_MODULE(block_frames, [](sol::table& engine, modapi::Host&) {
    blockframes::install(engine);
});
