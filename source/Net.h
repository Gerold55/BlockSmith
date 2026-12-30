// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Dimensions.h"
#include "ModSync.h"
#include <memory>
// Multiplayer networking (ENet, UDP; authenticated encryption for all connected-player packets).
//
//  GameServer - runs inside the host's game ("Host Game" in the pause menu). The host's
//               World is the real one: it loads chunks around every player, streams them
//               to clients, checks and applies their block edits and sends out every change.
//  GameClient - used after joining from the Multiplayer screen. Its World is in remote mode
//               and only holds what the server sent.
//
// Neither class touches the window or OpenGL, so the same server code can later run in a
// dedicated (windowless) server.

#include <glm/glm.hpp>
#include "DayTime.h"
#include <cstdint>
#include <deque>
#include <algorithm>
#include <functional>
#include <map>
#include <string>
#include <utility>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "World.h"
#include "PlayerMovement.h"
#include "Entities.h"

typedef struct _ENetHost ENetHost;
typedef struct _ENetPeer ENetPeer;
typedef struct _ENetPacket ENetPacket;

namespace net {

constexpr uint16_t kDefaultPort      = 30000;
constexpr uint32_t kProtocolVersion  = 22;   // 22: a player's size and step height (position ack), and others' size; 21: the position ack carries the fall-speed limit; 20: the position ack carries lift and gliding, entities carry a glow, hits carry the attack charge; 19: the physics multipliers include swimming; 18: the position ack carries a push still wearing off; 17: entities carry a tint (self:set_tint);  16: entities carry worn armour and a held item;  15: entities carry a model and texture override;  14: the position ack carries physics multipliers (speed, jump, gravity); 13: entities carry scale, pitch and roll; 12: block ids are 16 bits (region palettes)
                                            // 7: the server decides each player's game mode
                                            // 8: passwords by per-server challenge-response (Auth.h)
                                            // 9: dimensions (S_DIMENSION, S_PLAYER_DIM), mod messages
                                            // 10: block text (signs: C/S_BLOCK_TEXT, chunks' TEXT section)
                                            // 11: authenticated encrypted ENet sessions
// The oldest server protocol this game can still play on. A newer game may join an older server
// (it speaks the older protocol), never the other way round. Raise it when support for an old
// protocol is dropped.
constexpr uint32_t kMinProtocolVersion = 11;   // plaintext multiplayer peers are not accepted
constexpr int      kMaxClients       = 64;
constexpr int      kMaxViewDistance  = 10;   // chunks the server will send around a player

// Mod messages (engine.send_to_server / send_to_player): a channel is a name of letters,
// digits and _ : . - (a mod's name first: "hud", "minigame:score"), at most 64 long
constexpr size_t kMaxModMessage           = 32 * 1024;  // bytes of text from the server
constexpr size_t kMaxModMessageFromPlayer = 4 * 1024;   // ... and from a player
constexpr double kModMessageBurst         = 40.0;       // from a player: this many at once,
constexpr double kModMessageRate          = 20.0;       // then this many a second
inline bool validModChannel(const std::string& c) {
    if (c.empty() || c.size() > 64) return false;
    for (const char ch : c) {
        const bool ok = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') ||
                        ch == '_' || ch == ':' || ch == '.' || ch == '-';
        if (!ok) return false;
    }
    return true;
}

// Another player as this game sees them (positions are smoothed between updates).
// Another player as this game sees them. Drawn 100 ms in the past, smoothly between the
// two snapshots around that moment (entity interpolation), so they never stutter or guess.
struct PlayerView {
    struct Snapshot {
        double time;          // server clock
        glm::vec3 position;
        float yaw, pitch;
    };
    std::string name;
    std::string dimension;        // which dimension they're in ("" = the overworld)
    glm::vec3 position{0.0f};     // where to draw them this frame
    float yaw = 0.0f, pitch = 0.0f;
    float size = 1.0f;            // how big to draw them (engine.set_player_body)
    std::deque<Snapshot> snapshots;   // oldest first
    double lastUpdate = 0.0;      // when the last snapshot arrived (local steady clock)
    // For /netstats: position updates received per second
    int updatesCounted = 0;
    double rateWindowStart = 0.0;
    float updateRate = 0.0f;
    glm::vec3 color{1.0f};
    bool hasPosition = false;
    int ping = -1;                // ms, from the server every couple of seconds (-1 = not known yet)
    std::string skin;             // their skin (PNG bytes), "" = the game's own
    std::map<std::string, std::string> equip;   // what they wear: slot -> picture (Equipment.h)
    uint32_t equipVersion = 0;
    uint32_t skinVersion = 0;     // goes up each time `skin` changes (the game makes a new picture of it)
};
using PlayerMap = std::unordered_map<uint16_t, PlayerView>;

// A line to show in chat, with its colour.
struct ChatLine {
    std::string text;
    glm::vec3 color{1.0f};
};

// Seconds since the program started (used as the time stamp in position updates).
float clockSeconds();

// Shown in the server list (and checked against the server's version).
constexpr const char* kVersionName = "BlockSmith 0.1";   // the engine
// ENet "connect data" meaning "just tell me your status, I'm not joining".
constexpr uint32_t kStatusQuery = 0x53544154;   // "STAT"
constexpr int kMaxMotdLength = 200;       // the description may contain {colour} tags
constexpr size_t kMaxIconBytes = 64 * 1024;   // server_icon.png (64x64 recommended)
constexpr uint16_t kLanPort = 30001;          // LAN games announce themselves on this UDP port

// What the game stores instead of the player's password (a SHA-256 of it, in settings.txt).
// It never leaves the player's PC: logins prove knowledge of it with a per-server
// challenge-response (Auth.h), so no server receives anything it could replay elsewhere.
std::string passwordToken(const std::string& password);
bool generateSigningKeyPair(std::string& publicKeyHex, std::string& secretKeyHex);
bool signingPublicKeyFromSecret(const std::string& secretKeyHex, std::string& publicKeyHex);
bool validSigningKeyPair(const std::string& publicKeyHex, const std::string& secretKeyHex);
std::string signingKeyFingerprint(const std::string& publicKeyHex);

// A skin is a small PNG: this checks the signature, the size in bytes and the picture's size (8..256 pixels a side)
constexpr size_t kMaxSkinBytes = 40000;
bool validSkinPng(const std::string& bytes);

// What a joining player proved, handed to GameServer::canJoin (see Auth.h)
struct AuthProof {
    std::string serverId;     // this server's identity, as sent in the challenge
    std::string nonce;        // the challenge (fresh, single use)
    std::string response;     // HMAC answer; "" = the player has no password
    std::string registerKey;  // this server's key for the player: sent only when the server said
                              // it had no account for the name ("" otherwise)
    bool hasPassword() const { return !response.empty(); }
    // Does `response` answer the challenge for this stored per-server key?
    bool matches(const std::string& storedKey, const std::string& name) const;
};

// "host", "host:port" -> host + port (kDefaultPort if none). False if empty/invalid.
bool parseAddress(const std::string& text, std::string& host, uint16_t& port);

// Player names: 1-16 letters, digits, '_' or '-'.
bool validPlayerName(const std::string& name);

} // namespace net

