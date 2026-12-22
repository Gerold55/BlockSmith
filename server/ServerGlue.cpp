// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// The dedicated server's glue to the heaviest Lua-binding headers (voice chat, mod info, the simple map generator). Kept in a file of its own
// so that neither ServerMain.cpp nor ServerLua.cpp has to read them: each compiles in far less memory.
#include "ServerShared.h"
#include "VoiceChat.h"
#include "VoiceNet.h"
#include "ModInfoLua.h"
#include "BasicMapgen.h"

namespace bssrv {
std::shared_ptr<voice::Server> makeVoiceServer() { return std::make_shared<voice::Server>(); }
void installVoiceLua(sol::state& lua, voice::Server& vs, GameServer& net) {
    voice::installServer(lua, vs);
    voice::bindServerHooks(lua, vs, [&lua]() { return &lua; });
    voice::installPush(lua, net);   // engine.push_player (explosions' knockback)
}
void voiceAttach(GameServer& net, voice::Server& vs) { voice::attachServer(net, vs); }
void voiceTick(GameServer& net, voice::Server& vs, std::set<uint16_t>& known) { voice::tickServer(net, vs, known); }
void installModInfo(sol::state& lua, const std::vector<fs::path>& modFiles, bool quiet) { modinfo::install(lua, modFiles, quiet); }
void modInfoNotifyLoaded(sol::state& lua) { modinfo::notifyModsLoaded(lua); }
void installSimpleMapgenFor(sol::state& lua, bool main) { basic_mapgen::installSimpleMapgen(lua, main); }
}  // namespace bssrv
