#pragma once
// Connects VoiceChat.h to the network classes (Net.h): GameServer carries a Server's packets, GameClient a Client's.
// Nothing in here decides anything: it only moves bytes between the two.

#include "VoiceChat.h"
#include "Net.h"
#include <set>

namespace voice {

// ---------------------------------------------------------------------------
// The server (the dedicated server, or the game that hosts)
// ---------------------------------------------------------------------------
// `hostClient`: when the game itself hosts, its own player is peer 0 and hears (and speaks) through this client
inline void attachServer(GameServer& net, Server& vs, Client* hostClient = nullptr) {
    Server::Transport t;
    t.peers = [&net]() {
        std::vector<Server::Peer> out;
        for (const auto& p : net.voicePeers()) out.push_back({ p.id, p.name, p.pos, p.dimension });
        return out;
    };
    t.sendVoice = [&net](uint16_t to, uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags, const uint8_t* d, size_t n) {
        net.sendVoice(to, speaker, codec, seq, gain, flags, d, n);
    };
    t.sendState = [&net](uint16_t to, uint16_t id, uint8_t flags) { net.sendVoiceState(to, id, flags); };
    t.sendConfig = [&net, hostClient](uint16_t to, const std::string& text) {
        if (to == kAll) {
            net.sendModMessageToAll("voice:config", text);
            if (hostClient) hostClient->applyConfig(text);
            return;
        }
        if (to == kHostId) { if (hostClient) hostClient->applyConfig(text); return; }
        for (const auto& p : net.voicePeers())
            if (p.id == to) { net.sendModMessage(p.name, "voice:config", text); return; }
    };
    vs.setTransport(std::move(t));
    net.onVoice = [&vs](uint16_t id, uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* d, size_t n) {
        vs.onVoicePacket(id, codec, seq, flags, d, n);
    };
    net.onVoiceState = [&vs](uint16_t id, uint8_t flags) { vs.onClientState(id, flags); };
}

// Once a frame: players who joined get the voice settings, players who left are forgotten, and
// "speaking" runs out. `known` is kept between calls.
inline void tickServer(GameServer& net, Server& vs, std::set<uint16_t>& known) {
    std::set<uint16_t> now;
    for (const auto& p : net.voicePeers()) {
        now.insert(p.id);
        if (!known.count(p.id)) vs.playerJoined(p.id, p.name);
    }
    for (uint16_t id : known) if (!now.count(id)) vs.playerLeft(id);
    known = std::move(now);
    vs.update();
}

// engine.push_player(name, vx, vy, vz): gives another player's movement a push (explosions, knockback). The
// server moves them, and their game follows the server. False for the game's own player (engine.add_player_velocity).
inline void installPush(sol::state_view lua, GameServer& net) {
    sol::table engine = lua["engine"].valid() ? lua["engine"].get<sol::table>() : lua.create_named_table("engine");
    GameServer* S = &net;
    engine["push_player"] = [S](const std::string& name, float x, float y, float z) {
        return S->running() && S->pushPlayer(name, glm::vec3(x, y, z));
    };
}

// ---------------------------------------------------------------------------
// A client joined to a server
// ---------------------------------------------------------------------------
inline void attachClient(GameClient& net, Client& c) {
    c.io.send = [&net](uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* d, size_t n) { return net.sendVoice(codec, seq, flags, d, n); };
    c.io.sendState = [&net](uint8_t flags) { return net.sendVoiceState(flags); };
    c.io.positionOf = [&net](uint16_t id, glm::vec3& pos) {
        auto it = net.players().find(id);
        if (it == net.players().end() || !it->second.hasPosition) return false;
        pos = it->second.position + glm::vec3(0.0f, 1.6f, 0.0f);    // (from their head)
        return true;
    };
    c.io.nameOf = [&net](uint16_t id) {
        auto it = net.players().find(id);
        return it == net.players().end() ? std::string() : it->second.name;
    };
    c.io.idOf = [&net](const std::string& name) {
        for (const auto& [id, p] : net.players()) if (p.name == name) return id;
        return kAll;
    };
}

// Once a frame, joined: what arrived goes to the client, which also captures and sends
inline void tickClient(GameClient& net, Client& c, double dt) {
    std::vector<Client::Packet> packets;
    for (auto& p : net.takeVoice()) packets.push_back({ p.speaker, p.codec, p.seq, p.gain, p.flags, std::move(p.data) });
    std::vector<Client::StateMsg> states;
    for (const auto& s : net.takeVoiceStates()) states.push_back({ s.id, s.flags });
    c.update(dt, std::move(packets), std::move(states));
}

// ---------------------------------------------------------------------------
// The game that hosts: its own player speaks to, and hears from, the server in this same process
// ---------------------------------------------------------------------------
struct HostQueues {
    std::vector<Client::Packet> packets;
    std::vector<Client::StateMsg> states;
};

inline void attachHostClient(GameServer& net, Server& vs, Client& c, HostQueues& q, const std::string& hostName) {
    c.io.send = [&vs](uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* d, size_t n) { vs.onVoicePacket(kHostId, codec, seq, flags, d, n); return true; };
    c.io.sendState = [&vs](uint8_t flags) { vs.onClientState(kHostId, flags); return true; };
    c.io.positionOf = [&net](uint16_t id, glm::vec3& pos) {
        for (const auto& p : net.voicePeers()) if (p.id == id) { pos = p.pos + glm::vec3(0.0f, 1.6f, 0.0f); return true; }
        return false;
    };
    c.io.nameOf = [&net, hostName](uint16_t id) {
        if (id == kHostId) return hostName;
        for (const auto& p : net.voicePeers()) if (p.id == id) return p.name;
        return std::string();
    };
    c.io.idOf = [&net](const std::string& name) {
        for (const auto& p : net.voicePeers()) if (p.name == name) return p.id;
        return kAll;
    };
    net.onHostVoice = [&q](uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags, std::vector<uint8_t> data) {
        if (q.packets.size() < 256) q.packets.push_back({ speaker, codec, seq, gain, flags, std::move(data) });
    };
    net.onHostVoiceState = [&q](uint16_t id, uint8_t flags) { if (q.states.size() < 256) q.states.push_back({ id, flags }); };
}
inline void detachHostClient(GameServer& net) { net.onHostVoice = nullptr; net.onHostVoiceState = nullptr; }
inline void tickHostClient(Client& c, HostQueues& q, double dt) {
    std::vector<Client::Packet> p; p.swap(q.packets);
    std::vector<Client::StateMsg> s; s.swap(q.states);
    c.update(dt, std::move(p), std::move(s));
}

} // namespace voice