// ===========================================================================
// Server
// ===========================================================================
class GameServer {
public:
    GameServer() = default;
    ~GameServer();
    GameServer(const GameServer&) = delete;
    GameServer& operator=(const GameServer&) = delete;

    // Starts listening on `port`. `world` must stay alive until stop().
    // hasHostPlayer = false for a dedicated (headless) server: nobody is "the host", and
    // hostName is only the server's display name (e.g. on the LAN list).
    bool start(World& world, uint16_t port, const std::string& gameFolder,
               const std::string& hostName, std::string& error, bool hasHostPlayer = true);
    // Kicks everyone with `reason` and closes the port.
    void stop(const std::string& reason = "The host closed the server");

    bool running() const { return m_host != nullptr; }
    uint16_t port() const { return m_port; }
    // Server-provided mods (ModSync.h): what this server runs. A joining game that can take them is
    // offered the list first, gets the files it lacks and runs them before it is let in.
    void setModManifest(std::shared_ptr<const modsync::Manifest> manifest) { m_modManifest = std::move(manifest); }
    // The same without the scripts, plus the server's definitions: for games that ask for only that
    void setThinManifest(std::shared_ptr<const modsync::Manifest> manifest) { m_thinManifest = std::move(manifest); }
    // A protected game: every joiner is offered only the thin set (media + definitions), kept in memory on their side
    void setProtectedMods(bool on) { m_protectedMods = on; }
    // The bytes of one file of the offered mods (source "game" / "global", the manifest's path)
    std::function<bool(const std::string& source, const std::string& path, std::string& bytes)> modFileReader;
    int playerCount() const;   // including the host
    // True while someone is logging in or has just been let in: the world loads chunks faster for that time
    bool loadBoost() const;
    double m_loadBoostUntil = 0.0;      // (see loadBoost)

    // Call every frame while hosting (also while paused or loading).
    void update(const glm::vec3& hostPos, float hostYaw, float hostPitch, float dt);

    // Other players, for drawing (the host itself isn't in here).
    const net::PlayerMap& players() const { return m_views; }

    // Lines for /netstats: each player's ping and position updates per second.
    std::vector<std::string> statsLines() const;

    // What the server list shows (the owner sets these in Settings > Server).
    // Can be changed while running; maxPlayers counts the host too.
    void setInfo(const std::string& motd, int maxPlayers);
    // PNG bytes shown next to the server in other players' lists (empty = none).
    void setIcon(std::vector<uint8_t> png);
    // What the host looks like to the joined players (a hosted game; PNG bytes, "" = the game's own)
    void setHostSkin(std::string png);
    // What the host wears (a hosted game): everyone sees it
    void setHostEquip(const std::map<std::string, std::string>& eq);
    const std::string& motd() const { return m_motd; }
    int maxPlayers() const { return m_maxPlayers; }

    // Chat from the host to everyone.
    void sendChat(const std::string& text);
    // A line to everyone as-is (server messages, "[Server] ...").
    void broadcastMessage(const std::string& text, const glm::vec3& color = glm::vec3(1.0f, 1.0f, 0.4f));

    // Dedicated server helpers
    std::vector<std::string> playerNames() const;                              // joined players
    // Moves a player (respawn, /tp). Their game follows on the next position update.
    bool teleportPlayer(const std::string& name, const glm::vec3& pos);
    // The keys a player holds right now (MoveInput::Key bits) and where they look - what riding a mob steers with. False if not here.
    bool playerInput(const std::string& name, uint8_t& keys, float& yaw, float& pitch) const;
    std::vector<std::pair<std::string, glm::vec3>> playerPositions() const;   // for saving
    bool kickPlayer(const std::string& name, const std::string& reason);
    // A joined player's IP address ("" if they aren't here) - for ban-ip
    std::string playerAddress(const std::string& name) const;
    // Asks a player's game to do something it decides itself: "give" (item, count), "clear",
    // "kill" (reason). Their game runs it (GameClient::takeActions; mods: on_server_action).
    bool sendAction(const std::string& name, const std::string& action,
                    const std::string& a = "", const std::string& b = "");
    // Asked first when someone joins, with their IP address: "" lets them in, else why not (ban-ip)
    std::function<std::string(const std::string& ip)> canJoinFrom;
    // Where a returning player should appear (return true + set pos), and a hook for
    // when a player leaves (to save their position). Optional.
    std::function<bool(const std::string& name, glm::vec3& pos)> spawnFor;
    std::function<void(const std::string& name, const glm::vec3& pos)> onLeave;
    // Asked before someone joins, after the password challenge: return "" to let them in, or
    // the reason they can't (banned, not on the whitelist, wrong password...). `proof` holds
    // their answer to this connection's challenge (check it with proof.matches(storedKey, name))
    // and, for a new account, the per-server key to store. Optional.
    std::function<std::string(const std::string& name, const net::AuthProof& proof)> canJoin;
    // Whether the server already has an account (a password) for this name: told to the
    // player in the challenge, so their game only sends a registration key when needed.
    std::function<bool(const std::string& name)> hasAccount;
    // This server's identity, bound into every password response (Auth.h). Set it before
    // start; it should stay the same across restarts (dedicated: server_id.txt).
    void setServerId(const std::string& id) { m_serverId = id; }
    const std::string& serverId() const { return m_serverId; }
    bool setSecureIdentity(const std::string& publicKeyHex, const std::string& secretKeyHex);
    std::string secureIdentityFingerprint() const;
    // A "/command" a player typed (without the slash). Reply with messagePlayer. Optional.
    std::function<void(const std::string& name, const std::string& command)> onCommand;
    // Tab in a player's chat: the text before their cursor ("/give Al" or "hello Bo") -> what
    // fits the word they're typing (the server's commands they may use, players, items...)
    std::function<std::vector<std::string>(const std::string& name, const std::string& text)> onComplete;
    // Called once someone has joined (e.g. to send them a welcome message). Optional.
    std::function<void(const std::string& name)> onJoin;
    // A player changed a block (and the server accepted it): for break/place sounds and mods
    std::function<void(const std::string& name, const glm::ivec3& pos, BlockId oldId, BlockId newId)> onPlayerEdit;

