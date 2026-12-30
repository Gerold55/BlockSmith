// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// enet includes <windows.h> on Windows; keep it from defining min/max/near/far macros.
#ifdef _WIN32
#  ifndef NOMINMAX
#    define NOMINMAX
#  endif
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#endif
#include <enet/enet.h>
#include <sodium.h>

#include "Net.h"
#include "AttackCharge.h"
#include "../api/ChunkTickets.h"   // v66
#include "Assembly.h"
#include "GameModes.h"   // v43
#include "Version.h"
#include "UpdateCheck.h"
#include "Sha256.h"
#include "Auth.h"
#include "Product.h"   // single-game builds only talk to their own copies
#include "ChunkData.h"
#include "Block.h"
#include "BlockDefs.h"
#include "Types.h"
#include <algorithm>
#include <array>
#include <bitset>
#include <unordered_set>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <iostream>
#include "SafeSpawn.h"   // v64
#include <limits>
#include <memory>

// ===========================================================================
// Protocol
//
// Every packet starts with a u8 message type. Integers are little-endian, floats are
// IEEE-754 32-bit, strings are u16 length + bytes. Blocks travel by NAME (not id), so
// the server and clients don't need identical block ids - only the same mods.
//
// Channel 0 (reliable, in order): everything except positions.
// Channel 1 (unreliable, sequenced): player positions.
// ===========================================================================
namespace {

enum Msg : uint8_t {
    C_KEY_HELLO = 30, // u32 protocol, 32-byte ephemeral X25519 public key
    S_KEY_HELLO = 31, // 32-byte ephemeral key, 32-byte identity key, 64-byte signature
    // client -> server
    C_HELLO   = 1,    // u32 protocol, str name, str game, u8 viewDistance, u8 hasPassword
                      // (no secret: the server answers with S_CHALLENGE)
    C_AUTH    = 6,    // str response, str registerKey   (answer to S_CHALLENGE; see Auth.h)
    C_INPUTS  = 2,    // u32 firstSeq, u16 count, { u8 keys, f32 yaw, f32 pitch, f32 dt }
    C_BLOCKS  = 3,    // u16 count, { i32 x y z, str block, u8 meta }
    C_CHAT    = 4,    // str text
    C_COMMAND = 5,    // str command (no slash) - run by the server, answered with S_CHAT
    C_COMPLETE = 7,   // str text before the cursor ("/give Al") - answered with S_COMPLETE
    C_ENTITY_ACT = 8, // u32 id, u8 kind (0 hit, 1 right-click, 2 pick), str item in hand
    C_DROP    = 9,    // str item, u16 count, f32 x y z, u8 returned [, f32 vx vy vz, f32 pickupDelay]
                      // items dropped next to the player (thrown: with a velocity)
    C_HARVEST = 10,   // str item in hand, i32 x y z   a tool used on a block (the scythe): the
                      // server works out what happens there and gives what it yields
    C_BLOCK_TEXT = 12,// i32 x y z, u8 side (0 front, 1 back), u8 lines, { str }   a player wrote on a
                      // block that holds text (a sign); the server checks and decides
    C_VOICE   = 13,   // u8 codec, u16 seq, u8 flags, rest = the voice data (unreliable; see VoiceChat.h)
    C_VOICE_STATE = 14, // u8 flags (muted, deafened, enabled)
    C_SKIN    = 15,   // u16 length, PNG bytes   what you look like (the server passes it on)
    C_CHAT_PREVIEW = 16, // str text   "how would this look?" (only if the welcome said the server previews chat)
    C_MOD_MSG = 11,   // str channel, str data   a mod's message to the server's mods (Lua:
                      // engine.send_to_server -> on_mod_message). Text only, never run.

    // server -> client
    S_WELCOME = 64,   // u16 yourId, u32 seed, f32 spawn x y z, str hostName
    S_KICK    = 65,   // str reason
    S_CHUNK   = 66,   // i32 cx cz, rest = chunk bytes (World::encodeChunk)
    S_UNLOAD  = 67,   // i32 cx cz
    S_BLOCKS  = 68,   // u16 count, { i32 x y z, str block, u8 meta }
    S_ADD     = 69,   // u16 id, str name
    S_REMOVE  = 70,   // u16 id
    S_PLAYERS = 71,   // f32 serverTime, u16 count, { u16 id, f32 time, f32 x y z yaw pitch }
    S_CHAT_PREVIEW = 107, // str text   what they typed, str how it would look
    S_CHAT    = 72,   // str text, f32 r g b [, u8 signed, str name, str said, str key, str salt, u32 seq, str signature]
    S_PINGS   = 73,   // u16 count, { u16 id, u16 ping ms }   (for the player list)
    S_STATUS  = 74,   // u32 protocol, str version, str game, str motd, u16 online, u16 max,
                      // u16 nameCount, { str name }    (server list; sent instead of joining)
    S_SHARED  = 76,   // u16 count, { str key, str value }   shared values (weather...)
    S_MODE    = 77,   // str gameMode, u8 isOperator   (the server decides; the game follows)
    S_CHALLENGE = 78, // str serverId, str nonce, u8 accountExists   (after C_HELLO; see Auth.h)
    S_FALLING = 80,   // u16 count, { i32 x y z, str block, u8 meta }   blocks that started falling
                      // (the game animates them; their landing is an ordinary S_BLOCKS change)
    S_ACTION  = 81,   // str action, str a, str b   the server asks the game to do something:
                      // "give" (item, count), "clear", "kill" (reason)
    S_COMPLETE = 82,  // str text, u16 count, { str }   what fits the word being typed (Tab)
    S_ENTITY_INFO = 83, // f32 serverTime, u16 count, { u32 id, str type, f32 x y z, f32 yaw, str anim,
                        //   f32 animSpeed, u8 loop, str nametag, str item, u16 itemCount, u8 hurtCount,
                        //   f32 width height, f32 health maxHealth }   (new to you, or changed)
    S_ENTITIES = 84,  // f32 serverTime, u16 count, { u32 id, f32 x y z, f32 yaw }   where they are now
    S_ENTITY_GONE = 85, // u16 count, { u32 id }   removed, or out of your range
    S_TIME    = 79,   // u32 wholeDays, f32 timeOfDay (0..1), f32 secondsPerDay, f32 speed  (DayTime.h)
                      // (older games ignore it and keep their own sky; no protocol change needed)
    S_DIMENSION = 87, // str dimension, f32 x y z, then the dimension type: f32 fixedTime (<0: none),
                      // u8 flags (1 skylight, 2 ceiling, 4 ultrawarm, 8 natural, 16 beds, 32 anchors),
                      // f32 coordinateScale, f32 ambientLight, u16 logicalHeight, str effects,
                      // f32 fog r g b, f32 sky r g b, u8 drawn (1 sky, 2 sun, 4 moon, 8 clouds,
                      // 16 weather), f32 gravity   - you're now in this dimension, here: your
                      // game drops its chunks and gets this dimension's
    S_PLAYER_DIM = 88,// u16 id, str dimension   which dimension another player is in (you only see
                      // the ones in yours)
    S_MOVE_START = 90,// u32 id, i32 x y z (from), i32 dx dy dz (offset), f32 seconds, i32 sx sy sz,
                      // u16 palette count, { str block }, u32 runs, { u8 palette, u8 meta, u32 count }
                      // a box of blocks started moving (World::startMove): the game animates it;
                      // the blocks leaving and arriving are ordinary S_BLOCKS changes
    S_MOVE_END = 91,  // u32 id   that move has been placed (its blocks were sent just before)
    S_ASM_CREATE = 100, // u32 id, u32 revision, f32 x y z (position), f32 vx vy vz, i32 turns, str tag, i32 sx sy sz,
                      // u16 palette count, { str block }, u32 runs, { u16 palette, u8 meta, u32 count }
                      // an assembly (Assembly.h) is here (or its blocks changed): your game keeps and draws it
    S_ASM_POSE = 101, // u32 id, f32 x y z, f32 vx vy vz, u8 snap   where it is now (snap: it was placed, do not ease)
    S_ASM_REMOVE = 102, // u32 id   it is gone
    S_BLOCK_TEXT = 89,// i32 x y z, u8 has (0: none now), then BlockText (writeText)   a block's text changed
    S_VOICE   = 92,   // u16 speaker, u8 codec, u16 seq, u8 gain, u8 flags, rest = the voice data (unreliable)
    S_VOICE_STATE = 93, // u16 id, u8 flags (speaking, muted, deafened, server-muted, enabled)
    S_SKIN    = 94,   // u16 id, u16 length, PNG bytes   what that player looks like
    S_MOD_MSG = 86,   // str channel, str data   a server mod's message to this game's mods (Lua:
                      // engine.send_to_player -> on_server_message). Text only, never run.
    S_ACK     = 75,   // u32 lastInputSeq, f32 x y z, f32 vx vy vz, u8 grounded, f32 speed jump gravity  (your real position)
};

constexpr int   kChunksPerUpdate     = 4;            // per client per frame
constexpr float kDayTimeInterval     = 5.0f;         // the time of day goes to everyone this often
constexpr size_t kMaxChunkBytesInFlight = 512 * 1024; // don't queue more than this per client
constexpr float kPositionInterval    = 1.0f / 30.0f; // 30 position updates a second
constexpr float kMaxReach            = 10.0f;        // blocks a player may edit from
constexpr double kInterpDelay        = 0.1;          // other players are drawn this far in the past (minimum)
constexpr double kMaxInterpDelay     = 0.35;         // ... and at most this far, on very jittery Wi-Fi
constexpr float  kMaxMoveBudget      = 2.0f;         // seconds of movement a player may be owed
constexpr size_t kMaxInputsPerPacket = 100;
constexpr double kConnectTimeoutSec  = 10.0;

const glm::vec3 kInfoColor(1.0f, 1.0f, 0.4f);
const glm::vec3 kChatColor(1.0f, 1.0f, 1.0f);

// A block's text on the wire: u8 waxed, then front and back: u8 r g b, u8 glowing, u8 lines, { str }
template <typename W> void writeText(W& w, const BlockText& t) {
    w.u8(t.waxed ? 1 : 0);
    for (const BlockTextSide* side : { &t.front, &t.back }) {
        w.u8(static_cast<uint8_t>(side->color >> 16)); w.u8(static_cast<uint8_t>(side->color >> 8)); w.u8(static_cast<uint8_t>(side->color));
        w.u8(side->glowing ? 1 : 0);
        const size_t n = std::min(side->lines.size(), BlockText::kMaxLines);
        w.u8(static_cast<uint8_t>(n));
        for (size_t i = 0; i < n; ++i) w.str(side->lines[i].substr(0, BlockText::kMaxLineBytes));
    }
}
template <typename R> bool readText(R& r, BlockText& t) {
    t.waxed = r.u8() != 0;
    for (BlockTextSide* side : { &t.front, &t.back }) {
        const uint32_t cr = r.u8(), cg = r.u8(), cb = r.u8();
        side->color = (cr << 16) | (cg << 8) | cb;
        side->glowing = r.u8() != 0;
        const int n = r.u8();
        side->lines.clear();
        for (int i = 0; i < n && r.ok; ++i) {
            std::string l = r.str();
            if (static_cast<size_t>(i) < BlockText::kMaxLines) side->lines.push_back(l.substr(0, BlockText::kMaxLineBytes));
        }
    }
    return r.ok;
}

using Clock = std::chrono::steady_clock;
double nowSeconds() {
    return std::chrono::duration<double>(Clock::now().time_since_epoch()).count();
}

inline int floorDiv(int a, int b) {
    int q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) --q;
    return q;
}
inline int positiveMod(int a, int b) { int m = a % b; return m < 0 ? m + b : m; }

World::ChunkCoord chunkOf(const glm::vec3& p) {
    return {floorDiv(static_cast<int>(std::floor(p.x)), CHUNK_WIDTH),
            floorDiv(static_cast<int>(std::floor(p.z)), CHUNK_WIDTH)};
}

// --- Writing / reading packets ---------------------------------------------
// Server-provided mods (ModSync.h)
enum ModPacket : uint8_t {
    C_MODS_NEED  = 16,  // u32 count, { u16 mod, u32 file }   the files this game lacks (maybe none)
    C_MODS_READY = 17,  // (nothing)   this game runs the server's mods now
    C_EQUIP = 19,       // u8 count, { str slot, str picture }   what you wear (the server passes it on)
    S_EQUIP = 99,       // u16 id, u8 count, { str slot, str picture }   what that player wears
    C_PLAYER_HIT = 18,  // str victim, str item in hand   a left click on another player (the server checks it)
    S_MODS_BEGIN = 95,  // u16 mods, u32 files, u32 bytes, 32 bytes digest   the server's mods follow
    S_MOD_INFO   = 96,  // str id, u8 source (0 game, 1 global), u32 files, { str path, u32 size, 32 bytes hash }
    S_MOD_DATA   = 97,  // u16 mod, u32 file, u32 offset, bytes   a piece of a requested file
    S_MODS_DONE  = 98,  // everything asked for was sent
};

struct Writer {
    std::vector<uint8_t> d;
    explicit Writer(uint8_t type) { d.push_back(type); }
    void u8(uint8_t v) { d.push_back(v); }
    void u16(uint16_t v) { d.push_back(v & 0xFF); d.push_back(v >> 8); }
    void u32(uint32_t v) { for (int i = 0; i < 4; ++i) d.push_back((v >> (8 * i)) & 0xFF); }
    void i32(int32_t v) { u32(static_cast<uint32_t>(v)); }
    void f32(float v) { uint32_t u; std::memcpy(&u, &v, 4); u32(u); }
    void str(const std::string& s) {
        const size_t n = std::min<size_t>(s.size(), 0xFFFF);
        u16(static_cast<uint16_t>(n));
        d.insert(d.end(), s.begin(), s.begin() + static_cast<std::ptrdiff_t>(n));
    }
    void bytes(const std::vector<uint8_t>& b) { d.insert(d.end(), b.begin(), b.end()); }
};

struct Reader {
    const uint8_t* d; size_t n; size_t p = 1; bool ok = true;   // p = 1 skips the type byte
    Reader(const uint8_t* data, size_t size) : d(data), n(size) {}
    bool need(size_t k) { if (!ok || p + k > n) { ok = false; return false; } return true; }
    uint8_t u8() { if (!need(1)) return 0; return d[p++]; }
    uint16_t u16() { if (!need(2)) return 0; uint16_t v = d[p] | (d[p + 1] << 8); p += 2; return v; }
    uint32_t u32() {
        if (!need(4)) return 0;
        uint32_t v = 0;
        for (int i = 0; i < 4; ++i) v |= static_cast<uint32_t>(d[p + i]) << (8 * i);
        p += 4;
        return v;
    }
    int32_t i32() { return static_cast<int32_t>(u32()); }
    float f32() { uint32_t u = u32(); float v; std::memcpy(&v, &u, 4); return std::isfinite(v) ? v : 0.0f; }
    std::string str() {
        const uint16_t len = u16();
        if (!need(len)) return {};
        std::string s(reinterpret_cast<const char*>(d + p), len);
        p += len;
        return s;
    }
    std::vector<uint8_t> rest() { std::vector<uint8_t> v(d + p, d + n); p = n; return v; }
    // Read in order. (Never write glm::vec3(r.f32(), r.f32(), r.f32()) - C++ doesn't say which
    // argument is evaluated first, and GCC goes right-to-left, which would swap x and z.)
    glm::vec3 vec3f() { const float x = f32(); const float y = f32(); const float z = f32(); return {x, y, z}; }
    glm::ivec3 ivec3() { const int x = i32(); const int y = i32(); const int z = i32(); return {x, y, z}; }
};

// What a player wears (Equipment.h): slot -> picture name, checked the same on every side
static bool validEquipSlot(const std::string& s) {
    if (s.compare(0, 4, "acc.") == 0) {                                   // an accessory slot (Accessories.h)
        if (s.size() < 5 || s.size() > 28) return false;
        for (size_t i = 4; i < s.size(); ++i) { const unsigned char c = s[i]; if (!(std::isalnum(c) || c == '_' || c == '-')) return false; }
        return true;
    }
    if (s == "model") return true;
    return s == "hand" || s == "head" || s == "chest" || s == "legs" || s == "feet" || s == "glove_left" || s == "glove_right" || s == "offhand";
}
static bool validEquipTexture(const std::string& t) {
    if (t.empty() || t.size() > 240 || t.find("..") != std::string::npos) return false;
    for (unsigned char c : t) if (!(std::isalnum(c) || c == '_' || c == '.' || c == '/' || c == ':' || c == '-' || c == '#' || c == '+' || c == '&' || c == '!' || c == '~')) return false;
    return true;
}
static void writeEquip(Writer& w, const std::map<std::string, std::string>& eq) {
    w.u8(static_cast<uint8_t>(eq.size()));
    for (const auto& [slot, tex] : eq) { w.str(slot); w.str(tex); }
}
static bool readEquip(Reader& r, std::map<std::string, std::string>& out) {
    const uint8_t n = r.u8();
    if (!r.ok || n > 16) return false;
    for (int i = 0; i < n; ++i) {
        const std::string slot = r.str();
        const std::string tex = r.str();
        if (!r.ok) return false;
        if (validEquipSlot(slot) && validEquipTexture(tex)) out[slot] = tex;
    }
    return true;
}

constexpr uint8_t kEncryptedPacket = 0xFF;
constexpr uint8_t kEncryptedPacketVersion = 1;
constexpr size_t kReplayWindowSize = 1024;
using KxPublicKey = std::array<unsigned char, crypto_kx_PUBLICKEYBYTES>;
using KxSecretKey = std::array<unsigned char, crypto_kx_SECRETKEYBYTES>;
using SessionKey = std::array<unsigned char, crypto_kx_SESSIONKEYBYTES>;

bool ensureSodium() {
    static const bool initialized = sodium_init() >= 0;
    return initialized;
}

struct ReplayWindow {
    uint64_t highest = 0;
    std::bitset<kReplayWindowSize> seen;

    bool accept(uint64_t sequence) {
        if (sequence == 0) return false;
        if (sequence > highest) {
            const uint64_t shift = sequence - highest;
            if (shift >= kReplayWindowSize) seen.reset();
            else seen <<= static_cast<size_t>(shift);
            highest = sequence;
            seen.set(0);
            return true;
        }
        const uint64_t behind = highest - sequence;
        if (behind >= kReplayWindowSize || seen.test(static_cast<size_t>(behind))) return false;
        seen.set(static_cast<size_t>(behind));
        return true;
    }
};

struct SecurePeer {
    bool serverRole = false;
    bool established = false;
    KxPublicKey localPublic{};
    KxSecretKey localSecret{};
    KxPublicKey remotePublic{};
    SessionKey receiveKey{};
    SessionKey sendKey{};
    uint64_t sendSequence = 0;
    ReplayWindow receiveWindow;
};

std::unordered_map<ENetPeer*, SecurePeer>& securePeers()
{
    static auto* peers =
        new std::unordered_map<ENetPeer*, SecurePeer>();

    return *peers;
}

std::unordered_set<ENetPeer*>& legacyPeers()    // peers that were allowed to talk plaintext (older servers, the player agreed)
{
    static auto* peers = new std::unordered_set<ENetPeer*>();
    return *peers;
}

void eraseSecurePeer(ENetPeer* peer)
{
    if (!peer)
        return;

    legacyPeers().erase(peer);

    auto& peers = securePeers();

    const auto it = peers.find(peer);
    if (it == peers.end())
        return;

    sodium_memzero(
        it->second.localSecret.data(),
        it->second.localSecret.size());

    sodium_memzero(
        it->second.receiveKey.data(),
        it->second.receiveKey.size());

    sodium_memzero(
        it->second.sendKey.data(),
        it->second.sendKey.size());

    peers.erase(it);
}

void sendRawTo(ENetPeer* peer, const uint8_t* data, size_t size, bool reliable) {
    if (!peer) return;
    ENetPacket* pkt = enet_packet_create(data, size, reliable ? ENET_PACKET_FLAG_RELIABLE : 0);
    if (!pkt) return;
    if (enet_peer_send(peer, reliable ? 0 : 1, pkt) != 0) enet_packet_destroy(pkt);
}

void sendRawTo(ENetPeer* peer, const Writer& w, bool reliable = true) {
    sendRawTo(peer, w.d.data(), w.d.size(), reliable);
}

void makeNonce(uint64_t sequence, unsigned char nonce[crypto_aead_xchacha20poly1305_ietf_NPUBBYTES]) {
    std::memset(nonce, 0, crypto_aead_xchacha20poly1305_ietf_NPUBBYTES);
    for (int i = 0; i < 8; ++i) nonce[16 + i] = static_cast<unsigned char>(sequence >> (8 * i));
}

bool encryptPacket(SecurePeer& session, const Writer& w, std::vector<uint8_t>& frame) {
    if (!session.established || session.sendSequence == std::numeric_limits<uint64_t>::max()) return false;
    const uint64_t sequence = ++session.sendSequence;
    frame.resize(10 + w.d.size() + crypto_aead_xchacha20poly1305_ietf_ABYTES);
    frame[0] = kEncryptedPacket;
    frame[1] = kEncryptedPacketVersion;
    for (int i = 0; i < 8; ++i) frame[2 + i] = static_cast<uint8_t>(sequence >> (8 * i));
    unsigned char nonce[crypto_aead_xchacha20poly1305_ietf_NPUBBYTES];
    makeNonce(sequence, nonce);
    unsigned long long encryptedSize = 0;
    const int result = crypto_aead_xchacha20poly1305_ietf_encrypt(
        frame.data() + 10, &encryptedSize, w.d.data(), static_cast<unsigned long long>(w.d.size()),
        frame.data(), 10, nullptr, nonce, session.sendKey.data());
    sodium_memzero(nonce, sizeof(nonce));
    if (result != 0) return false;
    frame.resize(10 + static_cast<size_t>(encryptedSize));
    return true;
}

bool decryptPacket(SecurePeer& session, const uint8_t* data, size_t size,
                   std::vector<uint8_t>& plain) {
    constexpr size_t headerSize = 10;
    if (!session.established || size < headerSize + crypto_aead_xchacha20poly1305_ietf_ABYTES ||
        data[0] != kEncryptedPacket || data[1] != kEncryptedPacketVersion) return false;
    uint64_t sequence = 0;
    for (int i = 0; i < 8; ++i) sequence |= static_cast<uint64_t>(data[2 + i]) << (8 * i);
    if (sequence == 0) return false;
    plain.resize(size - headerSize - crypto_aead_xchacha20poly1305_ietf_ABYTES);
    unsigned char nonce[crypto_aead_xchacha20poly1305_ietf_NPUBBYTES];
    makeNonce(sequence, nonce);
    unsigned long long plainSize = 0;
    const int result = crypto_aead_xchacha20poly1305_ietf_decrypt(
        plain.data(), &plainSize, nullptr, data + headerSize,
        static_cast<unsigned long long>(size - headerSize), data, headerSize, nonce,
        session.receiveKey.data());
    sodium_memzero(nonce, sizeof(nonce));
    if (result != 0 || plainSize == 0 || !session.receiveWindow.accept(sequence)) {
        sodium_memzero(plain.data(), plain.size());
        plain.clear();
        return false;
    }
    plain.resize(static_cast<size_t>(plainSize));
    return true;
}

std::vector<uint8_t> handshakeTranscript(const KxPublicKey& clientEphemeral,
                                         const KxPublicKey& serverEphemeral,
                                         const std::string& identityPublicKey) {
    static const uint8_t domain[] = "BlockSmith ENet secure handshake v1";
    std::vector<uint8_t> transcript(domain, domain + sizeof(domain));
    const std::string tag = product::networkTag();             // ("" for BlockSmith, so it is as it always was)
    transcript.insert(transcript.end(), tag.begin(), tag.end());
    const uint32_t version = net::kProtocolVersion;
    for (int i = 0; i < 4; ++i) transcript.push_back(static_cast<uint8_t>(version >> (8 * i)));
    transcript.insert(transcript.end(), clientEphemeral.begin(), clientEphemeral.end());
    transcript.insert(transcript.end(), serverEphemeral.begin(), serverEphemeral.end());
    transcript.insert(transcript.end(), identityPublicKey.begin(), identityPublicKey.end());
    return transcript;
}

// A single-game build also mixes its name into both session keys, so a copy that skipped the identity check still
// cannot read or write a packet
void bindToProduct(SecurePeer& session) {
    if (!product::kBuild) return;
    const std::string tag = product::networkTag();
    for (auto* key : { &session.receiveKey, &session.sendKey }) {
        std::array<unsigned char, 32> in{};
        std::copy(key->begin(), key->end(), in.begin());
        crypto_generichash(key->data(), key->size(), in.data(), in.size(),
                           reinterpret_cast<const unsigned char*>(tag.data()), std::min<size_t>(tag.size(), crypto_generichash_KEYBYTES_MAX));
        sodium_memzero(in.data(), in.size());
    }
}

