#pragma once
// Voice chat, the engine's half. The engine carries voice; a mod decides everything else.
//
//   What a client mod does          voice.start_capture{...}, voice.set_transmit(true) on a key (push to talk) or
//                                   voice.set_vad(0.02) (voice activation), mute / deafen, per-player volume,
//                                   drawing the "speaking" icons from voice.is_speaking(name).
//   What a server mod does          voice.set_mode("proximity" | "global" | "group" | "off"), range, who is muted,
//                                   groups (teams, parties, radios), or its own rule with voice.set_router.
//   What the engine does            captures the microphone, cuts it into 20 ms frames, compresses them (PCM16,
//                                   mu-law or IMA ADPCM, or a codec a mod brings), sends them as small UNRELIABLE
//                                   datagrams (a late or lost frame is skipped, never waited for), has the server
//                                   pass them on to the players it chose, and on the other side: reorders, smooths
//                                   (a jitter buffer), decodes and plays each speaker in 3D, where they stand.
//
// Voice is data, never code: packets are bytes, and the server checks every one (who sent it, how
// often, how big, who may hear it). Mods get PCM audio as Lua strings (16-bit little-endian mono).
//
// This file has no audio library in it: VoiceAudio.h (OpenAL) is the microphone and the speakers.
// The pieces that need no audio device (codecs, the jitter buffer, the server's routing) can be
// built and tested alone: define VOICE_NO_LUA to leave the Lua bindings out.
//
// ---------------------------------------------------------------------------------------------
// Lua, server side (the dedicated server, or the game that hosts)
//   voice.set_mode(m)  "proximity" (default: players within `range` blocks hear each other, in 3D), "global" (everyone),
//                      "group" (players in the same voice.set_group), "custom" (only what voice.set_router allows), "off"
//   voice.get_mode()   voice.set_range(blocks) / get_range()   voice.set_max_listeners(n)
//   voice.set_same_dimension(bool)   players in other dimensions never hear each other (default true)
//   voice.set_codec("pcm16" | "mulaw" | "adpcm")   what clients are told to use (their default)
//   voice.mute(name, true|false [, reason])   voice.is_muted(name)   (a muted player's voice goes nowhere)
//   voice.set_group(name, group | nil)        voice.get_group(name)
//   voice.set_party(name, party | nil)        voice.get_party(name)      voice.party_members(party) -> { names }
//                      a party always hears itself, at any distance and in any other dimension (not when the mode is "off")
//   voice.set_router(fn(speaker, listener, distance) -> false | true | gain 0..1)   with mode "custom", or to veto in any mode
//   voice.get_state(name) -> { speaking, muted, deafened, server_muted, enabled } or nil
//   voice.is_speaking(name)       voice.get_listeners(name) -> { names that hear them now }
//   voice.players_in_range(x, y, z, radius [, dimension]) -> { names }
//   hook on_voice_state(name, state)   a player's voice state changed (started / stopped speaking, muted...)
//   hook on_voice_packet(name, codec, bytes)   every packet, before it is passed on: return false to drop it
// Lua, client side (the player's game; client mods get the same through `client.voice`)
//   voice.available()          this computer can capture and play (an audio device exists)
//   voice.server_supported()   the server you are on carries voice;  voice.config() -> { mode, range, rate, frame_ms, codec }
//   voice.list_input_devices() -> { names }
//   voice.start_capture{ device = name|nil, source = "device" | "inject", rate = 16000, codec = "adpcm" } -> true | false, why
//   voice.stop_capture()   voice.is_capturing()
//   voice.set_transmit(bool)   push to talk: frames are sent while true.   voice.set_vad(threshold | false [, hangover_ms])
//   voice.set_muted(bool)   voice.set_deafened(bool)   voice.set_input_gain(g)   voice.set_output_volume(v)
//   voice.set_player_volume(name, v)   voice.mute_player(name, bool)   (only for you)
//   voice.get_level() -> 0..1 (the last frame's loudness, for a mic meter)   voice.stats() -> { sent, received, bytes_out, bytes_in, dropped }
//   voice.is_speaking(name)   voice.get_state(name)   voice.get_players() -> { name = state }
//   voice.inject(pcm)          audio into your own outgoing voice (a soundboard, a radio); with source = "inject" the only input
//   voice.play(pcm, { stream = "id", x, y, z, volume, spatial })   audio into your own speakers, in 3D if x, y, z (tts, radio static, music)
//   voice.stop_stream(id)      voice.send_raw(codec, payload)  a packet in a codec of your own (codec 16..255)
//   voice.encode(pcm, codec) / voice.decode(bytes, codec)   voice.rms(pcm)   voice.pcm_to_table(pcm) / voice.pcm_from_table(t)
//   voice.set_loopback(bool)   hear yourself (a mic test)
//   hooks: on_voice_capture(pcm, rms) -> nil | false (drop the frame) | pcm (replace it)     on_voice_receive(name, codec, bytes, seq) -> true | pcm
//          on_voice_state(name, state)
// ---------------------------------------------------------------------------------------------

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>
#include <glm/glm.hpp>
#ifndef VOICE_NO_LUA
#  include <sol/sol.hpp>
#endif