    // Before a player's block change is applied: "" = allowed, anything else = refused (the
    // player's game is sent the real block back). The text is shown to the player, except
    // kSilentRefusal. Optional. (Mods: can_edit_block)
    // Asked for every real change: a different block, or the same block with different metadata
    // (a door opening, a tank filling), with what's stored now and what's asked for.
    std::function<std::string(const std::string& name, const glm::ivec3& pos, BlockId oldId, uint8_t oldMeta,

                              BlockId newId, uint8_t newMeta)> canEdit;

    static constexpr const char* kSilentRefusal = "\x01";
    // A player's chat line, before everyone sees it: return false to drop it; `text` may be
    // changed. Optional. (Mods: on_player_chat)
    std::function<bool(const std::string& name, std::string& text)> onChat;
    // Chat preview: how a line would look once sent (Lua: on_chat_preview). previewsChat says whether to offer it.
    std::function<bool()> previewsChat;
    std::function<std::string(const std::string& name, const std::string& text)> onChatPreview;
    bool requireSignedChat = false;        // drop chat that carries no good signature (else it is marked)
    // Chat as it is kept: no control characters, no leading or trailing spaces
    static std::string cleanChatText(const std::string& in);
    // Chat and /commands from one player: a burst of kChatBurst, then one every
    // kChatRefillSeconds. More is dropped; kSpamKickStrikes drops in a row gets them kicked.
    static constexpr double kChatBurst = 6.0;
    static constexpr double kChatRefillSeconds = 0.75;
    static constexpr int kSpamKickStrikes = 25;
    // A chat line to one player only. False if they're not online.
    // ---- Game modes and operators: the server decides. Each player's game follows what it's
    //      told and won't let the player change it themselves (only the server/admins can). ----
    // Mode for a player as they join ("" = the default mode)
    std::function<std::string(const std::string& name)> modeFor;
    // Whether a player is an operator (told to their game, e.g. to show admin buttons)
    std::function<bool(const std::string& name)> isOperator;
    void setDefaultMode(const std::string& mode) { if (!mode.empty()) m_defaultMode = mode; }
    const std::string& defaultMode() const { return m_defaultMode; }
    // Changes a joined player's mode ("survival", "creative", or any mode a game defines)
    bool setPlayerMode(const std::string& name, const std::string& mode);
    std::string playerMode(const std::string& name) const;   // "" if not online
    bool setPlayerOperator(const std::string& name, bool op);

    // The BlockSmith version a player joined with ("" = an older game that doesn't say)
    std::string playerEngineVersion(const std::string& name) const;
    bool messagePlayer(const std::string& name, const std::string& text,
                       const glm::vec3& color = glm::vec3(1.0f, 1.0f, 0.4f));
    // The furthest any player may see, in chunks (they can choose less).
    void setMaxViewDistance(int chunks) { m_maxView = std::clamp(chunks, 2, net::kMaxViewDistance); }
    // The game's title from its game.conf, shown in server lists ("Plays Skyblock").
    void setGameTitle(const std::string& title) { m_gameTitle = title; }
    const std::string& game() const { return m_game; }
    // Lines the host should see in chat (joins, leaves, other players' messages).
    std::vector<net::ChatLine> takeChat();

    // Shared values: small key -> text pairs the server decides and every player gets (now
    // and when they join), e.g. the weather. Lua: engine.set_shared / get_shared.
    void setShared(const std::string& key, const std::string& value);
    const std::unordered_map<std::string, std::string>& shared() const { return m_shared; }

    // Entities (mobs, dropped items): the owner's EntityManager. Players get what's near them:
    // what each one is and looks like (when it appears or changes) and where it is, 20 times a
    // second. Their games only draw them; nothing else of the entity is sent.
    void setEntities(EntityManager* entities) { m_entityManager = entities; }
    // A player hit (kind 0) or right-clicked (kind 1) an entity, holding `item`. Already checked:
    // it exists and is within their reach, and they aren't clicking faster than 10 times a second.
    std::function<void(const std::string& name, uint32_t id, int kind, const std::string& item, const glm::vec3& playerPos)> onEntityAct;
    // A player hit another player (left click; or the host: hostHitPlayer). Already checked: both online in the same
    // dimension, the victim within reach (pvpReach + a little), and not faster than one hit per pvpMinInterval seconds.
    // The game decides what a hit does (Lua: on_player_hit); with nothing hooked here, a hit does nothing.
    std::function<void(const std::string& attacker, const std::string& victim, const std::string& item,
                       const glm::vec3& attackerPos, const glm::vec3& victimPos, const std::string& dimension)> onPlayerHit;
    float pvpReach = 4.5f;            // blocks (engine.set_pvp{ reach = })
    double pvpMinInterval = 0.25;     // seconds between one player's hits (engine.set_pvp{ min_interval = })
    bool hostHitPlayer(const std::string& victim, const std::string& item);