bool beginServerHandshake(ENetPeer* peer, const uint8_t* data, size_t size,
                          const std::string& identityPublicKey,
                          const std::string& identitySecretKey, std::string& error) {
    if (size == 0 || data[0] != C_KEY_HELLO) return false;
    const auto it = securePeers().find(peer);
    if (it == securePeers().end() || !it->second.serverRole || it->second.established) {
        error = "Unexpected encryption handshake";
        return true;
    }
    if (!ensureSodium() || size != 1 + 4 + crypto_kx_PUBLICKEYBYTES ||
        identityPublicKey.size() != crypto_sign_PUBLICKEYBYTES ||
        identitySecretKey.size() != crypto_sign_SECRETKEYBYTES) {
        error = "Invalid encryption handshake";
        return true;
    }
    Reader reader(data, size);              // (a Reader starts after the type byte: no u8() here)
    if (reader.u32() != net::kProtocolVersion) {
        error = "This server requires a client with encrypted multiplayer support";
        return true;
    }
    SecurePeer& session = it->second;
    const auto clientPublic = reader.rest();
    std::copy(clientPublic.begin(), clientPublic.end(), session.remotePublic.begin());
    if (crypto_kx_keypair(session.localPublic.data(), session.localSecret.data()) != 0) {
        error = "Could not create an encryption session";
        return true;
    }
    const auto transcript = handshakeTranscript(session.remotePublic, session.localPublic, identityPublicKey);
    std::array<unsigned char, crypto_sign_BYTES> signature{};
    unsigned long long signatureSize = 0;
    if (crypto_sign_detached(signature.data(), &signatureSize, transcript.data(),
                             static_cast<unsigned long long>(transcript.size()),
                             reinterpret_cast<const unsigned char*>(identitySecretKey.data())) != 0 ||
        signatureSize != signature.size() ||
        crypto_kx_server_session_keys(session.receiveKey.data(), session.sendKey.data(),
                                      session.localPublic.data(), session.localSecret.data(),
                                      session.remotePublic.data()) != 0) {
        error = "Could not establish an encryption session";
        return true;
    }
    bindToProduct(session);
    Writer response(S_KEY_HELLO);
    response.bytes(std::vector<uint8_t>(session.localPublic.begin(), session.localPublic.end()));
    response.bytes(std::vector<uint8_t>(identityPublicKey.begin(), identityPublicKey.end()));
    response.bytes(std::vector<uint8_t>(signature.begin(), signature.end()));
    session.established = true;
    sendRawTo(peer, response);
    sodium_memzero(signature.data(), signature.size());
    return true;
}

bool handleClientHandshake(ENetPeer* peer, const uint8_t* data, size_t size,
                           const std::string& knownPublicKeyHex, std::string& serverPublicKeyHex,
                           std::string& fingerprint, bool& identityChanged, std::string& error) {
    identityChanged = false;
    if (size == 0 || data[0] != S_KEY_HELLO) return false;
    const auto it = securePeers().find(peer);
    if (it == securePeers().end() || it->second.serverRole || it->second.established) {
        error = "Unexpected encryption handshake";
        return true;
    }
    constexpr size_t expectedSize = 1 + crypto_kx_PUBLICKEYBYTES +
                                    crypto_sign_PUBLICKEYBYTES + crypto_sign_BYTES;
    if (!ensureSodium() || size != expectedSize) {
        error = "Invalid encryption handshake";
        return true;
    }
    SecurePeer& session = it->second;
    size_t offset = 1;
    std::copy(data + offset, data + offset + session.remotePublic.size(), session.remotePublic.begin());
    offset += session.remotePublic.size();
    const std::string identityPublicKey(reinterpret_cast<const char*>(data + offset),
                                        crypto_sign_PUBLICKEYBYTES);
    offset += crypto_sign_PUBLICKEYBYTES;
    const auto transcript = handshakeTranscript(session.localPublic, session.remotePublic, identityPublicKey);
    if (crypto_sign_verify_detached(data + offset, transcript.data(),
                                    static_cast<unsigned long long>(transcript.size()),
                                    reinterpret_cast<const unsigned char*>(identityPublicKey.data())) != 0) {
        error = product::kBuild ? std::string("That server is not running ") + product::kTitle
                                : std::string("The server's encryption identity could not be verified");
        return true;
    }
    serverPublicKeyHex = auth::toHex(identityPublicKey);
    fingerprint = net::signingKeyFingerprint(serverPublicKeyHex);
    if (!knownPublicKeyHex.empty()) {
        const std::string knownPublicKey = auth::fromHex(knownPublicKeyHex);
        if (knownPublicKey.size() != crypto_sign_PUBLICKEYBYTES ||
            sodium_memcmp(knownPublicKey.data(), identityPublicKey.data(), identityPublicKey.size()) != 0) {
            identityChanged = true;
            error = "The server's encryption identity has changed (fingerprint " + fingerprint +
                    "). Verify it with the server owner before updating the saved key.";
            return true;
        }
    }
    if (crypto_kx_client_session_keys(session.receiveKey.data(), session.sendKey.data(),
                                      session.localPublic.data(), session.localSecret.data(),
                                      session.remotePublic.data()) != 0) {
        error = "Could not establish an encryption session";
        return true;
    }
    bindToProduct(session);
    session.established = !knownPublicKeyHex.empty();
    return true;
}

void sendTo(ENetPeer* peer, const Writer& w, bool reliable = true) {
    if (!peer || w.d.empty()) return;
    if (legacyPeers().count(peer)) { sendRawTo(peer, w, reliable); return; }      // an older server, agreed by the player
    const auto it = securePeers().find(peer);
    if (it != securePeers().end() && it->second.established) {
        std::vector<uint8_t> frame;
        if (encryptPacket(it->second, w, frame)) sendRawTo(peer, frame.data(), frame.size(), reliable);
        else {
            std::cerr << "[Net] Could not protect an outgoing multiplayer packet; disconnecting" << std::endl;
            enet_peer_disconnect_later(peer, 0);
        }
        return;
    }
    const uint8_t type = w.d[0];
    if (type == S_STATUS) sendRawTo(peer, w, reliable);
    else {
        std::cerr << "[Net] Refused to send a multiplayer packet before encryption was established" << std::endl;
        enet_peer_disconnect_later(peer, 0);
    }
}

// Signed chat: what a signature covers ties the words to this connection, this player and their order.
std::string chatSigned(const std::string& salt, const std::string& name, uint32_t seq, const std::string& text) {
    return "bsc1\n" + salt + "\n" + name + "\n" + std::to_string(seq) + "\n" + text;
}
bool chatSignatureGood(const std::string& keyHex, const std::string& what, const std::string& signatureHex) {
    const std::string key = auth::fromHex(keyHex), sig = auth::fromHex(signatureHex);
    if (!ensureSodium() || key.size() != crypto_sign_PUBLICKEYBYTES || sig.size() != crypto_sign_BYTES) return false;
    return crypto_sign_verify_detached(reinterpret_cast<const unsigned char*>(sig.data()),
                                       reinterpret_cast<const unsigned char*>(what.data()), what.size(),
                                       reinterpret_cast<const unsigned char*>(key.data())) == 0;
}

std::string blockName(BlockId id) {

    return id == 0 ? std::string() : BlockRegistry::getInstance().getBlock(id).name;
}

// "" = air. Returns false for a block this game doesn't have.
bool blockIdFromName(const std::string& name, BlockId& id) {

    // "" and "air" are air (id 0 - which getBlockId also returns for unknown names)
    if (name.empty() || name == "air") { id = 0; return true; }
    id = BlockRegistry::getInstance().getBlockId(name);
    return id != 0;
}

// Same colour for the same name everywhere.
glm::vec3 colorForName(const std::string& name) {
    uint32_t h = 2166136261u;
    for (unsigned char ch : name) { h ^= ch; h *= 16777619u; }
    const float hue = static_cast<float>(h % 360) / 60.0f;
    const float x = 1.0f - std::fabs(std::fmod(hue, 2.0f) - 1.0f);
    glm::vec3 c;
    if (hue < 1) c = {1, x, 0}; else if (hue < 2) c = {x, 1, 0}; else if (hue < 3) c = {0, 1, x};
    else if (hue < 4) c = {0, x, 1}; else if (hue < 5) c = {x, 0, 1}; else c = {1, 0, x};
    return c * 0.65f + glm::vec3(0.2f);
}

// Adds a snapshot of another player (time on the server's clock).
void pushSnapshot(net::PlayerView& v, double time, const glm::vec3& p, float yaw, float pitch) {
    if (!v.snapshots.empty() && time <= v.snapshots.back().time) return;   // old / duplicate
    v.snapshots.push_back({time, p, yaw, pitch});
    while (v.snapshots.size() > 512) v.snapshots.pop_front();
    if (!v.hasPosition) {
        v.position = p;
        v.yaw = yaw;
        v.pitch = pitch;
        v.hasPosition = true;
    }
    const double now = nowSeconds();
    v.lastUpdate = now;
    // Updates per second, for /netstats
    ++v.updatesCounted;
    if (now - v.rateWindowStart >= 1.0) {
        v.updateRate = static_cast<float>(v.updatesCounted / (now - v.rateWindowStart));
        v.updatesCounted = 0;
        v.rateWindowStart = now;
    }
}

float lerpAngle(float a, float b, float t) {
    const float d = std::fmod(b - a + 540.0f, 360.0f) - 180.0f;   // shortest way round
    return a + d * t;
}

// Entity interpolation: place every player where they were at `renderTime` (server clock),
// between the two snapshots around it. If the newest snapshot is late, carry on briefly
// in the direction they were going, then wait.
void interpolatePlayers(net::PlayerMap& views, double renderTime) {
    for (auto& [id, v] : views) {
        auto& snaps = v.snapshots;
        if (snaps.empty()) continue;
        // Forget snapshots we'll never need again (keep one before renderTime)
        while (snaps.size() > 2 && snaps[1].time < renderTime - 0.5) snaps.pop_front();

        if (renderTime <= snaps.front().time || snaps.size() == 1) {
            const auto& s = (renderTime <= snaps.front().time) ? snaps.front() : snaps.back();
            v.position = s.position; v.yaw = s.yaw; v.pitch = s.pitch;
            continue;
        }
        if (renderTime >= snaps.back().time) {
            // Past the newest: extrapolate up to 0.1 s from the last two, then hold still
            const auto& b = snaps.back();
            const auto& a = snaps[snaps.size() - 2];
            const double span = b.time - a.time;
            const double ahead = std::min(renderTime - b.time, 0.1);
            glm::vec3 p = b.position;
            if (span > 1e-4 && glm::distance(a.position, b.position) < 8.0f) {
                p += (b.position - a.position) * static_cast<float>(ahead / span);
            }
            v.position = p; v.yaw = b.yaw; v.pitch = b.pitch;
            continue;
        }
        size_t i = 1;
        while (i < snaps.size() && snaps[i].time < renderTime) ++i;
        const auto& a = snaps[i - 1];
        const auto& b = snaps[i];
        const float t = static_cast<float>((renderTime - a.time) / std::max(b.time - a.time, 1e-6));
        if (glm::distance(a.position, b.position) > 8.0f) {
            v.position = (t < 0.5f) ? a.position : b.position;   // teleported: don't slide across the map
        } else {
            v.position = glm::mix(a.position, b.position, t);
        }
        v.yaw = lerpAngle(a.yaw, b.yaw, t);
        v.pitch = a.pitch + (b.pitch - a.pitch) * t;
    }
}

// ENet slows down ("throttles") unreliable packets when the connection looks busy -
// e.g. while chunks are streaming - and silently drops positions, which makes other
// players stutter. Positions are tiny, so turn that off: always send them all.
void disableThrottle(ENetPeer* peer) {
    enet_peer_throttle_configure(peer, ENET_PEER_PACKET_THROTTLE_INTERVAL, 0, 0);
}

// enet_initialize once for the whole program.
bool ensureEnet() {
    static bool ok = false, tried = false;
    if (!tried) {
        tried = true;
        ok = enet_initialize() == 0;
        if (ok) std::atexit(enet_deinitialize);
        else std::cerr << "[Net] Could not start networking (enet_initialize failed)" << std::endl;
    }
    return ok;
}

// Chunk offsets sorted nearest-first, so chunk streaming sends close chunks first.
const std::vector<std::pair<int, int>>& ringOffsets() {
    static std::vector<std::pair<int, int>> offsets = [] {
        std::vector<std::pair<int, int>> v;
        const int r = net::kMaxViewDistance;
        for (int dx = -r; dx <= r; ++dx)
            for (int dz = -r; dz <= r; ++dz) v.push_back({dx, dz});
        std::sort(v.begin(), v.end(), [](const auto& a, const auto& b) {
            return a.first * a.first + a.second * a.second < b.first * b.first + b.second * b.second;
        });
        return v;
    }();
    return offsets;
}

} // namespace

// ===========================================================================
// Helpers
// ===========================================================================
float net::clockSeconds() {
    static const double start = nowSeconds();
    return static_cast<float>(nowSeconds() - start);
}

std::string net::passwordToken(const std::string& password) {
    if (password.empty()) return "";
    return sha256Hex("craft-and-ruin-password:" + password);   // stays on the player's PC
}

bool net::generateSigningKeyPair(std::string& publicKeyHex, std::string& secretKeyHex) {
    if (!ensureSodium()) return false;
    std::array<unsigned char, crypto_sign_PUBLICKEYBYTES> publicKey{};
    std::array<unsigned char, crypto_sign_SECRETKEYBYTES> secretKey{};
    if (crypto_sign_keypair(publicKey.data(), secretKey.data()) != 0) return false;
    publicKeyHex = auth::toHex(std::string(reinterpret_cast<const char*>(publicKey.data()), publicKey.size()));
    secretKeyHex = auth::toHex(std::string(reinterpret_cast<const char*>(secretKey.data()), secretKey.size()));
    sodium_memzero(secretKey.data(), secretKey.size());
    return true;
}

bool net::signingPublicKeyFromSecret(const std::string& secretKeyHex, std::string& publicKeyHex) {
    if (!ensureSodium()) return false;
    std::string secretKey = auth::fromHex(secretKeyHex);
    if (secretKey.size() != crypto_sign_SECRETKEYBYTES) {
        if (!secretKey.empty()) sodium_memzero(secretKey.data(), secretKey.size());
        return false;
    }
    std::array<unsigned char, crypto_sign_PUBLICKEYBYTES> publicKey{};
    const bool success = crypto_sign_ed25519_sk_to_pk(
        publicKey.data(), reinterpret_cast<const unsigned char*>(secretKey.data())) == 0;
    sodium_memzero(secretKey.data(), secretKey.size());
    if (!success) return false;
    publicKeyHex = auth::toHex(std::string(reinterpret_cast<const char*>(publicKey.data()), publicKey.size()));
    return true;
}

bool net::validSigningKeyPair(const std::string& publicKeyHex, const std::string& secretKeyHex) {
    if (!ensureSodium()) return false;
    const std::string publicKey = auth::fromHex(publicKeyHex);
    std::string secretKey = auth::fromHex(secretKeyHex);
    if (publicKey.size() != crypto_sign_PUBLICKEYBYTES ||
        secretKey.size() != crypto_sign_SECRETKEYBYTES) {
        if (!secretKey.empty()) sodium_memzero(secretKey.data(), secretKey.size());
        return false;
    }
    std::array<unsigned char, crypto_sign_PUBLICKEYBYTES> derived{};
    const bool derivedOk = crypto_sign_ed25519_sk_to_pk(
        derived.data(), reinterpret_cast<const unsigned char*>(secretKey.data())) == 0;
    sodium_memzero(secretKey.data(), secretKey.size());
    if (!derivedOk) return false;
    return sodium_memcmp(derived.data(), publicKey.data(), derived.size()) == 0;
}

std::string net::signingKeyFingerprint(const std::string& publicKeyHex) {
    if (!ensureSodium()) return "";
    const std::string publicKey = auth::fromHex(publicKeyHex);
    if (publicKey.size() != crypto_sign_PUBLICKEYBYTES) return "";
    std::array<unsigned char, 20> fingerprint{};
    crypto_generichash(fingerprint.data(), fingerprint.size(),
                       reinterpret_cast<const unsigned char*>(publicKey.data()),
                       publicKey.size(), nullptr, 0);
    const std::string result = auth::toHex(std::string(reinterpret_cast<const char*>(fingerprint.data()),
                                                        fingerprint.size()));
    sodium_memzero(fingerprint.data(), fingerprint.size());
    return result;
}

bool net::AuthProof::matches(const std::string& storedKey, const std::string& name) const {
    return auth::verify(storedKey, serverId, nonce, name, response);
}

bool net::parseAddress(const std::string& text, std::string& host, uint16_t& port) {
    std::string s = text;
    s.erase(0, s.find_first_not_of(" \t"));
    s.erase(s.find_last_not_of(" \t") + 1);
    if (s.empty()) return false;

    port = kDefaultPort;
    const size_t colon = s.rfind(':');
    if (colon != std::string::npos) {
        const std::string portText = s.substr(colon + 1);
        s = s.substr(0, colon);
        if (portText.empty() || portText.size() > 5 ||
            portText.find_first_not_of("0123456789") != std::string::npos) return false;
        const int p = std::stoi(portText);
        if (p <= 0 || p > 65535) return false;
        port = static_cast<uint16_t>(p);
    }
    host = s;
    return !host.empty();
}

bool net::validPlayerName(const std::string& name) {
    if (name.empty() || name.size() > 16) return false;
    for (char ch : name) {
        if (!(std::isalnum(static_cast<unsigned char>(ch)) || ch == '_' || ch == '-')) return false;
    }
    return true;
}

// ===========================================================================
// GameServer
// ===========================================================================
// At program exit the World may already be gone, so only close the socket here
// (call stop() first for a clean shutdown).
GameServer::~GameServer() {
    for (const auto& [id, c] : m_clients) eraseSecurePeer(c.peer);
    if (m_host) enet_host_destroy(m_host);
    if (m_lanSocket != -1) enet_socket_destroy(static_cast<ENetSocket>(m_lanSocket));
    if (!m_signSecretKey.empty()) sodium_memzero(m_signSecretKey.data(), m_signSecretKey.size());
}

bool GameServer::setSecureIdentity(const std::string& publicKeyHex, const std::string& secretKeyHex) {
    if (!net::validSigningKeyPair(publicKeyHex, secretKeyHex)) return false;
    if (!m_signSecretKey.empty()) sodium_memzero(m_signSecretKey.data(), m_signSecretKey.size());
    m_signPublicKey = auth::fromHex(publicKeyHex);
    m_signSecretKey = auth::fromHex(secretKeyHex);
    return true;
}

std::string GameServer::secureIdentityFingerprint() const {
    return net::signingKeyFingerprint(auth::toHex(m_signPublicKey));
}

bool GameServer::start(World& world, uint16_t port, const std::string& gameFolder,
                       const std::string& hostName, std::string& error, bool hasHostPlayer) {
    if (running()) { error = "Already hosting"; return false; }
    if (!product::kMultiplayer) { error = "This game has no multiplayer"; return false; }
    if (m_signPublicKey.size() != crypto_sign_PUBLICKEYBYTES ||
        m_signSecretKey.size() != crypto_sign_SECRETKEYBYTES) {
        error = "The server's encryption identity has not been configured";
        return false;
    }
    if (!ensureEnet()) { error = "Networking could not be started"; return false; }
    if (!ensureSodium()) { error = "Secure networking could not be started"; return false; }

    ENetAddress addr;
    addr.host = ENET_HOST_ANY;
    addr.port = port;
    // Room for max players plus a few extra connections (status checks, people being
    // told the server is full). ENet allows at most 4095.
    const size_t peers = static_cast<size_t>(std::clamp(m_maxPlayers + 16, 32, 4095));
    m_host = enet_host_create(&addr, peers, 2, 0, 0);
    if (!m_host) {
        error = "Port " + std::to_string(port) + " is already in use";
        return false;
    }

    m_world = &world;
    m_port = port;
    m_game = gameFolder;
    m_hostName = hostName;
    m_hasHost = hasHostPlayer;
    m_nextId = 1;
    m_clients.clear();
    m_views.clear();
    m_chat.clear();
    m_shared.clear();
    m_hostDimension.clear();
    m_world->setRecordChanges(true);
    if (forEachWorld) forEachWorld([](const std::string&, World& w) { w.setRecordChanges(true); });
    std::cout << "[Server] Hosting on port " << port << std::endl;
    std::cout << "[Server] Encryption fingerprint: " << secureIdentityFingerprint() << std::endl;
    return true;
}

void GameServer::stop(const std::string& reason) {
    if (!m_host) return;
    for (auto& [id, c] : m_clients) {
        Writer w(S_KICK);
        w.str(reason);
        sendTo(c.peer, w);
        enet_peer_disconnect_later(c.peer, 0);
    }
    // Give the goodbye packets a moment to leave
    enet_host_flush(m_host);
    ENetEvent ev;
    const double until = nowSeconds() + 0.3;
    while (!m_clients.empty() && nowSeconds() < until && enet_host_service(m_host, &ev, 20) >= 0) {
        if (ev.type == ENET_EVENT_TYPE_RECEIVE) enet_packet_destroy(ev.packet);
        if (ev.type == ENET_EVENT_TYPE_DISCONNECT) {
            eraseSecurePeer(ev.peer);
            if (Client* c = findByPeer(ev.peer)) m_clients.erase(c->id);
        }
    }
    for (const auto& [id, c] : m_clients) eraseSecurePeer(c.peer);
    enet_host_destroy(m_host);
    m_host = nullptr;
    m_clients.clear();
    m_views.clear();
    if (m_lanSocket != -1) {
        enet_socket_destroy(static_cast<ENetSocket>(m_lanSocket));
        m_lanSocket = -1;
    }
    if (m_world) {
        m_world->setRecordChanges(false);
        m_world->setExtraLoadCenters({});
    }
    m_world = nullptr;
    std::cout << "[Server] Stopped" << std::endl;
}

int GameServer::playerCount() const {
    int n = m_hasHost ? 1 : 0;
    for (const auto& [id, c] : m_clients) if (c.joined) ++n;
    return n;
}

GameServer::Client* GameServer::findByPeer(ENetPeer* peer) {
    const uint16_t id = static_cast<uint16_t>(reinterpret_cast<uintptr_t>(peer->data));
    auto it = m_clients.find(id);
    return (it != m_clients.end() && it->second.peer == peer) ? &it->second : nullptr;
}