namespace voice {

constexpr size_t   kMaxPacket    = 1100;       // bytes of one voice packet's payload
constexpr int      kDefaultRate  = 16000;      // Hz
constexpr int      kDefaultFrame = 20;         // ms
constexpr uint16_t kHostId       = 0;          // the game that hosts is player 0
constexpr uint16_t kAll          = 0xFFFF;
constexpr uint16_t kSelf         = 0xFFFE;     // loopback

enum Codec : uint8_t { PCM16 = 0, MULAW = 1, ADPCM = 2, CUSTOM = 16 };

// state flags (S_VOICE_STATE / C_VOICE_STATE)
enum StateFlag : uint8_t { F_SPEAKING = 1, F_MUTED = 2, F_DEAFENED = 4, F_SERVER_MUTED = 8, F_ENABLED = 16 };
// packet flags
enum PacketFlag : uint8_t { P_POSITIONAL = 1, P_END = 2 };

inline double now() {
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}
inline float clampf(float v, float lo, float hi) { return std::max(lo, std::min(hi, v)); }

// ===========================================================================
// Codecs
// ===========================================================================
inline uint8_t mulawEncode(int16_t sample) {
    const int kBias = 0x84, kClip = 32635;
    int s = sample;
    const int sign = (s >> 8) & 0x80;
    if (sign) s = -s;
    if (s > kClip) s = kClip;
    s += kBias;
    int exponent = 7;
    for (int mask = 0x4000; (s & mask) == 0 && exponent > 0; mask >>= 1) --exponent;
    const int mantissa = (s >> (exponent + 3)) & 0x0F;
    return static_cast<uint8_t>(~(sign | (exponent << 4) | mantissa));
}
inline int16_t mulawDecode(uint8_t u) {
    u = static_cast<uint8_t>(~u);
    const int sign = u & 0x80, exponent = (u >> 4) & 7, mantissa = u & 0x0F;
    int s = ((mantissa << 3) + 0x84) << exponent;
    s -= 0x84;
    return static_cast<int16_t>(sign ? -s : s);
}

// IMA ADPCM, 4 bits a sample. Each packet starts with its own predictor and step index (3 bytes), so
// a lost packet never spoils the next one.
namespace adpcm {
constexpr int kStep[89] = { 7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143,
    157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,724,796,876,963,1060,1166,1282,1411,1552,1707,1878,
    2066,2272,2499,2749,3024,3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899,15289,
    16818,18500,20350,22385,24623,27086,29794,32767 };
constexpr int kIndex[8] = { -1, -1, -1, -1, 2, 4, 6, 8 };
inline uint8_t encodeSample(int s, int& pred, int& idx) {
    int diff = s - pred, step = kStep[idx];
    uint8_t code = 0;
    if (diff < 0) { code = 8; diff = -diff; }
    int delta = step >> 3;
    if (diff >= step) { code |= 4; diff -= step; delta += step; }
    step >>= 1;
    if (diff >= step) { code |= 2; diff -= step; delta += step; }
    step >>= 1;
    if (diff >= step) { code |= 1; delta += step; }
    pred += (code & 8) ? -delta : delta;
    pred = std::max(-32768, std::min(32767, pred));
    idx = std::max(0, std::min(88, idx + kIndex[code & 7]));
    return code;
}
inline int decodeSample(uint8_t code, int& pred, int& idx) {
    const int step = kStep[idx];
    int delta = step >> 3;
    if (code & 4) delta += step;
    if (code & 2) delta += step >> 1;
    if (code & 1) delta += step >> 2;
    pred += (code & 8) ? -delta : delta;
    pred = std::max(-32768, std::min(32767, pred));
    idx = std::max(0, std::min(88, idx + kIndex[code & 7]));
    return pred;
}
} // namespace adpcm

// pcm -> bytes. Unknown / custom codecs: empty (the mod's own code does those).
inline std::vector<uint8_t> encode(uint8_t codec, const int16_t* pcm, size_t n) {
    std::vector<uint8_t> out;
    if (!pcm || n == 0) return out;
    if (codec == PCM16) {
        out.resize(n * 2);
        for (size_t i = 0; i < n; ++i) { out[i * 2] = static_cast<uint8_t>(pcm[i] & 0xFF); out[i * 2 + 1] = static_cast<uint8_t>((pcm[i] >> 8) & 0xFF); }
    } else if (codec == MULAW) {
        out.resize(n);
        for (size_t i = 0; i < n; ++i) out[i] = mulawEncode(pcm[i]);
    } else if (codec == ADPCM) {
        int pred = pcm[0], idx = 0;
        out.push_back(static_cast<uint8_t>(pred & 0xFF)); out.push_back(static_cast<uint8_t>((pred >> 8) & 0xFF));
        out.push_back(static_cast<uint8_t>(idx));
        for (size_t i = 0; i < n; i += 2) {
            const uint8_t a = adpcm::encodeSample(pcm[i], pred, idx);
            const uint8_t b = (i + 1 < n) ? adpcm::encodeSample(pcm[i + 1], pred, idx) : 0;
            out.push_back(static_cast<uint8_t>(a | (b << 4)));
        }
    }
    return out;
}

// bytes -> pcm (at most `maxSamples`). False for a codec this function doesn't know, or bad data.
inline bool decode(uint8_t codec, const uint8_t* d, size_t n, std::vector<int16_t>& out, size_t maxSamples = 48000) {
    out.clear();
    if (!d) return false;
    if (codec == PCM16) {
        const size_t count = std::min(n / 2, maxSamples);
        out.resize(count);
        for (size_t i = 0; i < count; ++i) out[i] = static_cast<int16_t>(d[i * 2] | (d[i * 2 + 1] << 8));
        return true;
    }
    if (codec == MULAW) {
        const size_t count = std::min(n, maxSamples);
        out.resize(count);
        for (size_t i = 0; i < count; ++i) out[i] = mulawDecode(d[i]);
        return true;
    }
    if (codec == ADPCM) {
        if (n < 3) return false;
        int pred = static_cast<int16_t>(d[0] | (d[1] << 8)), idx = std::min<int>(d[2], 88);
        const size_t count = std::min((n - 3) * 2, maxSamples);
        out.resize(count);
        for (size_t i = 0; i < count; ++i) {
            const uint8_t byte = d[3 + i / 2];
            out[i] = static_cast<int16_t>(adpcm::decodeSample((i & 1) ? (byte >> 4) : (byte & 0x0F), pred, idx));
        }
        return true;
    }
    return false;
}

inline float rms(const int16_t* pcm, size_t n) {
    if (!pcm || n == 0) return 0.0f;
    double sum = 0;
    for (size_t i = 0; i < n; ++i) sum += static_cast<double>(pcm[i]) * pcm[i];
    return static_cast<float>(std::sqrt(sum / static_cast<double>(n)) / 32768.0);
}

inline uint8_t codecFromName(const std::string& s, uint8_t fallback = ADPCM) {
    if (s == "pcm16" || s == "pcm") return PCM16;
    if (s == "mulaw") return MULAW;
    if (s == "adpcm") return ADPCM;
    return fallback;
}
inline const char* codecName(uint8_t c) { return c == PCM16 ? "pcm16" : c == MULAW ? "mulaw" : c == ADPCM ? "adpcm" : "custom"; }

// ===========================================================================
// Jitter buffer: what arrives out of order or in bursts is played in order and evenly
// ===========================================================================
class JitterBuffer {
public:
    explicit JitterBuffer(size_t prime = 2, size_t maxFrames = 12) : m_prime(prime), m_max(maxFrames) {}

    // seq: the packet's number (wraps at 65536). A frame older than the one already played is dropped.
    void push(uint16_t seq, std::vector<int16_t>&& pcm) {
        if (m_started && static_cast<int16_t>(seq - m_last) <= 0) return;            // late: its turn has passed
        for (const auto& f : m_frames) if (f.seq == seq) return;                       // twice
        Frame fr{ seq, std::move(pcm) };
        auto it = m_frames.begin();
        while (it != m_frames.end() && static_cast<int16_t>(it->seq - seq) < 0) ++it;   // keep them in order
        m_frames.insert(it, std::move(fr));
        while (m_frames.size() > m_max) { m_last = m_frames.front().seq; m_started = true; m_frames.pop_front(); }   // too far behind: skip ahead
    }
    // The next frame to play, or false when there isn't one yet (still filling, or the speaker stopped)
    bool pop(std::vector<int16_t>& out) {
        if (!m_playing) {
            if (m_frames.size() < m_prime) return false;
            m_playing = true;
        }
        if (m_frames.empty()) { m_playing = false; return false; }                    // ran dry: fill up again
        out = std::move(m_frames.front().pcm);
        m_last = m_frames.front().seq;
        m_started = true;
        m_frames.pop_front();
        return true;
    }
    size_t size() const { return m_frames.size(); }
    void clear() { m_frames.clear(); m_playing = false; m_started = false; }

private:
    struct Frame { uint16_t seq; std::vector<int16_t> pcm; };
    std::deque<Frame> m_frames;
    size_t m_prime, m_max;
    uint16_t m_last = 0;
    bool m_started = false, m_playing = false;
};

// ===========================================================================
// What the clients are told, and what the server keeps for each player
// ===========================================================================
struct Config {
    std::string mode = "proximity";
    float range = 48.0f;
    int rate = kDefaultRate;
    int frameMs = kDefaultFrame;
    uint8_t codec = ADPCM;
    bool positional = true;

    std::string toText() const {
        return "mode=" + mode + ";range=" + std::to_string(static_cast<int>(range)) + ";rate=" + std::to_string(rate) +
               ";frame=" + std::to_string(frameMs) + ";codec=" + std::to_string(static_cast<int>(codec)) +
               ";positional=" + (positional ? "1" : "0");
    }
    static Config fromText(const std::string& t) {
        Config c;
        size_t p = 0;
        while (p < t.size()) {
            size_t e = t.find(';', p);
            if (e == std::string::npos) e = t.size();
            const std::string kv = t.substr(p, e - p);
            const size_t eq = kv.find('=');
            if (eq != std::string::npos) {
                const std::string k = kv.substr(0, eq), v = kv.substr(eq + 1);
                const double num = std::atof(v.c_str());
                if (k == "mode") c.mode = v.substr(0, 16);
                else if (k == "range") c.range = clampf(static_cast<float>(num), 1.0f, 512.0f);
                else if (k == "rate") c.rate = (num == 8000 || num == 12000 || num == 16000 || num == 24000 || num == 48000) ? static_cast<int>(num) : kDefaultRate;
                else if (k == "frame") c.frameMs = (num == 10 || num == 20 || num == 40) ? static_cast<int>(num) : kDefaultFrame;
                else if (k == "codec") c.codec = static_cast<uint8_t>(std::max(0.0, std::min(255.0, num)));
                else if (k == "positional") c.positional = num != 0;
            }
            p = e + 1;
        }
        return c;
    }
};

// ===========================================================================
// The server: who hears whom
// ===========================================================================
class Server {
public:
    struct Peer { uint16_t id; std::string name; glm::vec3 pos; std::string dim; };
    struct Transport {
        std::function<std::vector<Peer>()> peers;                    // everyone joined (the host as kHostId)
        // an unreliable voice packet to one player (`to` == kHostId: the game that hosts plays it itself)
        std::function<void(uint16_t to, uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags,
                           const uint8_t* data, size_t n)> sendVoice;
        // a player's voice state to one player, or to everyone (to == kAll)  (reliable)
        std::function<void(uint16_t to, uint16_t id, uint8_t flags)> sendState;
        std::function<void(uint16_t to, const std::string& text)> sendConfig;   // reliable; to == kAll: everyone
    };