    // A player's game dropped items (a block they dug, or thrown out): checked to be next to them
    // How it was dropped: `returned` = it didn't fit in their inventory (picked up again a little
    // later); hasVelocity = thrown (Q, a death scatter) with `velocity`; pickupDelay < 0 = usual.
    struct DropInfo { bool returned = false; bool hasVelocity = false; glm::vec3 velocity{0.0f}; float pickupDelay = -1.0f; };
    std::function<void(const std::string& name, const std::string& item, int count, const glm::vec3& pos, const DropInfo& how)> onDropItem;
    // pinv (lualib/pinv.lua): the server decides for players whose inventory it keeps.
    //   actionHook(name, "give"|"clear", a, b): 1 done on the server, 0 managed but nothing fit, -1 not managed (send the action as before)
    //   dropGate(name, item, count, returned): false = a game says it dropped something that is not theirs: nothing is spawned
    std::function<int(const std::string& name, const std::string& action, const std::string& a, const std::string& b)> actionHook;
    std::function<bool(const std::string& name, const std::string& item, int count, bool returned)> dropGate;
    // A player used the tool in their hand on a block (the scythe on a crop). Already checked:
    // the block is loaded and within their reach, at most 10 a second (with entity hits). The
    // server works out what happens from its own world (Lua: on_player_harvest).
    std::function<void(const std::string& name, const std::string& item, const glm::ivec3& pos)> onHarvest;
    // Mod messages (Lua: engine.send_to_server / send_to_player): text on a named channel
    // between the server's mods and a player's game. Data only - nothing in them is ever run.
    // From a player: checked (net::validModChannel, size, at most kModMessageBurst at once and
    // kModMessageRate a second), then onModMessage.
    std::function<void(const std::string& name, const std::string& channel, const std::string& text)> onModMessage;
    bool sendModMessage(const std::string& name, const std::string& channel, const std::string& text);
    int sendModMessageToAll(const std::string& channel, const std::string& text);   // -> how many got it

    // Voice chat (VoiceChat.h): small unreliable datagrams on channel 1. The server passes a player's voice
    // on to the players VoiceChat.h's router chooses.
    struct VoicePeer { uint16_t id; std::string name; glm::vec3 pos; std::string dimension; };
    std::vector<VoicePeer> voicePeers() const;                       // everyone joined (the host as id 0)
    std::function<void(uint16_t id, uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* data, size_t size)> onVoice;
    std::function<void(uint16_t id, uint8_t flags)> onVoiceState;    // a player's own state (muted, deafened...)
    // to one player (0 is the game that hosts: its owner hears it through onHostVoice)
    void sendVoice(uint16_t to, uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags, const uint8_t* data, size_t size);
    void sendVoiceState(uint16_t to, uint16_t id, uint8_t flags);    // to == 0xFFFF: everyone
    std::function<void(uint16_t speaker, uint8_t codec, uint16_t seq, uint8_t gain, uint8_t flags, std::vector<uint8_t> data)> onHostVoice;
    std::function<void(uint16_t id, uint8_t flags)> onHostVoiceState;
    // Gives a player's movement a push (explosions, knockback): their next ACK carries the new speed
    bool pushPlayer(const std::string& name, const glm::vec3& velocity);
    bool setPlayerPhysics(const std::string& name, float speed, float jump, float gravity, float swim = 1.0f, float lift = 0.0f, float maxFall = 0.0f);
    bool setPlayerBody(const std::string& name, float size, float step);
    bool setPlayerGliding(const std::string& name, bool on);

    // Dimensions (Dimensions.h). The world's dimensions are shared by everyone on it; each
    // player is in one of them. The owner gives the world of a dimension ("" = the overworld;
    // nullptr: no such dimension) and every loaded one (for their changes and load centres).
    // Without these, everything is the world given to start().
    std::function<World*(const std::string& dimension)> worldFor;
    std::function<void(const std::function<void(const std::string& dimension, World& world)>&)> forEachWorld;
    // Which dimension a player was in last time (dedicated server: saved with them)
    std::function<std::string(const std::string& name)> dimensionFor;
    // A player moved to another dimension (setPlayerDimension): from, to ("" = the overworld)
    std::function<void(const std::string& name, const std::string& from, const std::string& to)> onDimensionChange;
    std::string playerDimension(const std::string& name) const;   // "" = the overworld (or not online)

    // Block text (signs). A player wrote `lines` on one side (0 front, 1 back) of the block at pos:
    // checked (online, within reach, a block that holds text, not waxed, then canEditText - the
    // mods' can_edit_text, which may refuse with a reason or change the lines), then set in their
    // dimension's world; everyone with that chunk gets it. `why`: what to tell them ("" = nothing).
    bool editBlockText(const std::string& name, const glm::ivec3& pos, int side, std::vector<std::string> lines,
                       std::string* why = nullptr);
    std::function<bool(const std::string& name, const glm::ivec3& pos, int side, std::vector<std::string>& lines,
                       std::string& refusal)> canEditText;
    std::function<void(const std::string& name, const glm::ivec3& pos, int side)> onTextEdit;
    // Sends a joined player to `dimension` at pos: their game drops its chunks and gets that
    // dimension's. False: not online, or no such dimension.
    bool setPlayerDimension(const std::string& name, const std::string& dimension, const glm::vec3& pos);
    // The host's own player (hosting from the game) is in this dimension
    void setHostDimension(const std::string& dimension);
    struct Place { std::string name, dimension; glm::vec3 pos; float yaw = 0.0f, pitch = 0.0f; bool op = false; };   // yaw / pitch: where they look (degrees)
    std::vector<Place> playerPlaces() const;
    // Changes a block for a joined player with the same checks as their own edits: loaded,
    // within reach (+ slack, at most 4), undiggable blocks only in creative, then canEdit (spawn
    // protection, can_edit_block). True = changed (onPlayerEdit is called; everyone sees it).
    // False = refused, not online, or nothing to change (the block and metadata are already
    // exactly that); `why` = what to tell them ("" = nothing).
    // `meta` is the metadata to set (checked like the block: a metadata-only change is a change).
    bool playerSetBlock(const std::string& name, const glm::ivec3& pos, const std::string& block,
                        std::string* why = nullptr, float slack = 0.0f, uint8_t meta = 0);