void GameServer::update(const glm::vec3& hostPos, float hostYaw, float hostPitch, float dt) {
    if (!m_host) return;
    m_hostPos = hostPos;
    m_hostYaw = hostYaw;
    m_hostPitch = hostPitch;

    // 1. Network events
    ENetEvent ev;
    while (m_host && enet_host_service(m_host, &ev, 0) > 0) {
        switch (ev.type) {
        case ENET_EVENT_TYPE_CONNECT: {
            if (ev.data == net::kStatusQuery) {
                // Server list check: answer and hang up (not a player)
                ev.peer->data = nullptr;
                sendStatus(ev.peer);
                enet_peer_disconnect_later(ev.peer, 0);
                break;
            }
            const uint16_t id = m_nextId++;
            if (m_nextId == 0) m_nextId = 1;
            Client c;
            c.peer = ev.peer;
            c.id = id;
            ev.peer->data = reinterpret_cast<void*>(static_cast<uintptr_t>(id));
            disableThrottle(ev.peer);
            m_clients[id] = std::move(c);
            SecurePeer session;
            session.serverRole = true;
            securePeers()[ev.peer] = std::move(session);
            break;
        }
        case ENET_EVENT_TYPE_RECEIVE: {
            std::string handshakeError;
            if (beginServerHandshake(ev.peer, ev.packet->data, ev.packet->dataLength,
                                     m_signPublicKey, m_signSecretKey, handshakeError)) {
                if (!handshakeError.empty()) {
                    std::cerr << "[Net] Rejected encryption handshake: " << handshakeError << std::endl;
                    enet_peer_disconnect_now(ev.peer, 0);
                    eraseSecurePeer(ev.peer);
                    if (Client* c = findByPeer(ev.peer)) dropClient(c->id);
                }
            } else {
                std::vector<uint8_t> plain;
                const auto secure = securePeers().find(ev.peer);
                if (secure == securePeers().end() ||
                    !decryptPacket(secure->second, ev.packet->data, ev.packet->dataLength, plain)) {
                    std::cerr << "[Net] Rejected an unauthenticated multiplayer packet" << std::endl;
                    enet_peer_disconnect_now(ev.peer, 0);
                    eraseSecurePeer(ev.peer);
                    if (Client* c = findByPeer(ev.peer)) dropClient(c->id);
                } else if (Client* c = findByPeer(ev.peer)) {
                    handlePacket(*c, plain.data(), plain.size());
                    sodium_memzero(plain.data(), plain.size());
                }
            }
            enet_packet_destroy(ev.packet);
            break;
        }
        case ENET_EVENT_TYPE_DISCONNECT:
            eraseSecurePeer(ev.peer);
            if (Client* c = findByPeer(ev.peer)) dropClient(c->id);
            break;
        default:
            break;
        }
    }

    for (auto& [id, mc] : m_clients) pumpMods(mc);   // (server-provided mods being sent)

    // 2. Keep chunks loaded around every joined player, in their own dimension's world (the
    //    owner's DimensionWorlds does the same for the dimensions it keeps)
    std::map<std::string, std::vector<World::LoadCenter>> centers;
    for (const auto& [id, c] : m_clients) {
        if (c.joined && c.hasPosition) centers[c.dimension].push_back({c.position, c.viewDistance});
        else if (!c.joined && c.hasSpawnHint) centers[std::string()].push_back({c.spawnHint, 4});   // (about to join)
    }
    if (forEachWorld) {
        forEachWorld([&](const std::string& dim, World& w) {
            auto& list = centers[dim];
            chunktickets::Registry::get().appendCenters(dim, list);   // v66: chunks a mod keeps loaded
            w.setExtraLoadCenters(list);
        });
    } else {
        auto& list = centers[std::string()];
        chunktickets::Registry::get().appendCenters(std::string(), list);
        m_world->setExtraLoadCenters(list);
    }

    // 3. Blocks that started falling (sand, gravel), then block changes (player edits, water,
    //    mods) -> everyone in that dimension who has that chunk. Falling first: the block
    //    leaves its cell in the same update, and players should see it start falling, not a hole.
    if (forEachWorld) {
        forEachWorld([&](const std::string& dim, World& w) {
            w.setRecordChanges(true);
            sendMoveStarts(w.takeMoveStarts(), dim);     // (before the blocks leave: it lifts out)
            sendFallingStarts(w.takeFallingStarts(), dim);
            sendBlockChanges(w.takeBlockChanges(), dim);
            sendTextChanges(w, w.takeTextChanges(), dim);
            sendMoveEnds(w.takeMoveEnds(), dim);          // (after they arrived: it settles in)
            sendAssemblies(w, dim, dt);
        });
    } else {
        sendMoveStarts(m_world->takeMoveStarts(), std::string());
        sendFallingStarts(m_world->takeFallingStarts(), std::string());
        sendBlockChanges(m_world->takeBlockChanges(), std::string());
        sendTextChanges(*m_world, m_world->takeTextChanges(), std::string());
        sendMoveEnds(m_world->takeMoveEnds(), std::string());
        sendAssemblies(*m_world, std::string(), dt);
    }

    // 4. Chunks
    for (auto& [id, c] : m_clients) {
        if (c.joined && c.hasPosition) streamChunks(c);
    }

    // The time of day, every few seconds
    if (m_hasDayClock) {
        m_dayTimer += dt;
        if (m_dayTimer >= kDayTimeInterval) {
            m_dayTimer = 0.0f;
            for (auto& [id, c] : m_clients) if (c.joined) sendDayTime(c.peer);
            m_daySent = m_dayClock;
            m_daySentAt = net::clockSeconds();
        }
    }

    // 5. Positions, 20 times a second
    m_posTimer += dt;
    if (m_posTimer >= kPositionInterval) {
        m_posTimer = std::fmod(m_posTimer, kPositionInterval);
        sendPositions();
    }
    // Entities, 20 times a second
    m_entityTimer += dt;
    if (m_entityTimer >= 0.05f) {
        m_entityTimer = std::fmod(m_entityTimer, 0.05f);
        sendEntities();
    }

    // Let LAN players see this game, every 1.5 seconds
    m_lanTimer -= dt;
    if (m_lanTimer <= 0.0f) {
        m_lanTimer = 1.5f;
        announceLan();
    }

    // Pings for the player list (Tab), every 2 seconds
    m_pingTimer += dt;
    if (m_pingTimer >= 2.0f) {
        m_pingTimer = 0.0f;
        Writer w(S_PINGS);
        uint16_t n = 0;
        w.u16(0);
        if (m_hasHost) { w.u16(0); w.u16(0); ++n; }   // the host
        for (const auto& [id, c] : m_clients) {
            if (!c.joined) continue;
            const int ping = static_cast<int>(std::min<enet_uint32>(c.peer->roundTripTime, 65535));
            w.u16(id); w.u16(static_cast<uint16_t>(ping)); ++n;
            auto it = m_views.find(id);
            if (it != m_views.end()) it->second.ping = ping;
        }
        w.d[1] = n & 0xFF;
        w.d[2] = n >> 8;
        for (auto& [id, c] : m_clients) {
            if (c.joined) sendTo(c.peer, w);
        }
    }

    // Host view of the other players: a snapshot of the server's simulation every frame,
    // drawn 100 ms behind so bursts of inputs arriving together still look smooth.
    for (auto& [id, c] : m_clients) {
        // Up to 2 s of movement can be owed: after a Wi-Fi stall the queued movement is caught
        // up instead of thrown away (which snapped the player back up to 10 blocks). Over
        // any longer stretch nobody can move faster than real time.
        if (c.joined) c.moveBudget = std::min(c.moveBudget + dt, kMaxMoveBudget);
    }
    interpolatePlayers(m_views, net::clockSeconds() - kInterpDelay);
    enet_host_flush(m_host);
}

// Movement inputs from a client: run each one through the same movement code the client
// used, in order. Inputs already applied are skipped (the client resends unconfirmed ones).
void GameServer::handleInputs(Client& c, const uint8_t* data, size_t size) {
    Reader r(data, size);
    const uint32_t first = r.u32();
    const uint16_t count = r.u16();
    if (!r.ok || count > 400) return;
    for (uint16_t i = 0; i < count; ++i) {
        MoveInput in;
        in.keys = r.u8();
        c.lastKeys = in.keys;
        if (!gamemodes::get(c.mode).can_fly) in.keys &= static_cast<uint8_t>(~MoveInput::Fly);   // flying: only the modes that allow it (v43)
        in.noClip = gamemodes::get(c.mode).no_clip;   // spectator: through blocks
        in.yaw = r.f32();
        in.pitch = std::clamp(r.f32(), -90.0f, 90.0f);
        float dt = r.f32();
        if (!r.ok) break;
        const uint32_t seq = first + i;
        if (seq <= c.lastSeq) continue;
        dt = std::clamp(dt, 0.0f, kMaxMoveStep);
        // Only as much movement as real time allows (a speed hack would run out of budget)
        const glm::vec3 before = c.sim.position;
        if (c.moveBudget + 0.001f >= dt) {
            c.moveBudget -= dt;
            stepMovement(c.sim, in, dt, worldOf(c));
        } else {
            ++c.droppedInputs;
        }
        ++c.inputsThisSecond;
        c.movedThisSecond += glm::length(glm::vec2(c.sim.position.x - before.x, c.sim.position.z - before.z));
        c.lastSeq = seq;
        c.yaw = in.yaw;
        c.pitch = in.pitch;

        // One snapshot per input, spaced by the input's own dt
        c.simClock += dt;
        if (!c.simOffsetSet) {
            c.simOffset = net::clockSeconds() - c.simClock;
            c.simOffsetSet = true;
        }
        const double t = c.simClock + c.simOffset;
        pushSnapshot(m_views[c.id], t, c.sim.position, c.yaw, c.pitch);
        c.lastSnapTime = t;
    }
    // Keep the timeline in step with real time, gently: a sudden jump would bunch up or
    // stretch the snapshots and the player would visibly speed up or slow down.
    const double sample = net::clockSeconds() - c.simClock;
    c.simOffset += (sample - c.simOffset) * 0.05;
    c.position = c.sim.position;
    c.hasPosition = true;

    const double now = nowSeconds();
    if (now - c.statsWindow >= 1.0) {
        const float span = static_cast<float>(now - c.statsWindow);
        c.inputsPerSecond = static_cast<int>(c.inputsThisSecond / span);
        c.speed = c.movedThisSecond / span;
        c.inputsThisSecond = 0;
        c.movedThisSecond = 0.0f;
        c.statsWindow = now;
    }
}

void GameServer::handlePacket(Client& c, const uint8_t* data, size_t size) {
    if (size == 0) return;
    const uint8_t type = data[0];

    if (!c.joined) {
        if (type == C_HELLO) handleHello(c, data, size);
        else if (type == C_AUTH) handleAuth(c, data, size);
        else if (type == C_MODS_NEED) handleModNeed(c, data, size);
        else if (type == C_MODS_READY) {
            if (c.modStage == 3 && !c.modsDone) { c.modsDone = true; c.modStage = 0; finishJoin(c, c.helloName, c.helloView); }
        }
        return;
    }

    switch (type) {
    case C_INPUTS:
        handleInputs(c, data, size);
        break;
    case C_BLOCKS:
        handleBlocks(c, data, size);
        break;
    case C_CHAT: {
        Reader r(data, size);
        std::string text = r.str();
        if (!r.ok) return;
        const std::string said = text;                    // (as they signed it)
        uint32_t seq = 0; std::string signature;
        if (r.p < r.n) { seq = r.u32(); signature = r.str(); }
        const bool signedOk = r.ok && !c.chatKey.empty() && seq > c.chatSeq && said.size() <= 256
                              && chatSignatureGood(c.chatKey, chatSigned(c.chatSalt, c.name, seq, said), signature);
        if (signedOk) c.chatSeq = seq;
        r.ok = true;
        if (text.size() > 256) text.resize(256);
        text = cleanChatText(text);
        if (text.empty() || !allowChat(c)) return;
        if (!signedOk && requireSignedChat) { sendMessageTo(c, "This server only takes signed chat messages", kInfoColor); return; }
        if (onChat) {
            const std::string name = c.name;              // (a mod may kick this player)
            const uint16_t cid = c.id;
            if (!onChat(name, text) || text.empty()) return;
            if (text.size() > 256) text.resize(256);
            text = cleanChatText(text);
            if (m_clients.find(cid) == m_clients.end()) return;
        }
        if (!signedOk) broadcastChat("[Not Secure] <" + c.name + "> " + text, kChatColor);
        else broadcastSignedChat("<" + c.name + "> " + text, kChatColor, c.name, said, c.chatKey, c.chatSalt, seq, signature);
        break;
    }
    case C_CHAT_PREVIEW: {
        Reader r(data, size);
        std::string text = r.str();
        if (!r.ok || !onChatPreview || net::clockSeconds() < c.previewAt) return;
        c.previewAt = net::clockSeconds() + 0.1f;
        if (text.size() > 256) text.resize(256);
        const std::string clean = cleanChatText(text);
        std::string look = clean.empty() ? std::string() : onChatPreview(c.name, clean);
        if (look.size() > 512) look.resize(512);
        Writer w(S_CHAT_PREVIEW);
        w.str(text);
        w.str(cleanChatText(look));
        sendTo(c.peer, w);
        break;
    }
    case C_COMPLETE: {
        Reader r(data, size);
        std::string text = r.str();
        if (!c.joined || !r.ok || text.size() > 256) return;
        const double now = net::clockSeconds();
        if (now - c.completeWindow > 1.0) { c.completeWindow = now; c.completeCount = 0; }
        if (++c.completeCount > 20) return;           // (a flood: just no answer)
        std::vector<std::string> list;
        if (onComplete) {
            std::string clean = cleanChatText(text);
            if (!clean.empty() && (text.back() == ' ' || text.back() == '\t')) clean += ' ';   // "/give " = its 1st argument
            list = onComplete(c.name, clean);
        }
        if (list.size() > 200) list.resize(200);
        Writer w(S_COMPLETE);
        w.str(text);
        w.u16(static_cast<uint16_t>(list.size()));
        for (const auto& x : list) w.str(x);
        sendTo(c.peer, w);
        break;
    }
    case C_ENTITY_ACT: {
        Reader r(data, size);
        const uint32_t id = r.u32();
        const uint8_t kind = r.u8();
        const std::string item = r.str();
        if (!r.ok || !c.joined || kind > 2 || item.size() > 64 || !m_entityManager || !onEntityAct) return;
        const double now = net::clockSeconds();
        if (now - c.entityActWindow > 1.0) { c.entityActWindow = now; c.entityActs = 0; c.drops = 0; }
        if (++c.entityActs > 10) return;
        const Entity* e = m_entityManager->get(id);
        if (!e) return;
        const EntityType* t = m_entityManager->type(e->type);
        const float reach = 6.0f + (t ? std::max(t->width, t->height) : 1.0f);
        const glm::vec3 eye = c.position + glm::vec3(0.0f, 1.62f, 0.0f);
        const glm::vec3 centre = e->pos + glm::vec3(0.0f, t ? t->height * 0.5f : 0.5f, 0.0f);
        if (glm::distance(eye, centre) > reach) return;           // too far (or cheating)
        const std::string name = c.name;
        const glm::vec3 where = c.position;
        const uint8_t charge = r.u8();
        attackcharge::current = r.ok ? charge / 255.0f : 1.0f;
        { dims::InDimension here(c.dimension); onEntityAct(name, id, kind, item, where); }
        attackcharge::current = 1.0f;
        break;
    }
    case C_PLAYER_HIT: {
        Reader r(data, size);
        const std::string victim = r.str();
        const std::string item = r.str();
        if (!r.ok || !c.joined) return;
        attackcharge::current = r.u8() / 255.0f;
        playerHit(c.name, c.position, c.dimension, c.pvpLast, victim, item);
        attackcharge::current = 1.0f;
        break;
    }
    case C_DROP: {
        Reader r(data, size);
        const std::string item = r.str();
        const int count = r.u16();
        const glm::vec3 p = r.vec3f();
        GameServer::DropInfo how;
        how.returned = r.u8() != 0;
        if (r.ok && r.n - r.p >= 16) {                 // thrown (newer games)
            const glm::vec3 v = r.vec3f();
            const float delay = r.f32();
            if (r.ok) {
                how.hasVelocity = true;
                how.velocity = glm::clamp(v, glm::vec3(-12.0f), glm::vec3(12.0f));
                how.pickupDelay = std::clamp(delay, -1.0f, 10.0f);
            }
        }
        if (!r.ok || !c.joined || item.empty() || item.size() > 64 || count <= 0 || !onDropItem) return;
        const double now = net::clockSeconds();
        if (now - c.entityActWindow > 1.0) { c.entityActWindow = now; c.entityActs = 0; c.drops = 0; }
        if (++c.drops > 30) return;
        if (glm::distance(p, c.position + glm::vec3(0.0f, 1.0f, 0.0f)) > 8.0f) return;
        const std::string name = c.name;
        if (dropGate && !dropGate(name, item, std::min(count, 64 * 64), how.returned)) break;
        { dims::InDimension here(c.dimension); onDropItem(name, item, std::min(count, 64 * 64), p, how); }
        break;
    }
    case C_HARVEST: {
        Reader r(data, size);
        const std::string item = r.str();
        const glm::ivec3 pos = r.ivec3();
        if (!r.ok || !c.joined || item.empty() || item.size() > 64 || !onHarvest) return;
        const double now = net::clockSeconds();
        if (now - c.entityActWindow > 1.0) { c.entityActWindow = now; c.entityActs = 0; c.drops = 0; }
        if (++c.entityActs > 10) return;
        const glm::vec3 eye = c.position + glm::vec3(0.0f, 1.62f, 0.0f);
        if (glm::distance(eye, glm::vec3(pos) + glm::vec3(0.5f)) > kMaxReach) return;
        if (worldOf(c).chunkData(chunkOf(glm::vec3(pos))) == nullptr) return;
        const std::string name = c.name;
        dims::InDimension here(c.dimension);   // (the mod's world functions act in their dimension)
        onHarvest(name, item, pos);
        break;
    }
    case C_BLOCK_TEXT: {
        Reader r(data, size);
        const glm::ivec3 pos = r.ivec3();
        const int side = r.u8();
        const int n = r.u8();
        std::vector<std::string> lines;
        for (int i = 0; i < n && r.ok; ++i) lines.push_back(r.str());
        if (!r.ok || !c.joined || side > 1 || n > static_cast<int>(BlockText::kMaxLines)) return;
        for (auto& l : lines) { if (l.size() > BlockText::kMaxLineBytes) l.resize(BlockText::kMaxLineBytes); l = cleanChatText(l); }
        // (at most 10 a second, with hits and drops)
        const double now = net::clockSeconds();
        if (now - c.entityActWindow > 1.0) { c.entityActWindow = now; c.entityActs = 0; c.drops = 0; }
        if (++c.entityActs > 10) return;
        const std::string name = c.name;
        std::string why;
        if (!editBlockText(name, pos, side, lines, &why) && !why.empty()) sendMessageTo(c, why, glm::vec3(1.0f, 0.55f, 0.55f));
        break;
    }
    case C_SKIN: {
        Reader r(data, size);
        const uint16_t n = r.u16();
        if (!r.ok || n == 0 || n > net::kMaxSkinBytes || r.p + n > r.n) return;
        std::string png(reinterpret_cast<const char*>(r.d + r.p), n);
        if (!net::validSkinPng(png) || png == c.skin) return;
        const double now = net::clockSeconds();
        if (now - c.skinAt < 3.0) return;                         // (one change every 3 seconds)
        c.skinAt = now;
        c.skin = png;
        if (auto it = m_views.find(c.id); it != m_views.end()) { it->second.skin = png; ++it->second.skinVersion; }   // (the host sees it too)
        Writer w(S_SKIN);
        w.u16(c.id); w.u16(n);
        w.bytes(std::vector<uint8_t>(png.begin(), png.end()));
        for (auto& [oid, other] : m_clients) {
            if (!other.joined || oid == c.id) continue;
            sendTo(other.peer, w);
        }
        break;
    }
    case C_EQUIP: {
        Reader r(data, size);
        std::map<std::string, std::string> eq;
        if (!c.joined || !readEquip(r, eq) || eq == c.equip) return;
        const double now = net::clockSeconds();
        if (now - c.equipAt < 0.05) return;                       // (at most 20 a second: a held item being drawn changes quickly)
        c.equipAt = now;
        c.equip = eq;
        if (auto it = m_views.find(c.id); it != m_views.end()) { it->second.equip = eq; ++it->second.equipVersion; }  // (the host sees it too)
        Writer w(S_EQUIP);
        w.u16(c.id);
        writeEquip(w, eq);
        for (auto& [oid, other] : m_clients) {
            if (!other.joined || oid == c.id) continue;
            sendTo(other.peer, w);
        }
        break;
    }
    case C_MOD_MSG: {
        Reader r(data, size);
        const std::string channel = r.str();
        const std::string text = r.str();
        if (!r.ok || !c.joined || !onModMessage || !net::validModChannel(channel) ||
            text.size() > net::kMaxModMessageFromPlayer) return;
        // at most kModMessageBurst at once, kModMessageRate a second after that (extra ones dropped)
        const double now = net::clockSeconds();
        c.modTokens = std::min(net::kModMessageBurst, c.modTokens + (now - c.modRefillAt) * net::kModMessageRate);
        c.modRefillAt = now;
        if (c.modTokens < 1.0) return;
        c.modTokens -= 1.0;
        const std::string name = c.name;   // (a mod may kick them: c gone after)
        dims::InDimension here(c.dimension);
        onModMessage(name, channel, text);
        break;
    }
    case C_VOICE: {
        Reader r(data, size);
        const uint8_t codec = r.u8();
        const uint16_t seq = r.u16();
        const uint8_t flags = r.u8();
        const std::vector<uint8_t> payload = r.rest();
        if (!r.ok || !c.joined || !onVoice || payload.empty() || payload.size() > 1100) return;
        onVoice(c.id, codec, seq, flags, payload.data(), payload.size());
        break;
    }
    case C_VOICE_STATE: {
        Reader r(data, size);
        const uint8_t flags = r.u8();
        if (r.ok && c.joined && onVoiceState) onVoiceState(c.id, flags);
        break;
    }
    case C_COMMAND: {
        Reader r(data, size);
        std::string command = r.str();
        if (!r.ok) return;
        if (command.size() > 256) command.resize(256);
        command = cleanChatText(command);
        if (command.empty() || !allowChat(c)) return;
        if (onCommand) {
            const std::string name = c.name;   // the command may kick this player (c gone after)
            dims::InDimension here(c.dimension);   // (a command runs where its player is, as in Minecraft)
            onCommand(name, command);
        } else {
            messagePlayer(c.name, "This server doesn't run commands", glm::vec3(1.0f, 0.55f, 0.55f));
        }
        break;
    }
    default:
        break;
    }
}