    struct PlayerState {
        std::string name;
        bool selfMuted = false, deafened = false, serverMuted = false, enabled = false;
        std::string group;
        std::string party;      // players in the same party always hear each other, at any distance (any mode but "off")
        double lastPacket = -10.0;
        bool speaking = false;
        double tokens = 200.0, refill = 0.0;
        uint8_t lastSent = 0xFF;                                      // the flags last announced
    };

    Config cfg;
    int maxListeners = 32;
    bool sameDimension = true;
    std::function<bool(const std::string& speaker, const std::string& listener, float distance, float& gain)> router;
    std::function<void(const std::string& name, uint8_t flags)> onState;                 // (Lua hook)
    std::function<bool(const std::string& name, uint8_t codec, size_t bytes)> onPacket;  // (Lua hook): false drops it

    void setTransport(Transport t) { m_t = std::move(t); }

    uint8_t flagsOf(const PlayerState& p) const {
        return static_cast<uint8_t>((p.speaking ? F_SPEAKING : 0) | (p.selfMuted ? F_MUTED : 0) | (p.deafened ? F_DEAFENED : 0) |
                                    (p.serverMuted ? F_SERVER_MUTED : 0) | (p.enabled ? F_ENABLED : 0));
    }

    // A player joined: tell them how voice works here, and everybody's state
    void playerJoined(uint16_t id, const std::string& name) {
        PlayerState& p = m_players[id];
        p.name = name;
        p.enabled = false;
        if (m_t.sendConfig) m_t.sendConfig(id, cfg.toText());
        if (m_t.sendState)
            for (const auto& [other, st] : m_players)
                if (other != id && st.enabled) m_t.sendState(id, other, flagsOf(st));
    }
    void playerLeft(uint16_t id) {
        auto it = m_players.find(id);
        if (it == m_players.end()) return;
        if (m_t.sendState) m_t.sendState(kAll, id, 0);
        m_players.erase(it);
    }
    void broadcastConfig() { if (m_t.sendConfig) m_t.sendConfig(kAll, cfg.toText()); }

    // A player's own flags (muted, deafened, enabled)
    void onClientState(uint16_t id, uint8_t flags) {
        auto it = m_players.find(id);
        if (it == m_players.end()) return;
        PlayerState& p = it->second;
        p.selfMuted = (flags & F_MUTED) != 0;
        p.deafened = (flags & F_DEAFENED) != 0;
        p.enabled = (flags & F_ENABLED) != 0;
        announce(id, p);
    }

    // A voice packet from a player. Everything about it is checked here.
    void onVoicePacket(uint16_t from, uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* d, size_t n) {
        auto it = m_players.find(from);
        if (it == m_players.end() || n == 0 || n > kMaxPacket || cfg.mode == "off") return;
        PlayerState& p = it->second;
        const double t = now();
        p.tokens = std::min(200.0, p.tokens + (t - p.refill) * 100.0);      // 100 packets a second, 200 at once
        p.refill = t;
        if (p.tokens < 1.0) return;
        p.tokens -= 1.0;
        if (p.serverMuted) return;
        if (onPacket && !onPacket(p.name, codec, n)) return;
        p.lastPacket = t;
        p.enabled = true;
        if (!p.speaking && !(flags & P_END)) { p.speaking = true; announce(from, p); }

        const std::vector<Peer> peers = m_t.peers ? m_t.peers() : std::vector<Peer>();
        const Peer* me = nullptr;
        for (const auto& q : peers) if (q.id == from) { me = &q; break; }
        if (!me) return;

        struct Cand { const Peer* peer; float dist; float gain; bool party; };
        std::vector<Cand> cands;
        for (const auto& q : peers) {
            if (q.id == from) continue;
            auto ps = m_players.find(q.id);
            if (ps != m_players.end() && ps->second.deafened) continue;
            const bool otherDim = sameDimension && q.dim != me->dim;
            if (otherDim && (p.party.empty() || ps == m_players.end() || ps->second.party != p.party)) continue;
            const float dist = glm::length(q.pos - me->pos);
            float gain = 1.0f;
            bool hear = false;
            if (cfg.mode == "global") hear = true;
            else if (cfg.mode == "proximity") hear = dist <= cfg.range;
            else if (cfg.mode == "group") hear = !p.group.empty() && ps != m_players.end() && ps->second.group == p.group;
            else if (cfg.mode == "custom") hear = false;
            if (router && (cfg.mode == "custom" || hear)) {
                float g = 1.0f;
                if (routed(p.name, ps != m_players.end() ? ps->second.name : q.name, dist, g, t)) { hear = true; gain = g; }
                else hear = false;
            }
            if (otherDim) hear = false;
            bool viaParty = false;
            if (!hear && cfg.mode != "off" && !p.party.empty() && ps != m_players.end() && ps->second.party == p.party) {
                hear = true; gain = 1.0f; viaParty = true;       // a party ignores distance, dimension and the router
            }
            if (hear) cands.push_back({ &q, dist, gain, viaParty });
        }
        if (static_cast<int>(cands.size()) > maxListeners) {
            std::partial_sort(cands.begin(), cands.begin() + maxListeners, cands.end(), [](const Cand& a, const Cand& b) { return a.dist < b.dist; });
            cands.resize(static_cast<size_t>(maxListeners));
        }
        m_lastListeners[from].clear();
        const uint8_t outFlags = static_cast<uint8_t>((cfg.positional && cfg.mode == "proximity" ? P_POSITIONAL : 0) | (flags & P_END));
        for (const auto& c : cands) {
            m_lastListeners[from].push_back(c.peer->name);
            if (m_t.sendVoice) m_t.sendVoice(c.peer->id, from, codec, seq, static_cast<uint8_t>(clampf(c.gain, 0.0f, 1.0f) * 255.0f + 0.5f), static_cast<uint8_t>(c.party ? (outFlags & ~P_POSITIONAL) : outFlags), d, n);
        }
    }

    // time passes: nobody is "speaking" 0.4 s after their last packet
    void update() {
        const double t = now();
        for (auto& [id, p] : m_players)
            if (p.speaking && t - p.lastPacket > 0.4) { p.speaking = false; announce(id, p); }
    }

    // ---- what mods ask for ----
    PlayerState* find(const std::string& name) {
        for (auto& [id, p] : m_players) if (p.name == name) return &p;
        return nullptr;
    }
    uint16_t idOf(const std::string& name) const {
        for (const auto& [id, p] : m_players) if (p.name == name) return id;
        return kAll;
    }
    bool setServerMuted(const std::string& name, bool muted) {
        for (auto& [id, p] : m_players) if (p.name == name) { p.serverMuted = muted; announce(id, p); return true; }
        return false;
    }
    bool setGroup(const std::string& name, const std::string& g) {
        PlayerState* p = find(name);
        if (!p) return false;
        p->group = g.substr(0, 48);
        return true;
    }
    std::vector<std::string> listenersOf(const std::string& name) const {
        const uint16_t id = idOf(name);
        auto it = m_lastListeners.find(id);
        return it == m_lastListeners.end() ? std::vector<std::string>() : it->second;
    }
    const std::map<uint16_t, PlayerState>& players() const { return m_players; }
    Transport& transport() { return m_t; }

private:
    Transport m_t;
    std::map<uint16_t, PlayerState> m_players;
    std::map<uint16_t, std::vector<std::string>> m_lastListeners;
    struct Cached { float gain; bool hear; double until; };
    std::unordered_map<uint32_t, Cached> m_routeCache;