    // The time of day (DayTime.h). The owner (the dedicated server, or the game when hosting)
    // calls this every tick with its clock; players get it when they join, every few seconds,
    // and at once when it jumps (a "time set") or its speed changes.
    void setDayTime(const DayClock& clock);

private:
    void sendDayTime(ENetPeer* peer);
    DayClock m_dayClock;          // the owner's clock, as of the last setDayTime
    DayClock m_daySent;           // ...as last sent to everyone, and when
    double m_daySentAt = 0.0;
    bool m_hasDayClock = false;
    float m_dayTimer = 0.0f;
    void sendShared(ENetPeer* peer, const std::vector<std::pair<std::string, std::string>>& values);
    struct Client {
        ENetPeer* peer = nullptr;
        double completeWindow = 0.0;   // (completion requests: at most 20 a second)
        int completeCount = 0;
        uint16_t id = 0;
        bool joined = false;
        // Between C_HELLO and C_AUTH: the challenge we sent and what they asked for
        bool challenged = false;
        std::string nonce;
        std::string helloName;
        int helloView = 8;
        std::string engineVersion;    // their BlockSmith ("0.1-alpha"), "" from older games
        std::string mode;             // game mode the server gave them
        bool op = false;
        std::string name;
        std::string skin;             // their skin (PNG), as they sent it
        std::map<std::string, std::string> equip;   // what they wear (Equipment.h)
        double equipAt = -100.0;
        double skinAt = -100.0;       // when (a new skin at most every 3 seconds)
        int viewDistance = 8;
        glm::vec3 position{0.0f};     // = sim.position (kept for reach checks, chunk loading...)
        float yaw = 0.0f, pitch = 0.0f;
        std::string chatKey, chatSalt; // signed chat: their public key (hex; "" = none), this connection's salt
        uint32_t chatSeq = 0;
        float previewAt = 0.0f;
        uint8_t lastKeys = 0;          // movement keys in their newest input (MoveInput::Key bits): riding reads them
        bool hasPosition = false;
        MoveState sim;                // the server's own copy of this player's movement
        std::unordered_map<uint32_t, uint32_t> asmSeen;   // assemblies this player has been sent (id -> revision)
        std::string asmDim;           // ...in this dimension
        uint32_t lastSeq = 0;         // last input applied (sent back so the client can reconcile)
        float moveBudget = 0.2f;      // seconds of movement they may still send (stops speed hacks)
        // Timeline of their movement: each input moves simClock on by its dt. simOffset turns
        // that into server time, so snapshots are evenly spaced even when inputs arrive in bursts.
        double simClock = 0.0;
        double simOffset = 0.0;
        bool simOffsetSet = false;
        double lastSnapTime = 0.0;    // server time of their newest snapshot
        // For F3 / netstats
        int inputsThisSecond = 0, inputsPerSecond = 0;
        int droppedInputs = 0;        // refused because they sent more movement than time allowed
        // Chat flood limit (kChatBurst...): tokens left, when they were last topped up, strikes
        double chatTokens = kChatBurst;
        double chatRefillAt = 0.0;
        int spamStrikes = 0;
        double lastSpamWarning = -100.0;
        float movedThisSecond = 0.0f, speed = 0.0f;   // horizontal blocks/second on the server
        double statsWindow = 0.0;
        std::unordered_set<World::ChunkCoord, PairHash> sentChunks;
        // Entities this player's game knows about: what we last told it
        struct KnownEntity { uint32_t version = 0; glm::vec3 pos{0.0f}; float yaw = 0.0f; };
        std::unordered_map<uint32_t, KnownEntity> knownEntities;
        double entityActWindow = 0.0;     // (hits / right-clicks / drops: at most 10 / 30 a second)
        int entityActs = 0, drops = 0;
        double pvpLast = 0.0;             // (when this player last hit another: at most one every pvpMinInterval)
        double modTokens = net::kModMessageBurst, modRefillAt = 0.0;   // (mod messages: flood limit)
        std::string dimension;            // which dimension they're in ("" = the overworld)
        bool hasSpawnHint = false;        // where they will appear (once they have said hello): its chunks load early
        glm::vec3 spawnHint{0.0f};
        double joinedAt = 0.0;            // when they were let in (the server logs how fast their chunks came)
        int chunksSentTotal = 0;
        // Server-provided mods: stage 0 none, 1 offered (waiting for their answer), 2 sending,
        // 3 sent (waiting for "ready": their game is loading them)
        bool modsCapable = false;
        bool adoptsGame = false;      // will run the server's game: needn't have it installed
        bool wantsThin = false;       // wants only definitions and files (no scripts)
        bool offerThin = false;       // ... and was offered that
        bool modsDone = false;
        int modStage = 0;
        double modOfferAt = 0.0;
        std::vector<std::pair<uint16_t, uint32_t>> modQueue;
        size_t modQueuePos = 0;
        std::string modBytes;             // the file being sent
        size_t modOffset = 0;
        bool modFileLoaded = false;
    };
    void beginModOffer(Client& c);
    void handleModNeed(Client& c, const uint8_t* data, size_t size);
    void pumpMods(Client& c);
    std::shared_ptr<const modsync::Manifest> m_modManifest;
    std::shared_ptr<const modsync::Manifest> m_thinManifest;
    bool m_protectedMods = false;
    const modsync::Manifest* offeredManifest(const Client& c) const { return (c.offerThin && m_thinManifest) ? m_thinManifest.get() : m_modManifest.get(); }
    World& worldOf(const Client& c) const;
    World& worldByDim(const std::string& dimension) const;
    void sendDimension(Client& c);
    std::string m_hostDimension;
    void sendEntities();
    EntityManager* m_entityManager = nullptr;
    float m_entityTimer = 0.0f;

    void handlePacket(Client& c, const uint8_t* data, size_t size);
    void sendStatus(ENetPeer* peer);
    void handleHello(Client& c, const uint8_t* data, size_t size);
    void handleAuth(Client& c, const uint8_t* data, size_t size);
    void finishJoin(Client& c, const std::string& name, int view);
    void handleBlocks(Client& c, const uint8_t* data, size_t size);
    std::string editRefusal(const Client& c, const glm::ivec3& pos, BlockId id, uint8_t meta, float slack);

    void handleInputs(Client& c, const uint8_t* data, size_t size);
    void kick(Client& c, const std::string& reason);
    void sendMessageTo(Client& c, const std::string& text, const glm::vec3& color);
    bool allowChat(Client& c);
    void broadcastSignedChat(const std::string& line, const glm::vec3& color, const std::string& name, const std::string& said,
                             const std::string& key, const std::string& salt, uint32_t seq, const std::string& signature);
    void dropClient(uint16_t id);
    void sendMode(Client& c);

    void streamChunks(Client& c);
    void sendBlockChanges(const std::vector<World::BlockChange>& changes, const std::string& dimension);
    void sendTextChanges(const World& world, const std::vector<glm::ivec3>& changes, const std::string& dimension);
    void sendFallingStarts(const std::vector<World::FallingStart>& starts, const std::string& dimension);
    void sendMoveStarts(const std::vector<World::MoveStart>& starts, const std::string& dimension);
    void sendMoveEnds(const std::vector<uint32_t>& ends, const std::string& dimension);
    void sendAssemblies(World& world, const std::string& dimension, float dt);   // steps them, tells everyone in that dimension (Assembly.h)
    void sendPositions();
    void broadcastChat(const std::string& text, const glm::vec3& color);