void GameServer::handleHello(Client& c, const uint8_t* data, size_t size) {
    Reader r(data, size);
    const uint32_t protocol = r.u32();
    const std::string name = r.str();
    const std::string game = r.str();
    const int view = r.u8();
    if (!r.ok) { kick(c, "Bad hello packet"); return; }
    (void)r.u8();   // hasPassword (informational)
    std::string engine;                 // their BlockSmith, if their game is new enough to say
    uint32_t theirMin = protocol;       // the oldest protocol they can speak (older games: only their own)
    {
        Reader extra = r;
        const std::string v = extra.str();
        if (extra.ok) {
            for (char ch : v.substr(0, 40)) {
                if ((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '.' || ch == '-') engine += ch;
            }
            const uint32_t m = extra.u32();
            if (extra.ok && m <= protocol) theirMin = m;
            const uint8_t caps = extra.u8();                       // bit 0: can take the server's mods
            if (extra.ok) { c.modsCapable = (caps & 1) != 0; c.adoptsGame = (caps & 2) != 0; c.wantsThin = (caps & 4) != 0; }
            const std::string key = extra.str();
            if (extra.ok && key.size() == 2 * crypto_sign_PUBLICKEYBYTES && auth::fromHex(key).size() == crypto_sign_PUBLICKEYBYTES) c.chatKey = key;
        }
    }
    c.engineVersion = engine;

    // Who may join: a game as new as this server or newer (a newer game speaks the older
    // protocol); an older game has to update first
    const std::string theirs = engine.empty() ? std::string("an older BlockSmith") : "BlockSmith " + engine;
    const std::string olderGame = "Your game (" + theirs + ") is older than this server (BlockSmith " BLOCKSMITH_VERSION
                                  "). An update is available - please install it to join.";
    if (protocol < net::kProtocolVersion) { kick(c, olderGame); return; }
    if (theirMin > net::kProtocolVersion) {
        kick(c, "This server (BlockSmith " BLOCKSMITH_VERSION ") is too old for your game (" + theirs +
                ") - it no longer speaks this server's version. Ask the owner to update it.");
        return;
    }
    {
        update::Version mine, them;
        update::parseVersion(BLOCKSMITH_VERSION, mine);
        if (!update::parseVersion(engine, them) || update::compareRelease(them, mine) < 0) { kick(c, olderGame); return; }
    }
    if (!net::validPlayerName(name)) { kick(c, "Invalid name (use 1-16 letters, numbers, _ or -)"); return; }
    // (a game that takes the server's own game along with its mods needn't have this one installed)
    if (game != m_game && !(c.adoptsGame && c.modsCapable && m_modManifest && !m_modManifest->mods.empty())) {
        const std::string title = m_gameTitle.empty() ? m_game : m_gameTitle;
        kick(c, "This server plays " + title + " (" + m_game + "). Select that game on the title screen first.");
        return;
    }
    if (c.challenged) { kick(c, "Bad hello packet"); return; }

    // Password challenge (Auth.h): a fresh single-use nonce bound to this server's identity.
    // Nothing secret has been sent yet; the player answers with C_AUTH.
    if (m_serverId.empty()) m_serverId = "temp-" + auth::randomHex(16);   // setServerId wasn't called
    // Where they will appear, so that area starts loading now - while they log in and get the mods -
    // instead of after they are let in (the overworld only: another dimension loads when they arrive)
    {
        std::string dim;
        if (dimensionFor) dim = dimensionFor(name);
        if (dim.empty() || dim == dims::kOverworld) {
            glm::vec3 hint(8.5f, 100.0f, 8.5f), saved;
            if (spawnFor && spawnFor(name, saved)) hint = saved;
            c.spawnHint = hint;
            c.hasSpawnHint = true;
            m_loadBoostUntil = net::clockSeconds() + 30.0;     // (loads faster while they log in)
        }
    }
    c.challenged = true;
    c.nonce = auth::randomHex(32);
    c.helloName = name;
    c.helloView = view;
    Writer w(S_CHALLENGE);
    w.str(m_serverId);
    w.str(c.nonce);
    w.u8((hasAccount && hasAccount(name)) ? 1 : 0);
    sendTo(c.peer, w);
}

void GameServer::handleAuth(Client& c, const uint8_t* data, size_t size) {
    if (!c.challenged || c.nonce.empty()) { kick(c, "Bad login packet"); return; }
    Reader r(data, size);
    net::AuthProof proof;
    proof.response = r.str();
    proof.registerKey = r.str();
    proof.serverId = m_serverId;
    proof.nonce = c.nonce;
    c.nonce.clear();                       // single use, whatever happens next
    c.challenged = false;
    if (!r.ok || proof.response.size() > 128 || proof.registerKey.size() > 128) { kick(c, "Bad login packet"); return; }
    const std::string name = c.helloName;

    if (canJoinFrom && c.peer) {               // banned IP address (ban-ip)
        char ip[64] = {0};
        if (enet_address_get_host_ip(&c.peer->address, ip, sizeof(ip)) == 0) {
            const std::string reason = canJoinFrom(ip);
            if (!reason.empty()) { kick(c, reason); return; }
        }
    }
    if (canJoin) {
        const std::string reason = canJoin(name, proof);   // banned, not whitelisted, wrong password...
        if (!reason.empty()) { kick(c, reason); return; }
    }
    finishJoin(c, name, c.helloView);
}

void GameServer::finishJoin(Client& c, const std::string& name, int view) {
    if (m_hasHost && name == m_hostName) { kick(c, "Someone called '" + name + "' is already playing"); return; }
    for (const auto& [id, other] : m_clients) {
        if (other.joined && other.name == name) { kick(c, "Someone called '" + name + "' is already playing"); return; }
    }
    if (playerCount() >= m_maxPlayers) {
        kick(c, "The server is full (" + std::to_string(m_maxPlayers) + " players)");
        return;
    }
    // Server-provided mods: a game that can take them gets the server's mods before it is let in
    if (m_protectedMods && !c.modsDone && !c.modsCapable) { kick(c, "This server's game is protected: update BlockSmith to join"); return; }
    if (!c.modsDone && c.modsCapable && m_modManifest && !m_modManifest->mods.empty()) {
        beginModOffer(c);
        return;
    }

    c.name = name;
    c.viewDistance = std::clamp(view, 2, m_maxView);
    c.joined = true;
    c.joinedAt = net::clockSeconds();
    m_loadBoostUntil = c.joinedAt + 20.0;               // (their surroundings load faster for a while)

    // Spawn: where they were last time (dedicated server), else on the ground at the world
    // spawn if it's loaded, else next to the host
    glm::vec3 spawn = m_hostPos + glm::vec3(1.0f, 0.0f, 1.0f);
    World& over = worldByDim(std::string());
    const int ground = over.groundHeightAt(8, 8);
    if (ground >= 0) {
        spawn = glm::vec3(8.5f, static_cast<float>(ground), 8.5f);
        if (safespawn::enabled()) { const safespawn::Result r = safespawn::find(over, 8, 8, 64); if (r.found) spawn = glm::vec3(r.x + 0.5f, static_cast<float>(r.y), r.z + 0.5f); }
    }
    else if (!m_hasHost) spawn = glm::vec3(8.5f, 100.0f, 8.5f);
    glm::vec3 saved;
    if (spawnFor && spawnFor(name, saved)) spawn = saved;
    // Where they were last time, in which dimension (a dimension that no longer exists: the
    // overworld, at its spawn)
    c.dimension.clear();
    if (dimensionFor) {
        std::string d = dimensionFor(name);
        if (d == dims::kOverworld) d.clear();
        if (!d.empty() && worldFor && worldFor(d)) c.dimension = d;
        else if (!d.empty()) spawn = (ground >= 0) ? glm::vec3(8.5f, static_cast<float>(ground), 8.5f) : glm::vec3(8.5f, 100.0f, 8.5f);
    }
    c.position = spawn;
    c.hasPosition = true;

    Writer w(S_WELCOME);
    w.u16(c.id);
    w.u32(static_cast<uint32_t>(over.seed()));
    w.f32(spawn.x); w.f32(spawn.y); w.f32(spawn.z);
    w.str(m_hostName);
    w.u32(net::kProtocolVersion);   // (newer clients read it; older ones ignore the end of the packet)
    w.u32(static_cast<uint32_t>(over.seed() >> 32));      // (the seed's high half, likewise)
    if (ensureSodium()) {                                 // (chat: what this connection's signatures are tied to)
        unsigned char salt[16]; randombytes_buf(salt, sizeof(salt));
        c.chatSalt = auth::toHex(std::string(reinterpret_cast<const char*>(salt), sizeof(salt)));
    }
    c.chatSeq = 0;
    w.u8(previewsChat && previewsChat() ? 1 : 0);
    w.str(c.chatSalt);
    sendTo(c.peer, w);

    // Tell the newcomer who's here, and everyone else about the newcomer
    if (m_hasHost) {
        Writer host(S_ADD);
        host.u16(0);
        host.str(m_hostName);
        sendTo(c.peer, host);
    }
    if (m_hasHost && !m_hostDimension.empty()) { Writer d(S_PLAYER_DIM); d.u16(0); d.str(m_hostDimension); sendTo(c.peer, d); }
    for (const auto& [id, other] : m_clients) {
        if (!other.joined || id == c.id) continue;
        Writer a(S_ADD); a.u16(id); a.str(other.name); sendTo(c.peer, a);
        Writer b(S_ADD); b.u16(c.id); b.str(c.name); sendTo(other.peer, b);
        // which dimension each is in (the overworld isn't said: older games don't know dimensions)
        if (!other.dimension.empty()) { Writer d(S_PLAYER_DIM); d.u16(id); d.str(other.dimension); sendTo(c.peer, d); }
        if (!c.dimension.empty()) { Writer d(S_PLAYER_DIM); d.u16(c.id); d.str(c.dimension); sendTo(other.peer, d); }
    }
    // What the others look like (the host's, then each player's): the newcomer's own goes out when it sends it
    if (m_hasHost && !m_hostSkin.empty()) {
        Writer s(S_SKIN); s.u16(0); s.u16(static_cast<uint16_t>(m_hostSkin.size()));
        s.bytes(std::vector<uint8_t>(m_hostSkin.begin(), m_hostSkin.end())); sendTo(c.peer, s);
    }
    for (const auto& [id, other] : m_clients) {
        if (!other.joined || id == c.id || other.skin.empty()) continue;
        Writer s(S_SKIN); s.u16(id); s.u16(static_cast<uint16_t>(other.skin.size()));
        s.bytes(std::vector<uint8_t>(other.skin.begin(), other.skin.end())); sendTo(c.peer, s);
    }
    // What the others wear (the host, then each player): the newcomer's own goes out when it sends it
    if (m_hasHost && !m_hostEquip.empty()) { Writer e(S_EQUIP); e.u16(0); writeEquip(e, m_hostEquip); sendTo(c.peer, e); }
    for (const auto& [id, other] : m_clients) {
        if (!other.joined || id == c.id || other.equip.empty()) continue;
        Writer e(S_EQUIP); e.u16(id); writeEquip(e, other.equip); sendTo(c.peer, e);
    }
    // Not in the overworld: their game switches to that dimension before any chunk arrives
    if (!c.dimension.empty()) sendDimension(c);

    net::PlayerView& v = m_views[c.id];
    v.name = name;
    v.color = colorForName(name);
    v.dimension = c.dimension;
    c.sim = MoveState{spawn, glm::vec3(0.0f), false};
    c.lastSeq = 0;
    c.moveBudget = 0.2f;
    c.simClock = 0.0;
    c.simOffsetSet = false;
    c.lastSnapTime = net::clockSeconds();
    pushSnapshot(v, c.lastSnapTime, spawn, 0.0f, 0.0f);

    // Everything shared so far (weather...), so they see the same world as everyone else
    if (!m_shared.empty()) {
        sendShared(c.peer, std::vector<std::pair<std::string, std::string>>(m_shared.begin(), m_shared.end()));
    }

    // The time of day, so their sky matches everyone's from the start
    if (m_hasDayClock) sendDayTime(c.peer);

    // Their game mode and whether they're an operator
    c.mode = modeFor ? modeFor(name) : std::string();
    if (c.mode.empty()) c.mode = m_defaultMode;
    c.op = isOperator ? isOperator(name) : false;
    sendMode(c);

    std::cout << "[Server] " << name << " joined" << std::endl;
    broadcastChat(name + " joined the game", kInfoColor);
    if (onJoin) { dims::InDimension here(c.dimension); onJoin(name); }
}

void GameServer::beginModOffer(Client& c) {
    c.offerThin = (c.wantsThin || m_protectedMods) && m_thinManifest && !m_thinManifest->mods.empty();
    if (m_protectedMods && !c.offerThin) { kick(c, "This server's game is protected and its files are not available right now"); return; }
    const modsync::Manifest& m = c.offerThin ? *m_thinManifest : *m_modManifest;
    c.modStage = 1;
    c.modOfferAt = nowSeconds();
    Writer b(S_MODS_BEGIN);
    b.u16(static_cast<uint16_t>(m.mods.size()));
    b.u32(static_cast<uint32_t>(m.fileCount()));
    b.u32(static_cast<uint32_t>(std::min<uint64_t>(m.totalBytes(), 0xFFFFFFFFull)));
    const std::string digest = m.digest();
    b.bytes(std::vector<uint8_t>(digest.begin(), digest.end()));
    b.str(m_game);
    b.str(m_gameTitle.empty() ? m_game : m_gameTitle);
    b.u8(c.offerThin ? (m_protectedMods ? 2 : 1) : 0);   // 2: thin, and kept in memory only
    sendTo(c.peer, b);
    for (const auto& mod : m.mods) {
        Writer w(S_MOD_INFO);
        w.str(mod.id);
        w.u8(mod.source == "game" ? 0 : mod.source == "gamefiles" ? 2 : mod.source == "clientmods" ? 3 : mod.source == "defs" ? 4 : 1);
        w.u32(static_cast<uint32_t>(mod.files.size()));
        for (const auto& f : mod.files) {
            w.str(f.path);
            w.u32(f.size);
            w.bytes(std::vector<uint8_t>(f.hash.begin(), f.hash.end()));
        }
        sendTo(c.peer, w);
    }
    std::cout << "[Server] Offering " << c.helloName << " the server's " << m.mods.size() << " mods ("
              << m.fileCount() << " files, " << m.totalBytes() / 1024 << " KB)" << std::endl;
}

void GameServer::handleModNeed(Client& c, const uint8_t* data, size_t size) {
    const modsync::Manifest* om = offeredManifest(c);
    if (c.modStage != 1 || !om) return;
    Reader r(data, size);
    const uint32_t n = r.u32();
    if (!r.ok || n > modsync::kMaxFiles) { kick(c, "Bad mod request"); return; }
    std::vector<std::pair<uint16_t, uint32_t>> queue;
    uint64_t bytes = 0;
    for (uint32_t i = 0; i < n; ++i) {
        const uint16_t mi = r.u16();
        const uint32_t fi = r.u32();
        if (!r.ok || mi >= om->mods.size() || fi >= om->mods[mi].files.size()) { kick(c, "Bad mod request"); return; }
        bytes += om->mods[mi].files[fi].size;
        queue.emplace_back(mi, fi);
    }
    if (bytes > modsync::kMaxTotalBytes) { kick(c, "Bad mod request"); return; }
    c.modQueue = std::move(queue);
    c.modQueuePos = 0;
    c.modFileLoaded = false;
    c.modOffset = 0;
    c.modStage = 2;
    c.modOfferAt = nowSeconds();
}

// Sends the files they asked for, a few pieces a tick (a slow player doesn't hold the server up)
void GameServer::pumpMods(Client& c) {
    const modsync::Manifest* om = offeredManifest(c);
    if (c.modStage == 0 || c.joined || !om) return;
    const double now = nowSeconds();
    if (now - c.modOfferAt > 300.0) { kick(c, "Getting the server's mods took too long"); return; }
    if (c.modStage != 2) return;
    int budget = 16;
    while (budget-- > 0 && c.modQueuePos < c.modQueue.size()) {
        const auto [mi, fi] = c.modQueue[c.modQueuePos];
        const modsync::Mod& mod = om->mods[mi];
        const modsync::File& f = mod.files[fi];
        if (!c.modFileLoaded) {
            c.modBytes.clear();
            if (!modFileReader || !modFileReader(mod.source, f.path, c.modBytes) || c.modBytes.size() != f.size ||
                modsync::sha256(c.modBytes) != f.hash) {
                kick(c, "The server's mods changed while you were joining. Please try again.");
                return;
            }
            c.modOffset = 0;
            c.modFileLoaded = true;
        }
        const size_t n = std::min(modsync::kChunkBytes, c.modBytes.size() - c.modOffset);
        Writer w(S_MOD_DATA);
        w.u16(mi); w.u32(fi); w.u32(static_cast<uint32_t>(c.modOffset));
        w.bytes(std::vector<uint8_t>(c.modBytes.begin() + static_cast<std::ptrdiff_t>(c.modOffset),
                                     c.modBytes.begin() + static_cast<std::ptrdiff_t>(c.modOffset + n)));
        sendTo(c.peer, w);
        c.modOffset += n;
        c.modOfferAt = now;
        if (c.modOffset >= c.modBytes.size()) { ++c.modQueuePos; c.modFileLoaded = false; c.modBytes.clear(); }
    }
    if (c.modQueuePos >= c.modQueue.size()) {
        Writer d(S_MODS_DONE);
        sendTo(c.peer, d);
        c.modStage = 3;                  // now their game loads the mods: it says so with C_MODS_READY
        c.modOfferAt = now;
        c.modQueue.clear();
    }
}

void GameServer::sendMode(Client& c) {
    Writer w(S_MODE);
    w.str(c.mode);
    w.u8(c.op ? 1 : 0);
    sendTo(c.peer, w);
}

bool GameServer::setPlayerMode(const std::string& name, const std::string& mode) {
    if (!gamemodes::exists(mode)) return false;   // v43: any registered mode
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.mode = mode;
        sendMode(c);
        return true;
    }
    return false;
}

std::string GameServer::playerMode(const std::string& name) const {
    for (const auto& [id, c] : m_clients) if (c.joined && c.name == name) return c.mode;
    return "";
}

bool GameServer::setPlayerOperator(const std::string& name, bool op) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.op = op;
        sendMode(c);
        return true;
    }
    return false;
}

bool GameServer::playerInput(const std::string& name, uint8_t& keys, float& yaw, float& pitch) const {
    for (const auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        keys = c.lastKeys; yaw = c.yaw; pitch = c.pitch;
        return true;
    }
    return false;
}

bool GameServer::teleportPlayer(const std::string& name, const glm::vec3& pos) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.sim.position = pos;
        c.sim.velocity = glm::vec3(0.0f);
        c.sim.grounded = false;
        c.position = pos;
        c.moveBudget = 0.2f;
        return true;
    }
    return false;
}

void GameServer::sendTextChanges(const World& world, const std::vector<glm::ivec3>& changes, const std::string& dimension) {
    if (changes.empty()) return;
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.dimension != dimension) continue;
        for (const auto& pos : changes) {
            if (!c.sentChunks.count(chunkOf(glm::vec3(pos)))) continue;   // (it comes with the chunk)
            Writer w(S_BLOCK_TEXT);
            w.i32(pos.x); w.i32(pos.y); w.i32(pos.z);
            const BlockText* t = world.getBlockTextAt(pos);
            w.u8(t ? 1 : 0);
            if (t) writeText(w, *t);
            sendTo(c.peer, w);
        }
    }
}

bool GameServer::editBlockText(const std::string& name, const glm::ivec3& pos, int side,
                               std::vector<std::string> lines, std::string* why) {
    if (why) why->clear();
    for (auto& [cid, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        World& world = worldOf(c);
        const glm::vec3 eye = c.position + glm::vec3(0.0f, 1.62f, 0.0f);
        if (glm::distance(eye, glm::vec3(pos) + glm::vec3(0.5f)) > kMaxReach + 1.0f) return false;
        if (!world.chunkData(chunkOf(glm::vec3(pos)))) return false;
        const BlockId id = world.getBlockAt(pos);

        if (id == 0 || !BlockRegistry::getInstance().getBlock(id).holdsText) return false;
        const BlockText* old = world.getBlockTextAt(pos);
        if (old && old->waxed) { if (why) *why = "It's waxed: it can't be changed"; return false; }
        if (lines.size() > BlockText::kMaxLines) lines.resize(BlockText::kMaxLines);
        dims::InDimension here(c.dimension);
        if (canEditText) {
            std::string refusal;
            if (!canEditText(name, pos, side, lines, refusal)) { if (why) *why = refusal; return false; }
        }
        BlockText t = old ? *old : BlockText();
        (side == 1 ? t.back : t.front).lines = lines;
        world.setBlockTextAt(pos, t);
        if (onTextEdit) onTextEdit(name, pos, side);
        return true;
    }
    return false;
}

World& GameServer::worldByDim(const std::string& dimensionIn) const {
    const std::string dimension = dimensionIn == dims::kOverworld ? std::string() : dimensionIn;
    if (worldFor) {
        if (World* w = worldFor(dimension)) return *w;
        if (World* o = worldFor(std::string())) return *o;
    }
    return *m_world;
}

World& GameServer::worldOf(const Client& c) const { return worldByDim(c.dimension); }

void GameServer::sendDimension(Client& c) {
    const DimensionType t = dims::Registry::get().type(c.dimension.empty() ? std::string(dims::kOverworld) : c.dimension);
    Writer w(S_DIMENSION);
    w.str(c.dimension.empty() ? std::string(dims::kOverworld) : c.dimension);
    w.f32(c.position.x); w.f32(c.position.y); w.f32(c.position.z);
    w.f32(static_cast<float>(t.fixedTime));
    w.u8(static_cast<uint8_t>((t.hasSkylight ? 1 : 0) | (t.hasCeiling ? 2 : 0) | (t.ultrawarm ? 4 : 0) |
                              (t.natural ? 8 : 0) | (t.bedWorks ? 16 : 0) | (t.respawnAnchorWorks ? 32 : 0)));
    w.f32(static_cast<float>(t.coordinateScale));
    w.f32(t.ambientLight);
    w.u16(static_cast<uint16_t>(t.logicalHeight));
    w.str(t.effects);
    w.f32(t.fogColor.r); w.f32(t.fogColor.g); w.f32(t.fogColor.b);
    w.f32(t.skyColor.r); w.f32(t.skyColor.g); w.f32(t.skyColor.b);
    // what's drawn overhead, and its gravity (the game predicts its own movement with it)
    w.u8(static_cast<uint8_t>((t.showSky ? 1 : 0) | (t.showSun ? 2 : 0) | (t.showMoon ? 4 : 0) |
                              (t.showClouds ? 8 : 0) | (t.showWeather ? 16 : 0)));
    w.f32(t.gravity);
    sendTo(c.peer, w);
}

std::string GameServer::playerDimension(const std::string& name) const {
    if (m_hasHost && name == m_hostName) return m_hostDimension;
    for (const auto& [id, c] : m_clients) if (c.joined && c.name == name) return c.dimension;
    return std::string();
}

std::vector<GameServer::Place> GameServer::playerPlaces() const {
    std::vector<Place> out;
    for (const auto& [id, c] : m_clients) if (c.joined) out.push_back({c.name, c.dimension, c.position, c.yaw, c.pitch, c.op});
    return out;
}

bool GameServer::setPlayerDimension(const std::string& name, const std::string& dimensionIn, const glm::vec3& pos) {
    const std::string dimension = dimensionIn == dims::kOverworld ? std::string() : dimensionIn;
    if (!dimension.empty() && !(worldFor && worldFor(dimension))) return false;
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        const std::string from = c.dimension;
        c.dimension = dimension;
        c.sim.position = pos;
        c.sim.velocity = glm::vec3(0.0f);
        c.sim.grounded = false;
        c.position = pos;
        c.moveBudget = 0.2f;
        c.sentChunks.clear();       // their game drops every chunk: this dimension's come fresh
        c.knownEntities.clear();
        sendDimension(c);
        // everyone else: which dimension they're in now (their game shows them or not)
        for (auto& [oid, o] : m_clients) {
            if (!o.joined || oid == id) continue;
            Writer d(S_PLAYER_DIM); d.u16(id); d.str(dimension.empty() ? std::string(dims::kOverworld) : dimension);
            sendTo(o.peer, d);
        }
        if (m_views.count(id)) m_views[id].dimension = dimension;
        if (onDimensionChange && from != dimension) onDimensionChange(name, from, dimension);
        return true;
    }
    return false;
}

void GameServer::setHostDimension(const std::string& dimensionIn) {
    const std::string dimension = dimensionIn == dims::kOverworld ? std::string() : dimensionIn;
    if (dimension == m_hostDimension) return;
    m_hostDimension = dimension;
    for (auto& [id, c] : m_clients) {
        if (!c.joined) continue;
        Writer d(S_PLAYER_DIM); d.u16(0); d.str(dimension.empty() ? std::string(dims::kOverworld) : dimension);
        sendTo(c.peer, d);
    }
}

void GameServer::sendDayTime(ENetPeer* peer) {
    Writer w(S_TIME);
    const double whole = std::floor(m_dayClock.total);
    w.u32(static_cast<uint32_t>(std::min(whole, 4.0e9)));
    w.f32(static_cast<float>(m_dayClock.total - whole));
    w.f32(static_cast<float>(m_dayClock.secondsPerDay));
    w.f32(static_cast<float>(m_dayClock.speed));
    sendTo(peer, w);
}

void GameServer::setDayTime(const DayClock& clock) {
    // Where players' games think the time is now: what they were last sent, run on since
    const double now = net::clockSeconds();
    bool sendNow = !m_hasDayClock || clock.speed != m_daySent.speed || clock.secondsPerDay != m_daySent.secondsPerDay;
    if (!sendNow) {
        const double predicted = m_daySent.total + (now - m_daySentAt) * m_daySent.rate();
        sendNow = std::abs(clock.total - predicted) * clock.secondsPerDay > 2.0;   // a jump (time set / add)
    }
    m_dayClock = clock;
    m_hasDayClock = true;
    if (sendNow) {
        m_dayTimer = 0.0f;
        for (auto& [id, c] : m_clients) if (c.joined) sendDayTime(c.peer);
        m_daySent = clock;
        m_daySentAt = now;
    }
}

void GameServer::sendShared(ENetPeer* peer, const std::vector<std::pair<std::string, std::string>>& values) {
    Writer w(S_SHARED);
    w.u16(static_cast<uint16_t>(values.size()));
    for (const auto& [k, v] : values) { w.str(k); w.str(v); }
    sendTo(peer, w);
}

void GameServer::setShared(const std::string& key, const std::string& value) {
    if (key.empty()) return;
    const auto it = m_shared.find(key);
    if (it != m_shared.end() && it->second == value) return;   // nothing new
    m_shared[key] = value;
    for (auto& [id, c] : m_clients) {
        if (c.joined) sendShared(c.peer, {{key, value}});
    }
}

void GameServer::sendMessageTo(Client& c, const std::string& text, const glm::vec3& color) {
    Writer w(S_CHAT);
    w.str(text);
    w.f32(color.r); w.f32(color.g); w.f32(color.b);
    sendTo(c.peer, w);
}

// Chat from players: no control characters (they could fake new lines or confuse the chat
// box); UTF-8 letters are kept. Leading/trailing spaces go.
std::string GameServer::cleanChatText(const std::string& in) {
    std::string out;
    out.reserve(in.size());
    for (unsigned char ch : in) {
        if (ch < 32 || ch == 127) { if (ch == '\t') out += ' '; continue; }
        out += static_cast<char>(ch);
    }
    const size_t a = out.find_first_not_of(' ');
    if (a == std::string::npos) return "";
    return out.substr(a, out.find_last_not_of(' ') - a + 1);
}

// Flood limit for chat and /commands (kChatBurst...). False = drop this one.
bool GameServer::allowChat(Client& c) {
    const double now = std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
    if (c.chatRefillAt <= 0.0) c.chatRefillAt = now;
    c.chatTokens = std::min(kChatBurst, c.chatTokens + (now - c.chatRefillAt) / kChatRefillSeconds);
    c.chatRefillAt = now;
    if (c.chatTokens >= 1.0) {
        c.chatTokens -= 1.0;
        if (c.chatTokens >= kChatBurst - 1.0) c.spamStrikes = 0;   // calmed down
        return true;
    }
    if (++c.spamStrikes >= kSpamKickStrikes) {
        kick(c, "Kicked for spamming chat");
        return false;   // (c is gone)
    }
    if (now - c.lastSpamWarning > 2.0) {
        c.lastSpamWarning = now;
        sendMessageTo(c, "You're sending messages too fast - slow down.", glm::vec3(1.0f, 0.55f, 0.55f));
    }
    return false;
}

std::string GameServer::playerEngineVersion(const std::string& name) const {
    for (const auto& [id, c] : m_clients) if (c.joined && c.name == name) return c.engineVersion;
    return "";
}

bool GameServer::sendModMessage(const std::string& name, const std::string& channel, const std::string& text) {
    if (!net::validModChannel(channel) || text.size() > net::kMaxModMessage) return false;
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        Writer w(S_MOD_MSG);
        w.str(channel);
        w.str(text);
        sendTo(c.peer, w);
        return true;
    }
    return false;
}

int GameServer::sendModMessageToAll(const std::string& channel, const std::string& text) {
    if (!net::validModChannel(channel) || text.size() > net::kMaxModMessage) return 0;
    int n = 0;
    for (auto& [id, c] : m_clients) {
        if (!c.joined) continue;
        Writer w(S_MOD_MSG);
        w.str(channel);
        w.str(text);
        sendTo(c.peer, w);
        ++n;
    }
    return n;
}

std::vector<GameServer::VoicePeer> GameServer::voicePeers() const {
    std::vector<VoicePeer> out;
    if (m_hasHost) out.push_back({ 0, m_hostName, m_hostPos, m_hostDimension });
    for (const auto& [id, c] : m_clients)
        if (c.joined) out.push_back({ id, c.name, c.position, c.dimension });
    return out;
}

void GameServer::sendVoice(uint16_t to, uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags, const uint8_t* data, size_t size) {
    if (!data || size == 0 || size > 1100) return;
    if (to == 0) {
        if (onHostVoice) onHostVoice(speaker, codec, seq, gain, flags, std::vector<uint8_t>(data, data + size));
        return;
    }
    auto it = m_clients.find(to);
    if (it == m_clients.end() || !it->second.joined) return;
    Writer w(S_VOICE);
    w.u16(speaker); w.u8(codec); w.u16(seq); w.u8(gain); w.u8(flags);
    w.d.insert(w.d.end(), data, data + size);
    sendTo(it->second.peer, w, false);     // unreliable: a late voice packet is worth nothing
}

void GameServer::sendVoiceState(uint16_t to, uint16_t id, uint8_t flags) {
    if (to == 0 || to == 0xFFFF) { if (onHostVoiceState) onHostVoiceState(id, flags); if (to == 0) return; }
    Writer w(S_VOICE_STATE);
    w.u16(id); w.u8(flags);
    for (auto& [cid, c] : m_clients) {
        if (!c.joined || (to != 0xFFFF && cid != to)) continue;
        sendTo(c.peer, w);
    }
}