    void announce(uint16_t id, PlayerState& p) {
        const uint8_t f = flagsOf(p);
        if (f == p.lastSent) return;
        p.lastSent = f;
        if (m_t.sendState) m_t.sendState(kAll, id, f);
        if (onState) onState(p.name, f);
    }
    // the router function is asked at most 4 times a second for each pair
    bool routed(const std::string& from, const std::string& to, float dist, float& gain, double t) {
        const uint32_t key = static_cast<uint32_t>(std::hash<std::string>()(from) * 31u + std::hash<std::string>()(to));
        auto it = m_routeCache.find(key);
        if (it != m_routeCache.end() && it->second.until > t) { gain = it->second.gain; return it->second.hear; }
        float g = 1.0f;
        const bool hear = router(from, to, dist, g);
        if (m_routeCache.size() > 4096) m_routeCache.clear();
        m_routeCache[key] = { g, hear, t + 0.25 };
        gain = g;
        return hear;
    }
};

// ===========================================================================
// The client: capture, sending, receiving, playing
// ===========================================================================

// The microphone and the speakers (VoiceAudio.h is the OpenAL one; tests use a fake)
class AudioBackend {
public:
    virtual ~AudioBackend() = default;
    virtual bool available() = 0;
    virtual std::vector<std::string> inputDevices() = 0;
    virtual bool captureOpen(const std::string& device, int rate) = 0;
    virtual void captureClose() = 0;
    virtual size_t captureRead(int16_t* out, size_t maxSamples) = 0;         // what has been recorded since the last call
    // speaker streams: a stream plays what is queued, one buffer after another
    virtual int streamOpen() = 0;
    virtual void streamClose(int handle) = 0;
    virtual void streamQueue(int handle, const int16_t* pcm, size_t n, int rate) = 0;
    virtual size_t streamQueued(int handle) = 0;                             // samples waiting to be played
    virtual void streamPlace(int handle, bool positional, const glm::vec3& pos, float maxDistance) = 0;
    virtual void streamGain(int handle, float gain) = 0;
    virtual void service() {}                                                // once a frame
    // where voice plays: "" = the game's own sound device, otherwise one of outputDevices()
    virtual std::vector<std::string> outputDevices() { return {}; }
    virtual std::string outputDevice() { return {}; }
    virtual bool setOutputDevice(const std::string&, std::string* why = nullptr) { if (why) *why = "Not supported here"; return false; }
    virtual void setListener(const glm::vec3&, const glm::vec3&, const glm::vec3&) {}   // (the voice output has its own listener)
};

class Client {
public:
    struct IO {
        std::function<bool(uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* d, size_t n)> send;   // to the server
        std::function<bool(uint8_t flags)> sendState;
        std::function<bool(uint16_t id, glm::vec3& pos)> positionOf;     // where a speaker stands (false: not seen)
        std::function<std::string(uint16_t id)> nameOf;
        std::function<uint16_t(const std::string&)> idOf;
        std::function<std::string()> myName;
    };
    struct Packet { uint16_t speaker; uint8_t codec; uint16_t seq; uint8_t gain; uint8_t flags; std::vector<uint8_t> data; };
    struct StateMsg { uint16_t id; uint8_t flags; };
    struct PlayerView { uint8_t flags = 0; };

    AudioBackend* audio = nullptr;
    std::function<void(const std::string&)> rememberOutputDevice;   // voice.set_output_device(name, { remember = true })
    IO io;
    Config cfg;
    bool serverSupported = false;
    // what hooks and settings do
    bool capturing = false, injectOnly = false, transmit = false, muted = false, deafened = false, loopback = false;
    float vadThreshold = -1.0f;                 // < 0: off
    float vadHangoverMs = 250.0f;
    float inputGain = 1.0f, outputVolume = 1.0f;
    uint8_t sendCodec = ADPCM;
    float level = 0.0f;
    struct Stats { uint64_t sent = 0, received = 0, bytesOut = 0, bytesIn = 0, dropped = 0, played = 0; } stats;
    // hooks (set by the Lua binding): return false to drop the frame / replace its samples
    std::function<bool(std::vector<int16_t>& pcm, float rms)> onCapture;
    std::function<bool(const std::string& name, uint8_t codec, const std::vector<uint8_t>& data, uint16_t seq, std::vector<int16_t>& pcmOut)> onCustom;
    std::function<void(const std::string& name, uint8_t flags)> onState;
    // The player's permission to open the real microphone (Settings > Accessibility > Voice chat). A mod that
    // feeds its own audio (source = "inject") needs none. Unset: allowed (tests).
    std::function<bool()> micAllowed;

    void applyConfig(const std::string& text) {
        const Config c = Config::fromText(text);
        const bool rateChanged = c.rate != cfg.rate || c.frameMs != cfg.frameMs;
        cfg = c;
        serverSupported = true;
        if (!m_userCodec) sendCodec = cfg.codec < CUSTOM ? cfg.codec : static_cast<uint8_t>(ADPCM);
        if (rateChanged && capturing) { stopCapture(); startCapture(m_device, injectOnly); }
        if (io.sendState) io.sendState(stateFlags());
    }

    uint8_t stateFlags() const {
        return static_cast<uint8_t>((muted ? F_MUTED : 0) | (deafened ? F_DEAFENED : 0) | (capturing ? F_ENABLED : 0));
    }
    void pushState() { if (io.sendState) io.sendState(stateFlags()); }

    bool startCapture(const std::string& device, bool injectOnlyMode, std::string* why = nullptr) {
        if (capturing) stopCapture();
        injectOnly = injectOnlyMode;
        if (!injectOnlyMode) {
            if (micAllowed && !micAllowed()) { if (why) *why = "the player has not allowed mods to use the microphone (Settings > Accessibility > Voice chat)"; return false; }
            if (!audio || !audio->available()) { if (why) *why = "no audio device"; return false; }
            if (!audio->captureOpen(device, cfg.rate)) { if (why) *why = "can't open the microphone"; return false; }
        }
        m_device = device;
        m_capBuf.clear();
        m_inject.clear();
        capturing = true;
        pushState();
        return true;
    }
    void stopCapture() {
        if (!capturing) return;
        if (!injectOnly && audio) audio->captureClose();
        capturing = false;
        m_wasSending = false;
        pushState();
    }
    void setCodec(uint8_t c) { sendCodec = c; m_userCodec = true; }

    size_t frameSamples() const { return static_cast<size_t>(cfg.rate) * static_cast<size_t>(cfg.frameMs) / 1000; }

    // audio into the outgoing voice (a soundboard, a radio)
    void inject(const int16_t* pcm, size_t n) {
        if (m_inject.size() + n > static_cast<size_t>(cfg.rate) * 20) return;       // at most 20 seconds waiting
        m_inject.insert(m_inject.end(), pcm, pcm + n);
    }

    // audio into the speakers; positional: where it comes from
    void play(const std::string& stream, const int16_t* pcm, size_t n, int rate, bool positional, const glm::vec3& pos, float volume) {
        if (!audio || !audio->available() || !pcm || n == 0) return;
        Speaker& sp = speakerFor("local:" + stream, true);
        sp.localRate = rate;
        sp.volume = volume;
        audio->streamPlace(sp.handle, positional, pos, cfg.range);
        audio->streamGain(sp.handle, clampf(volume * outputVolume, 0.0f, 4.0f));
        audio->streamQueue(sp.handle, pcm, n, rate);
        sp.lastActive = now();
    }
    void stopStream(const std::string& stream) {
        auto it = m_speakers.find("local:" + stream);
        if (it == m_speakers.end()) return;
        if (audio) audio->streamClose(it->second.handle);
        m_speakers.erase(it);
    }