    Client* findByPeer(ENetPeer* peer);

    ENetHost* m_host = nullptr;
    World* m_world = nullptr;
    uint16_t m_port = 0;
    std::string m_game;
    std::string m_hostName;
    bool m_hasHost = true;
    int m_maxView = net::kMaxViewDistance;
    std::string m_gameTitle;
    std::string m_motd = "A BlockSmith server";
    int m_maxPlayers = 50;
    std::vector<uint8_t> m_icon;
    uint16_t m_nextId = 1;
    // LAN announcements ("Scanning for games on your local network" on other PCs)
    void announceLan();
    intptr_t m_lanSocket = -1;   // ENetSocket, -1 = none
    float m_lanTimer = 0.0f;           // 0 is the host
    std::unordered_map<uint16_t, Client> m_clients;
    net::PlayerMap m_views;
    std::vector<net::ChatLine> m_chat;
    std::unordered_map<std::string, std::string> m_shared;
    std::string m_defaultMode = "survival";
    std::string m_serverId;       // this server's identity for password challenges (setServerId)
    std::string m_signPublicKey;
    std::string m_signSecretKey;

    std::string m_hostSkin;
    std::map<std::string, std::string> m_hostEquip;
    glm::vec3 m_hostPos{0.0f};
    double m_hostPvpLast = 0.0;
    bool playerHit(const std::string& attacker, const glm::vec3& aPos, const std::string& aDim, double& last,
                   const std::string& victim, const std::string& item);
    float m_hostYaw = 0.0f, m_hostPitch = 0.0f;
    float m_posTimer = 0.0f;
    float m_pingTimer = 0.0f;
};

// ===========================================================================
// Client
// ===========================================================================
class GameClient {
public:
    enum class State { Idle, Connecting, Joined };

    // ---- server-provided mods (ModSync.h) ----
    // The server offers the mods it runs before it lets us in: Receiving -> Offered (the game
    // compares, maybe asks the player) -> requestMods -> Downloading -> Downloaded (the files are
    // checked and stored in the mirror) -> the game loads them -> modsReady -> the server lets us in.
    enum class ModPhase { None, Receiving, Offered, Downloading, Downloaded, Done };
    ModPhase modPhase() const { return m_modPhase; }
    const modsync::Manifest& modOffer() const { return m_modOffer; }
    // Where files that arrive are stored: the mirror's game mods and mods/ folders
    void setModMirror(const std::string& gameModsRoot, const std::string& globalRoot, const std::string& gameFilesRoot) {
        m_modMirror[0] = gameModsRoot; m_modMirror[1] = globalRoot; m_modMirror[2] = gameFilesRoot;
    }
    // The game the server plays (its folder name and title), from its offer
    const std::string& modGame() const { return m_modGame; }
    const std::string& modGameTitle() const { return m_modGameTitle; }
    // Ask for the server's definitions and files only (no scripts) - set before connect()
    void setWantsThin(bool on) { m_wantsThin = on; }
    bool modThin() const { return m_modThin; }
    bool modMemOnly() const { return m_modMemOnly; }   // ... and its files go to memory only, never to disk      // the server's offer is that
    void setClientModsMirror(const std::string& root) { m_modMirror[3] = root; }
    // Asks for these files (mod index, file index in the offer); an empty list asks for nothing
    void requestMods(const std::vector<std::pair<uint16_t, uint32_t>>& wanted);
    void modsReady();                              // the game runs the server's mods now
    uint64_t modBytesNeeded() const { return m_modBytesNeeded; }
    uint64_t modBytesGot() const { return m_modBytesGot; }
    // After the game reloaded its mods the world object is a new one: this connection uses that
    void rebindWorld(World& world) { m_world = &world; }

    struct Welcome {
        uint16_t playerId = 0;
        uint64_t seed = 0;
        glm::vec3 spawn{0.0f};
        std::string hostName;
    };

    GameClient() = default;
    ~GameClient();
    GameClient(const GameClient&) = delete;
    GameClient& operator=(const GameClient&) = delete;

    // Starts connecting (returns straight away; watch takeWelcome / takeDisconnect).
    // When the server accepts, `world` is reset and switched to remote mode.
    // passwordToken: net::passwordToken(password) from the player's settings, or "". It is
    // never sent: the game answers the server's challenge with it (Auth.h).
    // knownServerId: the identity this address had last time ("" = first visit). If the server
    // now claims a different one, the game refuses to answer with the password.
    bool connect(World& world, const std::string& address, const std::string& playerName,
                 const std::string& gameFolder, int viewDistance, std::string& error,
                 const std::string& passwordToken = "", const std::string& knownServerId = "",
                 const std::string& knownServerKey = "");
    // The identity of the server we joined (to remember it for next time), "" before the challenge
    const std::string& serverId() const { return m_serverId; }
    const std::string& serverPublicKeyHex() const { return m_serverKeyHex; }
    const std::string& serverFingerprint() const { return m_serverFingerprint; }
    bool serverIdentityPending() const { return m_serverIdentityPending; }
    bool serverIdentityChanged() const { return m_serverIdentityChanged; }
    bool acceptServerIdentity();
    // Older servers that predate the encrypted handshake speak plaintext (protocol 10 and below). The game never uses
    // them silently: when a server does not answer the handshake the player is asked (legacyPending), and may remember it.
    bool legacyPending() const { return m_legacyPending; }
    bool legacyActive() const { return m_legacy; }
    bool acceptLegacy();                                   // the player agreed: reconnect without encryption
    void setLegacyLookup(std::function<bool(const std::string&)> f) { m_legacyLookup = std::move(f); }   // "was this server allowed before?"
    uint32_t serverProtocol() const { return m_serverProtocol; }
    // Leaves the server (no-op when not connected).
    void disconnect();

    State state() const { return m_state; }
    bool active() const { return m_state != State::Idle; }
    const std::string& address() const { return m_addressText; }

    // Call every frame while connecting or joined (before the player moves). `local` is
    // the player's current movement state, used to check the server's corrections against.
    void update(const MoveState& local, float yaw, float pitch, float dt);

    // Client-side prediction: call right after moving the player with this input, so the
    // server can apply the same input. Inputs are numbered and kept until the server confirms.
    void recordInput(const MoveInput& input, float dt);
    // True when the server's position for us disagreed with ours: `out` is the corrected
    // state (server's answer with our newer inputs replayed on top). Apply it to the player.
    bool takeCorrection(MoveState& out);