bool GameServer::pushPlayer(const std::string& name, const glm::vec3& velocity) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.sim.velocity.y += velocity.y;
        c.sim.shove += glm::vec2(velocity.x, velocity.z);    // (walking sets its own x / z: a push is kept apart)
        c.sim.grounded = false;
        c.moveBudget = std::max(c.moveBudget, 0.2f);
        return true;
    }
    return false;
}

bool GameServer::setPlayerGliding(const std::string& name, bool on) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.sim.phys.glide = on;
        return true;
    }
    return false;
}

bool GameServer::setPlayerPhysics(const std::string& name, float speed, float jump, float gravity, float swim, float lift, float maxFall) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        const bool glide = c.sim.phys.glide;
        const float size = c.sim.phys.size, step = c.sim.phys.step;
        c.sim.phys = PhysicsMul{speed, jump, gravity, swim, lift, maxFall, glide, size, step};
        return true;
    }
    return false;
}

bool GameServer::setPlayerBody(const std::string& name, float size, float step) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        c.sim.phys.size = size;
        c.sim.phys.step = step;
        return true;
    }
    return false;
}

bool GameServer::messagePlayer(const std::string& name, const std::string& text, const glm::vec3& color) {
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        Writer w(S_CHAT);
        w.str(text);
        w.f32(color.r); w.f32(color.g); w.f32(color.b);
        sendTo(c.peer, w);
        return true;
    }
    return false;
}

// Why a player may not make this change ("" = they may): too far away (more than kMaxReach +
// slack from their eyes) or not loaded, an undiggable block outside creative (silently), then
// spawn protection and mods (canEdit: their reason, shown to them). `id` and `meta` are what the
// player asks for; canEdit runs when either differs from what's stored.
std::string GameServer::editRefusal(const Client& c, const glm::ivec3& pos, BlockId id, uint8_t meta, float slack) {

    const glm::vec3 eye = c.position + glm::vec3(0.0f, 1.62f, 0.0f);
    if (glm::distance(eye, glm::vec3(pos) + glm::vec3(0.5f)) > kMaxReach + slack) return kSilentRefusal;
    const World& world = worldOf(c);
    if (world.chunkData(chunkOf(glm::vec3(pos))) == nullptr) return kSilentRefusal;
    const BlockId was = world.getBlockAt(pos);

    const uint8_t wasMeta = world.getMetadataAt(pos);
    // Outside creative, blocks that can't be dug (bedrock...) can't be broken, whatever the
    // player's game says
    if (!gamemodes::get(c.mode).creative && id == 0 && was != 0 &&
        blockHardness(BlockRegistry::getInstance().getBlock(was)) < 0.0f) return kSilentRefusal;
    // v43: what the player's game mode allows (adventure: no breaking or placing unless the game listed the block; spectator: nothing)
    {
        const gamemodes::Edit kind = gamemodes::classify(was, id, wasMeta != meta);
        if (kind != gamemodes::Edit::None) {
            const BlockRegistry& reg = BlockRegistry::getInstance();
            if (!gamemodes::mayEdit(c.mode, kind, was ? reg.getBlock(was).name : std::string(), id ? reg.getBlock(id).name : std::string()))
                return "You can't do that in " + gamemodes::get(c.mode).title;
        }
    }
    // Mods may refuse it (spawn protection, claims...): checked last, for real changes only - a
    // different block, or new metadata on the same one (opening a door, filling a tank...)
    if (canEdit && (was != id || wasMeta != meta)) {
        dims::InDimension here(c.dimension);
        return canEdit(c.name, pos, was, wasMeta, id, meta);
    }
    return "";
}

void GameServer::handleBlocks(Client& c, const uint8_t* data, size_t size) {
    Reader r(data, size);
    World& world = worldOf(c);
    dims::InDimension here(c.dimension);   // (on_block_placed / broken run in their dimension)
    const uint16_t count = r.u16();
    std::vector<World::BlockChange> rejected;
    bool refusalSent = false;

    for (uint16_t i = 0; i < count && r.ok; ++i) {
        const glm::ivec3 pos = r.ivec3();
        const std::string name = r.str();
        const uint8_t meta = r.u8();
        if (!r.ok) break;

        BlockId id = 0;

        const bool loaded = world.chunkData(chunkOf(glm::vec3(pos))) != nullptr;
        const std::string why = blockIdFromName(name, id) ? editRefusal(c, pos, id, meta, 0.0f) : std::string(kSilentRefusal);
        if (why.empty()) {
            const BlockId oldId = world.getBlockAt(pos);

            world.setBlockWithMetaAt(pos, id, meta);
            if (onPlayerEdit && oldId != id) onPlayerEdit(c.name, pos, oldId, id);
            continue;
        }
        if (why != kSilentRefusal && !refusalSent) {
            sendMessageTo(c, why, glm::vec3(1.0f, 0.55f, 0.55f));
            refusalSent = true;   // one message for a whole batch of edits
        }
        // Undo the player's prediction: send them what's really there
        if (loaded) rejected.push_back({pos, world.getBlockAt(pos), world.getMetadataAt(pos)});
    }

    if (!rejected.empty()) {
        Writer w(S_BLOCKS);
        w.u16(static_cast<uint16_t>(rejected.size()));
        for (const auto& ch : rejected) {
            w.i32(ch.pos.x); w.i32(ch.pos.y); w.i32(ch.pos.z);
            w.str(blockName(ch.id));
            w.u8(ch.meta);
        }
        sendTo(c.peer, w);
    }
}

bool GameServer::playerSetBlock(const std::string& name, const glm::ivec3& pos, const std::string& block,
                                std::string* why, float slack, uint8_t meta) {
    if (why) why->clear();
    BlockId id = 0;

    if (!blockIdFromName(block, id)) return false;
    for (auto& [cid, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        const std::string refusal = editRefusal(c, pos, id, meta, std::clamp(slack, 0.0f, 4.0f));
        if (!refusal.empty()) {
            if (why && refusal != kSilentRefusal) *why = refusal;
            return false;
        }
        // (unloaded or out of reach was refused above.) Already exactly this block and metadata:
        // nothing changes, so it's no change to report - false, with no reason to show
        World& world = worldOf(c);
        const BlockId oldId = world.getBlockAt(pos);

        const uint8_t oldMeta = world.getMetadataAt(pos);
        if (oldId == id && oldMeta == meta) return false;
        world.setBlockWithMetaAt(pos, id, meta);
        dims::InDimension here(c.dimension);
        if (onPlayerEdit && oldId != id) onPlayerEdit(name, pos, oldId, id);
        return true;
    }
    return false;   // not online
}

void GameServer::kick(Client& c, const std::string& reason) {
    Writer w(S_KICK);
    w.str(reason);
    sendTo(c.peer, w);
    enet_peer_disconnect_later(c.peer, 0);
    std::cout << "[Server] Kicked " << (c.name.empty() ? "a player" : c.name) << ": " << reason << std::endl;
    // Out of the game straight away (they'd otherwise count as online until their
    // connection timed out, and couldn't rejoin). ENet still finishes the disconnect.
    // Callers must not use `c` after this.
    dropClient(c.id);
}

void GameServer::dropClient(uint16_t id) {
    auto it = m_clients.find(id);
    if (it == m_clients.end()) return;
    eraseSecurePeer(it->second.peer);
    const bool wasJoined = it->second.joined;
    const std::string name = it->second.name;
    if (wasJoined && onLeave) {   // e.g. save where they were
        dims::InDimension here(it->second.dimension);
        onLeave(name, it->second.position);
    }
    m_clients.erase(it);
    m_views.erase(id);

    if (wasJoined) {
        for (auto& [oid, other] : m_clients) {
            if (!other.joined) continue;
            Writer w(S_REMOVE);
            w.u16(id);
            sendTo(other.peer, w);
        }
        std::cout << "[Server] " << name << " left" << std::endl;
        broadcastChat(name + " left the game", kInfoColor);
    }
}

bool GameServer::loadBoost() const { return net::clockSeconds() < m_loadBoostUntil; }

void GameServer::streamChunks(Client& c) {
    const World::ChunkCoord center = chunkOf(c.position);
    const int view = c.viewDistance;

    // Drop chunks that are now too far away
    for (auto it = c.sentChunks.begin(); it != c.sentChunks.end();) {
        const int dx = it->first - center.first, dz = it->second - center.second;
        if (std::max(std::abs(dx), std::abs(dz)) > view + 1) {
            Writer w(S_UNLOAD);
            w.i32(it->first); w.i32(it->second);
            sendTo(c.peer, w);
            it = c.sentChunks.erase(it);
        } else {
            ++it;
        }
    }

    // Send the nearest loaded chunks they don't have yet
    int sent = 0;
    for (const auto& [dx, dz] : ringOffsets()) {
        if (sent >= (c.sentChunks.size() < 49 ? 16 : kChunksPerUpdate)) break;   // (a burst for the first 7x7)
        if (c.peer->reliableDataInTransit > kMaxChunkBytesInFlight) break;
        if (std::max(std::abs(dx), std::abs(dz)) > view) continue;

        const World::ChunkCoord cc{center.first + dx, center.second + dz};
        if (c.sentChunks.count(cc)) continue;
        const ChunkData* data = worldOf(c).chunkData(cc);
        if (!data) continue;   // not generated yet - next time

        Writer w(S_CHUNK);
        w.i32(cc.first); w.i32(cc.second);
        w.bytes(World::encodeChunk(*data, false));      // (block data - chests... - stays on the server)
        sendTo(c.peer, w);
        c.sentChunks.insert(cc);
        ++sent;
        if (c.joinedAt > 0.0) {
            ++c.chunksSentTotal;
            if (c.chunksSentTotal == 1 || c.chunksSentTotal == 25)
                std::cout << "[Server] " << c.name << ": " << (c.chunksSentTotal == 1 ? "first chunk" : "25 chunks") << " sent "
                          << (net::clockSeconds() - c.joinedAt) << " s after joining" << std::endl;
        }
    }
}

void GameServer::sendBlockChanges(const std::vector<World::BlockChange>& changes, const std::string& dimension) {
    if (changes.empty()) return;
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.dimension != dimension) continue;
        std::vector<const World::BlockChange*> mine;
        for (const auto& ch : changes) {
            if (c.sentChunks.count(chunkOf(glm::vec3(ch.pos)))) mine.push_back(&ch);
        }
        // Several packets if a lot changed at once
        for (size_t start = 0; start < mine.size(); start += 4096) {
            const size_t end = std::min(mine.size(), start + 4096);
            Writer w(S_BLOCKS);
            w.u16(static_cast<uint16_t>(end - start));
            for (size_t i = start; i < end; ++i) {
                w.i32(mine[i]->pos.x); w.i32(mine[i]->pos.y); w.i32(mine[i]->pos.z);
                w.str(blockName(mine[i]->id));
                w.u8(mine[i]->meta);
            }
            sendTo(c.peer, w);
        }
    }
}

void GameServer::sendMoveStarts(const std::vector<World::MoveStart>& starts, const std::string& dimension) {
    for (const auto& m : starts) {
        Writer w(S_MOVE_START);
        w.u32(m.id);
        w.i32(m.from.x); w.i32(m.from.y); w.i32(m.from.z);
        w.i32(m.offset.x); w.i32(m.offset.y); w.i32(m.offset.z);
        w.f32(m.seconds);
        w.i32(m.region.size.x); w.i32(m.region.size.y); w.i32(m.region.size.z);
        // the blocks by name (ids differ between games), the cells as runs
        std::vector<int> pal(std::max<size_t>(256, BlockRegistry::getInstance().getAllBlocks().size()), -1);
        std::vector<BlockId> names;
        for (BlockId id : m.region.ids) {
            if (id >= pal.size()) pal.resize(static_cast<size_t>(id) + 1, -1);
            if (pal[id] < 0) { pal[id] = static_cast<int>(names.size()); names.push_back(id); }
        }
        w.u16(static_cast<uint16_t>(names.size()));
        for (BlockId id : names) w.str(blockName(id));
        std::vector<std::tuple<uint16_t, uint8_t, uint32_t>> runs;
        for (size_t i = 0; i < m.region.ids.size();) {
            size_t j = i + 1;
            while (j < m.region.ids.size() && m.region.ids[j] == m.region.ids[i] && m.region.metas[j] == m.region.metas[i]) ++j;
            runs.emplace_back(static_cast<uint16_t>(pal[m.region.ids[i]]), m.region.metas[i], static_cast<uint32_t>(j - i));
            i = j;
        }
        w.u32(static_cast<uint32_t>(runs.size()));
        for (const auto& [p, meta, count] : runs) { w.u16(p); w.u8(meta); w.u32(count); }
        for (auto& [id, c] : m_clients) {
            if (c.joined && c.dimension == dimension) sendTo(c.peer, w);
        }
    }
}

void GameServer::sendMoveEnds(const std::vector<uint32_t>& ends, const std::string& dimension) {
    for (uint32_t moveId : ends) {
        Writer w(S_MOVE_END);
        w.u32(moveId);
        for (auto& [id, c] : m_clients) {
            if (c.joined && c.dimension == dimension) sendTo(c.peer, w);
        }
    }
}

void GameServer::sendAssemblies(World& world, const std::string& dimension, float dt) {
    assembly::Set& set = assembly::of(&world);
    set.step(world, dt);
    set.takeCreated(); set.takeChanged(); set.takeRemoved();   // (each player is brought up to date below from what they have been sent)
    static std::map<const World*, std::set<uint32_t>> pendingPoses, pendingSnaps;
    static std::map<const World*, float> clock;
    auto& poses = pendingPoses[&world];
    auto& snaps = pendingSnaps[&world];
    for (uint32_t id : set.takePosed()) poses.insert(id);
    for (uint32_t id : set.takeSnaps()) snaps.insert(id);
    float& t = clock[&world];
    t += dt;
    const bool sendPoses = t >= 0.05f;                         // twenty a second
    if (sendPoses) t = 0.0f;
    for (auto& [cid, c] : m_clients) {
        if (!c.joined || c.dimension != dimension) continue;
        if (c.asmDim != dimension) { c.asmSeen.clear(); c.asmDim = dimension; }
        for (auto it = c.asmSeen.begin(); it != c.asmSeen.end();) {
            if (!set.get(it->first)) {
                Writer w(S_ASM_REMOVE);
                w.u32(it->first);
                sendTo(c.peer, w);
                it = c.asmSeen.erase(it);
            } else {
                ++it;
            }
        }
        for (const auto& bp : set.all()) {
            const assembly::Body& b = *bp;
            const auto seen = c.asmSeen.find(b.id);
            if (seen != c.asmSeen.end() && seen->second == b.revision) continue;
            Writer w(S_ASM_CREATE);
            w.u32(b.id); w.u32(b.revision);
            w.f32(b.pos.x); w.f32(b.pos.y); w.f32(b.pos.z);
            w.f32(b.vel.x); w.f32(b.vel.y); w.f32(b.vel.z);
            w.i32(b.turns);
            w.str(b.tag);
            const Region& reg = b.region;
            w.i32(reg.size.x); w.i32(reg.size.y); w.i32(reg.size.z);
            std::vector<int> pal(std::max<size_t>(256, BlockRegistry::getInstance().getAllBlocks().size()), -1);
            std::vector<BlockId> names;
            for (BlockId id : reg.ids) {
                if (id >= pal.size()) pal.resize(static_cast<size_t>(id) + 1, -1);
                if (pal[id] < 0) { pal[id] = static_cast<int>(names.size()); names.push_back(id); }
            }
            w.u16(static_cast<uint16_t>(names.size()));
            for (BlockId id : names) w.str(blockName(id));
            std::vector<std::tuple<uint16_t, uint8_t, uint32_t>> runs;
            for (size_t i = 0; i < reg.ids.size();) {
                size_t j = i + 1;
                while (j < reg.ids.size() && reg.ids[j] == reg.ids[i] && reg.metas[j] == reg.metas[i]) ++j;
                runs.emplace_back(static_cast<uint16_t>(pal[reg.ids[i]]), reg.metas[i], static_cast<uint32_t>(j - i));
                i = j;
            }
            w.u32(static_cast<uint32_t>(runs.size()));
            for (const auto& [p, meta, count] : runs) { w.u16(p); w.u8(meta); w.u32(count); }
            w.u8(static_cast<uint8_t>((b.rules.solid ? 1 : 0) | (b.rules.carries ? 2 : 0) | (b.rules.collides ? 4 : 0) | (b.rules.pushes ? 8 : 0)));   // what it does here
            w.f32(b.pitch); w.f32(b.roll);
            { float tw[assembly::kTurnFloats]; assembly::turnToWire(b, tw); for (float f : tw) w.f32(f); }     // free rotation (v60)
            sendTo(c.peer, w);
            c.asmSeen[b.id] = b.revision;
        }
        if (sendPoses) {
            for (uint32_t id : poses) {
                const assembly::Body* b = set.get(id);
                if (!b || c.asmSeen.find(id) == c.asmSeen.end()) continue;
                const bool snap = snaps.count(id) > 0;
                Writer w(S_ASM_POSE);
                w.u32(id);
                w.f32(b->pos.x); w.f32(b->pos.y); w.f32(b->pos.z);
                w.f32(b->vel.x); w.f32(b->vel.y); w.f32(b->vel.z);
                w.u8(snap ? 1 : 0);
                w.f32(b->pitch); w.f32(b->roll);
                { float tw[assembly::kTurnFloats]; assembly::turnToWire(*b, tw); for (float f : tw) w.f32(f); }     // free rotation (v60)
                sendTo(c.peer, w, snap);                         // a poor connection loses a few poses: the next one fixes it
            }
        }
    }
    if (sendPoses) { poses.clear(); snaps.clear(); }
}

void GameServer::sendFallingStarts(const std::vector<World::FallingStart>& starts, const std::string& dimension) {
    if (starts.empty()) return;
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.dimension != dimension) continue;
        std::vector<const World::FallingStart*> mine;
        for (const auto& f : starts) {
            if (c.sentChunks.count(chunkOf(glm::vec3(f.cell)))) mine.push_back(&f);
        }
        for (size_t start = 0; start < mine.size(); start += 4096) {
            const size_t end = std::min(mine.size(), start + 4096);
            Writer w(S_FALLING);
            w.u16(static_cast<uint16_t>(end - start));
            for (size_t i = start; i < end; ++i) {
                w.i32(mine[i]->cell.x); w.i32(mine[i]->cell.y); w.i32(mine[i]->cell.z);
                w.str(blockName(mine[i]->id));
                w.u8(mine[i]->meta);
            }
            sendTo(c.peer, w);
        }
    }
}

void GameServer::sendPositions() {
    struct Entry { uint16_t id; float time; glm::vec3 p; float yaw, pitch; std::string dim; bool hidden = false; float size = 1.0f; };   // (hidden: v43, an invisible game mode)
    const float serverTime = net::clockSeconds();
    std::vector<Entry> all;
    if (m_hasHost) all.push_back({0, serverTime, m_hostPos, m_hostYaw, m_hostPitch, m_hostDimension, false, g_LocalPhysics.size});
    for (const auto& [id, c] : m_clients) {
        if (c.joined && c.hasPosition) {
            all.push_back({id, static_cast<float>(c.lastSnapTime), c.position, c.yaw, c.pitch, c.dimension, gamemodes::get(c.mode).invisible, c.sim.phys.size});
        }
    }

    for (auto& [id, c] : m_clients) {
        if (!c.joined) continue;

        // Your own real position, and the last input it includes (for reconciliation)
        Writer ack(S_ACK);
        ack.u32(c.lastSeq);
        ack.f32(c.sim.position.x); ack.f32(c.sim.position.y); ack.f32(c.sim.position.z);
        ack.f32(c.sim.velocity.x); ack.f32(c.sim.velocity.y); ack.f32(c.sim.velocity.z);
        ack.u8(c.sim.grounded ? 1 : 0);
        ack.f32(c.sim.shove.x); ack.f32(c.sim.shove.y);
        ack.f32(c.sim.phys.speed); ack.f32(c.sim.phys.jump); ack.f32(c.sim.phys.gravity); ack.f32(c.sim.phys.swim);
        ack.f32(c.sim.phys.lift); ack.u8(c.sim.phys.glide ? 1 : 0); ack.f32(c.sim.phys.maxFall);
        ack.f32(c.sim.phys.size); ack.f32(c.sim.phys.step);
        sendTo(c.peer, ack, false);

        // Everyone else you can see
        const float range = (c.viewDistance + 1) * static_cast<float>(CHUNK_WIDTH);
        Writer w(S_PLAYERS);
        w.f32(serverTime);
        const size_t countAt = w.d.size();
        w.u16(0);   // count, filled in below
        uint16_t n = 0;
        for (const Entry& e : all) {
            if (e.id == id || e.dim != c.dimension || e.hidden) continue;   // (other dimensions, and spectators: not seen)
            const glm::vec2 d(e.p.x - c.position.x, e.p.z - c.position.z);
            if (glm::length(d) > range) continue;   // too far to see
            w.u16(e.id);
            w.f32(e.time);
            w.f32(e.p.x); w.f32(e.p.y); w.f32(e.p.z);
            w.f32(e.yaw); w.f32(e.pitch);
            w.f32(e.size);
            ++n;
        }
        if (n == 0) continue;
        w.d[countAt] = n & 0xFF;
        w.d[countAt + 1] = n >> 8;
        sendTo(c.peer, w, false);
    }
}

// Each player's game gets the entities within its range: what they are when they come into
// range (or change: animation, name tag, a hit...), where they are when they move, and that
// they've gone when they're removed or out of range.
void GameServer::sendEntities() {
    if (!m_entityManager) return;
    const auto& all = m_entityManager->all();
    const float serverTime = net::clockSeconds();
    for (auto& [cid, c] : m_clients) {
        if (!c.joined || !c.hasPosition) continue;
        const float range = std::min(96.0f, (c.viewDistance + 1) * static_cast<float>(CHUNK_WIDTH));
        Writer info(S_ENTITY_INFO), pos(S_ENTITIES), gone(S_ENTITY_GONE);
        info.f32(serverTime);
        info.u16(0);
        pos.f32(serverTime);
        pos.u16(0);
        gone.u16(0);
        uint16_t nInfo = 0, nPos = 0, nGone = 0;
        // (the peer as its own variable: a lambda capturing the structured binding c is C++20)
        auto* const peer = c.peer;
        auto flush = [&](Writer& w, uint16_t n, size_t countAt, bool reliable) {
            if (n == 0) return;
            w.d[countAt] = n & 0xFF;
            w.d[countAt + 1] = n >> 8;
            sendTo(peer, w, reliable);
        };
        for (const auto& [id, e] : all) {
            if (e.removed || e.dimension != c.dimension) continue;   // (only your dimension's)
            const glm::vec2 d(e.pos.x - c.position.x, e.pos.z - c.position.z);
            if (glm::length(d) > range) continue;
            auto known = c.knownEntities.find(id);
            if (known == c.knownEntities.end() || known->second.version != e.version) {
                if (info.d.size() > 60000) continue;      // the rest next time
                const EntityView v = m_entityManager->view(e);
                info.u32(id);
                info.str(v.type);
                info.f32(v.pos.x); info.f32(v.pos.y); info.f32(v.pos.z);
                info.f32(v.yaw);
                info.str(v.anim);
                info.f32(v.animSpeed);
                info.u8(v.animLoop ? 1 : 0);
                info.str(v.nametag);
                info.str(v.item);
                info.u16(static_cast<uint16_t>(std::clamp(v.itemCount, 0, 65535)));
                info.u8(v.hurtCount);
                info.f32(v.width); info.f32(v.height);
                info.f32(v.health); info.f32(v.maxHealth);
                info.f32(v.scale); info.f32(v.pitch); info.f32(v.roll);
                info.u8(static_cast<uint8_t>(std::min<size_t>(v.bones.size(), 64)));
                for (size_t b = 0; b < v.bones.size() && b < 64; ++b) {
                    info.str(v.bones[b].bone);
                    info.f32(v.bones[b].degrees.x); info.f32(v.bones[b].degrees.y); info.f32(v.bones[b].degrees.z);
                }
                info.str(v.model); info.str(v.texture);
                info.u8(static_cast<uint8_t>(std::min<size_t>(v.worn.size(), 8)));
                { size_t n = 0; for (const auto& [slot, picture] : v.worn) { if (n++ >= 8) break; info.str(slot); info.str(picture); } }
                info.str(v.offhand.empty() ? v.held : v.held + "\n" + v.offhand);     // (both hands in the one string)
                info.u32(v.tint);
                info.u8(v.glowing ? 1 : 0);
                ++nInfo;
                c.knownEntities[id] = {e.version, e.pos, e.yaw};
            } else if (glm::distance(known->second.pos, e.pos) > 0.002f || std::fabs(known->second.yaw - e.yaw) > 0.1f) {
                if (nPos >= 3000) continue;
                pos.u32(id);
                pos.f32(e.pos.x); pos.f32(e.pos.y); pos.f32(e.pos.z);
                pos.f32(e.yaw);
                ++nPos;
                known->second.pos = e.pos;
                known->second.yaw = e.yaw;
            }
        }
        // Gone: removed, or now out of range
        for (auto it = c.knownEntities.begin(); it != c.knownEntities.end();) {
            auto e = all.find(it->first);
            bool keep = e != all.end() && !e->second.removed;
            if (keep) {
                const glm::vec2 d(e->second.pos.x - c.position.x, e->second.pos.z - c.position.z);
                keep = glm::length(d) <= range + 8.0f;     // (a little slack: no flicker at the edge)
            }
            if (keep || nGone >= 3000) { ++it; continue; }
            gone.u32(it->first);
            ++nGone;
            it = c.knownEntities.erase(it);
        }
        flush(gone, nGone, 1, true);
        flush(info, nInfo, 5, true);
        flush(pos, nPos, 5, false);
    }
}