    bool isSpeaking(const std::string& name) const {
        auto it = m_players.find(name);
        return it != m_players.end() && (it->second.flags & F_SPEAKING);
    }
    const std::map<std::string, PlayerView>& players() const { return m_players; }
    void mutePlayer(const std::string& name, bool m) { if (m) m_localMuted.insert(name); else m_localMuted.erase(name); }
    void playerVolume(const std::string& name, float v) { m_playerVolume[name] = clampf(v, 0.0f, 4.0f); }
    bool localMuted(const std::string& name) const { return m_localMuted.count(name) > 0; }

    // Once a frame
    void update(double dt, std::vector<Packet>&& packets, std::vector<StateMsg>&& states) {
        (void)dt;
        for (const auto& s : states) handleState(s);
        for (auto& p : packets) handlePacket(p);
        pumpCapture();
        pumpPlayback();
        if (audio) audio->service();
    }

    // the Lua binding sends custom-codec packets through here
    bool sendRaw(uint8_t codec, const uint8_t* d, size_t n) {
        if (n == 0 || n > kMaxPacket || !io.send || muted) return false;
        const bool ok = io.send(codec, m_seq++, 0, d, n);
        if (ok) { ++stats.sent; stats.bytesOut += n; }
        return ok;
    }
    // A new session (joined somewhere else, left): other players are forgotten, the microphone stays as it is
    void reset() {
        for (auto& [k, sp] : m_speakers) if (audio) audio->streamClose(sp.handle);
        m_speakers.clear();
        m_players.clear();
        m_lastHeard.clear();
        serverSupported = false;
    }

private:
    struct Speaker {
        int handle = 0;
        JitterBuffer jitter;
        double lastActive = 0.0;
        float volume = 1.0f;
        bool positional = false;
        int localRate = 0;
        std::string name;
        uint16_t id = 0;
    };
    std::map<std::string, Speaker> m_speakers;
    std::map<std::string, PlayerView> m_players;
    std::set<std::string> m_localMuted;
    std::map<std::string, float> m_playerVolume;
    std::vector<int16_t> m_capBuf, m_inject;
    std::string m_device;
    uint16_t m_seq = 0;
    bool m_userCodec = false, m_wasSending = false;
    double m_lastLoud = -10.0;

    Speaker& speakerFor(const std::string& key, bool local) {
        auto it = m_speakers.find(key);
        if (it != m_speakers.end()) return it->second;
        Speaker sp;
        sp.handle = audio ? audio->streamOpen() : 0;
        sp.name = key;
        (void)local;
        return m_speakers.emplace(key, std::move(sp)).first->second;
    }

    void handleState(const StateMsg& s) {
        const std::string name = io.nameOf ? io.nameOf(s.id) : std::string();
        if (name.empty()) return;
        serverSupported = true;
        PlayerView& v = m_players[name];
        const bool changed = v.flags != s.flags;
        v.flags = s.flags;
        if (s.flags == 0 && !(s.flags & F_ENABLED)) { /* left, or never used voice: kept so is_speaking is simply false */ }
        if (changed && onState) onState(name, s.flags);
    }

    void handlePacket(Packet& p) {
        if (p.speaker != kSelf) { ++stats.received; stats.bytesIn += p.data.size(); }
        std::string name = p.speaker == kSelf ? std::string("(you)") : (io.nameOf ? io.nameOf(p.speaker) : std::string());
        if (name.empty()) name = "#" + std::to_string(p.speaker);
        if (deafened || m_localMuted.count(name)) { ++stats.dropped; return; }
        std::vector<int16_t> pcm;
        if (p.codec >= CUSTOM) {
            if (!onCustom || !onCustom(name, p.codec, p.data, p.seq, pcm) || pcm.empty()) return;
        } else if (!decode(p.codec, p.data.data(), p.data.size(), pcm, static_cast<size_t>(cfg.rate) / 2)) {
            return;
        }
        if (pcm.empty()) return;
        Speaker& sp = speakerFor("p:" + std::to_string(p.speaker), false);
        sp.id = p.speaker;
        sp.name = name;
        sp.positional = (p.flags & P_POSITIONAL) != 0;
        sp.volume = (p.gain / 255.0f);
        sp.lastActive = now();
        sp.localRate = 0;
        sp.jitter.push(p.seq, std::move(pcm));
        // a packet is "speaking" for the speaker's icon too, without waiting for the server's state
        m_players[name].flags |= F_SPEAKING;
        m_lastHeard[name] = now();
    }

    std::map<std::string, double> m_lastHeard;

    void pumpCapture() {
        // the speaking flag of other players is the server's: it clears it. Ours decays on its own
        if (!capturing) return;
        if (!injectOnly && micAllowed && !micAllowed()) { stopCapture(); return; }   // the player took the permission back
        const size_t frame = std::max<size_t>(1, frameSamples());
        if (!injectOnly && audio) {
            int16_t tmp[4096];
            for (int guard = 0; guard < 16; ++guard) {
                const size_t got = audio->captureRead(tmp, 4096);
                if (got == 0) break;
                m_capBuf.insert(m_capBuf.end(), tmp, tmp + got);
                if (got < 4096) break;
            }
            if (m_capBuf.size() > frame * 50) m_capBuf.erase(m_capBuf.begin(), m_capBuf.end() - static_cast<std::ptrdiff_t>(frame * 10));   // far behind: keep the newest
        }
        // frames: the microphone's, or (inject mode / mixed in) what a mod injected
        auto takeFrame = [&](std::vector<int16_t>& out) -> bool {
            out.assign(frame, 0);
            bool any = false;
            if (!injectOnly && m_capBuf.size() >= frame) {
                std::copy(m_capBuf.begin(), m_capBuf.begin() + static_cast<std::ptrdiff_t>(frame), out.begin());
                m_capBuf.erase(m_capBuf.begin(), m_capBuf.begin() + static_cast<std::ptrdiff_t>(frame));
                any = true;
            }
            if (!m_inject.empty()) {
                const size_t n = std::min(frame, m_inject.size());
                for (size_t i = 0; i < n; ++i) out[i] = static_cast<int16_t>(std::max(-32768, std::min(32767, static_cast<int>(out[i]) + m_inject[i])));
                m_inject.erase(m_inject.begin(), m_inject.begin() + static_cast<std::ptrdiff_t>(n));
                any = true;
            }
            return any;
        };
        std::vector<int16_t> pcm;
        for (int guard = 0; guard < 8 && takeFrame(pcm); ++guard) {
            for (auto& s : pcm) s = static_cast<int16_t>(std::max(-32768.0f, std::min(32767.0f, s * inputGain)));
            const float loud = rms(pcm.data(), pcm.size());
            level = loud;
            if (onCapture && !onCapture(pcm, loud)) continue;                    // a mod dropped it
            bool send = false;
            if (vadThreshold >= 0.0f) {
                if (loud >= vadThreshold) m_lastLoud = now();
                send = (now() - m_lastLoud) * 1000.0 <= vadHangoverMs;
            } else {
                send = transmit;
            }
            if (injectOnly) send = true;                                         // a mod's own stream is always sent
            if (muted || !send) {
                if (m_wasSending && io.send && !muted) { uint8_t z = 0; io.send(sendCodec, m_seq++, P_END, &z, 1); }
                m_wasSending = false;
                continue;
            }
            m_wasSending = true;
            std::vector<uint8_t> bytes = encode(sendCodec < CUSTOM ? sendCodec : static_cast<uint8_t>(ADPCM), pcm.data(), pcm.size());
            if (!bytes.empty() && io.send && io.send(sendCodec < CUSTOM ? sendCodec : static_cast<uint8_t>(ADPCM), m_seq++, 0, bytes.data(), bytes.size())) {
                ++stats.sent; stats.bytesOut += bytes.size();
            }
            if (loopback && !bytes.empty()) {
                Packet self{ kSelf, sendCodec < CUSTOM ? sendCodec : static_cast<uint8_t>(ADPCM), static_cast<uint16_t>(m_seq - 1), 255, 0, std::move(bytes) };
                handlePacket(self);
            }
        }
    }