    // True once, when the server has accepted us.
    bool takeWelcome(Welcome& out);
    // True once, when the connection failed or ended (reason says why).
    bool takeDisconnect(std::string& reason);

    const net::PlayerMap& players() const { return m_views; }

    // Tells the server what you look like (PNG bytes); it passes it on to everyone
    bool sendSkin(const std::string& png);
    // What you wear (Equipment.h): the server tells everyone
    bool sendEquipment(const std::map<std::string, std::string>& eq);

    // Your ping to the server in ms (-1 when not connected), and your player id there.
    int ping() const;
    uint16_t playerId() const { return m_welcome.playerId; }

    // Lines for /netstats: ping to the server and updates per second from each player.
    std::vector<std::string> statsLines() const;

    void sendChat(const std::string& text);
    // This player's chat signing key (hex), set before joining; "" = chat goes unsigned
    std::string chatPublicKeyHex, chatSecretKeyHex;
    // How the server would show `text` ("" until it has said, or when it does not preview)
    std::string chatPreview(const std::string& text);
    // A "/command" (without the slash) for the server to run; it answers in chat.
    void sendCommand(const std::string& command);
    // Asks the server what fits the word being typed in chat (Tab). The answer comes later:
    // completionFor(text, out) has it once it's here; takeCompletionArrived() is true once then.
    void requestCompletion(const std::string& text);
    bool completionFor(const std::string& text, std::vector<std::string>& out) const {
        if (text != m_completeText || !m_completeHave) return false;
        out = m_completeList;
        return true;
    }
    bool takeCompletionArrived() { const bool a = m_completeArrived; m_completeArrived = false; return a; }
    std::vector<net::ChatLine> takeChat();

    // Shared values from the server (see GameServer::setShared)
    std::string getShared(const std::string& key) const {
        const auto it = m_shared.find(key);
        return it == m_shared.end() ? std::string() : it->second;
    }
    // Keys that changed since the last call (in order)
    std::vector<std::string> takeSharedChanges() { std::vector<std::string> out; out.swap(m_sharedChanges); return out; }
    // What the server asked our game to do (GameServer::sendAction), oldest first
    struct Action { std::string action, a, b; };
    std::vector<Action> takeActions() { std::vector<Action> out; out.swap(m_actions); return out; }
    // Game mode the server gave us ("" = not told yet / not online) and whether we're an operator
    const std::string& gameMode() const { return m_mode; }
    bool isOperator() const { return m_isOp; }
    // True once each time the server changes our mode or operator status
    bool takeModeChange() { const bool c = m_modeChanged; m_modeChanged = false; return c; }
    // The server's time of day, once each time it arrives (older servers never send one: then
    // the game keeps its own clock)
    bool takeDayTime(DayClock& out) { if (!m_dayTimeNew) return false; out = m_dayTime; m_dayTimeNew = false; return true; }
    // Entities near us (mobs, dropped items), where they are this frame (drawn a little in the
    // past, smoothly, like other players)
    const std::unordered_map<uint32_t, EntityView>& entities() const { return m_entityViews; }
    // Hit (kind 0) or right-click (kind 1) an entity, holding `item`; the server decides what happens
    void sendEntityAct(uint32_t id, int kind, const std::string& item);
    // A left click on another player: the server checks it and the game's on_player_hit decides what it does
    void sendPlayerHit(const std::string& victim, const std::string& item);
    // Drop items into the world next to us (what we dug, or threw out); the server makes them
    // returned = it was given to us but didn't fit; velocity (thrown) and pickupDelay (< 0 = usual)
    void sendDropItem(const std::string& item, int count, const glm::vec3& pos, bool returned = false,
                      const glm::vec3* velocity = nullptr, float pickupDelay = -1.0f);
    // Used `item` on the block at pos (the scythe): the server decides what it does and yields
    void sendHarvest(const std::string& item, const glm::ivec3& pos);
    // Mod messages (see GameServer::onModMessage): to the server's mods, and what its mods sent
    // us since the last call, oldest first
    bool sendModMessage(const std::string& channel, const std::string& text);
    // Voice chat (VoiceChat.h)
    bool sendVoice(uint8_t codec, uint16_t seq, uint8_t flags, const uint8_t* data, size_t size);   // unreliable
    bool sendVoiceState(uint8_t flags);
    struct VoicePacket { uint16_t speaker; uint8_t codec; uint16_t seq; uint8_t gain; uint8_t flags; std::vector<uint8_t> data; };
    struct VoiceStateMsg { uint16_t id; uint8_t flags; };
    std::vector<VoicePacket> takeVoice() { std::vector<VoicePacket> out; out.swap(m_voice); return out; }
    std::vector<VoiceStateMsg> takeVoiceStates() { std::vector<VoiceStateMsg> out; out.swap(m_voiceStates); return out; }
    // We wrote on a block (a sign): the server decides (GameServer::editBlockText)
    bool sendBlockText(const glm::ivec3& pos, int side, const std::vector<std::string>& lines);
    bool takeTextArrived() { const bool a = m_textArrived; m_textArrived = false; return a; }
    struct ModMessage { std::string channel, data; };
    std::vector<ModMessage> takeModMessages() { std::vector<ModMessage> out; out.swap(m_modMessages); return out; }
    // The dimension the server has us in ("" = the overworld) and its rules; true once each time
    // it changes, with where we are now (the game moves the player there and redraws the sky)
    const std::string& dimension() const { return m_dimension; }
    const DimensionType& dimensionType() const { return m_dimType; }
    bool takeDimensionChange(glm::vec3& pos) {
        if (!m_dimensionChanged) return false;
        m_dimensionChanged = false;
        pos = m_dimensionPos;
        return true;
    }

    // A block changed by the server (another player, water...): for break/place sounds
    std::function<void(const glm::ivec3& pos, BlockId oldId, BlockId newId)> onBlockChanged;


private:
    void handlePacket(const uint8_t* data, size_t size);
    void finish(const std::string& reason);
    void sendHello();
    void sendEdits();