void GameServer::broadcastChat(const std::string& text, const glm::vec3& color) {
    m_chat.push_back({text, color});
    for (auto& [id, c] : m_clients) {
        if (!c.joined) continue;
        Writer w(S_CHAT);
        w.str(text);
        w.f32(color.r); w.f32(color.g); w.f32(color.b);
        sendTo(c.peer, w);
    }
}

void GameServer::broadcastSignedChat(const std::string& line, const glm::vec3& color, const std::string& name, const std::string& said,
                                     const std::string& key, const std::string& salt, uint32_t seq, const std::string& signature) {
    m_chat.push_back({line == "<" + name + "> " + cleanChatText(said) ? line : line + " [Modified]", color});   // (the host's own screen)
    for (auto& [id, c] : m_clients) {
        if (!c.joined) continue;
        Writer w(S_CHAT);
        w.str(line);
        w.f32(color.r); w.f32(color.g); w.f32(color.b);
        w.u8(1);
        w.str(name); w.str(said); w.str(key); w.str(salt); w.u32(seq); w.str(signature);
        sendTo(c.peer, w);
    }
}

void GameServer::setInfo(const std::string& motd, int maxPlayers) {
    m_motd = motd.substr(0, net::kMaxMotdLength);
    m_maxPlayers = std::clamp(maxPlayers, 2, 4000);
}

void GameServer::sendStatus(ENetPeer* peer) {
    Writer w(S_STATUS);
    w.u32(net::kProtocolVersion);
    w.str(product::kBuild ? std::string(net::kVersionName) + "|" + product::networkTag() : std::string(net::kVersionName));
    w.str(m_game);
    w.str(m_motd);
    w.u16(static_cast<uint16_t>(playerCount()));
    w.u16(static_cast<uint16_t>(m_maxPlayers));
    std::vector<std::string> names;
    if (m_hasHost) names.push_back(m_hostName);
    for (const auto& [id, c] : m_clients) {
        if (c.joined && names.size() < 20) names.push_back(c.name);
    }
    w.u16(static_cast<uint16_t>(names.size()));
    for (const auto& n : names) w.str(n);
    // Icon, then the game's title: added last, so older clients that stop reading earlier still work
    w.u32(static_cast<uint32_t>(m_icon.size()));
    w.bytes(m_icon);
    w.str(m_gameTitle);
    w.str(BLOCKSMITH_VERSION);   // then which BlockSmith the server runs (newer servers only)
    w.str(BLOCKSMITH_COMMIT);
    sendTo(peer, w);
}

void GameServer::setIcon(std::vector<uint8_t> png) {
    if (png.size() > net::kMaxIconBytes) png.clear();
    m_icon = std::move(png);
}

// Tells everyone on the local network that this game is open to join.
// Message: "CRLAN1\n<port>\n<host name>\n<players>\n<max>\n<description>"
// the first line of a LAN announcement: each single-game build has its own, so only its games are listed
static std::string lanMagic() {
    return product::kBuild ? "CRLAN1-" + product::networkTag() : std::string("CRLAN1");
}

void GameServer::announceLan() {
    if (m_lanSocket == -1) {
        ENetSocket sock = enet_socket_create(ENET_SOCKET_TYPE_DATAGRAM);
        if (sock == ENET_SOCKET_NULL) return;
        enet_socket_set_option(sock, ENET_SOCKOPT_BROADCAST, 1);
        enet_socket_set_option(sock, ENET_SOCKOPT_NONBLOCK, 1);
        m_lanSocket = static_cast<intptr_t>(sock);
    }
    const std::string msg = lanMagic() + "\n" + std::to_string(m_port) + "\n" + m_hostName + "\n" +
                            std::to_string(playerCount()) + "\n" + std::to_string(m_maxPlayers) + "\n" + m_motd;
    ENetBuffer buf;
    buf.data = const_cast<char*>(msg.data());
    buf.dataLength = msg.size();
    ENetAddress to;
    to.port = net::kLanPort;
    to.host = ENET_HOST_BROADCAST;                       // every PC on the network
    enet_socket_send(static_cast<ENetSocket>(m_lanSocket), &to, &buf, 1);
    enet_address_set_host(&to, "127.0.0.1");             // and this PC (some systems don't loop broadcasts back)
    to.port = net::kLanPort;
    enet_socket_send(static_cast<ENetSocket>(m_lanSocket), &to, &buf, 1);
}

void GameServer::sendChat(const std::string& text) {
    if (!running() || text.empty()) return;
    broadcastChat("<" + m_hostName + "> " + text, kChatColor);
}

void GameServer::broadcastMessage(const std::string& text, const glm::vec3& color) {
    if (!running() || text.empty()) return;
    broadcastChat(text, color);
}

std::vector<std::string> GameServer::playerNames() const {
    std::vector<std::string> out;
    for (const auto& [id, c] : m_clients) if (c.joined) out.push_back(c.name);
    std::sort(out.begin(), out.end());
    return out;
}

std::string GameServer::playerAddress(const std::string& name) const {
    for (const auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name || !c.peer) continue;
        char ip[64] = {0};
        if (enet_address_get_host_ip(&c.peer->address, ip, sizeof(ip)) != 0) return "";
        return ip;
    }
    return "";
}

bool GameServer::sendAction(const std::string& name, const std::string& action, const std::string& a, const std::string& b) {
    if (actionHook && (action == "give" || action == "clear" || action == "damage")) {
        const int handled = actionHook(name, action, a, b);
        if (handled >= 0) return handled > 0;
    }
    for (auto& [id, c] : m_clients) {
        if (!c.joined || c.name != name) continue;
        Writer w(S_ACTION);
        w.str(action); w.str(a); w.str(b);
        sendTo(c.peer, w);
        return true;
    }
    return false;
}

std::vector<std::pair<std::string, glm::vec3>> GameServer::playerPositions() const {
    std::vector<std::pair<std::string, glm::vec3>> out;
    for (const auto& [id, c] : m_clients) if (c.joined) out.push_back({c.name, c.position});
    return out;
}

bool GameServer::kickPlayer(const std::string& name, const std::string& reason) {
    for (auto& [id, c] : m_clients) {
        if (c.joined && c.name == name) {
            kick(c, reason.empty() ? std::string("Kicked by the server") : reason);
            return true;
        }
    }
    return false;
}

std::vector<net::ChatLine> GameServer::takeChat() {
    std::vector<net::ChatLine> out;
    out.swap(m_chat);
    return out;
}

// ===========================================================================
// GameClient
// ===========================================================================
GameClient::~GameClient() {
    eraseSecurePeer(m_peer);
    if (m_host) enet_host_destroy(m_host);
}

bool GameClient::connect(World& world, const std::string& address, const std::string& playerName,
                         const std::string& gameFolder, int viewDistance, std::string& error,
                         const std::string& passwordToken, const std::string& knownServerId,
                         const std::string& knownServerKey) {
    disconnect();
    m_ended = false;
    m_endReason.clear();
    m_kickReason.clear();
    m_haveWelcome = false;

    if (!product::kMultiplayer) { error = "This game has no multiplayer"; return false; }
    if (!net::validPlayerName(playerName)) {
        error = "Pick a name first (1-16 letters, numbers, _ or -)";
        return false;
    }
    if (!knownServerKey.empty() && auth::fromHex(knownServerKey).size() != crypto_sign_PUBLICKEYBYTES) {
        error = "The saved encryption identity for this server is invalid";
        return false;
    }
    std::string hostText;
    uint16_t port = 0;
    if (!net::parseAddress(address, hostText, port)) {
        error = "That isn't a valid address (example: 192.168.1.20 or myserver.net:30000)";
        return false;
    }
    if (!ensureEnet()) { error = "Networking could not be started"; return false; }

    ENetAddress addr;
    if (enet_address_set_host(&addr, hostText.c_str()) != 0) {
        error = "Could not find '" + hostText + "'";
        return false;
    }
    addr.port = port;

    m_host = enet_host_create(nullptr, 1, 2, 0, 0);
    if (!m_host) { error = "Could not open a network socket"; return false; }
    m_peer = enet_host_connect(m_host, &addr, 2, 0);
    if (!m_peer) {
        enet_host_destroy(m_host);
        m_host = nullptr;
        error = "Could not start connecting";
        return false;
    }

    m_world = &world;
    m_addressText = hostText + ":" + std::to_string(port);
    m_name = playerName;
    m_password = passwordToken;
    m_knownServerId = knownServerId;
    m_knownServerKey = knownServerKey;
    m_serverId.clear();
    m_serverKeyHex.clear();
    m_serverFingerprint.clear();
    m_serverIdentityPending = false;
    m_serverIdentityChanged = false;
    m_game = gameFolder;
    m_viewDistance = std::clamp(viewDistance, 2, net::kMaxViewDistance);
    m_connectStarted = nowSeconds();
    m_state = State::Connecting;
    m_last = { address, playerName, gameFolder, passwordToken, knownServerId, knownServerKey, viewDistance, &world };
    m_legacy = !product::kBuild && m_legacyNext; m_legacyNext = false;   // (never unencrypted in a single-game build)
    m_legacyPending = false; m_enetConnected = false; m_gotKeyHello = false;
    m_serverProtocol = m_legacy ? 10 : 11;
    if (!m_legacy) m_legacyAllowed = !product::kBuild && m_legacyLookup && m_legacyLookup(m_addressText);
    m_views.clear();
    m_chat.clear();
    m_shared.clear();
    m_sharedChanges.clear();
    std::cout << "[Client] Connecting to " << m_addressText << " as " << m_name << std::endl;
    return true;
}

void GameClient::disconnect() {
    if (!m_host) {
        eraseSecurePeer(m_peer);
        m_peer = nullptr;
        m_state = State::Idle;
        m_serverIdentityPending = false;
        m_legacyPending = false;
        return;
    }
    if (m_peer) {
        enet_peer_disconnect(m_peer, 0);
        ENetEvent ev;
        const double until = nowSeconds() + 0.3;
        bool done = false;
        while (!done && nowSeconds() < until && enet_host_service(m_host, &ev, 20) >= 0) {
            if (ev.type == ENET_EVENT_TYPE_RECEIVE) enet_packet_destroy(ev.packet);
            if (ev.type == ENET_EVENT_TYPE_DISCONNECT) done = true;
        }
        if (!done) enet_peer_reset(m_peer);
    }
    eraseSecurePeer(m_peer);
    enet_host_destroy(m_host);
    m_host = nullptr;
    m_peer = nullptr;
    m_state = State::Idle;
    resetMods();   // (disconnect)
    m_serverIdentityPending = false;
    m_legacyPending = false;
    m_views.clear();
    m_entityViews.clear();
    m_entitySnaps.clear();
    m_mode.clear(); m_isOp = false; m_modeChanged = true;   // our own game decides again
    std::cout << "[Client] Disconnected" << std::endl;
}

void GameClient::finish(const std::string& reason) {
    m_dimension.clear();   // (back in our own world: its overworld)
    m_dimensionChanged = false;
    m_completeAsked.clear(); m_completeText.clear(); m_completeList.clear();
    m_completeHave = m_completeArrived = false;
    const bool wasJoined = m_state == State::Joined;
    eraseSecurePeer(m_peer);
    if (m_host) {
        enet_host_destroy(m_host);
        m_host = nullptr;
        m_peer = nullptr;
    }
    m_state = State::Idle;
    resetMods();   // (finish)
    m_serverIdentityPending = false;
    m_legacyPending = false;
    m_views.clear();
    m_entityViews.clear();
    m_entitySnaps.clear();
    if (!m_mode.empty() || m_isOp) { m_mode.clear(); m_isOp = false; m_modeChanged = true; }
    m_ended = true;
    if (!m_kickReason.empty()) m_endReason = m_kickReason;
    else m_endReason = wasJoined ? reason : "Could not connect to " + m_addressText +
                                            ". Is it running? If it's on another PC, that PC's firewall"
                                            " may be blocking the game (allow UDP port " +
                                            m_addressText.substr(m_addressText.rfind(':') + 1) + ").";
    std::cout << "[Client] " << m_endReason << std::endl;
}

void GameClient::update(const MoveState& local, float yaw, float pitch, float dt) {
    if (m_world && m_state == State::Joined) assembly::of(m_world).smooth(dt);   // assemblies ease to where the server says they are
    (void)yaw; (void)pitch;
    if (!m_host) return;
    m_local = local;

    ENetEvent ev;
    while (m_host && enet_host_service(m_host, &ev, 0) > 0) {
        switch (ev.type) {
        case ENET_EVENT_TYPE_CONNECT: {
            disableThrottle(m_peer);
            m_enetConnected = true;
            if (m_legacy) {                    // an older server, and the player agreed: plaintext
                legacyPeers().insert(m_peer);
                sendHello();
                break;
            }
            if (!ensureSodium()) {
                m_kickReason = "Secure networking could not be started";
                finish(m_kickReason);
                return;
            }
            SecurePeer session;
            if (crypto_kx_keypair(session.localPublic.data(), session.localSecret.data()) != 0) {
                m_kickReason = "Could not create an encryption session";
                finish(m_kickReason);
                return;
            }
            securePeers()[m_peer] = std::move(session);
            Writer w(C_KEY_HELLO);
            w.u32(net::kProtocolVersion);
            w.bytes(std::vector<uint8_t>(securePeers()[m_peer].localPublic.begin(),
                                         securePeers()[m_peer].localPublic.end()));
            sendRawTo(m_peer, w);
            m_keyHelloAt = nowSeconds();
            break;
        }
        case ENET_EVENT_TYPE_RECEIVE: {
            if (m_legacy) {
                handlePacket(ev.packet->data, ev.packet->dataLength);
                enet_packet_destroy(ev.packet);
                break;
            }
            std::string handshakeError;
            if (handleClientHandshake(m_peer, ev.packet->data, ev.packet->dataLength,
                                      m_knownServerKey, m_serverKeyHex,
                                      m_serverFingerprint, m_serverIdentityChanged, handshakeError)) {
                enet_packet_destroy(ev.packet);
                m_gotKeyHello = true;
                if (!handshakeError.empty()) {
                    m_kickReason = handshakeError;
                    finish(handshakeError);
                    return;
                }
                m_serverIdentityPending = m_knownServerKey.empty();
                if (!m_serverIdentityPending) sendHello();
                break;
            }
            std::vector<uint8_t> plain;
            const auto secure = securePeers().find(m_peer);
            if (secure == securePeers().end() ||
                !decryptPacket(secure->second, ev.packet->data, ev.packet->dataLength, plain)) {
                enet_packet_destroy(ev.packet);
                m_kickReason = "The server sent an unauthenticated or invalid multiplayer packet";
                finish(m_kickReason);
                return;
            }
            handlePacket(plain.data(), plain.size());
            sodium_memzero(plain.data(), plain.size());
            enet_packet_destroy(ev.packet);
            break;
        }
        case ENET_EVENT_TYPE_DISCONNECT:
            if (m_state == State::Connecting && !m_legacy && m_enetConnected && !m_gotKeyHello) {
                // dropped before the encrypted handshake got an answer: probably an older server without encryption
                eraseSecurePeer(m_peer);
                m_peer = nullptr;
                if (m_legacyAllowed) { reconnectLegacy(); return; }
                if (product::kBuild) { finish(std::string("That server is not running ") + product::kTitle); return; }
                m_legacyPending = true;
                break;
            }
            finish("Lost connection to the server");
            return;
        default:
            break;
        }
    }
    if (!m_host) return;

    if (m_state == State::Connecting && !m_legacy && !m_legacyPending && m_enetConnected && !m_gotKeyHello &&
        nowSeconds() - m_keyHelloAt > 3.0) {
        // the server heard us (ENet connected) but never answered the encrypted handshake: an older server
        if (m_legacyAllowed) { reconnectLegacy(); return; }
        if (m_peer) { eraseSecurePeer(m_peer); enet_peer_reset(m_peer); m_peer = nullptr; }
        if (product::kBuild) { finish(std::string("That server is not running ") + product::kTitle); return; }
        m_legacyPending = true;
    }
    if (m_state == State::Connecting && !m_serverIdentityPending && !m_legacyPending &&
        nowSeconds() - m_connectStarted > kConnectTimeoutSec) {
        finish("Timed out");
        return;
    }

    if (m_state == State::Joined) {
        sendEdits();
        m_posTimer += dt;
        if (m_posTimer >= kPositionInterval) {
            m_posTimer = std::fmod(m_posTimer, kPositionInterval);
            sendInputs();
        }
        // Other players: 100 ms behind the server's clock
        // Draw other players far enough in the past to cover how unevenly their updates arrive
        // (100 ms on a good network, more on jittery Wi-Fi), easing between values.
        // m_jitter = how stale a player's newest known position gets before the next one
        // arrives (their Wi-Fi, the server and ours all add to it). It jumps up at once and
        // settles down over several seconds, so a bad patch of Wi-Fi stays covered.
        if (m_clockSynced) {
            const double serverNow = net::clockSeconds() + m_clockOffset;
            double stalest = 0.0;
            for (const auto& [id, v] : m_views) {
                if (!v.snapshots.empty()) stalest = std::max(stalest, serverNow - v.snapshots.back().time);
            }
            stalest = std::min(stalest, 1.0);   // someone standing still / gone isn't Wi-Fi
            if (stalest > m_jitter) m_jitter = stalest;
            else m_jitter -= (m_jitter - stalest) * std::min(1.0, static_cast<double>(dt) * 0.3);
        }
        {
            const double target = std::clamp(m_jitter + 0.04, kInterpDelay, kMaxInterpDelay);
            // Change it gradually: a jump would make other players stop (delay going up) or
            // skip ahead (going down). This way they play at 75%..110% speed for a moment.
            const double step = static_cast<double>(dt);
            m_interpDelay += std::clamp(target - m_interpDelay, -step * 0.10, step * 0.25);
        }
        if (m_clockSynced) interpolatePlayers(m_views, net::clockSeconds() + m_clockOffset - m_interpDelay);
        if (m_clockSynced) interpolateEntities(net::clockSeconds() + m_clockOffset - m_interpDelay);
    }
    if (m_host) enet_host_flush(m_host);
}

void GameClient::failMods(const std::string& why) {
    finish("The server's mods could not be used: " + why);
}

void GameClient::requestMods(const std::vector<std::pair<uint16_t, uint32_t>>& wanted) {
    if (m_modPhase != ModPhase::Offered || !m_peer) return;
    m_modWanted.clear();
    m_modPartial.clear();
    m_modBytesNeeded = m_modBytesGot = 0;
    Writer w(C_MODS_NEED);
    w.u32(static_cast<uint32_t>(wanted.size()));
    for (const auto& [mi, fi] : wanted) {
        if (mi >= m_modOffer.mods.size() || fi >= m_modOffer.mods[mi].files.size()) continue;
        m_modWanted.insert((static_cast<uint64_t>(mi) << 32) | fi);
        m_modBytesNeeded += m_modOffer.mods[mi].files[fi].size;
        w.u16(mi); w.u32(fi);
    }
    sendTo(m_peer, w);
    m_modPhase = ModPhase::Downloading;
}

void GameClient::modsReady() {
    if (m_modPhase != ModPhase::Downloaded || !m_peer) return;
    Writer w(C_MODS_READY);
    sendTo(m_peer, w);
    m_modPhase = ModPhase::Done;
}

void GameClient::sendHello() {
    if (!m_peer) return;
    Writer w(C_HELLO);
    w.u32(net::kProtocolVersion);
    w.str(m_name);
    w.str(m_game);
    w.u8(static_cast<uint8_t>(m_viewDistance));
    w.u8(m_password.empty() ? 0 : 1);
    w.str(BLOCKSMITH_VERSION);
    w.u32(m_legacy ? 1u : net::kMinProtocolVersion);   // (an older server: the player agreed to its older protocol)
    w.u8(m_wantsThin ? 7 : 3);     // bit 0: the server's mods (ModSync.h), bit 1: its game too, bit 2: only its definitions and files
    w.str(chatPublicKeyHex);                       // (signed chat: servers before it ignore the end of the packet)
    sendTo(m_peer, w);
}

void GameClient::reconnectLegacy() {
    const ConnectArgs a = m_last;
    if (!a.world) { m_kickReason = "Lost connection to the server"; finish(m_kickReason); return; }
    std::string error;
    m_legacyNext = true;
    if (!connect(*a.world, a.address, a.name, a.game, a.view, error, a.passwordToken, a.knownServerId, a.knownServerKey)) {
        m_kickReason = error;
        finish(error);
    }
}

bool GameClient::acceptLegacy() {
    if (!m_legacyPending) return false;
    m_legacyAllowed = true;
    reconnectLegacy();
    return true;
}

bool GameClient::acceptServerIdentity() {
    if (!m_serverIdentityPending || !m_peer || m_serverKeyHex.empty()) return false;
    const auto secure = securePeers().find(m_peer);
    if (secure == securePeers().end() || secure->second.serverRole) return false;
    secure->second.established = true;
    m_serverIdentityPending = false;
    sendHello();
    return true;
}

void GameClient::sendEdits() {
    const auto changes = m_world->takeBlockChanges();
    if (changes.empty()) return;
    for (size_t start = 0; start < changes.size(); start += 4096) {
        const size_t end = std::min(changes.size(), start + 4096);
        Writer w(C_BLOCKS);
        w.u16(static_cast<uint16_t>(end - start));
        for (size_t i = start; i < end; ++i) {
            const auto& ch = changes[i];
            w.i32(ch.pos.x); w.i32(ch.pos.y); w.i32(ch.pos.z);
            w.str(blockName(ch.id));
            w.u8(ch.meta);
        }
        sendTo(m_peer, w);
    }
}