    void pumpPlayback() {
        if (!audio || !audio->available()) return;
        const double t = now();
        const size_t frame = std::max<size_t>(1, frameSamples());
        for (auto it = m_speakers.begin(); it != m_speakers.end();) {
            Speaker& sp = it->second;
            const bool isLocal = it->first.rfind("local:", 0) == 0;
            if (!isLocal) {
                std::vector<int16_t> pcm;
                // keep about 60 ms queued: the jitter buffer evens out what the network delivers
                int guard = 0;
                while (audio->streamQueued(sp.handle) < frame * 3 && sp.jitter.pop(pcm) && guard++ < 6)
                    audio->streamQueue(sp.handle, pcm.data(), pcm.size(), cfg.rate);
                glm::vec3 pos(0.0f);
                const bool placed = sp.positional && io.positionOf && io.positionOf(sp.id, pos);
                audio->streamPlace(sp.handle, placed, pos, cfg.range);
                float vol = sp.volume * outputVolume;
                auto pv = m_playerVolume.find(sp.name);
                if (pv != m_playerVolume.end()) vol *= pv->second;
                audio->streamGain(sp.handle, clampf(vol, 0.0f, 4.0f));
            }
            // a speaker silent for a while is let go (its source is freed)
            if (t - sp.lastActive > 5.0 && audio->streamQueued(sp.handle) == 0 && (isLocal || sp.jitter.size() == 0)) {
                audio->streamClose(sp.handle);
                it = m_speakers.erase(it);
                continue;
            }
            ++it;
        }
        // players whose voice has been quiet for half a second are not "speaking" (the server says so too)
        for (auto& [name, v] : m_players) {
            auto h = m_lastHeard.find(name);
            if ((v.flags & F_SPEAKING) && h != m_lastHeard.end() && t - h->second > 0.5 && !serverSupported) v.flags &= ~F_SPEAKING;
        }
    }
};

// ===========================================================================
// Lua
// ===========================================================================
#ifndef VOICE_NO_LUA

inline std::string pcmToString(const std::vector<int16_t>& pcm) {
    std::string s(pcm.size() * 2, '\0');
    for (size_t i = 0; i < pcm.size(); ++i) { s[i * 2] = static_cast<char>(pcm[i] & 0xFF); s[i * 2 + 1] = static_cast<char>((pcm[i] >> 8) & 0xFF); }
    return s;
}
inline std::vector<int16_t> pcmFromString(const std::string& s) {
    std::vector<int16_t> pcm(s.size() / 2);
    for (size_t i = 0; i < pcm.size(); ++i)
        pcm[i] = static_cast<int16_t>(static_cast<uint8_t>(s[i * 2]) | (static_cast<uint8_t>(s[i * 2 + 1]) << 8));
    return pcm;
}
inline uint8_t codecArg(const sol::object& o, uint8_t fallback) {
    if (o.is<std::string>()) return codecFromName(o.as<std::string>(), fallback);
    if (o.is<int>()) return static_cast<uint8_t>(std::max(0, std::min(255, o.as<int>())));
    return fallback;
}
inline sol::table stateTable(sol::state_view L, uint8_t f) {
    sol::table t = L.create_table();
    t["speaking"] = (f & F_SPEAKING) != 0;
    t["muted"] = (f & F_MUTED) != 0;
    t["deafened"] = (f & F_DEAFENED) != 0;
    t["server_muted"] = (f & F_SERVER_MUTED) != 0;
    t["enabled"] = (f & F_ENABLED) != 0;
    return t;
}

// The server's functions. `server` and `lua` must outlive the table.
inline void installServer(sol::state_view lua, Server& server) {
    sol::table v = lua["voice"].valid() ? lua["voice"].get<sol::table>() : lua.create_named_table("voice");
    Server* S = &server;
    v["set_mode"] = [S](const std::string& m) {
        if (m != "proximity" && m != "global" && m != "group" && m != "custom" && m != "off") return false;
        S->cfg.mode = m;
        S->cfg.positional = (m == "proximity");
        S->broadcastConfig();
        return true;
    };
    v["get_mode"] = [S]() { return S->cfg.mode; };
    v["set_range"] = [S](float r) { S->cfg.range = clampf(r, 1.0f, 512.0f); S->broadcastConfig(); };
    v["get_range"] = [S]() { return S->cfg.range; };
    v["set_max_listeners"] = [S](int n) { S->maxListeners = std::max(1, std::min(64, n)); };
    v["set_same_dimension"] = [S](bool b) { S->sameDimension = b; };
    v["set_codec"] = [S](const std::string& c) {
        if (c != "pcm16" && c != "mulaw" && c != "adpcm") return false;
        S->cfg.codec = codecFromName(c);
        S->broadcastConfig();
        return true;
    };
    v["mute"] = [S](const std::string& name, bool m, sol::optional<std::string>) { return S->setServerMuted(name, m); };
    v["is_muted"] = [S](const std::string& name) {
        auto* p = S->find(name);
        return p ? p->serverMuted : false;
    };
    v["set_group"] = [S](const std::string& name, sol::optional<std::string> g) { return S->setGroup(name, g.value_or("")); };
    v["get_group"] = [S](const std::string& name, sol::this_state ts) -> sol::object {
        auto* p = S->find(name);
        if (!p || p->group.empty()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, p->group);
    };
    // Parties: players in one party hear each other wherever they are (a private chat for friends)
    v["set_party"] = [S](const std::string& name, sol::optional<std::string> party) {
        auto* p = S->find(name);
        if (!p) return false;
        p->party = party.value_or("").substr(0, 48);
        return true;
    };
    v["get_party"] = [S](const std::string& name, sol::this_state ts) -> sol::object {
        auto* p = S->find(name);
        if (!p || p->party.empty()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, p->party);
    };
    v["party_members"] = [S](const std::string& party, sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (!party.empty()) for (const auto& [id, p] : S->players()) if (p.party == party) t[i++] = p.name;
        return t;
    };
    v["set_router"] = [S, lua](sol::optional<sol::function> fn) mutable {
        if (!fn) { S->router = nullptr; return; }
        sol::function f = *fn;
        S->router = [f](const std::string& from, const std::string& to, float dist, float& gain) {
            sol::protected_function_result r = f(from, to, dist);
            if (!r.valid()) return false;
            sol::object o = r.get<sol::object>();
            if (o.is<bool>()) { gain = 1.0f; return o.as<bool>(); }
            if (o.is<double>()) { gain = clampf(static_cast<float>(o.as<double>()), 0.0f, 1.0f); return gain > 0.0f; }
            return false;
        };
    };
    sol::object prevState = v["get_state"];
    v["get_state"] = [S, prevState](const std::string& name, sol::this_state ts) -> sol::object {
        auto* p = S->find(name);
        if (p) return sol::make_object(ts, stateTable(sol::state_view(ts), S->flagsOf(*p)));
        if (prevState.is<sol::function>()) { sol::protected_function f = prevState.as<sol::function>(); auto r = f(name); if (r.valid()) return r.get<sol::object>(); }
        return sol::make_object(ts, sol::lua_nil);
    };
    // (where this game is both the server and a player, the server's word counts; elsewhere the player's own view)
    sol::object prevSpeaking = v["is_speaking"];
    v["is_speaking"] = [S, prevSpeaking](const std::string& name) {
        auto* p = S->find(name);
        if (p) return p->speaking;
        if (prevSpeaking.is<sol::function>()) { sol::protected_function f = prevSpeaking.as<sol::function>(); auto r = f(name); if (r.valid() && r.get_type() == sol::type::boolean) return r.get<bool>(); }
        return false;
    };
    v["get_listeners"] = [S](const std::string& name, sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        for (const auto& n : S->listenersOf(name)) t[i++] = n;
        return t;
    };
    v["players_in_range"] = [S](float x, float y, float z, float radius, sol::optional<std::string> dim, sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (S->transport().peers)
            for (const auto& p : S->transport().peers())
                if ((!dim || p.dim == *dim) && glm::length(p.pos - glm::vec3(x, y, z)) <= radius) t[i++] = p.name;
        return t;
    };
}

// Hooks the server calls in Lua: on_voice_state(name, state), on_voice_packet(name, codec, bytes)
inline void bindServerHooks(sol::state_view lua, Server& server, std::function<sol::state*()> luaOf) {
    server.onState = [luaOf](const std::string& name, uint8_t flags) {
        sol::state* L = luaOf();
        if (!L) return;
        sol::object f = (*L)["on_voice_state"];
        if (f.is<sol::function>()) { sol::protected_function pf = f.as<sol::function>(); pf(name, stateTable(*L, flags)); }
    };
    server.onPacket = [luaOf](const std::string& name, uint8_t codec, size_t bytes) {
        sol::state* L = luaOf();
        if (!L) return true;
        sol::object f = (*L)["on_voice_packet"];
        if (!f.is<sol::function>()) return true;
        sol::protected_function pf = f.as<sol::function>();
        sol::protected_function_result r = pf(name, static_cast<int>(codec), static_cast<int>(bytes));
        return !(r.valid() && r.get_type() == sol::type::boolean && !r.get<bool>());
    };
    (void)lua;
}

// The client's functions
inline void installClient(sol::state_view lua, Client& client, std::function<sol::state*()> luaOf) {
    sol::table v = lua["voice"].valid() ? lua["voice"].get<sol::table>() : lua.create_named_table("voice");
    Client* C = &client;
    v["available"] = [C]() { return C->audio && C->audio->available(); };
    v["server_supported"] = [C]() { return C->serverSupported; };
    v["config"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        t["mode"] = C->cfg.mode; t["range"] = C->cfg.range; t["rate"] = C->cfg.rate; t["frame_ms"] = C->cfg.frameMs;
        t["codec"] = codecName(C->cfg.codec); t["positional"] = C->cfg.positional;
        return t;
    };
    v["list_input_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->inputDevices()) t[i++] = d;
        return t;
    };
    // Where the voice of other players plays: "" = the game's own sound device, or any name from list_output_devices()
    v["list_output_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->outputDevices()) t[i++] = d;
        return t;
    };
    v["get_output_device"] = [C]() { return C->audio ? C->audio->outputDevice() : std::string(); };
    v["set_output_device"] = [C](const std::string& name, sol::optional<sol::table> opts) {
        std::string why;
        const bool ok = C->audio && C->audio->setOutputDevice(name, &why);
        if (ok && opts && (*opts).get_or("remember", false) && C->rememberOutputDevice) C->rememberOutputDevice(name);
        return std::make_tuple(ok, why);
    };
    v["start_capture"] = [C](sol::optional<sol::table> o, sol::this_state ts) {
        std::string device, why;
        bool inject = false;
        if (o) {
            sol::object d = (*o)["device"];
            if (d.is<std::string>()) device = d.as<std::string>();
            sol::object src = (*o)["source"];
            inject = src.is<std::string>() && src.as<std::string>() == "inject";
            sol::object cod = (*o)["codec"];
            if (cod.valid() && cod.get_type() != sol::type::lua_nil) C->setCodec(codecArg(cod, ADPCM));
        }
        const bool ok = C->startCapture(device, inject, &why);
        return std::make_tuple(ok, ok ? sol::object(sol::lua_nil) : sol::make_object(ts, why));
    };
    v["stop_capture"] = [C]() { C->stopCapture(); };
    v["is_capturing"] = [C]() { return C->capturing; };
    v["set_transmit"] = [C](bool b) { C->transmit = b; };
    v["is_transmitting"] = [C]() { return C->transmit || C->vadThreshold >= 0.0f; };
    v["set_vad"] = [C](sol::object th, sol::optional<float> hangover) {
        C->vadThreshold = th.is<double>() ? clampf(static_cast<float>(th.as<double>()), 0.0f, 1.0f) : -1.0f;
        if (hangover) C->vadHangoverMs = clampf(*hangover, 0.0f, 3000.0f);
    };
    v["set_muted"] = [C](bool b) { C->muted = b; C->pushState(); };
    v["is_muted"] = [C]() { return C->muted; };
    v["set_deafened"] = [C](bool b) { C->deafened = b; C->pushState(); };
    v["is_deafened"] = [C]() { return C->deafened; };
    v["set_input_gain"] = [C](float g) { C->inputGain = clampf(g, 0.0f, 8.0f); };
    v["set_output_volume"] = [C](float g) { C->outputVolume = clampf(g, 0.0f, 4.0f); };
    v["set_player_volume"] = [C](const std::string& n, float g) { C->playerVolume(n, g); };
    v["mute_player"] = [C](const std::string& n, bool m) { C->mutePlayer(n, m); };
    v["is_player_muted"] = [C](const std::string& n) { return C->localMuted(n); };
    v["set_loopback"] = [C](bool b) { C->loopback = b; };
    v["get_level"] = [C]() { return C->level; };
    v["stats"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        t["sent"] = C->stats.sent; t["received"] = C->stats.received; t["bytes_out"] = C->stats.bytesOut;
        t["bytes_in"] = C->stats.bytesIn; t["dropped"] = C->stats.dropped;
        return t;
    };
    v["is_speaking"] = [C](const std::string& n) { return C->isSpeaking(n); };
    v["get_state"] = [C](const std::string& n, sol::this_state ts) -> sol::object {
        auto it = C->players().find(n);
        if (it == C->players().end()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, stateTable(sol::state_view(ts), it->second.flags));
    };
    v["get_players"] = [C](sol::this_state ts) {
        sol::state_view L(ts);
        sol::table t = L.create_table();
        for (const auto& [n, pv] : C->players()) t[n] = stateTable(L, pv.flags);
        return t;
    };
    v["inject"] = [C](const std::string& pcm) { auto s = pcmFromString(pcm); C->inject(s.data(), s.size()); };
    v["play"] = [C](const std::string& pcm, sol::optional<sol::table> o) {
        std::string id = "default";
        float vol = 1.0f;
        glm::vec3 pos(0.0f);
        bool spatial = false;
        int rate = C->cfg.rate;
        if (o) {
            sol::object s = (*o)["stream"];
            if (s.is<std::string>()) id = s.as<std::string>().substr(0, 48);
            sol::object vv = (*o)["volume"];
            if (vv.is<double>()) vol = static_cast<float>(vv.as<double>());
            sol::object r = (*o)["rate"];
            if (r.is<double>()) rate = std::max(4000, std::min(48000, static_cast<int>(r.as<double>())));
            sol::object x = (*o)["x"], y = (*o)["y"], z = (*o)["z"];
            if (x.is<double>() && y.is<double>() && z.is<double>()) {
                pos = glm::vec3(static_cast<float>(x.as<double>()), static_cast<float>(y.as<double>()), static_cast<float>(z.as<double>()));
                spatial = true;
            }
            sol::object sp = (*o)["spatial"];
            if (sp.is<bool>() && !sp.as<bool>()) spatial = false;
        }
        const auto samples = pcmFromString(pcm);
        C->play(id, samples.data(), samples.size(), rate, spatial, pos, vol);
    };
    v["stop_stream"] = [C](const std::string& id) { C->stopStream(id); };
    v["send_raw"] = [C](sol::object codec, const std::string& payload) {
        const uint8_t c = codecArg(codec, CUSTOM);
        if (c < CUSTOM) return false;
        return C->sendRaw(c, reinterpret_cast<const uint8_t*>(payload.data()), payload.size());
    };
    v["encode"] = [](const std::string& pcm, sol::object codec) {
        const auto s = pcmFromString(pcm);
        const auto b = encode(codecArg(codec, ADPCM), s.data(), s.size());
        return std::string(b.begin(), b.end());
    };
    v["decode"] = [](const std::string& bytes, sol::object codec) {
        std::vector<int16_t> out;
        if (!decode(codecArg(codec, ADPCM), reinterpret_cast<const uint8_t*>(bytes.data()), bytes.size(), out)) return std::string();
        return pcmToString(out);
    };
    v["rms"] = [](const std::string& pcm) { const auto s = pcmFromString(pcm); return rms(s.data(), s.size()); };
    v["pcm_to_table"] = [](const std::string& pcm, sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        const auto s = pcmFromString(pcm);
        for (size_t i = 0; i < s.size() && i < 96000; ++i) t[i + 1] = s[i];
        return t;
    };
    v["pcm_from_table"] = [](sol::table t) {
        std::vector<int16_t> s;
        for (size_t i = 1; i <= t.size() && i <= 96000; ++i) {
            sol::object o = t[i];
            const double d = o.is<double>() ? o.as<double>() : 0.0;
            s.push_back(static_cast<int16_t>(std::max(-32768.0, std::min(32767.0, d))));
        }
        return pcmToString(s);
    };

    // hooks
    client.onCapture = [luaOf](std::vector<int16_t>& pcm, float loud) {
        sol::state* L = luaOf();
        if (!L) return true;
        sol::object f = (*L)["on_voice_capture"];
        if (!f.is<sol::function>()) return true;
        sol::protected_function pf = f.as<sol::function>();
        sol::protected_function_result r = pf(pcmToString(pcm), loud);
        if (!r.valid()) return true;
        sol::object o = r.get<sol::object>();
        if (o.is<bool>() && !o.as<bool>()) return false;
        if (o.is<std::string>()) { auto s = pcmFromString(o.as<std::string>()); if (!s.empty()) pcm = std::move(s); }
        return true;
    };
    client.onCustom = [luaOf](const std::string& name, uint8_t codec, const std::vector<uint8_t>& data, uint16_t seq, std::vector<int16_t>& out) {
        sol::state* L = luaOf();
        if (!L) return false;
        sol::object f = (*L)["on_voice_receive"];
        if (!f.is<sol::function>()) return false;
        sol::protected_function pf = f.as<sol::function>();
        sol::protected_function_result r = pf(name, static_cast<int>(codec), std::string(data.begin(), data.end()), static_cast<int>(seq));
        if (!r.valid()) return false;
        sol::object o = r.get<sol::object>();
        if (o.is<std::string>()) { out = pcmFromString(o.as<std::string>()); return !out.empty(); }
        return false;
    };
    client.onState = [luaOf](const std::string& name, uint8_t flags) {
        sol::state* L = luaOf();
        if (!L) return;
        sol::object f = (*L)["on_voice_state"];
        if (f.is<sol::function>()) { sol::protected_function pf = f.as<sol::function>(); pf(name, stateTable(*L, flags)); }
    };
}

// What a CLIENT mod (a player's own script, sandboxed) gets: client.voice. The same functions as the
// game's `voice` table that make sense for a player's script (no hooks: it polls, in register_on_update and
// register_on_hud). Opening the microphone still needs the player's permission.
inline void installClientProxy(sol::table client, Client& c) {
    sol::state_view lua(client.lua_state());
    sol::table v = lua.create_table();
    Client* C = &c;
    v["available"] = [C]() { return C->audio && C->audio->available(); };
    v["server_supported"] = [C]() { return C->serverSupported; };
    v["config"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        t["mode"] = C->cfg.mode; t["range"] = C->cfg.range; t["codec"] = codecName(C->cfg.codec);
        return t;
    };
    v["list_input_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->inputDevices()) t[i++] = d;
        return t;
    };
    // Where the voice of other players plays: "" = the game's own sound device, or any name from list_output_devices()
    v["list_output_devices"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        if (C->audio) for (const auto& d : C->audio->outputDevices()) t[i++] = d;
        return t;
    };
    v["get_output_device"] = [C]() { return C->audio ? C->audio->outputDevice() : std::string(); };
    v["set_output_device"] = [C](const std::string& name, sol::optional<sol::table> opts) {
        std::string why;
        const bool ok = C->audio && C->audio->setOutputDevice(name, &why);
        if (ok && opts && (*opts).get_or("remember", false) && C->rememberOutputDevice) C->rememberOutputDevice(name);
        return std::make_tuple(ok, why);
    };
    v["start_capture"] = [C](sol::optional<sol::table> o, sol::this_state ts) {
        std::string device, why;
        bool inject = false;
        if (o) {
            sol::object d = (*o)["device"];
            if (d.is<std::string>()) device = d.as<std::string>();
            sol::object src = (*o)["source"];
            inject = src.is<std::string>() && src.as<std::string>() == "inject";
            sol::object cod = (*o)["codec"];
            if (cod.valid() && cod.get_type() != sol::type::lua_nil) C->setCodec(codecArg(cod, ADPCM));
        }
        const bool ok = C->startCapture(device, inject, &why);
        return std::make_tuple(ok, ok ? sol::object(sol::lua_nil) : sol::make_object(ts, why));
    };
    v["stop_capture"] = [C]() { C->stopCapture(); };
    v["is_capturing"] = [C]() { return C->capturing; };
    v["set_transmit"] = [C](bool b) { C->transmit = b; };
    v["set_vad"] = [C](sol::object th, sol::optional<float> hangover) {
        C->vadThreshold = th.is<double>() ? clampf(static_cast<float>(th.as<double>()), 0.0f, 1.0f) : -1.0f;
        if (hangover) C->vadHangoverMs = clampf(*hangover, 0.0f, 3000.0f);
    };
    v["set_muted"] = [C](bool b) { C->muted = b; C->pushState(); };
    v["is_muted"] = [C]() { return C->muted; };
    v["set_deafened"] = [C](bool b) { C->deafened = b; C->pushState(); };
    v["is_deafened"] = [C]() { return C->deafened; };
    v["set_input_gain"] = [C](float g) { C->inputGain = clampf(g, 0.0f, 8.0f); };
    v["set_output_volume"] = [C](float g) { C->outputVolume = clampf(g, 0.0f, 4.0f); };
    v["set_player_volume"] = [C](const std::string& n, float g) { C->playerVolume(n, g); };
    v["mute_player"] = [C](const std::string& n, bool m) { C->mutePlayer(n, m); };
    v["is_player_muted"] = [C](const std::string& n) { return C->localMuted(n); };
    v["set_loopback"] = [C](bool b) { C->loopback = b; };
    v["get_level"] = [C]() { return C->level; };
    v["is_speaking"] = [C](const std::string& n) { return C->isSpeaking(n); };
    v["get_state"] = [C](const std::string& n, sol::this_state ts) -> sol::object {
        auto it = C->players().find(n);
        if (it == C->players().end()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, stateTable(sol::state_view(ts), it->second.flags));
    };
    v["get_players"] = [C](sol::this_state ts) {
        sol::state_view L(ts);
        sol::table t = L.create_table();
        for (const auto& [n, pv] : C->players()) t[n] = stateTable(L, pv.flags);
        return t;
    };
    v["stats"] = [C](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        t["sent"] = C->stats.sent; t["received"] = C->stats.received; t["bytes_out"] = C->stats.bytesOut;
        t["bytes_in"] = C->stats.bytesIn; t["dropped"] = C->stats.dropped;
        return t;
    };
    v["inject"] = [C](const std::string& pcm) { auto s = pcmFromString(pcm); C->inject(s.data(), s.size()); };
    v["rms"] = [](const std::string& pcm) { const auto s = pcmFromString(pcm); return rms(s.data(), s.size()); };
    client["voice"] = v;
}

#endif // VOICE_NO_LUA

} // namespace voice