    std::vector<std::string> m_sharedChanges;
    std::vector<Action> m_actions;
    std::vector<ModMessage> m_modMessages;
    std::vector<VoicePacket> m_voice;
    std::vector<VoiceStateMsg> m_voiceStates;
    bool m_textArrived = false;
    std::string m_dimension;
    DimensionType m_dimType;
    glm::vec3 m_dimensionPos{0.0f};
    bool m_dimensionChanged = false;
    std::string m_completeText, m_completeAsked;   // what the last answer / question was for
    std::vector<std::string> m_completeList;
    bool m_completeHave = false, m_completeArrived = false;
    DayClock m_dayTime;
    bool m_dayTimeNew = false;
    std::string m_mode;
    bool m_isOp = false;
    bool m_modeChanged = false;
    ENetHost* m_host = nullptr;
    ENetPeer* m_peer = nullptr;
    World* m_world = nullptr;
    State m_state = State::Idle;
    ModPhase m_modPhase = ModPhase::None;
    modsync::Manifest m_modOffer;
    std::string m_modDigest;
    uint32_t m_modExpectMods = 0, m_modExpectFiles = 0;
    std::string m_modMirror[4];                    // 0 game mods, 1 global mods, 2 the game's own files, 3 the server's client mods
    std::string m_modGame, m_modGameTitle;
    bool m_wantsThin = false, m_modThin = false, m_modMemOnly = false;
    std::unordered_set<uint64_t> m_modWanted;      // (mod << 32 | file) still to arrive
    std::unordered_map<uint64_t, std::string> m_modPartial;
    uint64_t m_modBytesNeeded = 0, m_modBytesGot = 0;
    void failMods(const std::string& why);
    void resetMods() { m_modPhase = ModPhase::None; m_modOffer = modsync::Manifest(); m_modPartial.clear(); m_modWanted.clear(); m_modBytesNeeded = m_modBytesGot = 0; m_modThin = false; m_modMemOnly = false; }
    std::string m_addressText;
    std::string m_name;
    std::string m_password;   // token, not the password (never sent)
    std::string m_knownServerId, m_serverId;
    std::string m_knownServerKey, m_serverKeyHex, m_serverFingerprint;
    bool m_serverIdentityPending = false, m_serverIdentityChanged = false;
    bool m_legacyAllowed = false, m_legacyPending = false, m_legacy = false, m_legacyNext = false;
    bool m_enetConnected = false, m_gotKeyHello = false;
    double m_keyHelloAt = 0.0;
    uint32_t m_serverProtocol = 11;
    std::function<bool(const std::string&)> m_legacyLookup;
    struct ConnectArgs { std::string address, name, game, passwordToken, knownServerId, knownServerKey; int view = 8; World* world = nullptr; } m_last;
    void reconnectLegacy();
    std::string m_game;
    int m_viewDistance = 8;
    double m_connectStarted = 0.0;

    bool m_haveWelcome = false;
    Welcome m_welcome;
    bool m_ended = false;
    std::string m_endReason;
    std::string m_kickReason;

    net::PlayerMap m_views;
    std::vector<net::ChatLine> m_chat;
    bool m_previewsChat = false;
    std::string m_chatSalt, m_previewAsked, m_previewOf, m_previewText;
    uint32_t m_chatSeq = 0;
    double m_previewNext = 0.0;
    std::unordered_map<std::string, std::string> m_shared;
    float m_posTimer = 0.0f;

    struct EntitySnap { double time; glm::vec3 pos; float yaw; };
    std::unordered_map<uint32_t, EntityView> m_entityViews;
    std::unordered_map<uint32_t, std::deque<EntitySnap>> m_entitySnaps;
    void interpolateEntities(double renderTime);
    void syncClock(float serverTime);

    // Prediction & reconciliation
    struct PendingInput { uint32_t seq; MoveInput input; float dt; };
    void sendInputs();
    void reconcile(uint32_t ackSeq, const MoveState& server);
    std::deque<PendingInput> m_pending;   // sent but not yet confirmed by the server
    uint32_t m_nextSeq = 1;
    uint32_t m_lastAck = 0;
    MoveState m_local;
    MoveState m_correction;
    bool m_haveCorrection = false;
    int m_corrections = 0;                // for /netstats

    // Server clock estimate (for interpolating other players)
    double m_clockOffset = 0.0;           // server clock - our clock
    double m_jitter = 0.0;                // how late updates arrive, recently (seconds)
    double m_interpDelay = 0.1;           // how far in the past other players are drawn
    bool m_clockSynced = false;
};

// ===========================================================================
// Server list status ("is it online, what's it about, who's on")
// ===========================================================================
struct ServerStatus {
    enum class State { Pinging, Online, Offline } state = State::Pinging;
    std::string motd;
    std::string version;         // the server's kVersionName (the protocol)
    std::string engineVersion;   // the server's BlockSmith ("0.1-alpha"), "" from older servers
    std::string engineCommit;    // ...and its commit
    std::string game;            // game folder the server is playing
    std::string gameTitle;       // that game's title (from its game.conf), "" from older servers
    int players = 0, maxPlayers = 0;
    std::vector<std::string> names;   // up to 20 player names (hover in the list)
    std::vector<uint8_t> icon;        // PNG bytes (empty = no icon)
    int ping = -1;               // ms
    bool compatible = true;      // same protocol version
    std::string error;           // why it's offline
};

class ServerPinger {
public:
    ~ServerPinger();
    // Starts (or restarts) checking `address`. Results appear in status(address).
    void ping(const std::string& address);
    // Call every frame while the server list is open.
    void update();
    // nullptr if this address was never pinged.
    const ServerStatus* status(const std::string& address) const;
    void clear();

private:
    struct Query {
        ENetHost* host = nullptr;
        ENetPeer* peer = nullptr;
        double started = 0.0;
        double connectedAt = 0.0;
        ServerStatus result;
    };
    void finish(Query& q);
    std::unordered_map<std::string, Query> m_queries;
};

// ===========================================================================
// LAN games: hosts broadcast a small "I'm here" message every 1.5 s on kLanPort;
// the Multiplayer screen listens and lists them.
// ===========================================================================
struct LanGame {
    std::string address;    // "192.168.1.20:30000"
    std::string hostName;
    std::string motd;
    int players = 0, maxPlayers = 0;
    double lastSeen = 0.0;
};

class LanScanner {
public:
    ~LanScanner();
    void start();    // opens the listening socket (call when the Multiplayer screen opens)
    void stop();
    void update();   // reads announcements, forgets games not heard from for 5 s
    bool running() const { return m_socket != -1; }
    std::vector<LanGame> games() const;
private:
    intptr_t m_socket = -1;
    std::unordered_map<std::string, LanGame> m_games;
};