void GameClient::handlePacket(const uint8_t* data, size_t size) {
    if (size == 0) return;
    Reader r(data, size);

    switch (data[0]) {
    case S_WELCOME: {
        Welcome wel;
        wel.playerId = r.u16();
        wel.seed = r.u32();
        wel.spawn = r.vec3f();
        wel.hostName = r.str();
        if (!r.ok) return;
        if (!m_legacy) m_serverProtocol = (r.p + 4 <= r.n) ? r.u32() : 11;   // (a server before 12 does not say: 8-bit region palettes)
        if (r.p + 4 <= r.n) wel.seed |= static_cast<uint64_t>(r.u32()) << 32;
        m_previewsChat = false; m_chatSalt.clear(); m_chatSeq = 0; m_previewOf.clear(); m_previewText.clear();
        if (r.p < r.n) {
            const uint8_t flags = r.u8();
            const std::string salt = r.str();
            if (r.ok) { m_previewsChat = (flags & 1) != 0; m_chatSalt = salt; }
            r.ok = true;
        }
        // Fresh world that only holds what the server sends
        m_world->reset();
        m_world->setSaveDirectory("");
        m_world->setSeed(wel.seed);
        m_world->setRemote(true);
        m_welcome = wel;
        m_haveWelcome = true;
        m_pending.clear();
        m_nextSeq = 1;
        m_lastAck = 0;
        m_haveCorrection = false;
        m_corrections = 0;
        m_clockSynced = false;
        m_dimension.clear();
        m_dimType = DimensionType();
        m_dimType.name = dims::kOverworld;
        m_world->setDimension(std::string());
        m_state = State::Joined;
        std::cout << "[Client] Joined " << m_addressText << std::endl;
        break;
    }
    case S_MODS_BEGIN: {
        if (m_state != State::Connecting || m_modPhase != ModPhase::None) return;     // (only before we are let in)
        if (product::kBuild) { finish("That server offers mods; this game takes none"); return; }
        const uint16_t mods = r.u16();
        const uint32_t files = r.u32();
        (void)r.u32();
        std::string digest;
        for (int i = 0; i < 32; ++i) digest.push_back(static_cast<char>(r.u8()));
        m_modGame = r.str();
        m_modGameTitle = r.str();
        if (r.ok && !modsync::validModId(m_modGame)) { failMods("the game has a bad name"); return; }
        if (m_modGameTitle.size() > 60) m_modGameTitle.resize(60);
        { const uint8_t t = r.u8(); m_modThin = t != 0; m_modMemOnly = t == 2; }
        if (!r.ok || mods == 0 || mods > modsync::kMaxMods || files > modsync::kMaxFiles) { failMods("the offer is not valid"); return; }
        m_modOffer = modsync::Manifest();
        m_modDigest = digest;
        m_modExpectMods = mods;
        m_modExpectFiles = files;
        m_modPhase = ModPhase::Receiving;
        break;
    }
    case S_MOD_INFO: {
        if (m_modPhase != ModPhase::Receiving) return;
        modsync::Mod mod;
        mod.id = r.str();
        { const uint8_t src = r.u8(); mod.source = src == 0 ? "game" : src == 2 ? "gamefiles" : src == 3 ? "clientmods" : src == 4 ? "defs" : "global"; }
        const uint32_t n = r.u32();
        if (!r.ok || n > modsync::kMaxFilesPerMod) { failMods("the offer is not valid"); return; }
        for (uint32_t i = 0; i < n; ++i) {
            modsync::File f;
            f.path = r.str();
            f.size = r.u32();
            for (int k = 0; k < 32; ++k) f.hash.push_back(static_cast<char>(r.u8()));
            if (!r.ok) { failMods("the offer is not valid"); return; }
            mod.files.push_back(std::move(f));
        }
        m_modOffer.mods.push_back(std::move(mod));
        if (m_modOffer.mods.size() > m_modExpectMods) { failMods("the offer is not valid"); return; }
        if (m_modOffer.mods.size() == m_modExpectMods) {
            std::string why;
            if (!modsync::validate(m_modOffer, why) || m_modOffer.fileCount() != m_modExpectFiles || m_modOffer.digest() != m_modDigest) {
                failMods(why.empty() ? "the offer is not valid" : why);
                return;
            }
            if (m_modThin) for (const auto& mm : m_modOffer.mods) {     // (a thin offer never carries scripts, except the host's own client mods)
                if (mm.source == "clientmods") continue;
                for (const auto& ff : mm.files) if (modsync::lowerExt(ff.path) == "lua") { failMods("the offer carries scripts"); return; }
            }
            m_modPhase = ModPhase::Offered;
        }
        break;
    }
    case S_MOD_DATA: {
        if (m_modPhase != ModPhase::Downloading) return;
        const uint16_t mi = r.u16();
        const uint32_t fi = r.u32();
        const uint32_t off = r.u32();
        const std::vector<uint8_t> chunk = r.rest();
        const uint64_t key = (static_cast<uint64_t>(mi) << 32) | fi;
        if (!r.ok || mi >= m_modOffer.mods.size() || fi >= m_modOffer.mods[mi].files.size() || !m_modWanted.count(key)) {
            failMods("the server sent a file nobody asked for"); return;
        }
        const modsync::Mod& mod = m_modOffer.mods[mi];
        const modsync::File& f = mod.files[fi];
        std::string& buf = m_modPartial[key];
        if (off != buf.size() || buf.size() + chunk.size() > f.size) { failMods("a file arrived out of order"); return; }
        buf.append(chunk.begin(), chunk.end());
        m_modBytesGot += chunk.size();
        if (buf.size() == f.size) {
            const std::string& root = m_modMirror[mod.source == "game" ? 0 : mod.source == "gamefiles" ? 2 : mod.source == "clientmods" ? 3 : mod.source == "defs" ? 2 : 1];
            if (root.empty() || !((m_modMemOnly && mod.source != "clientmods") ? modsync::storeMemory(std::filesystem::path(root), f, buf) : modsync::store(std::filesystem::path(root), f, buf))) { failMods("a file did not match what the server promised (" + f.path + ")"); return; }
            m_modPartial.erase(key);
            m_modWanted.erase(key);
        }
        break;
    }
    case S_MODS_DONE:
        if (m_modPhase != ModPhase::Downloading) return;
        if (!m_modWanted.empty()) { failMods("some files never arrived"); return; }
        m_modPhase = ModPhase::Downloaded;
        break;
    case S_DIMENSION: {
        if (m_world) { assembly::Set& asmSet = assembly::of(m_world); asmSet.clear(); asmSet.takeRemoved(); }   // (the server sends this dimension's again)
        // The server put us in another dimension (or this is where we were last time): a fresh
        // world for its chunks, with its rules (sunlight, sky...)
        if (m_state != State::Joined) return;
        std::string name = r.str();
        const glm::vec3 pos = r.vec3f();
        DimensionType t;
        t.name = name;
        const float fixed = r.f32();
        t.fixedTime = fixed < 0.0f ? -1.0 : static_cast<double>(std::min(fixed, 1.0f));
        const uint8_t flags = r.u8();
        t.hasSkylight = flags & 1; t.hasCeiling = flags & 2; t.ultrawarm = flags & 4;
        t.natural = flags & 8; t.bedWorks = flags & 16; t.respawnAnchorWorks = flags & 32;
        t.coordinateScale = std::clamp(static_cast<double>(r.f32()), 0.00001, 30000000.0);
        t.ambientLight = std::clamp(r.f32(), 0.0f, 1.0f);
        t.logicalHeight = std::clamp<int>(r.u16(), 1, 256);
        t.effects = r.str();
        t.fogColor = glm::clamp(r.vec3f(), glm::vec3(0.0f), glm::vec3(1.0f));
        t.skyColor = glm::clamp(r.vec3f(), glm::vec3(0.0f), glm::vec3(1.0f));
        {
            const uint8_t sky = r.u8();
            t.showSky = sky & 1; t.showSun = sky & 2; t.showMoon = sky & 4; t.showClouds = sky & 8; t.showWeather = sky & 16;
            t.gravity = std::clamp(r.f32(), -4.0f, 10.0f);
        }
        if (!r.ok || !dims::validName(name)) return;
        if (t.effects != "nether" && t.effects != "end") t.effects = "overworld";
        t.caves = false;
        if (name == dims::kOverworld) name.clear();
        // (the server's rules for it win: our mods may not know this dimension)
        if (!name.empty()) dims::Registry::get().add(t);
        const uint64_t seed = m_world->seed();
        m_world->reset();
        m_world->setSaveDirectory("");
        m_world->setSeed(seed);
        m_world->setDimension(name);
        m_world->setRemote(true);
        m_dimension = name;
        m_dimType = name.empty() ? DimensionType() : t;
        if (name.empty()) m_dimType.name = dims::kOverworld;
        m_dimensionPos = pos;
        m_dimensionChanged = true;
        m_pending.clear();
        m_haveCorrection = false;
        m_local.position = pos;
        m_local.velocity = glm::vec3(0.0f);
        m_entityViews.clear();
        m_entitySnaps.clear();
        for (auto& [id, v] : m_views) {   // other players: shown again once they're in ours
            if (v.dimension != m_dimension) { v.snapshots.clear(); v.hasPosition = false; }
        }
        std::cout << "[Client] Now in " << (name.empty() ? std::string(dims::kOverworld) : name) << std::endl;
        break;
    }
    case S_MOVE_START: {
        if (m_state != State::Joined) return;
        const uint32_t moveId = r.u32();
        const glm::ivec3 from = r.ivec3();
        const glm::ivec3 offset = r.ivec3();
        const float seconds = r.f32();
        const glm::ivec3 size = r.ivec3();
        if (!r.ok || !Region::validSize(size) ||
            static_cast<size_t>(size.x) * static_cast<size_t>(size.y) * static_cast<size_t>(size.z) > World::kMaxMoveCells) break;
        const uint16_t n = r.u16();
        std::vector<BlockId> pal;

        for (uint16_t i = 0; i < n && r.ok; ++i) {
            BlockId id = 0;

            const std::string name = r.str();
            if (!blockIdFromName(name, id)) id = 0;     // (a block this game lacks: not drawn)
            pal.push_back(id);
        }
        Region region;
        region.resize(size);
        const uint32_t runs = r.u32();
        size_t at = 0;
        for (uint32_t i = 0; i < runs && r.ok; ++i) {
            const uint16_t p = m_serverProtocol >= 12 ? r.u16() : r.u8();     // (protocol 12: 16-bit palette indices)
            const uint8_t meta = r.u8();
            const uint32_t count = r.u32();
            if (!r.ok || p >= pal.size() || count > region.cells() - at) { r.ok = false; break; }
            for (uint32_t k = 0; k < count; ++k, ++at) { region.ids[at] = pal[p]; region.metas[at] = pal[p] ? meta : 0; }
        }
        if (!r.ok || at != region.cells()) break;
        m_world->addMoveVisual(moveId, from, offset, seconds, std::move(region));
        break;
    }
    case S_MOVE_END: {
        if (m_state != State::Joined) return;
        const uint32_t moveId = r.u32();
        if (r.ok) m_world->endMoveVisual(moveId);
        break;
    }
    case S_ASM_CREATE: {
        if (m_state != State::Joined || !m_world) return;
        const uint32_t id = r.u32(), revision = r.u32();
        const glm::vec3 pos = r.vec3f(), vel = r.vec3f();
        const int32_t turns = r.i32();
        const std::string tag = r.str();
        const glm::ivec3 size = r.ivec3();
        if (!r.ok || !Region::validSize(size) || static_cast<size_t>(size.x) * size.y * size.z > assembly::kMaxCells) break;
        const uint16_t n = r.u16();
        std::vector<BlockId> pal;
        for (uint16_t i = 0; i < n && r.ok; ++i) {
            BlockId bid = 0;
            if (!blockIdFromName(r.str(), bid)) bid = 0;
            pal.push_back(bid);
        }
        Region region;
        region.resize(size);
        const uint32_t runs = r.u32();
        size_t at = 0;
        for (uint32_t i = 0; i < runs && r.ok; ++i) {
            const uint16_t p = r.u16();
            const uint8_t meta = r.u8();
            const uint32_t count = r.u32();
            if (!r.ok || p >= pal.size() || count > region.cells() - at) { r.ok = false; break; }
            for (uint32_t k = 0; k < count; ++k, ++at) { region.ids[at] = pal[p]; region.metas[at] = pal[p] ? meta : 0; }
        }
        const uint8_t asmFlags = r.u8();
        const float asmPitch = r.f32(), asmRoll = r.f32();
        float asmTurn[assembly::kTurnFloats] = { 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0 };   // free rotation (v60); a server without it sends none
        if (r.ok && r.p + 4 * assembly::kTurnFloats <= r.n) for (int ti = 0; ti < assembly::kTurnFloats; ++ti) asmTurn[ti] = r.f32();
        if (!r.ok || at != region.cells()) break;
        assembly::Set& set = assembly::of(m_world);
        set.remote = true;
        if (assembly::Body* old = set.get(id)) {
            old->region = std::move(region);
            old->revision = revision;
            old->tag = tag;
            old->rebuild();
        } else {
            std::string why;
            if (assembly::Body* b = set.create(std::move(region), pos, why, id)) { b->revision = revision; b->turns = turns; b->tag = tag; }
        }
        if (assembly::Body* b = set.get(id)) { b->target = pos; b->vel = vel; b->rules.solid = (asmFlags & 1) != 0; b->rules.carries = (asmFlags & 2) != 0; b->rules.collides = (asmFlags & 4) != 0; b->rules.pushes = (asmFlags & 8) != 0; b->pitch = b->tPitch = asmPitch; b->roll = b->tRoll = asmRoll; assembly::turnFromWire(*b, asmTurn, true); }
        set.takeCreated(); set.takeChanged(); set.takeRemoved(); set.takePosed(); set.takeSnaps();
        break;
    }
    case S_ASM_POSE: {
        if (m_state != State::Joined || !m_world) return;
        const uint32_t id = r.u32();
        const glm::vec3 pos = r.vec3f(), vel = r.vec3f();
        const bool snap = r.u8() != 0;
        const float poseP = r.f32(), poseR = r.f32();
        float poseTurn[assembly::kTurnFloats] = { 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0 };   // free rotation (v60)
        const bool poseHasTurn = r.ok && r.p + 4 * assembly::kTurnFloats <= r.n;
        if (poseHasTurn) for (int ti = 0; ti < assembly::kTurnFloats; ++ti) poseTurn[ti] = r.f32();
        if (!r.ok || !std::isfinite(pos.x + pos.y + pos.z + vel.x + vel.y + vel.z)) break;
        if (assembly::Body* b = assembly::of(m_world).get(id)) {
            b->target = pos;
            b->vel = vel;
            b->tPitch = poseP; b->tRoll = poseR;
            if (poseHasTurn) assembly::turnFromWire(*b, poseTurn, snap);
            if (snap) { b->pos = pos; b->pitch = poseP; b->roll = poseR; }
        }
        break;
    }
    case S_ASM_REMOVE: {
        if (m_state != State::Joined || !m_world) return;
        const uint32_t id = r.u32();
        if (r.ok) { assembly::Set& set = assembly::of(m_world); set.remove(id); set.takeRemoved(); }
        break;
    }
    case S_BLOCK_TEXT: {
        if (m_state != State::Joined) return;
        const glm::ivec3 pos = r.ivec3();
        const bool has = r.u8() != 0;
        BlockText t;
        if (has && !readText(r, t)) return;
        if (!r.ok) return;
        m_world->applyNetworkText(pos, has ? &t : nullptr);
        m_textArrived = true;
        break;
    }
    case S_PLAYER_DIM: {
        const uint16_t id = r.u16();
        std::string dim = r.str();
        if (!r.ok) return;
        if (dim == dims::kOverworld) dim.clear();
        auto& v = m_views[id];
        v.dimension = dim;
        if (dim != m_dimension) { v.snapshots.clear(); v.hasPosition = false; }
        break;
    }
    case S_CHALLENGE: {
        // Prove we know the password without sending anything replayable (Auth.h)
        const std::string serverId = r.str();
        const std::string nonce = r.str();
        const bool accountExists = r.u8() != 0;
        if (!r.ok || serverId.empty() || nonce.empty() || serverId.size() > 128 || nonce.size() > 128) {
            m_kickReason = "The server sent a bad login challenge";   // (shown as is, not "could not connect")
            finish(m_kickReason);
            break;
        }
        m_serverId = serverId;
        Writer w(C_AUTH);
        if (m_password.empty()) {
            w.str(""); w.str("");                          // no password: nothing to prove
        } else {
            if (!m_knownServerId.empty() && serverId != m_knownServerId) {
                // A different server answering at this address: don't hand it a response
                m_kickReason = "This server's identity changed since you last joined, so your password was not "
                               "used. If its owner reinstalled it, remove the line 'server_id." + m_addressText +
                               "' from settings.txt and join again.";
                finish(m_kickReason);
                break;
            }
            // The slow part (PBKDF2): once per (token, name), then remembered
            static std::string cachedFor, cachedKey;
            const std::string cacheId = m_password + "\n" + auth::toLower(m_name);
            if (cachedFor != cacheId) { cachedKey = auth::playerKey(m_password, m_name); cachedFor = cacheId; }
            const std::string serverKey = auth::serverKey(cachedKey, serverId);
            w.str(auth::response(serverKey, serverId, nonce, m_name));
            w.str(accountExists ? std::string() : serverKey);   // only to create the account
        }
        sendTo(m_peer, w);
        break;
    }
    case S_KICK:
        // The server is dropping us anyway - leave now with its reason
        m_kickReason = r.str();
        if (m_kickReason.empty()) m_kickReason = "Disconnected by the server";
        finish(m_kickReason);
        break;
    case S_CHUNK: {
        if (m_state != State::Joined) return;
        const int cx = r.i32(), cz = r.i32();
        if (!r.ok) return;
        auto chunk = std::make_shared<ChunkData>();
        if (World::decodeChunk(r.rest(), *chunk)) m_world->insertChunk(cx, cz, std::move(chunk));
        break;
    }
    case S_UNLOAD: {
        const int cx = r.i32(), cz = r.i32();
        if (r.ok && m_state == State::Joined) m_world->removeChunk(cx, cz);
        break;
    }
    case S_MODE: {
        Reader r(data, size);
        const std::string mode = r.str();
        const uint8_t op = r.u8();
        if (!r.ok) break;
        m_mode = mode;
        m_isOp = op != 0;
        m_modeChanged = true;
        break;
    }
    case S_FALLING: {
        if (m_state != State::Joined) return;
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const glm::ivec3 pos = r.ivec3();
            const std::string name = r.str();
            const uint8_t meta = r.u8();
            if (!r.ok) break;
            BlockId id = 0;

            if (blockIdFromName(name, id) && id != 0) m_world->addFallingVisual(pos, id, meta);
        }
        break;
    }
    case S_COMPLETE: {
        const std::string text = r.str();
        const uint16_t count = r.u16();
        std::vector<std::string> list;
        for (uint16_t i = 0; i < count && r.ok; ++i) list.push_back(r.str());
        if (!r.ok) break;
        m_completeText = text;
        m_completeList = std::move(list);
        m_completeHave = m_completeArrived = true;
        break;
    }
    case S_MOD_MSG: {
        if (m_state != State::Joined) return;
        ModMessage m;
        m.channel = r.str();
        m.data = r.str();
        // (kept for the game's mods to read this frame; a flood beyond 1024 waiting is dropped)
        if (r.ok && net::validModChannel(m.channel) && m_modMessages.size() < 1024) m_modMessages.push_back(std::move(m));
        break;
    }
    case S_VOICE: {
        if (m_state != State::Joined) return;
        VoicePacket p;
        p.speaker = r.u16(); p.codec = r.u8(); p.seq = r.u16(); p.gain = r.u8(); p.flags = r.u8();
        p.data = r.rest();
        if (r.ok && !p.data.empty() && p.data.size() <= 1100 && m_voice.size() < 256) m_voice.push_back(std::move(p));
        break;
    }
    case S_VOICE_STATE: {
        if (m_state != State::Joined) return;
        VoiceStateMsg s;
        s.id = r.u16(); s.flags = r.u8();
        if (r.ok && m_voiceStates.size() < 256) m_voiceStates.push_back(s);
        break;
    }
    case S_ACTION: {
        if (m_state != State::Joined) return;
        Action a;
        a.action = r.str(); a.a = r.str(); a.b = r.str();
        if (r.ok && !a.action.empty() && m_actions.size() < 256) m_actions.push_back(std::move(a));
        break;
    }
    case S_TIME: {
        const uint32_t whole = r.u32();
        const float frac = r.f32();
        const float secondsPerDay = r.f32();
        const float speed = r.f32();
        if (!r.ok) break;
        m_dayTime.total = static_cast<double>(whole) + std::clamp(static_cast<double>(frac), 0.0, 0.999999);
        m_dayTime.secondsPerDay = std::clamp(static_cast<double>(secondsPerDay), 0.0, 1.0e7);
        m_dayTime.speed = std::clamp(static_cast<double>(speed), 0.0, 1000.0);
        m_dayTimeNew = true;
        break;
    }
    case S_SHARED: {
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            std::string key = r.str();
            std::string value = r.str();
            if (!r.ok) break;
            m_shared[key] = value;
            m_sharedChanges.push_back(key);
        }
        break;
    }
    case S_BLOCKS: {
        if (m_state != State::Joined) return;
        const uint16_t count = r.u16();
        // A big change at once (a mod filling or copying a box, a build moving) isn't someone
        // breaking blocks: no dust and sounds for each one. Nor for blocks a move takes or places.
        const bool effects = count <= 32;
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const glm::ivec3 pos = r.ivec3();
            const std::string name = r.str();
            const uint8_t meta = r.u8();
            if (!r.ok) break;
            BlockId id = 0;

            if (!blockIdFromName(name, id)) id = 0;   // block we don't have -> air
            const BlockId oldId = m_world->getBlockAt(pos);

            m_world->applyNetworkBlock(pos, id, meta);
            if (effects && onBlockChanged && oldId != id && !m_world->isInMove(pos)) onBlockChanged(pos, oldId, id);
        }
        break;
    }
    case S_ADD: {
        const uint16_t id = r.u16();
        const std::string name = r.str();
        if (!r.ok) return;
        auto& v = m_views[id];
        v.name = name;
        v.color = colorForName(name);
        break;
    }
    case S_REMOVE: {
        const uint16_t id = r.u16();
        if (r.ok) m_views.erase(id);
        break;
    }
    case S_SKIN: {
        const uint16_t id = r.u16();
        const uint16_t n = r.u16();
        if (!r.ok || n == 0 || n > net::kMaxSkinBytes || r.p + n > r.n) return;
        std::string png(reinterpret_cast<const char*>(r.d + r.p), n);
        if (!net::validSkinPng(png)) return;
        const auto it = m_views.find(id);
        if (it == m_views.end()) return;                           // (not here: S_ADD comes first)
        it->second.skin = std::move(png);
        ++it->second.skinVersion;
        break;
    }
    case S_EQUIP: {
        const uint16_t id = r.u16();
        std::map<std::string, std::string> eq;
        if (!r.ok || !readEquip(r, eq)) return;
        const auto it = m_views.find(id);
        if (it == m_views.end()) return;
        if (it->second.equip == eq) return;
        it->second.equip = std::move(eq);
        ++it->second.equipVersion;
        break;
    }
    case S_PLAYERS: {
        const float serverTime = r.f32();
        const uint16_t count = r.u16();
        if (!r.ok) return;
        syncClock(serverTime);

        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const uint16_t id = r.u16();
            const float time = r.f32();
            const glm::vec3 p = r.vec3f();
            const float yaw = r.f32();
            const float pitch = r.f32();
            const float size = m_serverProtocol >= 22 ? r.f32() : 1.0f;
            if (!r.ok) break;
            auto it = m_views.find(id);
            if (it != m_views.end()) { it->second.size = std::clamp(size, 0.1f, 4.0f); pushSnapshot(it->second, time, p, yaw, pitch); }
        }
        break;
    }
    case S_ENTITY_INFO: {
        const float serverTime = r.f32();
        if (r.ok) syncClock(serverTime);
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            EntityView v;
            v.id = r.u32();
            v.type = r.str();
            v.pos = r.vec3f();
            v.yaw = r.f32();
            v.anim = r.str();
            v.animSpeed = r.f32();
            v.animLoop = r.u8() != 0;
            v.nametag = r.str();
            v.item = r.str();
            v.itemCount = r.u16();
            v.hurtCount = r.u8();
            v.width = r.f32();
            v.height = r.f32();
            v.health = r.f32();
            v.maxHealth = r.f32();
            v.scale = r.f32(); v.pitch = r.f32(); v.roll = r.f32();
            for (uint8_t b = 0, bones = r.u8(); b < bones && r.ok; ++b) {
                BoneTurn t;
                t.bone = r.str();
                t.degrees = r.vec3f();
                if (b < 64) v.bones.push_back(std::move(t));
            }
            v.model = r.str(); v.texture = r.str();
            for (uint8_t w = 0, worn = r.u8(); w < worn && r.ok; ++w) {
                const std::string slot = r.str(), picture = r.str();
                if (w < 8 && slot.size() <= 28 && picture.size() <= 96 && picture.find("..") == std::string::npos) v.worn[slot] = picture;
            }
            v.held = r.str();
            if (const size_t cut = v.held.find('\n'); cut != std::string::npos) { v.offhand = v.held.substr(cut + 1); v.held.resize(cut); }
            v.tint = r.u32();
            v.glowing = m_serverProtocol >= 20 && r.u8() != 0;
            if (!r.ok) break;
            auto& snaps = m_entitySnaps[v.id];
            auto it = m_entityViews.find(v.id);
            if (it == m_entityViews.end()) {
                snaps.clear();
                m_entityViews[v.id] = v;
            } else {
                // keep the smoothed position; everything else is new
                const glm::vec3 shownPos = it->second.pos;
                const float shownYaw = it->second.yaw;
                it->second = v;
                it->second.pos = shownPos;
                it->second.yaw = shownYaw;
            }
            if (snaps.empty() || serverTime > snaps.back().time) snaps.push_back({serverTime, v.pos, v.yaw});
            while (snaps.size() > 64) snaps.pop_front();
        }
        break;
    }
    case S_ENTITIES: {
        const float serverTime = r.f32();
        if (r.ok) syncClock(serverTime);
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const uint32_t id = r.u32();
            const glm::vec3 p = r.vec3f();
            const float yaw = r.f32();
            if (!r.ok) break;
            if (!m_entityViews.count(id)) continue;          // its info hasn't arrived yet
            auto& snaps = m_entitySnaps[id];
            if (!snaps.empty() && serverTime <= snaps.back().time) continue;
            snaps.push_back({serverTime, p, yaw});
            while (snaps.size() > 64) snaps.pop_front();
        }
        break;
    }
    case S_ENTITY_GONE: {
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const uint32_t id = r.u32();
            if (!r.ok) break;
            m_entityViews.erase(id);
            m_entitySnaps.erase(id);
        }
        break;
    }
    case S_ACK: {
        const uint32_t seq = r.u32();
        MoveState server;
        server.position = r.vec3f();
        server.velocity = r.vec3f();
        server.grounded = r.u8() != 0;
        server.shove.x = r.f32(); server.shove.y = r.f32();
        server.phys.speed = r.f32(); server.phys.jump = r.f32(); server.phys.gravity = r.f32(); server.phys.swim = r.f32();
        if (m_serverProtocol >= 20) { server.phys.lift = r.f32(); server.phys.glide = r.u8() != 0; }
        if (m_serverProtocol >= 21) server.phys.maxFall = r.f32();   // (an older server has neither)
        if (m_serverProtocol >= 22) { server.phys.size = r.f32(); server.phys.step = r.f32(); }
        if (r.ok) g_LocalPhysics = server.phys;
        if (r.ok && m_state == State::Joined) reconcile(seq, server);
        break;
    }
    case S_PINGS: {
        const uint16_t count = r.u16();
        for (uint16_t i = 0; i < count && r.ok; ++i) {
            const uint16_t id = r.u16();
            const uint16_t ping = r.u16();
            if (!r.ok) break;
            auto it = m_views.find(id);
            if (it != m_views.end()) it->second.ping = ping;
        }
        break;
    }
    case S_CHAT: {
        net::ChatLine line;
        line.text = r.str();
        line.color = r.vec3f();
        if (!r.ok) break;
        if (r.p < r.n && r.u8() == 1) {                    // a player's signed line: check it ourselves
            const std::string name = r.str(), said = r.str(), key = r.str(), salt = r.str();
            const uint32_t seq = r.u32();
            const std::string signature = r.str();
            if (!r.ok || !chatSignatureGood(key, chatSigned(salt, name, seq, said), signature)) line.text = "[Not Secure] " + line.text;
            else if (line.text != "<" + name + "> " + GameServer::cleanChatText(said)) line.text += " [Modified]";
        }
        m_chat.push_back(line);
        break;
    }
    case S_CHAT_PREVIEW: {
        const std::string of = r.str(), look = r.str();
        if (r.ok) { m_previewOf = of; m_previewText = look; }
        break;
    }
    default:
        break;
    }
}

void GameClient::recordInput(const MoveInput& input, float dt) {
    if (m_state != State::Joined) return;
    dt = std::min(dt, kMaxMoveStep);
    if (dt <= 0.0f) return;
    m_pending.push_back({m_nextSeq++, input, dt});
    while (m_pending.size() > 2000) m_pending.pop_front();   // server unreachable for a long time
}

// Sends every input the server hasn't confirmed yet (up to a limit). Resending them each
// time means a lost packet costs nothing - the next one carries the same inputs.
void GameClient::sendInputs() {
    if (m_pending.empty()) return;
    const size_t n = std::min(m_pending.size(), kMaxInputsPerPacket);
    Writer w(C_INPUTS);
    w.u32(m_pending.front().seq);
    w.u16(static_cast<uint16_t>(n));
    for (size_t i = 0; i < n; ++i) {
        const auto& p = m_pending[i];
        w.u8(p.input.keys);
        w.f32(p.input.yaw);
        w.f32(p.input.pitch);
        w.f32(p.dt);
    }
    sendTo(m_peer, w, false);
}

// The server says: "after your input #ackSeq you were at `server`". Start from there,
// replay the inputs it hasn't seen yet, and correct our player only if we ended up
// somewhere different (another player pushed a block in the way, lag, cheating...).
void GameClient::reconcile(uint32_t ackSeq, const MoveState& server) {
    if (ackSeq < m_lastAck) return;   // older than one we already used
    m_lastAck = ackSeq;
    while (!m_pending.empty() && m_pending.front().seq <= ackSeq) m_pending.pop_front();

    MoveState s = server;
    for (const auto& p : m_pending) stepMovement(s, p.input, p.dt, *m_world);

    const float posError = glm::distance(s.position, m_local.position);
    const float velError = glm::length(s.velocity - m_local.velocity);
    if (posError > 0.02f || velError > 0.5f) {
        m_correction = s;
        m_haveCorrection = true;
        m_local = s;
        ++m_corrections;
    }
}

bool GameClient::takeCorrection(MoveState& out) {
    if (!m_haveCorrection) return false;
    m_haveCorrection = false;
    out = m_correction;
    return true;
}

bool GameClient::takeWelcome(Welcome& out) {
    if (!m_haveWelcome) return false;
    m_haveWelcome = false;
    out = m_welcome;
    return true;
}

bool GameClient::takeDisconnect(std::string& reason) {
    if (!m_ended) return false;
    m_ended = false;
    reason = m_endReason;
    return true;
}

void GameClient::sendCommand(const std::string& command) {
    if (m_state != State::Joined || command.empty()) return;
    Writer w(C_COMMAND);
    w.str(command);
    sendTo(m_peer, w);
}

void GameClient::requestCompletion(const std::string& text) {
    if (m_state != State::Joined || text == m_completeAsked) return;
    m_completeAsked = text;
    Writer w(C_COMPLETE);
    w.str(text);
    sendTo(m_peer, w);
}

// Estimate the server's clock. A packet can't arrive before it was sent, so the largest
// (server time - our time) seen is the best estimate; drift down slowly.
void GameClient::syncClock(float serverTime) {
    const double sample = serverTime - net::clockSeconds();
    if (!m_clockSynced || sample > m_clockOffset) m_clockOffset = sample;
    else m_clockOffset += (sample - m_clockOffset) * 0.01;
    m_clockSynced = true;
}

// A player hit another player (or the host did): both must be online in the same dimension, the victim within reach, and
// the attacker not faster than pvpMinInterval. Then the game decides (onPlayerHit -> on_player_hit in Lua).
bool GameServer::playerHit(const std::string& attacker, const glm::vec3& aPos, const std::string& aDim, double& last,
                           const std::string& victim, const std::string& item) {
    if (!onPlayerHit || victim.empty() || victim == attacker || victim.size() > 64 || item.size() > 64) return false;
    glm::vec3 vPos(0.0f);
    std::string vDim;
    bool found = false;
    if (m_hasHost && victim == m_hostName) { vPos = m_hostPos; vDim = m_hostDimension; found = true; }
    else for (const auto& [id, other] : m_clients) {
        if (other.joined && other.name == victim) { vPos = other.position; vDim = other.dimension; found = true; break; }
    }
    if (!found || vDim != aDim) return false;
    const glm::vec3 eye = aPos + glm::vec3(0.0f, 1.62f, 0.0f);
    if (glm::distance(eye, vPos + glm::vec3(0.0f, 0.9f, 0.0f)) > pvpReach + 1.5f) return false;   // too far (or cheating)
    const double now = net::clockSeconds();
    if (now - last < pvpMinInterval) return false;
    last = now;
    { dims::InDimension here(aDim); onPlayerHit(attacker, victim, item, aPos, vPos, aDim); }
    return true;
}

bool GameServer::hostHitPlayer(const std::string& victim, const std::string& item) {
    if (!m_hasHost) return false;
    return playerHit(m_hostName, m_hostPos, m_hostDimension, m_hostPvpLast, victim, item);
}

void GameClient::sendPlayerHit(const std::string& victim, const std::string& item) {
    if (m_state != State::Joined) return;
    Writer w(C_PLAYER_HIT);
    w.str(victim);
    w.str(item);
    w.u8(static_cast<uint8_t>(attackcharge::current * 255.0f));
    sendTo(m_peer, w);
}

void GameClient::sendEntityAct(uint32_t id, int kind, const std::string& item) {
    if (m_state != State::Joined) return;
    Writer w(C_ENTITY_ACT);
    w.u32(id);
    w.u8(static_cast<uint8_t>(kind));
    w.str(item);
    w.u8(static_cast<uint8_t>(attackcharge::current * 255.0f));
    sendTo(m_peer, w);
}

bool GameClient::sendBlockText(const glm::ivec3& pos, int side, const std::vector<std::string>& lines) {
    if (m_state != State::Joined || side < 0 || side > 1) return false;
    Writer w(C_BLOCK_TEXT);
    w.i32(pos.x); w.i32(pos.y); w.i32(pos.z);
    w.u8(static_cast<uint8_t>(side));
    const size_t n = std::min(lines.size(), BlockText::kMaxLines);
    w.u8(static_cast<uint8_t>(n));
    for (size_t i = 0; i < n; ++i) w.str(lines[i].substr(0, BlockText::kMaxLineBytes));
    sendTo(m_peer, w);
    return true;
}

bool GameClient::sendModMessage(const std::string& channel, const std::string& text) {
    if (m_state != State::Joined || !net::validModChannel(channel) || text.size() > net::kMaxModMessageFromPlayer) return false;
    Writer w(C_MOD_MSG);
    w.str(channel);
    w.str(text);
    sendTo(m_peer, w);
    return true;
}

bool GameClient::sendVoice(uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* data, size_t size) {
    if (m_state != State::Joined || !data || size == 0 || size > 1100) return false;
    Writer w(C_VOICE);
    w.u8(codec); w.u16(seq); w.u8(flags);
    w.d.insert(w.d.end(), data, data + size);
    sendTo(m_peer, w, false);     // unreliable
    return true;
}

bool GameClient::sendVoiceState(uint8_t flags) {
    if (m_state != State::Joined) return false;
    Writer w(C_VOICE_STATE);
    w.u8(flags);
    sendTo(m_peer, w);
    return true;
}

void GameClient::sendHarvest(const std::string& item, const glm::ivec3& pos) {
    if (m_state != State::Joined || item.empty() || item.size() > 64) return;
    Writer w(C_HARVEST);
    w.str(item);
    w.i32(pos.x); w.i32(pos.y); w.i32(pos.z);
    sendTo(m_peer, w);
}

void GameClient::sendDropItem(const std::string& item, int count, const glm::vec3& pos, bool returned,
                              const glm::vec3* velocity, float pickupDelay) {
    if (m_state != State::Joined || item.empty() || count <= 0) return;
    Writer w(C_DROP);
    w.str(item);
    w.u16(static_cast<uint16_t>(std::min(count, 65535)));
    w.f32(pos.x); w.f32(pos.y); w.f32(pos.z);
    w.u8(returned ? 1 : 0);
    if (velocity) {
        w.f32(velocity->x); w.f32(velocity->y); w.f32(velocity->z);
        w.f32(pickupDelay);
    }
    sendTo(m_peer, w);
}

// Like the other players: each entity where it was at renderTime, between the two updates
// around it (a jump of more than 8 blocks is a teleport: no sliding across the map)
void GameClient::interpolateEntities(double renderTime) {
    for (auto& [id, v] : m_entityViews) {
        auto it = m_entitySnaps.find(id);
        if (it == m_entitySnaps.end() || it->second.empty()) continue;
        auto& snaps = it->second;
        while (snaps.size() > 2 && snaps[1].time < renderTime - 0.5) snaps.pop_front();
        if (renderTime <= snaps.front().time || snaps.size() == 1) {
            const auto& sn = renderTime <= snaps.front().time ? snaps.front() : snaps.back();
            v.pos = sn.pos; v.yaw = sn.yaw;
            continue;
        }
        if (renderTime >= snaps.back().time) {
            v.pos = snaps.back().pos; v.yaw = snaps.back().yaw;
            continue;
        }
        size_t i = 1;
        while (i < snaps.size() && snaps[i].time < renderTime) ++i;
        const auto& a = snaps[i - 1];
        const auto& b = snaps[i];
        const float t = static_cast<float>((renderTime - a.time) / std::max(b.time - a.time, 1e-6));
        v.pos = glm::distance(a.pos, b.pos) > 8.0f ? (t < 0.5f ? a.pos : b.pos) : glm::mix(a.pos, b.pos, t);
        v.yaw = lerpAngle(a.yaw, b.yaw, t);
    }
}

bool net::validSkinPng(const std::string& b) {
    static const unsigned char sig[8] = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' };
    if (b.size() < 33 || b.size() > net::kMaxSkinBytes) return false;
    if (std::memcmp(b.data(), sig, 8) != 0) return false;
    const unsigned char* p = reinterpret_cast<const unsigned char*>(b.data());
    if (std::memcmp(p + 12, "IHDR", 4) != 0) return false;                      // the first chunk is the header
    const uint32_t w = (uint32_t(p[16]) << 24) | (uint32_t(p[17]) << 16) | (uint32_t(p[18]) << 8) | p[19];
    const uint32_t h = (uint32_t(p[20]) << 24) | (uint32_t(p[21]) << 16) | (uint32_t(p[22]) << 8) | p[23];
    return w >= 8 && w <= 256 && h >= 8 && h <= 256;
}

bool GameClient::sendSkin(const std::string& png) {
    if (m_state != State::Joined || !net::validSkinPng(png)) return false;
    Writer w(C_SKIN);
    w.u16(static_cast<uint16_t>(png.size()));
    w.bytes(std::vector<uint8_t>(png.begin(), png.end()));
    sendTo(m_peer, w);
    return true;
}

bool GameClient::sendEquipment(const std::map<std::string, std::string>& eq) {
    if (m_state != State::Joined) return false;
    Writer w(C_EQUIP);
    writeEquip(w, eq);
    sendTo(m_peer, w);
    return true;
}

void GameServer::setHostEquip(const std::map<std::string, std::string>& eq) {
    if (eq == m_hostEquip) return;
    m_hostEquip = eq;
    if (!m_hasHost) return;
    Writer e(S_EQUIP);
    e.u16(0);
    writeEquip(e, m_hostEquip);
    for (auto& [id, other] : m_clients) if (other.joined) sendTo(other.peer, e);
}

void GameServer::setHostSkin(std::string png) {
    if (!png.empty() && !net::validSkinPng(png)) png.clear();
    if (png == m_hostSkin) return;
    m_hostSkin = std::move(png);
    if (!m_hasHost || m_hostSkin.empty()) return;
    Writer s(S_SKIN); s.u16(0); s.u16(static_cast<uint16_t>(m_hostSkin.size()));
    s.bytes(std::vector<uint8_t>(m_hostSkin.begin(), m_hostSkin.end()));
    for (auto& [id, other] : m_clients) if (other.joined) sendTo(other.peer, s);
}

void GameClient::sendChat(const std::string& text) {
    if (m_state != State::Joined || text.empty()) return;
    Writer w(C_CHAT);
    std::string said = text;
    if (said.size() > 256) said.resize(256);
    w.str(said);
    if (!chatSecretKeyHex.empty() && !m_chatSalt.empty() && ensureSodium()) {
        std::string secret = auth::fromHex(chatSecretKeyHex);
        if (secret.size() == crypto_sign_SECRETKEYBYTES) {
            const uint32_t seq = ++m_chatSeq;
            const std::string what = chatSigned(m_chatSalt, m_name, seq, said);
            unsigned char sig[crypto_sign_BYTES];
            if (crypto_sign_detached(sig, nullptr, reinterpret_cast<const unsigned char*>(what.data()), what.size(),
                                     reinterpret_cast<const unsigned char*>(secret.data())) == 0) {
                w.u32(seq);
                w.str(auth::toHex(std::string(reinterpret_cast<const char*>(sig), sizeof(sig))));
            }
            sodium_memzero(secret.data(), secret.size());
        }
    }
    sendTo(m_peer, w);
}

std::string GameClient::chatPreview(const std::string& text) {
    if (m_state != State::Joined || !m_previewsChat || text.empty()) return "";
    const double now = net::clockSeconds();
    if (text != m_previewAsked && now >= m_previewNext) {
        m_previewAsked = text;
        m_previewNext = now + 0.2;
        Writer w(C_CHAT_PREVIEW);
        w.str(text);
        sendTo(m_peer, w);
    }
    return m_previewOf == text ? m_previewText : std::string();
}

std::vector<net::ChatLine> GameClient::takeChat() {
    std::vector<net::ChatLine> out;
    out.swap(m_chat);
    return out;
}

// ===========================================================================
// /netstats
// ===========================================================================
namespace {
std::string rateText(const net::PlayerView& v) {
    // No update for over a second = the rate shown would be stale
    const double age = nowSeconds() - v.lastUpdate;
    const float rate = age > 1.5 ? 0.0f : v.updateRate;
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%.0f updates/s", rate);
    return buf;
}
}

std::vector<std::string> GameServer::statsLines() const {
    std::vector<std::string> out;
    out.push_back("Hosting on port " + std::to_string(m_port) + ", " + std::to_string(playerCount()) + " players");
    for (const auto& [id, c] : m_clients) {
        if (!c.joined) continue;
        char buf[200];
        std::snprintf(buf, sizeof(buf), "%s: ping %u ms, %d inputs/s, moving %.1f blocks/s, refused %d",
                      c.name.c_str(), c.peer->roundTripTime, c.inputsPerSecond, c.speed, c.droppedInputs);
        out.push_back(buf);
        auto it = m_views.find(id);
        if (it != m_views.end()) {
            const auto& v = it->second;
            const double behind = v.snapshots.empty() ? 0.0
                                : (net::clockSeconds() - v.snapshots.back().time) * 1000.0;
            std::snprintf(buf, sizeof(buf), "   drawn from %s, newest %.0f ms old", rateText(v).c_str(), behind);
            out.push_back(buf);
        }
    }
    return out;
}

int GameClient::ping() const {
    if (m_state != State::Joined || !m_peer) return -1;
    return static_cast<int>(m_peer->roundTripTime);
}

std::vector<std::string> GameClient::statsLines() const {
    std::vector<std::string> out;
    if (m_state != State::Joined || !m_peer) {
        out.push_back("Not connected to a server");
        return out;
    }
    out.push_back("Server " + m_addressText + ": ping " + std::to_string(m_peer->roundTripTime) + " ms");
    out.push_back("Your position corrected by the server " + std::to_string(m_corrections) +
                  " times, " + std::to_string(m_pending.size()) + " inputs waiting");
    {
        char jb[160];
        std::snprintf(jb, sizeof(jb), "Other players' updates arrive up to %.0f ms apart - drawn %.0f ms behind",
                      m_jitter * 1000.0, m_interpDelay * 1000.0);
        out.push_back(jb);
    }
    for (const auto& [id, v] : m_views) {
        const double behind = v.snapshots.empty() ? 0.0
                            : (net::clockSeconds() + m_clockOffset - v.snapshots.back().time) * 1000.0;
        char buf[160];
        std::snprintf(buf, sizeof(buf), "%s: drawn from %s, newest %.0f ms old", v.name.c_str(),
                      rateText(v).c_str(), behind);
        out.push_back(buf);
    }
    return out;
}

// ===========================================================================
// ServerPinger
// ===========================================================================
namespace {
constexpr double kStatusTimeoutSec = 5.0;
}

ServerPinger::~ServerPinger() { clear(); }

void ServerPinger::clear() {
    for (auto& [addr, q] : m_queries) {
        if (q.host) enet_host_destroy(q.host);
    }
    m_queries.clear();
}

void ServerPinger::finish(Query& q) {
    if (q.peer) enet_peer_reset(q.peer);
    if (q.host) enet_host_destroy(q.host);
    q.host = nullptr;
    q.peer = nullptr;
}

void ServerPinger::ping(const std::string& address) {
    Query& q = m_queries[address];
    finish(q);
    q.result = ServerStatus{};

    std::string hostText;
    uint16_t port = 0;
    ENetAddress addr;
    if (!net::parseAddress(address, hostText, port)) {
        q.result.state = ServerStatus::State::Offline;
        q.result.error = "Invalid address";
        return;
    }
    if (!ensureEnet() || enet_address_set_host(&addr, hostText.c_str()) != 0) {
        q.result.state = ServerStatus::State::Offline;
        q.result.error = "Unknown host";
        return;
    }
    addr.port = port;
    q.host = enet_host_create(nullptr, 1, 2, 0, 0);
    if (q.host) q.peer = enet_host_connect(q.host, &addr, 2, net::kStatusQuery);
    if (!q.host || !q.peer) {
        finish(q);
        q.result.state = ServerStatus::State::Offline;
        q.result.error = "Can't connect to server";
        return;
    }
    q.started = nowSeconds();
}

void ServerPinger::update() {
    for (auto& [address, q] : m_queries) {
        if (!q.host) continue;
        ENetEvent ev;
        while (q.host && enet_host_service(q.host, &ev, 0) > 0) {
            if (ev.type == ENET_EVENT_TYPE_CONNECT) {
                q.connectedAt = nowSeconds();
            } else if (ev.type == ENET_EVENT_TYPE_RECEIVE) {
                Reader r(ev.packet->data, ev.packet->dataLength);
                if (ev.packet->dataLength > 0 && ev.packet->data[0] == S_STATUS) {
                    ServerStatus st;
                    const uint32_t protocol = r.u32();
                    st.version = r.str();
                    st.game = r.str();
                    st.motd = r.str();
                    st.players = r.u16();
                    st.maxPlayers = r.u16();
                    const uint16_t n = r.u16();
                    for (uint16_t i = 0; i < n && r.ok; ++i) st.names.push_back(r.str());
                    if (r.ok) {
                        // Optional extras (older servers don't send them): icon, then game title
                        Reader extra = r;
                        const uint32_t len = extra.u32();
                        if (extra.ok && len <= net::kMaxIconBytes && extra.need(len)) {
                            if (len > 0) st.icon.assign(ev.packet->data + extra.p, ev.packet->data + extra.p + len);
                            extra.p += len;
                            const std::string title = extra.str();
                            if (extra.ok) st.gameTitle = title;
                            const std::string engine = extra.str();
                            const std::string commit = extra.str();
                            if (extra.ok) { st.engineVersion = engine.substr(0, 40); st.engineCommit = commit.substr(0, 48); }
                        }
                    }
                    if (r.ok) {
                        st.state = ServerStatus::State::Online;
                        // Can we join? Its protocol is one we speak, and its BlockSmith isn't newer
                        // than ours (a newer game joins an older server, not the other way round)
                        st.compatible = protocol <= net::kProtocolVersion && protocol >= net::kMinProtocolVersion;
                        {   // (a single-game build marks its version: only the same mark is the same game)
                            const size_t bar = st.version.find('|');
                            const std::string theirTag = bar == std::string::npos ? std::string() : st.version.substr(bar + 1);
                            if (bar != std::string::npos) st.version.resize(bar);
                            if (theirTag != product::networkTag()) st.compatible = false;
                        }
                        {
                            update::Version theirs, mine;
                            if (update::parseVersion(st.engineVersion, theirs) && update::parseVersion(BLOCKSMITH_VERSION, mine) &&
                                update::compareRelease(theirs, mine) > 0) st.compatible = false;
                        }
                        // The server answers the moment the handshake finishes: one round trip
                        st.ping = static_cast<int>((nowSeconds() - (q.connectedAt > 0 ? q.connectedAt : q.started)) * 1000.0);
                        q.result = st;
                    }
                }
                enet_packet_destroy(ev.packet);
                if (q.result.state == ServerStatus::State::Online) { finish(q); break; }
            } else if (ev.type == ENET_EVENT_TYPE_DISCONNECT) {
                if (q.result.state != ServerStatus::State::Online) {
                    q.result.state = ServerStatus::State::Offline;
                    q.result.error = "Can't connect to server";
                }
                finish(q);
                break;
            }
        }
        if (q.host && nowSeconds() - q.started > kStatusTimeoutSec) {
            finish(q);
            q.result.state = ServerStatus::State::Offline;
            q.result.error = "Can't connect to server";
        }
    }
}

const ServerStatus* ServerPinger::status(const std::string& address) const {
    auto it = m_queries.find(address);
    return it != m_queries.end() ? &it->second.result : nullptr;
}

// ===========================================================================
// LanScanner
// ===========================================================================
LanScanner::~LanScanner() { stop(); }

void LanScanner::start() {
    if (m_socket != -1 || !ensureEnet()) return;
    ENetSocket sock = enet_socket_create(ENET_SOCKET_TYPE_DATAGRAM);
    if (sock == ENET_SOCKET_NULL) return;
    enet_socket_set_option(sock, ENET_SOCKOPT_REUSEADDR, 1);   // several games on one PC can all listen
    enet_socket_set_option(sock, ENET_SOCKOPT_NONBLOCK, 1);
    enet_socket_set_option(sock, ENET_SOCKOPT_BROADCAST, 1);
    ENetAddress addr;
    addr.host = ENET_HOST_ANY;
    addr.port = net::kLanPort;
    if (enet_socket_bind(sock, &addr) != 0) {
        std::cerr << "[LAN] Could not listen on UDP port " << net::kLanPort << std::endl;
        enet_socket_destroy(sock);
        return;
    }
    m_socket = static_cast<intptr_t>(sock);
}

void LanScanner::stop() {
    if (m_socket != -1) enet_socket_destroy(static_cast<ENetSocket>(m_socket));
    m_socket = -1;
    m_games.clear();
}

void LanScanner::update() {
    if (m_socket == -1) return;
    const double now = nowSeconds();
    char data[1024];
    for (int guard = 0; guard < 64; ++guard) {
        ENetAddress from;
        ENetBuffer buf;
        buf.data = data;
        buf.dataLength = sizeof(data) - 1;
        const int n = enet_socket_receive(static_cast<ENetSocket>(m_socket), &from, &buf, 1);
        if (n <= 0) break;
        const std::string msg(data, static_cast<size_t>(n));

        // Split into lines; the description is everything after the 5th line break
        std::vector<std::string> parts;
        size_t start = 0;
        while (parts.size() < 5) {
            const size_t nl = msg.find('\n', start);
            if (nl == std::string::npos) break;
            parts.push_back(msg.substr(start, nl - start));
            start = nl + 1;
        }
        if (parts.size() < 5 || parts[0] != lanMagic()) continue;

        char ip[64] = {};
        if (enet_address_get_host_ip(&from, ip, sizeof(ip)) != 0) continue;
        LanGame g;
        try {
            g.address = std::string(ip) + ":" + std::to_string(std::stoi(parts[1]));
            g.players = std::stoi(parts[3]);
            g.maxPlayers = std::stoi(parts[4]);
        } catch (...) { continue; }
        g.hostName = parts[2].substr(0, 32);
        g.motd = msg.substr(start, net::kMaxMotdLength);
        g.lastSeen = now;
        m_games[g.address] = g;
    }
    for (auto it = m_games.begin(); it != m_games.end();) {
        if (now - it->second.lastSeen > 5.0) it = m_games.erase(it); else ++it;
    }
}

std::vector<LanGame> LanScanner::games() const {
    std::vector<LanGame> out;
    auto portOf = [](const std::string& a) { return a.substr(a.rfind(':') + 1); };
    for (const auto& [addr, g] : m_games) {
        // A game on this PC can arrive twice (broadcast + 127.0.0.1): keep the network address
        if (addr.rfind("127.0.0.1:", 0) == 0) {
            bool dup = false;
            for (const auto& [other, og] : m_games) {
                if (other != addr && portOf(other) == portOf(addr) && og.hostName == g.hostName) dup = true;
            }
            if (dup) continue;
        }
        out.push_back(g);
    }
    std::sort(out.begin(), out.end(), [](const LanGame& a, const LanGame& b) { return a.address < b.address; });
    return out;
}
