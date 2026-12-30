// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once

#include "WorldFiles.h"
#include "VfsLua.h"   // v44
#include "AttackCharge.h"
#include "Vfs.h"   // the game pack / memory layer (bsvfs::)
// EngineCore.h: everything main.cpp used to define before main(): the engine's shared state and helpers.
// main.cpp (the window, sessions and main loop) and EngineLua.cpp (the engine.* Lua API) both include it.
#include <deque>
#include "ItemTint.h"
#include <glad/glad.h>
#include <GLFW/glfw3.h>
#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>

// Use the best graphics card. On PCs and laptops with both a built-in (integrated) GPU and
// a dedicated NVIDIA/AMD one, Windows starts programs on the built-in one unless the
// program asks otherwise. The NVIDIA and AMD drivers look for these two values in the
// game's .exe and switch to the dedicated GPU when they find them. (They must be in the
// .exe itself, not a DLL - which is why they're here in main.cpp.)
#if defined(_WIN32) && defined(BLOCKSMITH_MAIN_TU)
extern "C" {
__declspec(dllexport) unsigned long NvOptimusEnablement = 0x00000001;
__declspec(dllexport) int AmdPowerXpressRequestHighPerformance = 1;
}
#endif

#ifdef BLOCKSMITH_MAIN_TU
#define STB_IMAGE_IMPLEMENTATION
#endif
#include <stb_image.h>
#include "VfsStb.h"   // (stbi_load reads from the game pack too)

#define SOL_ALL_SAFETIES_ON 1
#include <sol/sol.hpp>

#ifndef _WIN32
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <cerrno>
#include <cstring>
#endif
#include <atomic>
#include <memory>
#include <cmath>
#include <iostream>
#include <vector>
#include <string>
#include <set>
#include <map>
#include <unordered_map>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>
#include <exception>
#include <algorithm>
#include <cstdio>
#include <cctype>
#include "ModApi.h"
inline std::vector<glm::ivec3>& g_DigQueue = modapi::digQueue();   // engine.dig_block: dug by the main loop (api/ModApi.h)
#include "ModOrder.h"
#include "ModInfoLua.h"
#include "SafeReplace.h"
#include "PackZips.h"
#include "ClientMods.h"
#include "SelectionBox.h"
#include <nlohmann/json.hpp>
#include "ClientSettings.h"
#include "ClientModSync.h"
#include "Auth.h"
#include <cstdlib>
#include <iomanip>
#include <random>

#include "Types.h"
#include "Block.h"
#include "ModelItem.h"
#include "ChunkData.h"
#include "WorldRenderer.h"
#include "BasicMapgen.h"
#include "DimensionsLua.h"
#include "SignShape.h"
#include "MirrorShape.h"
#include "Mirrors.h"
#include "BlockTextures.h"
#include "SignText.h"
#include "BlockTextLua.h"
#include "BlockDataLua.h"
#include "BlockUpdates.h"
#include "BlockStateLua.h"
#include "StructureAPI.h"
#include "TerrainPasses.h"
#include "WorldSeed.h"
#include "BlockSpin.h"       // animated block models: a model block that turns (engine.set_block_spin)
#include "BlockFrames.h"     // moving textures on model blocks (engine.set_block_frames)
#include "AssemblyLua.h"    // assemblies: blocks that move as one thing (assembly.*)
#include "AssemblyView.h"
#include "server/Narrator.h"
#include "server/VoiceChat.h"    // voice chat: codecs, the server's routing, the client
#include "server/VoiceNet.h"     // ...carried by Net.h's GameServer / GameClient
#include "server/VoiceAudio.h"   // ...heard and spoken through OpenAL
#include "TextureAnim.h"
#include "VoxelVolume.h"
#include "Spotlights.h"
#include "UdpInput.h"
#include "GpuCheck.h"
#include "Bloom.h"
#include "Fxaa.h"   // v86: Settings > Video > Anti-Aliasing
#include "BlockSmithShaders.h"
#include "SunShafts.h"
#include "LightWells.h"
#include "SceneCopy.h"
#include "ShaderPacks.h"
#include "DimensionWorlds.h"
#include "Net.h"
#include "LuaValueCodec.h"
#include "BlockDefs.h"
#include "PlayerMovement.h"
#include "PlayerAvatars.h"
#include "World.h"
#include "Player.h"
#include "Raycast.h"
#include "DoorShape.h"
#include "FirstPerson.h"
#include "Hotbar.h"
#include "Equipment.h"
#include "Accessories.h"
#include "ItemGlint.h"
#include "FontRenderer.h"
#include "ChatSystem.h"
#include "Lighting.h"
#include "Skybox.h"
#include "Light.h"
#include "ChunkMesh.h"
#include "Model.h"
#include "Clouds.h"
#include "GraphicsOptions.h"
#include "Fog.h"
#include "MainMenu.h"
#include "Inventory.h" // Include your new dedicated Inventory module
#include "CaveGenerator.h"
#include "CaveLua.h"
#include "NoiseLua.h"
#include "ChunkGenerator.h"
#include "Fluids.h"
#include "WeatherEffects.h"
#include "Audio.h"
#include "server/Firewall.h"
#include "LuaSandbox.h"
#include <functional>
#include "UiDraw.h"
#include "ServerLuaApi.h"
#include "EntityLua.h"
#include "GroupsLua.h"  // groups.* and hardness.*
#include "ToolsLua.h"   // the tools API (tools.*)
#include "BlockModifiers.h"
#include "RemoteLua.h"
#include "UpdateCheck.h"
#include "Diagnostics.h"
#include "WebLink.h"
#include "Settings.h"
#include "ParticleSystem.h"
#include "../api/Gamepad.h"

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

namespace {
    constexpr Dimensions2D baseResolution{1920, 1080};

    inline void scaleCursorToFramebuffer(GLFWwindow* window, double& x, double& y,
                                  int framebufferWidth, int framebufferHeight) {
        int windowWidth = 0;
        int windowHeight = 0;
        glfwGetWindowSize(window, &windowWidth, &windowHeight);
        if (windowWidth == 0 || windowHeight == 0) return;

        x *= static_cast<double>(framebufferWidth) / windowWidth;
        y *= static_cast<double>(framebufferHeight) / windowHeight;
    }
}

// Underwater look. Clear, Minecraft-like water by default: you can see a good distance,
// with a light blue-green fog that only gets dark deep down. Games change these with
// underwater.set_shallow_color / set_deep_color / set_visibility / set_tint_strength.
struct UnderwaterSettings {
    glm::vec3 shallowColor      = glm::vec3(0.22f, 0.45f, 0.62f);   // soft blue-green, not deep blue
    glm::vec3 deepColor         = glm::vec3(0.05f, 0.14f, 0.28f);
    float       shallowVisibility = 48.0f;   // blocks until things fade fully into the fog
    float       deepVisibility    = 20.0f;
    float       fullDepth         = 48.0f;   // depth where it's fully "deep"
    float       fadeInSeconds     = 0.6f;
    float       fadeOutSeconds    = 0.4f;
    // How much everything is coloured like the water, however close: this is what makes a small
    // pool look underwater too (the fog alone only shows on things far away, as in the ocean)
    float       tintStrength      = 0.42f;
    float       fogStartFraction  = 0.04f;   // fog starts this far (of the visibility) away
    // Colours set from Lua (underwater.set_shallow_color / set_deep_color). If not, they come
    // from the water block itself (its texture and tint), so being underwater looks like the water.
    bool        colorsFromLua     = false;
};

inline std::string g_CurrentModPath = "";
inline std::string g_ActiveGameFolder = product::kBuild ? product::kGame : "craft_and_ruin";
inline std::string g_ActiveWorldName = "world_alpha";
// The first session of a launch loads only the base mod (the menus), not a game: a game (and the
// other mods) is loaded when a world is opened. Many games installed = no slower start.
inline bool g_MenuOnlySession = false;
inline std::string g_LoadedGameFolder;   // the game whose mods were loaded at startup (worlds are tied to it)
inline std::map<std::string, std::string> g_ModFileStatus;   // mod .lua file (canonical path) -> "" if it ran OK, else the error
inline Hotbar* g_Hotbar = nullptr;
inline FontRenderer* g_FontRenderer = nullptr;
inline ChatSystem* g_ChatSystem = nullptr;
inline LightingSystem* g_LightingSystem = nullptr;
// Light traced through the blocks around the camera (VoxelVolume.h) and mods' spotlights
// (Spotlights.h: lights.add_spot...)
inline VoxelVolume g_Voxels;
inline Spotlights g_Spotlights;
// What the graphics card can take (GpuCheck.h, at startup) and the lighting the player chose:
// quality 0 off (no traced shadows), 1 low, 2 high; bloom on/off (Bloom.h)
inline GpuCaps g_GpuCaps;
// True only while the Settings screen handles the player's own mouse click: lighting and visual
// effects are the player's choice, never a mod's or a server's (setVideoSetting refuses them).
inline bool g_PlayerSettingsClick = false;
inline int g_LightQuality = 0;
inline bool g_BloomOn = false;
inline bool g_WavingOn = true;       // Settings > Shaders: water, leaves and plants move in the wind
inline int  g_WaterReflections = 1;   // Settings (Lighting High): 0 = water reflects the sky only, 1 = the world too
inline bool g_MirrorsOn = true;     // Settings: Mirror Reflections (the player's choice only)
// The aurora (sky.set_aurora): what's shown now fades toward the target at `rate` per second
struct AuroraState {
    float current = 0.0f, target = 0.0f, rate = 0.0f;
    glm::vec3 low{ 0.30f, 0.95f, 0.82f }, high{ 0.55f, 0.34f, 1.00f };
    float speed = 1.0f, size = 1.0f, direction = 0.0f;
    bool nightOnly = true;
    float pixels = 0.0f;      // "pixel" style: sky pixels across 90 degrees; 0 = "smooth"
    float haze = 1.0f;        // the soft glow round the curtains in the sky
    float light = 1.0f;       // how much it lights the land
    void update(float dt) {
        if (current == target) return;
        if (rate <= 0.0f) { current = target; return; }
        const float step = rate * dt;
        current = current < target ? std::min(target, current + step) : std::max(target, current - step);
    }
};
inline AuroraState g_Aurora;

// Outline boxes mods draw in the world (engine.set_outline): a selection, a plot, a build site
struct OutlineBox { glm::vec3 mn, mx; glm::vec4 color; };
inline std::map<std::string, OutlineBox> g_Outlines;
constexpr size_t kMaxOutlines = 512;

// Builds moving (World::movingRegions, StructureAPI.h): each drawn with the real chunk mesher, as
// 16 x 16 columns of blocks, meshed once when it starts moving and slid along as it goes
struct MovingVisual {
    const World* world = nullptr;
    struct Piece { std::unique_ptr<ChunkData> data; std::unique_ptr<ChunkMesh> mesh; glm::ivec3 at; };
    std::vector<Piece> pieces;
};
inline std::map<uint32_t, MovingVisual> g_MovingVisuals;
#include "Ghost.h"        // see-through previews of regions (engine.set_ghost)
inline bool g_FilmicOn = true;          // filmic exposure for Lighting Low/High (Settings; the player's choice)
inline SceneCopy g_SceneCopy;           // the frame before water is drawn: water reflections (High)
inline float g_BloomStrength = 0.6f, g_BloomThreshold = 0.75f;   // (a game can tune them: sky.set_bloom)
inline Bloom g_Bloom;
inline BloomParams g_BloomParams;      // (every other number of the look: sky.set_bloom{...}, mods/base/bloom.lua)
inline float g_SunShineAmount = 1.0f;  // the player's own multiplier of the shine around the sun (Settings > Sun Shine, 0..2)
inline float g_BloomAmount = 1.0f;      // the player's own multiplier (Settings > Bloom Amount, 0..2)
inline BlockSmithShaders g_BlockSmithShaders;
// Sun shafts in the air (SunShafts.h; lighting quality High), and how strong a game wants them
inline SunShafts g_SunShafts;
inline float g_SunShaftStrength = 0.8f;
inline Skybox* g_Skybox = nullptr;
inline Clouds* g_Clouds = nullptr;
inline WeatherEffects g_Weather;   // rain/snow/sky tint/flashes - decided in Lua (mods/weather)
inline AudioSystem g_Audio;        // OpenAL: block sounds, Lua's sound.*, music

// A block's sound (footstep, dig, dug, place - see BlockProperty), in the world at `pos`.
// Falls back: no dig sound -> footstep; no dug sound -> dig, then footstep.
inline void playBlockSound(BlockId id, const char* kind, const glm::vec3& pos, float gainScale = 1.0f) {

    if (id == 0 || !g_Audio.available()) return;
    const BlockProperty& b = BlockRegistry::getInstance().getBlock(id);
    const BlockProperty::SoundSpec* spec = nullptr;
    const std::string k = kind;
    auto pick = [&spec](const BlockProperty::SoundSpec& s) { if (!spec && !s.name.empty()) spec = &s; };
    if (k == "footstep") pick(b.soundFootstep);
    else if (k == "dig") { pick(b.soundDig); pick(b.soundFootstep); }
    else if (k == "dug") { pick(b.soundDug); pick(b.soundDig); pick(b.soundFootstep); }
    else if (k == "place") { pick(b.soundPlace); pick(b.soundFootstep); }
    if (!spec) return;
    SoundParams p;
    p.positional = true;
    p.position = pos;
    p.gain = spec->gain * gainScale;
    p.pitch = spec->pitch * (k == "dig" ? 0.9f + 0.2f * (std::rand() / static_cast<float>(RAND_MAX)) : 1.0f);
    p.maxDistance = k == "footstep" ? 16.0f : 24.0f;
    g_Audio.play(spec->name, p);
}
inline glm::vec3 g_PlayerPosition(0.0f);   // feet, updated every frame (engine.get_player_position)
inline float g_FootstepDistance = 1.3f;    // blocks walked between footstep sounds (engine.set_footstep_distance)

// Survival / creative (engine.set_creative). Creative: blocks break at once and placing is
// free. Survival: hold to dig (block hardness and tools), placing uses up the stack.
inline bool g_Creative = true;
struct DigState {
    bool active = false;
    glm::ivec3 pos{0};
    float progress = 0.0f;   // 0..1
    float seconds = 1.0f;    // how long this block takes with the held item
    float cooldown = 0.0f;   // short pause after each block, like Minecraft
    float particleTimer = 0.0f;
}; inline DigState g_Dig;
// The pause after a dug block (engine.set_dig_delay): after an ordinary one, and after one that breaks at once
inline float g_DigDelay = 0.25f, g_DigDelayInstant = 0.25f;
// How fast this player digs, as a multiple of normal (engine.set_dig_speed): a haste or a tiredness
inline float g_DigSpeed = 1.0f;
// Cracks a game shows on blocks the player isn't digging (engine.set_block_crack): another player's work, a door
// being broken down. Keyed by the caller's name for it; each fades on its own unless it is set again.
struct BlockCrack { glm::ivec3 pos{0}; float progress = 0.0f; double until = 0.0; };
inline std::unordered_map<std::string, BlockCrack> g_BlockCracks;
// Crack picture for survival digging (engine.set_dig_crack_texture): a vertical strip of
// `stages` square pictures, first stage at the top. 0 = no picture: a darkening box instead.
inline GLuint g_CrackTexture = 0;
inline int g_CrackStages = 10;
// A mod's own inventory screen (survival): open/closed (toggle_main_inventory decides)
inline bool g_LuaInventoryOpen = false;
inline sol::state* g_Lua = nullptr;   // the game's Lua, for engine code that needs to call a hook

// Mod storage (engine.get_storage / set_storage): text values saved with the world,
// in saves/<world>/mod_storage.txt, so mods remember health, hunger, game mode...
inline std::unordered_map<std::string, std::string> g_ModStorage;
// What the world generator threads see of the world's mod storage (world:mapgen_style...): a copy
// published whenever a world's storage is loaded (or cleared). The threads start before a world is
// opened, so they can't be given the storage when they are made: they ask for the current copy
// each time. (Atomic shared_ptr operations: the main thread publishes while threads read.)
inline std::shared_ptr<const std::unordered_map<std::string, std::string>> g_WorldGenStorage =
    std::make_shared<const std::unordered_map<std::string, std::string>>();
inline void publishWorldGenStorage() {
    std::atomic_store(&g_WorldGenStorage, std::make_shared<const std::unordered_map<std::string, std::string>>(g_ModStorage));
}
// The open world's folder, as the generator threads see it (engine.read_world_data there).
inline std::shared_ptr<const std::string> g_WorldGenDir = std::make_shared<const std::string>();
inline std::atomic<int> g_WorldGenSession{ 0 };   // counts the openings, so a reopened world is read afresh
inline void publishWorldGenDir(const std::string& dir) { ++g_WorldGenSession; std::atomic_store(&g_WorldGenDir, std::make_shared<const std::string>(dir)); }
inline bool g_ModStorageDirty = false;
inline uint8_t g_LastMoveKeys = 0;   // movement keys held this frame (after engine.set_player_controls)

// Puts items in the hotbar: onto a stack of the same item, else the first empty slot.
void hotbarScreenRect(const Hotbar& hb, float W, float H, float& x, float& y, float& w, float& h);   // Hotbar.cpp
void hotbarSlotRect(const Hotbar& hb, int i, float W, float H, float& x, float& y, float& size);       // Hotbar.cpp

// The player's client mods (clientmods/ folder, see ClientMods.h). Lives next to the game's Lua
// state in main(); null before it's made and after it's gone.
inline ClientMods* g_ClientMods = nullptr;
inline cmsync::Client g_ClientModSync;                 // client mods the server we joined provides (ClientModSync.h)
inline std::function<void()> g_ReloadClientMods;        // reload the client mods now (set where they are loaded)
inline std::string g_ServerModsKey;                     // the server we are on, as a name for its cache folder and its saved answer
inline bool g_FlyAllowed = true;   // creative players may fly (engine.set_fly_allowed)

// Pick block: puts the block at `pos` in the player's hand - or the item its `pick` property
// names (crops pick their seeds). A mod's on_pick_block(x, y, z, item, meta, block) goes first
// (return true = handled). Then, in creative only: select the item if it's in the hotbar;
// otherwise put it in the selected slot if that's empty, else in the next empty slot (and select
// that), else replace what's in the selected slot - Minecraft's rules.
inline void pickBlock(sol::state& lua, World& world, const glm::ivec3& pos) {
    if (!g_Hotbar) return;
    const BlockId blockId = world.getBlockAt(pos);

    if (blockId == 0) return;
    auto& reg = BlockRegistry::getInstance();
    const BlockProperty& block = reg.getBlock(blockId);
    const std::string item = block.pick.empty() ? block.name : block.pick;
    const BlockId id = reg.getBlockId(item);

    if (id == 0) return;                      // `pick` names something that doesn't exist

    sol::protected_function hook = lua["on_pick_block"];
    if (hook.valid()) {
        auto r = hook(pos.x, pos.y, pos.z, item, static_cast<int>(world.getMetadataAt(pos)), block.name);
        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_pick_block: " << err.what() << std::endl; }
        else if (r.get_type() == sol::type::boolean && r.get<bool>()) return;
    }
    if (!g_Creative) return;

    const int n = g_Hotbar->slotCount;
    for (int i = 0; i < n; ++i) {
        if (g_Hotbar->getSlot(i).blockId == id) { g_Hotbar->activeSlot = i; return; }
    }
    int slot = g_Hotbar->activeSlot;
    if (g_Hotbar->getSlot(slot).blockId != 0) {
        for (int k = 1; k < n; ++k) {
            const int i = (g_Hotbar->activeSlot + k) % n;
            if (g_Hotbar->getSlot(i).blockId == 0) { slot = i; break; }
        }
    }
    g_Hotbar->setSlot(slot, id, 64);
    g_Hotbar->activeSlot = slot;
}

inline bool giveHotbarItem(const std::string& fullName, int count) {
    if (!g_Hotbar) return false;
    // "name|data": a dropped tool comes back with its wear (ToolsLua.h)
    const std::string name = toolslua::itemName(fullName);
    const std::string stackMeta = toolslua::itemMeta(fullName);
    const BlockId id = BlockRegistry::getInstance().getBlockId(name);

    if (id == 0) return false;
    const int n = std::max(1, count);
    for (int i = 0; i < g_Hotbar->slotCount; ++i) {
        HotbarSlot s = g_Hotbar->getSlot(i);
        if (s.blockId == id && s.meta.empty() && stackMeta.empty() && s.count + n <= 64) { g_Hotbar->setSlot(i, id, s.count + n); return true; }
    }
    for (int i = 0; i < g_Hotbar->slotCount; ++i) {
        if (g_Hotbar->getSlot(i).blockId == 0) { g_Hotbar->setSlot(i, id, n, &stackMeta); return true; }
    }
    // Hotbar full: a mod's inventory may take it - on_hotbar_full(name, count) -> true if stored
    if (g_Lua) {
        sol::protected_function hook = (*g_Lua)["on_hotbar_full"];
        if (hook.valid()) {
            auto r = hook(fullName, n);
            if (r.valid() && r.get_type() == sol::type::boolean && r.get<bool>()) return true;
        }
    }
    return false;
}

inline std::string escapeStorage(const std::string& v) {
    std::string o;
    for (char ch : v) {
        if (ch == '\\') o += "\\\\";
        else if (ch == '\n') o += "\\n";
        else if (ch == '\t') o += "\\t";
        else o += ch;
    }
    return o;
}
inline std::string unescapeStorage(const std::string& v) {
    std::string o;
    for (size_t i = 0; i < v.size(); ++i) {
        if (v[i] == '\\' && i + 1 < v.size()) {
            const char n = v[++i];
            o += n == 'n' ? '\n' : n == 't' ? '\t' : n;
        } else {
            o += v[i];
        }
    }
    return o;
}   // rain/snow/sky tint/flashes - decided in Lua (mods/weather)
// Shared values (engine.set_shared): decided by whoever runs the world (singleplayer, the
// host, or the server) and seen by every player. Here: this game's own copy.
inline std::unordered_map<std::string, std::string> g_SharedValues;
inline std::vector<std::string> g_SharedChanged;   // keys to report to on_shared_changed
// Mod messages that stay in this game (singleplayer, or the host's own): for its own
// on_server_message (from engine.send_to_player / send_to_all), and for its own
// on_mod_message (engine.send_to_server while not on someone else's server). Delivered
// once a frame, so a mod's handler never runs inside the call that sent it.
struct LocalModMessage { std::string channel, data; };
inline std::vector<LocalModMessage> g_ModToOwnGame, g_ModToOwnServer;
inline World* g_WorldInstance = nullptr;
// Dimensions (Dimensions.h). The world on screen (g_WorldInstance) is the dimension this game's
// player is in; when hosting, other dimensions with guests in them run in the background here.
inline DimensionWorlds g_DimWorlds;
inline std::string g_WorldDir;           // the open world's folder (its dimensions are inside it)
inline bool g_DimensionSwitched = false; // the main loop throws the old dimension's meshes away
// The world mods' world functions act on: the dimension the code runs in (dims::current() - the
// player, block or entity it's about), which may be a background one when hosting
World* apiWorld();
inline float g_PlaceRepeatSeconds = 0.2f;   // holding right-click places again this often (0 = off)
inline float g_EntityReach = 4.5f;           // how far off a creature or thing can be hit or used (engine.set_entity_reach)
inline float g_BlockReach = 6.0f;            // how far off a block can be dug, placed or used (engine.set_block_reach)
inline FirstPersonView g_FirstPerson;        // the hand / held block in first person (FirstPerson.h)
inline FirstPersonView g_FirstPersonOff;     // the same for the offhand, on the other side (only drawn while something is in it)

// ---- Block light (Light.h) settings, from Lua (sky.set_min_light etc.) ----
struct LightSettings {
    float minLight = 0.02f;          // the darkest anything gets (a sealed cave)
    float brightness = 0.35f;        // the game's: 0 = moody (Minecraft's default), 1 = bright (sky.set_brightness)
    float playerBrightness = 0.5f;   // the player's slider (Settings > Video): 0.5 = the game's choice
    // What's drawn. Below the middle, the player's slider takes the game's brightness down
    // toward moody; above it, the game's look stays and a gamma lift is added on top of the
    // final light (u_Gamma), which also brightens caves and nights - like Minecraft's slider.
    float effectiveBrightness() const {
        if (playerBrightness <= 0.5f) return brightness * (playerBrightness / 0.5f);
        return brightness;
    }
    float gammaLift() const { return playerBrightness > 0.5f ? (playerBrightness - 0.5f) / 0.5f : 0.0f; }
    float blockLightScale = 1.0f;    // strength of torches and other light sources
    bool heldLight = true;           // holding a light source lights up around you
};
inline LightSettings g_LightSettings;

// The light of the item in the player's hand (a torch lights the cave as you walk), as one
// of LightingSystem's moving point lights
struct HeldLight {
    int id = -1;
    void update(const World& w);
};
inline HeldLight g_HeldLight;
inline WorldRenderer* g_WorldRenderer = nullptr;   // client-side drawing of g_WorldInstance

// Multiplayer: the server runs inside this game while hosting; the client while joined.
inline GameServer g_Server;
inline GameClient g_Client;
// Voice chat (VoiceChat.h): the routing (when this game hosts), and this game's microphone and speakers
inline voice::Server g_VoiceServer;
inline voice::Client g_Voice;
inline voice::OpenALVoice g_VoiceAudio;
inline voice::HostQueues g_VoiceHostQueues;
inline std::set<uint16_t> g_VoiceKnown;

// ---- Entities (mobs, dropped items): Entities.h / EntityLua.h ----
// Run here in singleplayer and when hosting; joined to a server, the server runs them and this
// game only draws what it's told (g_Client.entities()).
inline EntityManager g_Entities;
inline EntityLua g_EntityLua;
inline BlockModifiers g_BlockMods;                      // ABMs and LBMs (BlockModifiers.h)
struct EntityVisual {                            // a registered type's looks (loaded once)
    std::shared_ptr<AnimatedModel> model;
    std::shared_ptr<AnimationSet> anims;
    float scale = 1.0f;
    std::string modelRef, texture;               // what it was built from (a per-entity override keeps whichever it doesn't change)
    std::map<std::string, std::string> boneNames;   // armour bone -> this model's bone (def.bone_names)
    std::string handBone;                           // the bone that holds things (def.hand_bone)
};
inline std::map<std::string, EntityVisual> g_EntityVisuals;
// A model / texture chosen for one entity (self:set_model): built on first use, then kept. Defined in EngineLua.cpp.
const EntityVisual* entityVisualFor(const std::string& type, const std::string& model, const std::string& texture);
inline std::map<std::string, std::string> g_ModelReplacements;   // engine.set_model_replacement: this game only
inline std::map<std::string, std::string> g_TextureReplacements; // engine.set_texture_replacement: creature skins, likewise
struct EntityLook {                              // per entity, this game only: animation clock, red flash
    uint8_t hurtCount = 0;
    double hurtUntil = 0.0;
    glm::vec3 pos{0.0f};                         // where it was last seen, and its size (for its "poof")
    float width = 0.6f, height = 1.0f;
    bool item = false;
    std::string anim;
    double animStart = 0.0;
    double animSeen = 0.0;    // when animTime was last moved on
    double animTime = 0.0;    // how far into the animation (so a change of speed does not make it jump)
    bool seen = false;
};
inline std::unordered_map<uint32_t, EntityLook> g_EntityLooks;
class ParticleSystem;
inline ParticleSystem* g_Particles = nullptr;   // the game's particles (made with the GL context)
inline bool entitiesHere() { return g_Client.state() != GameClient::State::Joined; }   // we run them
// The light a model gets where it stands (sunlight - dark in caves and at night - and block
// light), for the model shader's u_LocalLight. Defined below main's helpers.
glm::vec3 modelLightAt(const glm::vec3& pos);

// Drops items into the world: ours to make (singleplayer, hosting), or asked of the server.
// pickupDelay: seconds before anyone can pick it up (Minecraft: 2 for thrown items).
// May this game's player pick items up now? can_pick_up_item(item, count) -> false says no
// (the survival mod: not while dead). Defined further down (needs the Lua state).
bool canPickUpItem(const std::string& item, int count);

inline bool dropItemInWorld(const std::string& item, int count, const glm::vec3& pos, const glm::vec3& vel, float pickupDelay) {
    if (item.empty() || count <= 0 || BlockRegistry::getInstance().getBlockId(toolslua::itemName(item)) == 0) return false;
    if (entitiesHere()) {
        Entity* e = g_Entities.get(g_Entities.dropItem(item, count, pos, vel));
        if (!e) return false;
        e->pickupDelay = pickupDelay;
        return true;
    }
    if (g_Client.state() == GameClient::State::Joined) {
        g_Client.sendDropItem(item, count, pos, false, &vel, pickupDelay);
        return true;
    }
    return false;
}

// The other players in this game's dimension (the ones elsewhere aren't seen, like Minecraft;
// they're still in the player list)
inline const net::PlayerMap& playersHere() {
    const net::PlayerMap& all = g_Server.running() ? g_Server.players() : g_Client.players();
    const std::string mine = g_WorldInstance ? g_WorldInstance->dimension() : std::string();
    bool same = true;
    for (const auto& [id, v] : all) if (v.dimension != mine) { same = false; break; }
    if (same) return all;
    static net::PlayerMap here;
    here.clear();
    for (const auto& [id, v] : all) if (v.dimension == mine) here.emplace(id, v);
    return here;
}

// What to draw and click this frame: ours, or the server's (only this dimension's)
inline std::vector<EntityView> currentEntityViews() {
    std::vector<EntityView> out;
    if (entitiesHere()) {
        out.reserve(g_Entities.all().size());
        const std::string mine = g_WorldInstance ? g_WorldInstance->dimension() : std::string();
        for (const auto& [id, e] : g_Entities.all()) if (!e.removed && e.dimension == mine) out.push_back(g_Entities.view(e));
    } else {
        out.reserve(g_Client.entities().size());
        for (const auto& [id, v] : g_Client.entities()) out.push_back(v);
    }
    return out;
}
// The nearest entity (not a dropped item) the ray hits within maxDist, and how far; 0 = none
inline uint32_t raycastEntities(const glm::vec3& o, const glm::vec3& d, float maxDist, float& dist) {
    if (entitiesHere()) return g_Entities.raycast(o, d, maxDist, &dist);
    uint32_t best = 0;
    dist = maxDist;
    for (const auto& [id, v] : g_Client.entities()) {
        if (v.type == EntityManager::kItemType) continue;
        const float hw = v.width * 0.5f + 0.05f;
        const glm::vec3 mn(v.pos.x - hw, v.pos.y, v.pos.z - hw), mx(v.pos.x + hw, v.pos.y + v.height + 0.05f, v.pos.z + hw);
        float t0 = 0.0f, t1 = dist;
        bool hit = true;
        for (int a = 0; a < 3 && hit; ++a) {
            if (std::fabs(d[a]) < 1e-8f) { if (o[a] < mn[a] || o[a] > mx[a]) hit = false; continue; }
            float ta = (mn[a] - o[a]) / d[a], tb = (mx[a] - o[a]) / d[a];
            if (ta > tb) std::swap(ta, tb);
            t0 = std::max(t0, ta);
            t1 = std::min(t1, tb);
            if (t0 > t1) hit = false;
        }
        if (hit && t0 < dist) { dist = t0; best = id; }
    }
    return best;
}
inline ServerPinger g_Pinger;    // server list: online? description? players?
inline LanScanner g_Lan;         // games hosted on the local network (Multiplayer screen)
inline std::string g_NetError;
inline bool g_NetDisconnected = false;   // the connection ended while we were in the world (shown as the Disconnected screen)
// Why the last world couldn't be opened or was closed (world_select.lua shows it: engine.take_world_error)
inline std::string g_WorldError;
// LOADING timed out but the chunk under the player isn't loaded (e.g. its save file can't be
// read yet): the loading screen says so and offers Esc = back to the menu, while it keeps trying
inline bool g_SpawnChunkWaiting = false;
inline bool g_LoadingBackdrop = false;   // the loading screen has the game's panorama behind it (render_loading gets it as info.backdrop)
inline bool g_ShowDebugInfo = false;   // F3: FPS, ping and multiplayer info in the top-left corner
inline bool g_DebugCombo = false;      // F3 is down and another key has been used with it
inline bool g_AdvancedTooltips = false; // F3+H: games show item ids, durability and such (engine.advanced_tooltips)
inline std::string g_GpuName;          // graphics card in use (shown on F3)
inline float g_Fps = 0.0f;       // frames per second, updated twice a second (shown by /netstats)   // why the last connection failed/ended (shown on the Multiplayer screen)
inline MainMenu* g_MainMenu = nullptr;
// Is there a newer BlockSmith? (UpdateCheck.h - one small version file, read as data). Made once,
// on the first session, and kept for the life of the game.
inline std::unique_ptr<update::Checker> g_Updates;
inline InventorySystem g_Inventory; // Dedicated C++ inventory system instance
inline float g_FieldOfView = 70.0f;
inline FogSettings g_Fog;
// fog.set_veil: a nearer fog a mod lays over the game's own for a while (deep places, smoke, a sandstorm, blindness).
// It only ever shortens the view, and clearing it leaves the game's fog as it was.
struct FogVeil { bool on = false; float start = 0.0f, end = 0.0f, strength = 1.0f; glm::vec3 color{ 0.0f }; };
inline FogVeil g_FogVeil;
// The looks as the mods left them when they loaded. Leaving a world goes back to these, not to the engine's bare defaults:
// rejoining doesn't run the mods again, so anything wiped here (fog range, clouds) would stay wiped.
inline FogSettings g_FogAtLoad;
inline LightSettings g_LightAtLoad;
inline std::map<std::string, CloudLook> g_CloudLooksAtLoad;
inline CloudSettings g_CloudsAtLoad;
inline CloudShape g_CloudShapeAtLoad;
inline UnderwaterSettings g_Underwater;
inline float g_UnderwaterBlend = 0.0f;
inline bool g_Paused = false;   // pause menu open (drawn by pause_menu.lua)

// Loading screen state
inline bool g_SpawnPlaced = false;
inline double g_LoadStartTime = 0.0;
inline double g_LoadBoostUntil = 0.0;      // after loading: faster meshing until then
inline float g_LoadingProgress = 0.0f;
// Problems found while the mods load (a recipe that names an item nobody made, a mod file that failed, a callback that
// stopped...). Shown under the progress bar of the loading screen and kept for the log. Lua: engine.report_load_problem(source, text).
inline std::vector<std::string> g_LoadProblems;   // the first 200 (the rest only counted)
inline int g_LoadProblemCount = 0;
inline void addLoadProblem(const std::string& source, const std::string& text) {
    ++g_LoadProblemCount;
    std::cerr << "[Problem] " << source << ": " << text << std::endl;
    if (g_LoadProblems.size() < 200) g_LoadProblems.push_back(source + ": " + text);
}
// While mods load, Lua can call engine.loading_tick("what it is doing") from a long job: the window is kept alive and the
// loading screen redrawn (set by the session code in main.cpp, empty the rest of the time).
inline std::function<void(const std::string&)> g_LoadingTickFn;
inline std::string g_LoadingStatus;   // second line of the loading screen (e.g. the mod being run)
inline bool g_LoadingTravel = false;          // this wait is a trip to another dimension (loading.lua shows that dimension's own screen)
inline std::string g_LoadingDim, g_LoadingFromDim;   // ...to and from ("" = the overworld)
constexpr int kSpawnReadyRadius = 2;        // chunks around the spawn that must be ready
constexpr int kServerLoadRadius = 3;       // chunks around you that must be ready before you are let into a server (7 x 7)
constexpr double kLoadTimeoutSec = 120.0;   // start anyway after this long
constexpr double kLoadStallSec = 25.0;      // ...or when no chunk has become ready for this long

struct WaterColors {
    glm::vec3 shallow;
    glm::vec3 deep;
};

enum class GameState {
    MENU,
    WORLD_SELECT,   // singleplayer world list (drawn by world_select.lua)
    MODS,           // installed mods list (drawn by mods_menu.lua)
    TEXTURE_PACKS,  // texture pack picker (drawn by texture_packs.lua)
    LANGUAGE,       // language picker (drawn by language_menu.lua)
    SETTINGS,       // settings from the title screen (drawn by settings_menu.lua)
    MULTIPLAYER,    // server list / joining (drawn by multiplayer.lua)
    LOADING,
    PLAYING
};
inline GameState g_CurrentGameState = GameState::MENU;

struct GameInfo {
    std::string folderName;
    std::string title = "Unnamed Game";
    std::string author = "Unknown";
    std::string description = "";
    // Declared in game.conf so the menus know them BEFORE the game's Lua is loaded:
    std::string modes;                 // modes = survival, creative   (the buttons on the New World screen)
    std::string defaultMode;           // default_mode = survival
    bool superflat = false;            // superflat = true             (the game has blocks for a flat world)
    std::string worldOptions;          // world_options = id:Label, id:Label   (on/off switches on the New World screen)
    int autoJump = -1;                 // auto_jump = on | off     (offers the player an Auto-Jump setting, starting on or off)
    std::string font;                  // font = fonts/MyFont.ttf      (a TrueType file in the game's folder: the game's own text font)
};

inline GameInfo parseGameConfig(const fs::path& gameDirPath) {
    GameInfo info;
    info.folderName = gameDirPath.filename().string();

    fs::path confPath = gameDirPath / "game.conf";
    if (!fs::exists(confPath)) {
        confPath = gameDirPath / "mod.conf";
    }
    if (!fs::exists(confPath)) {
        info.title = info.folderName;
        return info;
    }

    bsvfs::ifstream file(confPath);
    std::string line;
    while (std::getline(file, line)) {
        line.erase(0, line.find_first_not_of(" \t\r\n"));
        line.erase(line.find_last_not_of(" \t\r\n") + 1);

        if (line.empty() || line[0] == '#') continue;

        size_t delimiter = line.find('=');
        if (delimiter != std::string::npos) {
            std::string key = line.substr(0, delimiter);
            std::string val = line.substr(delimiter + 1);

            key.erase(0, key.find_first_not_of(" \t"));
            key.erase(key.find_last_not_of(" \t") + 1);
            val.erase(0, val.find_first_not_of(" \t"));
            val.erase(val.find_last_not_of(" \t") + 1);

            if (key == "title" || key == "name") info.title = val;
            else if (key == "author") info.author = val;
            else if (key == "description") info.description = val;
            else if (key == "modes") info.modes = val;
            else if (key == "default_mode") info.defaultMode = val;
            else if (key == "superflat") info.superflat = (val == "true" || val == "1" || val == "yes");
            else if (key == "world_options") info.worldOptions = val;
            else if (key == "font") info.font = val;
            else if (key == "auto_jump") info.autoJump = (val == "on" || val == "true" || val == "1" || val == "yes") ? 1 : 0;
        }
    }
    return info;
}

// Fonts the game's Lua loaded (ui.load_font): handle n is g_LuaFonts[n-1]. g_UiFont is the one ui.draw_text uses now
// (nullptr = the main font). Cleared with the renderer at the end of every session.
inline std::vector<std::unique_ptr<FontRenderer>> g_LuaFonts;
inline FontRenderer* g_UiFont = nullptr;
inline std::string g_GameFontApplied;   // the file the main font was last switched to for a game ("" = the engine's own)

// The file for a game.conf `font =` value: inside the game's folder only (no absolute paths, no ..). "" if none / not a file.
inline std::string gameFontFile(const std::string& folder, const std::string& value) {
    if (folder.empty() || value.empty() || value[0] == '/' || value[0] == '\\' || value.find("..") != std::string::npos ||
        value.find(':') != std::string::npos) return "";
    for (const char* root : { "games", "../../games" }) {
        std::error_code ec;
        const fs::path p = fs::path(root) / folder / value;
        if (fs::is_regular_file(p, ec)) return p.generic_string();
    }
    return "";
}

// The main font for a game: its game.conf `font =` file, else the engine's own (fonts/PixeloidSans.ttf, then the system's).
// Cheap when nothing changes. Called when the game on the title screen changes and when a session starts.
inline bool gameInstalled(const std::string& folder);
inline void applyGameFont(const std::string& folder) {
    if (!g_FontRenderer) return;
    std::string want;
    if (!folder.empty() && gameInstalled(folder)) {
        for (const char* root : { "games", "../../games" }) {
            std::error_code ec;
            if (fs::is_directory(fs::path(root) / folder, ec)) { want = gameFontFile(folder, parseGameConfig(fs::path(root) / folder).font); break; }
        }
    }
    if (want == g_GameFontApplied) return;
    g_GameFontApplied = want;
    if (want.empty()) {
        if (!g_FontRenderer->init("fonts/PixeloidSans.ttf")) g_FontRenderer->init(FontRenderer::systemFonts());
        return;
    }
    if (!g_FontRenderer->init(want)) {
        std::cerr << "[Font] game font " << want << " couldn't be used - keeping the current font" << std::endl;
    }
}

inline std::vector<GameInfo> getAvailableGames() {
    std::vector<GameInfo> games;
    std::string gamesDir = "games";
    if (!fs::exists(gamesDir) && fs::exists("../../games")) gamesDir = "../../games";

    if (fs::exists(gamesDir)) {
        for (const auto& entry : fs::directory_iterator(gamesDir)) {
            if (entry.is_directory()) {
                fs::path confPath = entry.path() / "game.conf";
                if (fs::exists(confPath) || fs::exists(entry.path() / "mod.conf")) {
                    games.push_back(parseGameConfig(entry.path()));
                }
            }
        }
    }

    if (games.empty()) {
        games.push_back({"craft_and_ruin", "Craft & Ruin", "Brandon", "Default Voxel Survival Game"});
    }
    return games;
}

// Is this game installed: a folder of that name in games/ (the same rule the title screen uses
// to list the games you can pick)
inline bool gameInstalled(const std::string& folder) {
    if (folder.empty() || folder == "." || folder == ".." || folder.find('/') != std::string::npos ||
        folder.find('\\') != std::string::npos || folder.find(':') != std::string::npos) return false;
    std::error_code ec;
    for (const char* root : { "games", "../../games" }) {
        if (fs::is_directory(fs::path(root) / folder, ec)) return true;
    }
    return false;
}

inline std::vector<std::string> getAvailableWorlds() {
    std::vector<std::string> worlds;
    std::string savesDir = "saves";
    if (!fs::exists(savesDir) && fs::exists("../../saves")) savesDir = "../../saves";

    if (fs::exists(savesDir)) {
        for (const auto& entry : fs::directory_iterator(savesDir)) {
            if (entry.is_directory()) {
                worlds.push_back(entry.path().filename().string());
            }
        }
    }
    if (worlds.empty()) worlds.push_back("world_alpha");
    return worlds;
}

// ===========================================================================
// World saves
//   saves/<name>/world.dat      seed, player position/look, hotbar (text key=value)
//   saves/<name>/chunks/*.bin   chunks that were changed (written by World)
// ===========================================================================

inline Player* g_PlayerInstance = nullptr;
// Server-side mod events and functions (ServerLuaApi.h): on_player_join, can_edit_block,
// engine.get_online_players... - the same as on the dedicated server
inline ServerLuaApi g_ServerApi;
inline bool g_PendingWorldOpen = false;          // open g_ActiveWorldName at the start of LOADING
// Playing a world that needs other mods (or another game) than the ones loaded: the session ends,
// everything mods made is thrown away and loaded again for that world, and it opens - all behind
// the loading screen, in the same window (see main)
struct ReloadRequest {
    bool pending = false;
    std::string world;   // open this world once the mods are loaded ("" = back to the title screen)
    std::string game;
};
inline ReloadRequest g_Reload;
// A server to join once the selected game's mods are loaded ("" = none): engine.join_server, main
inline std::string g_JoinAfterReload;
inline int g_SessionGeneration = 0;              // goes up with every reload (caches of the old mods check it)
inline double g_LastAutosave = 0.0;
inline double g_SavingShownUntil = 0.0;   // the "Saving world" mark in the corner stays until then
constexpr double kAutosaveSeconds = 120.0;

inline fs::path savesRoot() {
    if (!fs::exists("saves") && fs::exists("../../saves")) return fs::path("../../saves");
    return fs::path("saves");
}

inline uint32_t randomSeed() {
    std::random_device rd;
    return rd() ^ (rd() << 16);
}

// Empty -> random. Otherwise as api/WorldSeed.h reads it (Java's way).
inline uint64_t seedFromText(std::string t) {
    while (!t.empty() && std::isspace(static_cast<unsigned char>(t.back()))) t.pop_back();
    while (!t.empty() && std::isspace(static_cast<unsigned char>(t.front()))) t.erase(t.begin());
    if (t.empty()) return randomSeed();
    return worldseed::fromText(t);
}

// Keeps letters, digits, spaces, '-' and '_' so the name is a safe folder name.
inline std::string sanitizeWorldName(const std::string& raw) {
    std::string out;
    for (unsigned char c : raw) {
        if (std::isalnum(c) || c == ' ' || c == '-' || c == '_') out.push_back(static_cast<char>(c));
    }
    while (!out.empty() && out.back() == ' ') out.pop_back();
    while (!out.empty() && out.front() == ' ') out.erase(out.begin());
    if (out.empty()) out = "New World";
    if (out.size() > 32) out.resize(32);
    return out;
}

struct WorldMeta {
    bool valid = false;
    uint64_t seed = 0;
    bool hasPlayer = false;
    glm::vec3 position{0.0f};
    float yaw = 0.0f, pitch = 0.0f;
    std::vector<std::pair<std::string, int>> hotbar;   // block name ("" = empty), count
    std::vector<std::string> hotbarMeta;               // each stack's data ("" = none)
    std::string offhandName, offhandMeta;              // the offhand slot ("" = empty): "offhand=<name> <count> [meta]"
    int offhandCount = 0;
    std::string game;                                  // games/<folder> this world belongs to ("" = older save)
    std::string timeLine;                              // "time=<days> <speed>" (DayTime.h), "" = new
    std::string dimension;                             // where the player is ("" = the overworld)
};

inline bool readWorldMeta(const fs::path& file, WorldMeta& meta) {
    bsvfs::ifstream in(file);
    if (!in) return false;

    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        const size_t eq = line.find('=');
        if (eq == std::string::npos) continue;

        const std::string key = line.substr(0, eq);
        std::istringstream val(line.substr(eq + 1));

        if (key == "seed") {
            long long typed = 0;
            val >> typed;
            meta.seed = static_cast<uint64_t>(typed);
            meta.valid = !val.fail();
        } else if (key == "player") {
            val >> meta.position.x >> meta.position.y >> meta.position.z;
            meta.hasPlayer = !val.fail();
        } else if (key == "look") {
            val >> meta.yaw >> meta.pitch;
        } else if (key == "game") {
            meta.game = line.substr(eq + 1);
        } else if (key == "time") {
            meta.timeLine = line;
        } else if (key == "dimension") {
            meta.dimension = line.substr(eq + 1);
            if (!dims::validName(meta.dimension) || meta.dimension == dims::kOverworld) meta.dimension.clear();
        } else if (key == "offhand") {
            std::string name, stackMeta;
            int count = 0;
            val >> name >> count >> stackMeta;
            if (name != "-" && count > 0) { meta.offhandName = name; meta.offhandCount = count; meta.offhandMeta = stackMeta; }
        } else if (key.rfind("hotbar", 0) == 0) {
            const int idx = std::atoi(key.c_str() + 6);
            std::string name;
            int count = 0;
            std::string stackMeta;
            val >> name >> count >> stackMeta;
            if (idx >= 1 && idx <= 64) {
                if (static_cast<int>(meta.hotbar.size()) < idx) meta.hotbar.resize(idx);
                if (static_cast<int>(meta.hotbarMeta.size()) < idx) meta.hotbarMeta.resize(idx);
                meta.hotbar[idx - 1] = { name == "-" ? "" : name, count };
                meta.hotbarMeta[idx - 1] = stackMeta;
            }
        }
    }
    return meta.valid;
}

// withHotbar: write the hotbar that's on screen now. Only for the world being played - a world
// that is just being created must not get it (that was the hotbar of the last world played, so
// every new world started with the previous world's items).
inline bool writeWorldMeta(const fs::path& file, uint64_t seed, const Player* player, const std::string& game,
                    bool withHotbar = true) {
    std::error_code ec;
    fs::create_directories(file.parent_path(), ec);
    const fs::path tmp = file.string() + ".tmp";

    {
        std::ofstream out(tmp, std::ios::trunc);
        if (!out) return false;
        out << std::fixed << std::setprecision(3);
        out << "version=1\n";
        if (!game.empty()) out << "game=" << game << "\n";
        out << "seed=" << worldseed::toText(seed) << "\n";
        if (player) {
            out << "player=" << player->position.x << " " << player->position.y << " " << player->position.z << "\n";
            out << "look=" << player->yaw << " " << player->pitch << "\n";
            // the dimension they're in (the overworld isn't written: older games read the file too)
            if (g_WorldInstance && !g_WorldInstance->dimension().empty()) out << "dimension=" << g_WorldInstance->dimension() << "\n";
        }
        // The time of day: only for the world being played (a new world starts in the morning)
        if (g_LightingSystem && withHotbar) out << g_LightingSystem->clock.saveLine() << "\n";
        if (g_Hotbar && withHotbar) {
            for (int i = 0; i < g_Hotbar->slotCount; ++i) {
                const HotbarSlot s = g_Hotbar->getSlot(i);
                const std::string name = s.blockId ? BlockRegistry::getInstance().getBlock(s.blockId).name : "-";
                out << "hotbar" << (i + 1) << "=" << name << " " << (s.blockId ? s.count : 0);
                if (s.blockId && !s.meta.empty()) out << " " << s.meta;
                out << "\n";
            }
            const HotbarSlot oh = g_Hotbar->getOffhand();
            if (oh.blockId && oh.count > 0) {
                out << "offhand=" << BlockRegistry::getInstance().getBlock(oh.blockId).name << " " << oh.count;
                if (!oh.meta.empty()) out << " " << oh.meta;
                out << "\n";
            }
        }
        if (!out) return false;
    }

    if (!replaceFile(tmp, file, ec)) {   // the old file stays as it was
        std::cerr << "[Save] Could not replace " << file.string() << ": " << ec.message() << std::endl;
        return false;
    }
    return true;
}

// Writes changed chunks + world.dat for the world that is currently open.
inline void saveCurrentWorld() {
    World* w = g_WorldInstance;
    if (!w || w->saveDirectory().empty() || g_WorldDir.empty()) return;

    g_SavingShownUntil = glfwGetTime() + 2.0;
    // Every dimension's chunks (the one we're in, and any running in the background)
    const int written = w->saveAll() + g_DimWorlds.saveAll();
    g_BlockMods.saveDimension(w->dimension(), w->saveDirectory());
    g_DimWorlds.forEach([](const std::string& d, World& dw) { g_BlockMods.saveDimension(d, dw.saveDirectory()); });
    // (the world's own files are in its folder, whichever dimension we're in)
    if (entitiesHere() && !g_Entities.save(g_WorldDir, [](Entity& e) { g_EntityLua.saveData(e); })) {
        std::cerr << "[Save] Could not save entities.txt" << std::endl;
    }
    {
        std::ofstream f(fs::path(g_WorldDir) / "mod_storage.txt");
        for (const auto& [k, v] : g_ModStorage) f << escapeStorage(k) << '\t' << escapeStorage(v) << '\n';
        g_ModStorageDirty = false;
    }
    const bool metaOk = writeWorldMeta(fs::path(g_WorldDir) / "world.dat", w->seed(),
                                       g_PlayerInstance, g_LoadedGameFolder);
    std::cout << "[Save] Saved '" << g_ActiveWorldName << "' (" << written << " changed chunks"
              << (metaOk ? "" : ", world.dat FAILED") << ")" << std::endl;
}

// This game's own player goes to another dimension (singleplayer, or the host): the dimension
// it leaves is saved (and keeps running in the background while guests are there), the one it
// goes to is loaded into the world on screen. Like Minecraft's, the trip shows a short wait
// while the new dimension's chunks arrive. False: joined to someone else's server (that server
// decides), or no such dimension.
inline World* apiWorld() {
    if (!g_WorldInstance) return nullptr;
    const std::string& d = dims::current();
    if (d == g_WorldInstance->dimension() || g_Client.active()) return g_WorldInstance;   // (joined: only ours)
    if (World* w = g_DimWorlds.get(d)) return w;
    return g_WorldInstance;
}

extern GameServer g_Server;
extern ServerLuaApi g_ServerApi;
std::string playerName();
inline bool changeLocalDimension(sol::state& lua, const std::string& toIn, const glm::vec3& pos) {
    World* w = g_WorldInstance;
    if (!w || !g_PlayerInstance || g_Client.active()) return false;
    const std::string to = DimensionWorlds::norm(toIn);
    if (!to.empty() && !dims::Registry::get().has(to)) return false;
    if (!std::isfinite(pos.x) || !std::isfinite(pos.y) || !std::isfinite(pos.z)) return false;
    const std::string from = w->dimension();
    g_PlayerInstance->velocity = glm::vec3(0.0f);
    if (to == from) { g_PlayerInstance->position = pos; return true; }

    // 1. The dimension we leave: everything changed in it goes to disk
    w->finishMoves();
    structure::runMoveCallbacks(lua, *w);
    w->saveAll();
    if (!g_WorldDir.empty()) g_BlockMods.saveDimension(from, w->saveDirectory());
    // 2. The one we go to: if it was running in the background (guests there), it's saved and
    //    taken over by the world on screen (which reads those chunks back from disk)
    if (World* bg = g_DimWorlds.find(to); bg && bg != w) g_DimWorlds.unload(to);
    // 3. The world on screen becomes that dimension
    w->reset();
    w->setDimension(to);
    if (!g_WorldDir.empty()) {
        std::error_code ec;
        const fs::path dir = fs::path(g_WorldDir) / dims::folderOf(to);
        fs::create_directories(dir / "chunks", ec);
        w->setSaveDirectory(dir.string());
        g_BlockMods.loadDimension(to, dir.string());
    }
    if (g_Server.running()) w->setRecordChanges(true);
    // 4. Guests still in the dimension we left: it runs on in the background for them
    if (g_Server.running()) {
        for (const auto& p : g_Server.playerPlaces()) {
            if (p.dimension == from) { g_DimWorlds.get(from); break; }
        }
    }
    g_PlayerInstance->position = pos;
    g_Dig = DigState{};
    dims::currentRef() = to;
    g_DimensionSwitched = true;
    if (g_Server.running()) g_Server.setHostDimension(to);
    std::cout << "[Dimension] " << playerName() << ": " << (from.empty() ? std::string(dims::kOverworld) : from)
              << " -> " << (to.empty() ? std::string(dims::kOverworld) : to) << std::endl;
    g_ServerApi.dimensionChanged(playerName(), from, to);
    return true;
}

// Can this world be played with the game that is currently loaded?
// Older saves without a "game=" line belong to whichever game opens them first.
inline bool worldBelongsToLoadedGame(const WorldMeta& meta, std::string* why = nullptr) {
    if (meta.game.empty() || meta.game == g_LoadedGameFolder) return true;
    if (why) *why = "This world was made with '" + meta.game + "', but '" + g_LoadedGameFolder + "' is loaded.";
    return false;
}

inline std::string worldGame(const std::string& world) {
    WorldMeta meta;
    if (!world.empty() && readWorldMeta(savesRoot() / world / "world.dat", meta) && !meta.game.empty()) return meta.game;
    return g_ActiveGameFolder;
}

inline bool canPickUpItem(const std::string& item, int count) {
    if (!gamemodes::local().can_pickup) return false;
    if (!g_Lua) return true;
    sol::protected_function hook = (*g_Lua)["can_pick_up_item"];
    if (!hook.valid()) return true;
    auto r = hook(toolslua::itemName(item), count);
    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] can_pick_up_item: " << err.what() << std::endl; return true; }
    return !(r.get_type() == sol::type::boolean && !r.get<bool>());
}

inline glm::vec3 modelLightAt(const glm::vec3& pos) {
    if (!g_WorldInstance) return glm::vec3(1.0f);
    const uint16_t l = g_WorldInstance->getLightAt(glm::ivec3(glm::floor(pos)));
    auto curve = [](int level) {          // the world shader's brightness curve (lightCurve)
        const float x = std::clamp(level / 15.0f, 0.0f, 1.0f);
        const float v = x / (4.0f - 3.0f * x);
        const float inv = 1.0f - v;
        return 1.0f - inv * inv * inv * inv;
    };
    float daylight = 1.0f;                // as the world shader: dimmer at night
    if (g_LightingSystem) daylight = std::clamp(g_LightingSystem->getSunDirection().y * 0.6f + 0.4f, 0.28f, 1.0f);
    const glm::vec3 sun(curve(light::sky(l)) * daylight);
    const glm::vec3 block = glm::vec3(curve(light::red(l)), curve(light::green(l)), curve(light::blue(l))) * g_LightSettings.blockLightScale;
    glm::vec3 lit = glm::vec3(1.0f) - (glm::vec3(1.0f) - sun) * (glm::vec3(1.0f) - glm::min(block, glm::vec3(1.0f)));
    // (a dimension may never get fully dark, the Nether say: creatures there follow the ground around them)
    return glm::max(lit, glm::vec3(std::max({ 0.1f, g_LightSettings.minLight, g_WorldInstance->dimensionType().ambientLight })));
}

// Opens g_ActiveWorldName: creates it if new, otherwise restores seed, player and hotbar.
// Returns false (and opens nothing) if the world belongs to a different game.
// ---------------------------------------------------------------------------
// World thumbnails: saves/<world>/thumbnail.png, a picture of the world for the world list.
// Taken from the game view (before the hand and HUD are drawn) when the game is paused, and
// a few seconds after a world first opens if it has none yet.
// ---------------------------------------------------------------------------
inline bool g_ThumbnailWanted = false;       // take one this frame
inline bool g_ThumbnailChecked = false;      // (the "has none yet" check, once per opened world)
inline double g_WorldOpenedAt = 0.0;
// The picture is only taken when the player leaves: "Quit to Title" or closing the game. The quit is held back
// one frame so the thumbnail can be read from a finished frame (reading it costs a few hundred ms on Vulkan,
// which used to show as a stall every time the pause menu opened or every 5 minutes).
//   0 = nothing pending, 1 = quit asked for, waiting for the frame to be drawn, 2 = frame taken: do the quit now
inline int g_ThumbQuit = 0;
inline bool g_ThumbQuitIsClose = false;      // (true: closing the window / Quit Game; false: Quit to Title)
inline bool g_ThumbQuitDone = false;        // (set while the held-back quit_to_menu runs again)
inline int g_ThumbQuitWaited = 0;            // (frames waited: gives up after a few so a quit can never hang)
inline double g_LastThumbnailAt = 0.0;      // (while playing, the picture is refreshed every few minutes)

// A plain PNG (8-bit RGB, deflate "stored" blocks: no compression library needed)
inline bool writePngRGB(const fs::path& file, const std::vector<uint8_t>& rgb, int w, int h) {
    auto crc32 = [](const uint8_t* d, size_t n, uint32_t c = 0xFFFFFFFFu) {
        for (size_t i = 0; i < n; ++i) {
            c ^= d[i];
            for (int k = 0; k < 8; ++k) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u)));
        }
        return c;
    };
    auto be32 = [](std::vector<uint8_t>& v, uint32_t x) {
        v.push_back(uint8_t(x >> 24)); v.push_back(uint8_t(x >> 16)); v.push_back(uint8_t(x >> 8)); v.push_back(uint8_t(x));
    };
    std::vector<uint8_t> raw;                       // each row: filter byte 0, then the pixels
    raw.reserve(static_cast<size_t>(h) * (w * 3 + 1));
    for (int y = 0; y < h; ++y) {
        raw.push_back(0);
        raw.insert(raw.end(), rgb.begin() + static_cast<size_t>(y) * w * 3, rgb.begin() + static_cast<size_t>(y + 1) * w * 3);
    }
    std::vector<uint8_t> z = { 0x78, 0x01 };        // zlib header, then stored blocks of up to 65535
    for (size_t pos = 0; pos < raw.size() || pos == 0;) {
        const size_t len = std::min<size_t>(65535, raw.size() - pos);
        const bool last = pos + len >= raw.size();
        z.push_back(last ? 1 : 0);
        z.push_back(uint8_t(len)); z.push_back(uint8_t(len >> 8));
        z.push_back(uint8_t(~len)); z.push_back(uint8_t(~len >> 8));
        z.insert(z.end(), raw.begin() + pos, raw.begin() + pos + len);
        pos += len;
        if (last) break;
    }
    uint32_t a = 1, b = 0;                          // adler32
    for (uint8_t c : raw) { a = (a + c) % 65521; b = (b + a) % 65521; }
    be32(z, (b << 16) | a);

    std::vector<uint8_t> png = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' };
    auto chunk = [&](const char* type, const std::vector<uint8_t>& data) {
        be32(png, static_cast<uint32_t>(data.size()));
        std::vector<uint8_t> td(type, type + 4);
        td.insert(td.end(), data.begin(), data.end());
        png.insert(png.end(), td.begin(), td.end());
        be32(png, crc32(td.data(), td.size()) ^ 0xFFFFFFFFu);
    };
    std::vector<uint8_t> ihdr;
    be32(ihdr, static_cast<uint32_t>(w)); be32(ihdr, static_cast<uint32_t>(h));
    ihdr.insert(ihdr.end(), { 8, 2, 0, 0, 0 });    // 8 bits, RGB
    chunk("IHDR", ihdr);
    chunk("IDAT", z);
    chunk("IEND", {});
    const fs::path tmp = file.string() + ".tmp";
    {
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (!out) return false;
        out.write(reinterpret_cast<const char*>(png.data()), static_cast<std::streamsize>(png.size()));
        if (!out) return false;
    }
    std::error_code ec;
    return replaceFile(tmp, file, ec);
}

// Reads the frame being drawn (width x height pixels) and saves a 320x180 thumbnail of its
// middle (16:9) for the world being played
inline void saveWorldThumbnail(int width, int height) {
    if (g_ActiveWorldName.empty() || width < 16 || height < 16) return;
    const fs::path dir = savesRoot() / g_ActiveWorldName;
    std::error_code ec;
    if (!fs::is_directory(dir, ec)) return;
    std::vector<uint8_t> frame(static_cast<size_t>(width) * height * 3);
    rhi::readScreenRGB(width, height, frame.data());
    // The biggest 16:9 area in the middle, shrunk to 320x180 by averaging
    const int TW = 320, TH = 180;
    int cw = width, ch = width * 9 / 16;
    if (ch > height) { ch = height; cw = height * 16 / 9; }
    const int ox = (width - cw) / 2, oy = (height - ch) / 2;
    std::vector<uint8_t> out(static_cast<size_t>(TW) * TH * 3);
    for (int ty = 0; ty < TH; ++ty) {
        const int y0 = oy + ty * ch / TH, y1 = std::max(y0 + 1, oy + (ty + 1) * ch / TH);
        for (int tx = 0; tx < TW; ++tx) {
            const int x0 = ox + tx * cw / TW, x1 = std::max(x0 + 1, ox + (tx + 1) * cw / TW);
            uint32_t sum[3] = { 0, 0, 0 }, n = 0;
            for (int y = y0; y < y1; y += std::max(1, (y1 - y0) / 3)) {
                for (int x = x0; x < x1; x += std::max(1, (x1 - x0) / 3)) {
                    const uint8_t* p = &frame[(static_cast<size_t>(y) * width + x) * 3];
                    sum[0] += p[0]; sum[1] += p[1]; sum[2] += p[2]; ++n;
                }
            }
            uint8_t* o = &out[(static_cast<size_t>(TH - 1 - ty) * TW + tx) * 3];   // (GL reads bottom-up)
            for (int c = 0; c < 3; ++c) o[c] = static_cast<uint8_t>(sum[c] / std::max(1u, n));
        }
    }
    if (writePngRGB(dir / "thumbnail.png", out, TW, TH)) {
        std::cout << "[World] Thumbnail saved for '" << g_ActiveWorldName << "'" << std::endl;
    }
}

// "Just now", "5 minutes ago", "Yesterday", "3 days ago"...
inline std::string playedAgo(fs::file_time_type when) {
    const auto secs = std::chrono::duration_cast<std::chrono::seconds>(fs::file_time_type::clock::now() - when).count();
    if (secs < 90) return "Just now";
    const long long mins = secs / 60, hours = mins / 60, days = hours / 24;
    if (mins < 60) return std::to_string(mins) + " minutes ago";
    if (hours < 24) return hours == 1 ? "An hour ago" : std::to_string(hours) + " hours ago";
    if (days < 2) return "Yesterday";
    if (days < 31) return std::to_string(days) + " days ago";
    if (days < 62) return "Last month";
    return std::to_string(days / 30) + " months ago";
}

inline bool openActiveWorld(World& world, Player& player) {
    const fs::path dir = savesRoot() / g_ActiveWorldName;

    WorldMeta meta;
    const bool existing = readWorldMeta(dir / "world.dat", meta);

    std::string why;
    if (existing && !worldBelongsToLoadedGame(meta, &why)) {
        std::cerr << "[World] Refusing to open '" << g_ActiveWorldName << "': " << why << std::endl;
        return false;
    }

    std::error_code ec;
    fs::create_directories(dir / "chunks", ec);

    world.reset();
    g_ThumbnailChecked = false;          // (a new world gets its first thumbnail after a few seconds)
    g_WorldOpenedAt = glfwGetTime();
    g_LastThumbnailAt = g_WorldOpenedAt;
    g_SharedValues.clear();   // shared values (weather...) belong to a world
    g_SharedChanged.clear();
    g_ModToOwnGame.clear();
    g_ModToOwnServer.clear();
    g_ModStorage.clear();     // so does mod storage
    {
        bsvfs::ifstream f(dir / "mod_storage.txt");
        std::string line;
        while (std::getline(f, line)) {
            const size_t tab = line.find('\t');
            if (tab != std::string::npos) g_ModStorage[unescapeStorage(line.substr(0, tab))] = unescapeStorage(line.substr(tab + 1));
        }
    }
    publishWorldGenStorage();   // (the generator threads read the world's options from this)
    g_Dig = DigState{};
    g_DimWorlds.unloadAll();
    g_WorldDir = dir.string();
    publishWorldGenDir(g_WorldDir);
    g_DimWorlds.primary = &world;
    g_DimWorlds.worldDir = g_WorldDir;
    if (!g_WorldDir.empty()) chunktickets::Registry::get().setFile((fs::path(g_WorldDir) / "chunk_tickets.txt").string());   // v66
    // The dimension the player was in (one no longer registered: back to the overworld spawn)
    std::string dimension = meta.dimension;
    if (!dimension.empty() && !dims::Registry::get().has(dimension)) {
        std::cout << "[World] The dimension '" << dimension << "' isn't there any more: back to the overworld" << std::endl;
        dimension.clear();
        meta.hasPlayer = false;
    }
    world.setDimension(dimension);
    dims::currentRef() = dimension;
    if (dimension.empty()) world.setSaveDirectory(dir.string());
    else {
        fs::create_directories(dir / dims::folderOf(dimension) / "chunks", ec);
        world.setSaveDirectory((dir / dims::folderOf(dimension)).string());
    }
    world.setSeed(existing ? meta.seed : randomSeed());

    // The time of day carries on where it was (a new world: morning)
    if (g_LightingSystem) {
        g_LightingSystem->clock = DayClock{};
        g_LightingSystem->customTimeOfDay = -1.0f;
        if (!meta.timeLine.empty()) g_LightingSystem->clock.loadLine(meta.timeLine);
    }

    // Hotbar: empty, then restore what was saved
    if (g_Hotbar) {
        for (int i = 0; i < g_Hotbar->slotCount; ++i) g_Hotbar->setSlot(i, 0, 0);
        for (size_t i = 0; i < meta.hotbar.size() && static_cast<int>(i) < g_Hotbar->slotCount; ++i) {
            const auto& entry = meta.hotbar[i];
            if (entry.first.empty()) continue;
            const BlockId id = BlockRegistry::getInstance().getBlockId(entry.first);

            if (id != 0) {
                const std::string stackMeta = i < meta.hotbarMeta.size() ? meta.hotbarMeta[i] : std::string();
                g_Hotbar->setSlot(static_cast<int>(i), id, entry.second > 0 ? entry.second : 64, &stackMeta);
            }
        }
        g_Hotbar->setOffhand(0, 0);
        if (!meta.offhandName.empty()) {
            const BlockId oid = BlockRegistry::getInstance().getBlockId(meta.offhandName);
            if (oid != 0) g_Hotbar->setOffhand(oid, meta.offhandCount, &meta.offhandMeta);
        }
    }

    // Player: saved position, or a fresh spawn (LOADING finds the ground)
    if (existing && meta.hasPlayer) {
        player.position = meta.position;
        player.yaw = meta.yaw;
        player.pitch = meta.pitch;
        g_SpawnPlaced = true;
    } else {
        player.position = glm::vec3(8.0f, 100.0f, 8.0f);
        g_SpawnPlaced = false;
    }

    // Which chunks the once-only LBMs have already been through
    g_BlockMods.loadWorld(dir.string());
    if (!dimension.empty()) g_BlockMods.loadDimension(dimension, world.saveDirectory());

    // Its mobs and dropped items (their mods' on_spawn gets what on_save gave them)
    g_EntityLua.reset();
    g_EntityLooks.clear();
    {
        const int n = g_Entities.load(dir.string());
        g_EntityLua.activateAll();
        if (n > 0) std::cout << "[World] " << n << " entities" << std::endl;
    }

    // Make sure the seed is on disk straight away
    // (also stamps older saves with the game that opened them)
    writeWorldMeta(dir / "world.dat", world.seed(), (existing && meta.hasPlayer) ? &player : nullptr,
                   g_LoadedGameFolder);
    g_LastAutosave = glfwGetTime();

    std::cout << "[World] " << (existing ? "Loaded" : "Created") << " world '" << g_ActiveWorldName
              << "' (seed " << worldseed::toText(world.seed()) << ", game " << g_LoadedGameFolder << ")" << std::endl;
    return true;
}

// ---- Reloading the mods while playing (/reload, engine.reload_mods, auto_reload_mods) -----------
// The world is saved, every mod starts again from scratch (the same as when a world with other
// mods opens), and the world opens again where you were. Only in a world that's yours: not on
// someone else's server, and not while guests are on a LAN game you host.
inline std::string g_ReloadNote;                 // said in chat once the world is open again
extern GameServer g_Server;
extern std::string g_LoadedGameFolder;
inline bool requestModReload(std::string& why, const std::string& note) {
    if (g_Reload.pending) { why = "Already reloading"; return false; }
    if (g_Client.active()) { why = "You're on someone else's server: only its owner can reload its mods"; return false; }
    if (g_Server.running() && g_Server.playerCount() > 1) { why = "Players are connected to your game: reload when they've left"; return false; }
    if (g_CurrentGameState != GameState::PLAYING || g_ActiveWorldName.empty()) { why = "Not in a world"; return false; }
    std::cout << "[Mods] Reloading the mods (" << note << ")" << std::endl;
    std::cout << "[ReloadDiag] accepted world='" << g_ActiveWorldName << "' game='" << g_LoadedGameFolder << "'" << std::endl; std::cout.flush();
    g_Reload = ReloadRequest{ true, g_ActiveWorldName, g_LoadedGameFolder };
    g_ReloadNote = "Mods reloaded (" + note + ")";
    return true;
}

// Watches the mod folders while you play (settings.txt: auto_reload_mods = true): saving a mod's
// Lua file, picture, sound or model reloads the mods by itself, once the files have stopped
// changing (an editor saving several files counts once).
std::vector<fs::path> modWatchRoots();
struct ModWatchSnapshot {
    uint64_t fingerprint = 1469598103934665603ull;
    std::string newest;
};

inline ModWatchSnapshot modWatchSnapshot() {
    static const std::set<std::string> kExt = {
        ".lua", ".png", ".jpg", ".jpeg", ".ogg", ".wav", ".json", ".bbmodel", ".obj", ".b3d"
    };
    ModWatchSnapshot snapshot;
    fs::file_time_type newestTime{};
    bool haveNewest = false;
    for (const fs::path& root : modWatchRoots()) {
        std::error_code ec;
        for (auto it = fs::recursive_directory_iterator(root, fs::directory_options::skip_permission_denied, ec);
             it != fs::recursive_directory_iterator(); it.increment(ec)) {
            if (ec) break;
            const fs::path& p = it->path();
            const std::string name = p.filename().string();
            if (it->is_directory(ec)) {
                if (name == "_storage" || name == "_server" || name == "cache" || (!name.empty() && name[0] == '.')) it.disable_recursion_pending();
                continue;
            }
            std::string ext = p.extension().string();
            for (auto& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (!kExt.count(ext) && name != "mod.conf") continue;
            const auto t = it->last_write_time(ec);
            if (ec) continue;
            const uint64_t h = std::hash<std::string>{}(p.generic_string()) ^
                               static_cast<uint64_t>(t.time_since_epoch().count());
            snapshot.fingerprint = (snapshot.fingerprint ^ h) * 1099511628211ull;
            if (!haveNewest || t > newestTime) { newestTime = t; snapshot.newest = name; haveNewest = true; }
        }
    }
    return snapshot;
}

inline uint64_t g_ModWatchBaseline = 0;
inline int g_ModWatchBaselineGeneration = -1;

inline void initializeModWatchBaseline() {
    g_ModWatchBaseline = modWatchSnapshot().fingerprint;
    g_ModWatchBaselineGeneration = g_SessionGeneration;
}

inline void watchModFiles(double now) {
    static int gen = -1;
    static double nextScan = 0.0, changedAt = -1.0;
    static uint64_t pending = 0;
    static std::string changedFile;
    if (gen != g_SessionGeneration) { gen = g_SessionGeneration; changedAt = -1.0; nextScan = 0.0; }
    if (g_ModWatchBaselineGeneration != g_SessionGeneration) return;
    if (now < nextScan || g_Reload.pending) return;
    nextScan = now + 1.0;
    const ModWatchSnapshot snapshot = modWatchSnapshot();
    if (snapshot.fingerprint == g_ModWatchBaseline) { changedAt = -1.0; return; }
    if (changedAt < 0.0 || snapshot.fingerprint != pending) {
        changedAt = now; pending = snapshot.fingerprint; changedFile = snapshot.newest; return;
    }
    if (now - changedAt < 0.6) return;                                  // (still being saved)
    g_ModWatchBaseline = snapshot.fingerprint;
    std::string why;
    if (!requestModReload(why, changedFile + " changed") && g_ChatSystem)
        g_ChatSystem->addMessage("[Mods] " + changedFile + " changed, but can't reload: " + why, glm::vec3(1.0f, 0.8f, 0.4f));
}

// Switches to the loading screen; the world itself is opened from the main loop.
std::string worldGame(const std::string& world);
std::set<std::string> resolveGlobalMods(const std::string& game, const std::string& world);
extern std::set<std::string> g_LoadedGlobalMods;

extern bool g_HudHidden;

inline void beginLoadingWorld(GLFWwindow* win) {
    // Every world starts with the HUD showing (F1 hides it only until you leave that world)
    g_HudHidden = false;
    // This world runs other mods (or is another game's): load those first, then open it
    const std::string game = worldGame(g_ActiveWorldName);
    if (!g_Reload.pending && (g_MenuOnlySession || game != g_LoadedGameFolder || resolveGlobalMods(game, g_ActiveWorldName) != g_LoadedGlobalMods)) {
        std::cout << "[Mods] '" << g_ActiveWorldName << "' needs other mods than the ones loaded: reloading for it" << std::endl;
        g_Reload = ReloadRequest{ true, g_ActiveWorldName, game };
    }
    g_CurrentGameState = GameState::LOADING;
    g_PendingWorldOpen = true;
    g_SpawnPlaced = false;
    g_LoadStartTime = glfwGetTime();
    g_LoadingProgress = 0.0f;
    g_LoadingTravel = false;
    g_Paused = false;
    glfwSetInputMode(win, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
}

struct SavedWorldInfo {
    std::string name;
    std::string seed;
    std::string game;
    std::string gameMode;   // "world:game_mode" from its mod storage ("" = not set)
    std::map<std::string, std::string> options;   // every "world:<id>" it was made with
    fs::file_time_type lastPlayed;
};

// The options a world was made with: its mod storage's "world:<id>" values, by id
inline std::map<std::string, std::string> readWorldOptions(const fs::path& worldDir) {
    std::map<std::string, std::string> out;
    bsvfs::ifstream f(worldDir / "mod_storage.txt");
    std::string line;
    while (std::getline(f, line)) {
        const size_t tab = line.find('\t');
        if (tab == std::string::npos) continue;
        const std::string key = unescapeStorage(line.substr(0, tab));
        if (key.rfind("world:", 0) == 0 && out.size() < 64) out[key.substr(6)] = unescapeStorage(line.substr(tab + 1));
    }
    return out;
}

// One value from a world's mod storage (saves/<world>/mod_storage.txt), "" if not there
inline std::string readWorldStorage(const fs::path& worldDir, const std::string& key) {
    bsvfs::ifstream f(worldDir / "mod_storage.txt");
    std::string line;
    while (std::getline(f, line)) {
        const size_t tab = line.find('\t');
        if (tab != std::string::npos && unescapeStorage(line.substr(0, tab)) == key) {
            return unescapeStorage(line.substr(tab + 1));
        }
    }
    return "";
}

// Worlds for the game currently selected on the title screen, most recently played first.
// Older saves with no game recorded are shown for every game until one opens them.
inline std::vector<SavedWorldInfo> listSavedWorlds() {
    std::vector<SavedWorldInfo> list;
    const fs::path root = savesRoot();
    std::error_code ec;
    if (!fs::exists(root, ec)) return list;

    for (const auto& entry : fs::directory_iterator(root, ec)) {
        if (!entry.is_directory()) continue;
        SavedWorldInfo info;
        info.name = entry.path().filename().string();

        WorldMeta meta;
        const fs::path dat = entry.path() / "world.dat";
        info.seed = readWorldMeta(dat, meta) ? worldseed::toText(meta.seed) : "?";
        info.game = meta.game;
        if (!info.game.empty() && info.game != g_ActiveGameFolder) continue;   // another game's world

        info.gameMode = readWorldStorage(entry.path(), "world:game_mode");
        info.options = readWorldOptions(entry.path());
        info.lastPlayed = fs::exists(dat, ec) ? fs::last_write_time(dat, ec) : fs::last_write_time(entry.path(), ec);
        list.push_back(info);
    }

    std::sort(list.begin(), list.end(),
              [](const SavedWorldInfo& a, const SavedWorldInfo& b) { return a.lastPlayed > b.lastPlayed; });
    return list;
}

// Creates saves/<name>/ with a world.dat holding the seed. `options` (e.g. game_mode =
// "survival") go into the new world's mod storage as world:<key>, for mods to read with
// engine.get_storage("world:game_mode"). Returns the folder name used.
inline std::string createWorld(const std::string& rawName, const std::string& seedText,
                        const std::map<std::string, std::string>& options = {}) {
    const std::string base = sanitizeWorldName(rawName);
    std::string name = base;
    for (int n = 2; fs::exists(savesRoot() / name); ++n) {
        name = base + " (" + std::to_string(n) + ")";
    }

    std::error_code ec;
    fs::create_directories(savesRoot() / name / "chunks", ec);
    // (for the game selected on the title screen: playing it loads that game's mods)
    writeWorldMeta(savesRoot() / name / "world.dat", seedFromText(seedText), nullptr, g_ActiveGameFolder,
                   false);   // a new world starts with an empty hotbar
    if (!options.empty()) {
        std::ofstream f(savesRoot() / name / "mod_storage.txt");
        for (const auto& [k, v] : options) f << escapeStorage("world:" + k) << '\t' << escapeStorage(v) << '\n';
    }
    std::cout << "[World] Created save folder '" << name << "' for game '" << g_ActiveGameFolder << "'" << std::endl;
    return name;
}

// Can the world list be used right now? Always: playing a world of another game (or with other
// mods) reloads the mods for it first.
inline bool selectedGameIsLoaded() {
    return true;
}

// Permanently deletes saves/<name>. Refuses anything that isn't a world folder directly
// inside saves/, a world from another game, or the world that is currently open.
inline bool deleteWorld(const std::string& name, std::string& error) {
    if (name.empty() || name == "." || name == ".." ||
        name.find('/') != std::string::npos || name.find('\\') != std::string::npos ||
        name.find(':') != std::string::npos) {
        error = "Invalid world name.";
        return false;
    }

    std::error_code ec;
    const fs::path root = fs::weakly_canonical(savesRoot(), ec);
    const fs::path dir = fs::weakly_canonical(savesRoot() / name, ec);
    if (ec || dir.parent_path() != root || !fs::is_directory(dir, ec)) {
        error = "World folder not found.";
        return false;
    }

    WorldMeta meta;
    readWorldMeta(dir / "world.dat", meta);
    if (!meta.game.empty() && meta.game != g_ActiveGameFolder) {
        error = "That world belongs to another game.";
        return false;
    }

    if (g_WorldInstance && !g_WorldInstance->saveDirectory().empty() &&
        fs::weakly_canonical(g_WorldInstance->saveDirectory(), ec) == dir) {
        error = "That world is currently open.";
        return false;
    }

    const auto removed = fs::remove_all(dir, ec);
    if (ec) {
        error = "Could not delete: " + ec.message();
        return false;
    }
    std::cout << "[World] Deleted '" << name << "' (" << removed << " files)" << std::endl;
    return true;
}

// ===========================================================================
// Installed mods (for the Mods screen)
// ===========================================================================

inline std::string modPathKey(const fs::path& p) {
    std::error_code ec;
    const fs::path c = fs::weakly_canonical(p, ec);
    return (ec ? p : c).string();
}

struct ModRoot {
    fs::path path;
    std::string source;   // "Global" or "Game: <folder>"
};

// Same folders the startup loader reads, each listed once.
// ---- Server-provided mods (ModSync.h): the mods this game runs while it is on a server that sends
//      its own. A mirror of the server's mods stands in for the player's own mods/ and the game's mods ----
struct ServerMods {
    bool active = false;
    fs::path globalRoot, gameRoot;     // the mirror: cache/servermods/<server>/mods and games/_servers/<server>/mods
    std::string address, digest;
    std::string gameId;                // the server's game as a games/ folder: "_servers/<server>"
    fs::path clientModsRoot;           // the server's client mods (they run on this game instead of the player's own)
    bool thin = false;                 // runs none of the server's scripts: only its definitions and files (and its client mods)
    std::string prevGame;              // the game this PC had before joining (back to it on leaving)
};
inline ServerMods g_ServerMods;

// What joining a server that sends its mods needs (see serverModsStep)
struct ModPlan {
    struct Copy { uint16_t mod; uint32_t file; fs::path from; };
    bool analysed = false, accepted = false, applied = false, prompt = false;
    std::vector<std::pair<uint16_t, uint32_t>> need;     // files to download
    std::vector<Copy> copies;                            // files this PC already has (into the mirror)
    uint64_t needBytes = 0;
    std::vector<std::string> names;                      // mods with something to download
    std::string digestHex;
    fs::path mirrorGlobal, mirrorGame, mirrorGameFiles, mirrorClientMods;
    std::string gameId, gameTitle;
};
inline ModPlan g_ModPlan;
inline bool g_ModsReadyPending = false;    // the reload for a server's mods is under way: say "ready" when it's done
inline bool g_ModsRestoring = false;       // ... or the one that brings the player's own mods back

inline std::vector<ModRoot> modRoots() {
    if (g_ServerMods.active && !g_ServerMods.thin) {           // (the server's mods; the player's own are set aside until they leave)
        return { { g_ServerMods.globalRoot, "Global" }, { g_ServerMods.gameRoot, "Game: " + g_LoadedGameFolder } };
    }
    std::vector<ModRoot> roots;
    std::set<std::string> seen;
    auto add = [&](const std::string& rel, const std::string& source) {
        std::string resolved = rel;
        if (!fs::exists(resolved) && fs::exists("../../" + rel)) resolved = "../../" + rel;
        std::error_code ec;
        if (!fs::is_directory(resolved, ec)) return;
        const std::string key = modPathKey(resolved);
        if (seen.insert(key).second) roots.push_back({ fs::path(resolved), source });
    };
    add("mods", "Global");
    add("../mods", "Global");
    add("../../mods", "Global");
    add("games/" + g_LoadedGameFolder + "/mods", "Game: " + g_LoadedGameFolder);
    return roots;
}

// The folders auto_reload_mods watches: the mods folders, shared Lua libraries, client mods
inline std::vector<fs::path> modWatchRoots() {
    std::vector<fs::path> out;
    for (const auto& r : modRoots()) out.push_back(r.path);
    for (const std::string& rel : { std::string("lualib"), std::string("games/") + g_LoadedGameFolder + "/lualib" }) {
        std::error_code ec;
        if (fs::is_directory(rel, ec)) out.push_back(rel);
        else if (fs::is_directory("../../" + rel, ec)) out.push_back("../../" + rel);
    }
    if (g_ClientMods && !g_ClientMods->folder().empty()) {
        out.push_back(g_ClientMods->folder());
    }
    return out;
}

// key = value lines (mod.conf style)
inline std::map<std::string, std::string> readConfFile(const fs::path& file) {
    std::map<std::string, std::string> out;
    bsvfs::ifstream in(file);
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty() || line[0] == '#') continue;
        const size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string key = line.substr(0, eq), val = line.substr(eq + 1);
        auto trim = [](std::string& s) {
            s.erase(0, s.find_first_not_of(" \t"));
            const size_t e = s.find_last_not_of(" \t");
            s.erase(e == std::string::npos ? 0 : e + 1);
        };
        trim(key);
        trim(val);
        out[key] = val;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Turning mods in the mods/ folder on and off
//   Saved in mods/mod_settings.txt as lines like:   my_mod = false
//   Mods are on unless listed as false. Changes apply on the next start.
//   Mods in games/<game>/mods are part of the game and can't be switched off here.
// ---------------------------------------------------------------------------

inline std::map<std::string, bool> g_ModEnabledAtStartup;   // what the loader actually did this run

inline fs::path globalModsFolder() {
    // Several "mods" folders can exist (e.g. an empty one next to the exe and the real one two levels
    // up): use the one that holds the base mod, else the first one that holds any mod folder.
    fs::path firstGlobal, withMods;
    for (const auto& r : modRoots()) {
        if (r.source != "Global") continue;
        std::error_code ec;
        if (fs::is_directory(r.path / "base", ec)) return r.path;
        if (firstGlobal.empty()) firstGlobal = r.path;
        if (withMods.empty()) {
            for (const auto& e : fs::directory_iterator(r.path, ec)) {
                if (e.is_directory(ec) && e.path().filename() != "clientmods") { withMods = r.path; break; }
            }
        }
    }
    if (!withMods.empty()) return withMods;
    if (!firstGlobal.empty()) return firstGlobal;
    return fs::path("mods");
}

inline fs::path modSettingsFile() {
    return globalModsFolder() / "mod_settings.txt";
}

inline std::map<std::string, bool> loadModSettings() {
    std::map<std::string, bool> settings;
    for (const auto& [key, val] : readConfFile(modSettingsFile())) {
        settings[key] = !(val == "false" || val == "0" || val == "off" || val == "no");
    }
    return settings;
}

inline bool saveModSettings(const std::map<std::string, bool>& settings) {
    const fs::path file = modSettingsFile();
    const fs::path tmp = file.string() + ".tmp";
    {
        std::ofstream out(tmp, std::ios::trunc);
        if (!out) return false;
        out << "# Mods switched on/off on the Mods screen. Changes apply when the game restarts.\n";
        for (const auto& [id, on] : settings) out << id << " = " << (on ? "true" : "false") << "\n";
        if (!out) return false;
    }
    std::error_code ec;
    if (!replaceFile(tmp, file, ec)) {   // the old file stays as it was
        std::cerr << "[Mods] Could not replace " << file.string() << ": " << ec.message() << std::endl;
        return false;
    }
    return true;
}

// A mod that can't be switched off: the base mod (it contains the Mods screen itself),
// or any mod whose mod.conf says "required = true".
inline bool modIsRequired(const fs::path& modFolder, const std::string& id) {
    if (id == "base") return true;
    std::error_code ec;
    const fs::path conf = modFolder / "mod.conf";
    if (!fs::exists(conf, ec)) return false;
    auto kv = readConfFile(conf);
    return kv["required"] == "true";
}

inline bool modIsEnabled(const fs::path& rootFolder, const std::string& id) {
    if (modIsRequired(rootFolder / id, id)) return true;
    const auto settings = loadModSettings();
    const auto it = settings.find(id);
    return it == settings.end() || it->second;
}

struct ModInfo {
    std::string id;           // folder or file name
    std::string title, author, description, version, depends, image;
    std::string icon;         // small square logo (mod.conf icon = ..., or icon.png): the list
    std::string source;       // Global / Game: x
    std::string path;
    std::string status;       // "loaded", "error", "not_loaded", "disabled"
    std::string error;
    int luaFiles = 0;
    bool isFolder = false;
    bool enabled = true;      // switched on (takes effect on restart)
    bool required = false;    // can't be switched off
    bool restartNeeded = false;
};

std::string resolvePreviewImage(const fs::path& folder, const std::string& configured);
// A mod's or pack's small logo: `configured` (mod.conf / pack.conf `icon = ...`), else icon.png
// (and pack.png, for packs). "" if there's none.
std::string resolveIconImage(const fs::path& folder, const std::string& configured, bool pack = false);

// Fills status/error from what happened when the files were run at startup.
inline void applyLoadStatus(ModInfo& m, const std::vector<fs::path>& files) {
    bool ran = false;
    for (const auto& f : files) {
        const auto it = g_ModFileStatus.find(modPathKey(f));
        if (it == g_ModFileStatus.end()) continue;
        ran = true;
        if (!it->second.empty() && m.error.empty()) m.error = it->second;
    }
    m.status = !m.error.empty() ? "error" : (ran ? "loaded" : "not_loaded");
}

std::map<std::string, bool> loadGameModDefaults(const std::string& game);
bool writeOnOffFile(const fs::path& file, const std::map<std::string, bool>& values, const std::string& header);
fs::path gameModsFile(const std::string& game);
bool validFolderName(const std::string& name);
bool globalModOn(const std::string& game, const std::string& world, const std::string& id,
                 const std::map<std::string, bool>* gameDefaults = nullptr,
                 const std::map<std::string, bool>* worldChoices = nullptr);

// Every mod folder and loose .lua file in the mods/ folder (game mods are not listed).
inline std::vector<ModInfo> listInstalledMods() {
    std::vector<ModInfo> mods;
    // "enabled" = on by default for the selected game's worlds (the Mods screen sets that)
    const auto gameDefaults = loadGameModDefaults(g_ActiveGameFolder);
    const std::map<std::string, bool> noWorld;
    for (const auto& root : modRoots()) {
        if (root.source != "Global") continue;   // only the mods/ folder

        std::error_code ec;
        for (const auto& entry : fs::directory_iterator(root.path, ec)) {
            if (entry.is_directory() && entry.path().filename() == "clientmods") continue;   // client mods: listed separately
            ModInfo m;
            m.source = root.source;
            m.path = entry.path().string();
            std::vector<fs::path> files;

            if (entry.is_directory()) {
                m.isFolder = true;
                m.id = entry.path().filename().string();
                m.image = resolvePreviewImage(entry.path(), "");
                m.icon = resolveIconImage(entry.path(), "");
                for (const auto& f : fs::recursive_directory_iterator(entry.path(), ec)) {
                    if (f.is_regular_file() && f.path().extension() == ".lua") files.push_back(f.path());
                }
                if (files.empty()) continue;   // not a mod (e.g. a textures folder)

                const fs::path conf = entry.path() / "mod.conf";
                if (fs::exists(conf, ec)) {
                    auto kv = readConfFile(conf);
                    m.title = kv.count("title") ? kv["title"] : kv["name"];
                    m.author = kv["author"];
                    m.description = kv["description"];
                    m.version = kv["version"];
                    m.depends = kv["depends"];
                    m.image = resolvePreviewImage(entry.path(), kv["image"]);
                    m.icon = resolveIconImage(entry.path(), kv["icon"]);
                }
            } else if (entry.is_regular_file() && entry.path().extension() == ".lua") {
                m.id = entry.path().filename().string();
                files.push_back(entry.path());
            } else {
                continue;
            }

            if (m.title.empty()) m.title = m.id;
            m.luaFiles = static_cast<int>(files.size());
            m.required = modIsRequired(entry.path(), m.id);
            m.enabled = globalModOn(g_ActiveGameFolder, "", m.id, &gameDefaults, &noWorld);

            applyLoadStatus(m, files);
            const auto started = g_ModEnabledAtStartup.find(m.id);
            const bool wasOn = started == g_ModEnabledAtStartup.end() || started->second;
            if (!wasOn) m.status = "disabled";
            m.restartNeeded = false;   // applied when a world is opened (no restart)

            mods.push_back(m);
        }
    }
    std::sort(mods.begin(), mods.end(), [](const ModInfo& a, const ModInfo& b) {
        return a.title < b.title;
    });
    return mods;
}

// Switches a mod in mods/ on or off for the selected game's worlds (they pick it up when opened).
inline bool setModEnabled(const std::string& id, bool on, std::string& error) {
    if (id.empty() || id.find('/') != std::string::npos || id.find('\\') != std::string::npos ||
        id.find("..") != std::string::npos) {
        error = "Invalid mod name.";
        return false;
    }
    const fs::path root = globalModsFolder();
    std::error_code ec;
    if (!fs::exists(root / id, ec)) {
        error = "Mod not found.";
        return false;
    }
    if (!on && modIsRequired(root / id, id)) {
        error = "This mod is required and can't be switched off.";
        return false;
    }

    // The selected game's default (worlds that haven't chosen for themselves follow it)
    auto defaults = loadGameModDefaults(g_ActiveGameFolder);
    defaults[id] = on;
    if (!validFolderName(g_ActiveGameFolder) ||
        !writeOnOffFile(gameModsFile(g_ActiveGameFolder), defaults,
                        "# Mods from the mods/ folder that worlds of '" + g_ActiveGameFolder + "' run, unless a world\n"
                        "# chooses otherwise (saves/<world>/world_mods.txt). Set on the Mods screen.\n")) {
        error = "Could not save " + gameModsFile(g_ActiveGameFolder).string();
        return false;
    }
    std::cout << "[Mods] " << id << " is now " << (on ? "on" : "off") << " for worlds of " << g_ActiveGameFolder << std::endl;
    return true;
}

// ---------------------------------------------------------------------------
// Which mods a world runs ( world.mt, with Minecraft-style game-wide defaults)
//   - A game's own mods (games/<game>/mods) always run with it.
//   - Mods in the mods/ folder run only where they're switched on:
//       mods/game_mods_<game>.txt      the game's defaults: "my_mod = true" (Mods screen)
//       saves/<world>/world_mods.txt   one world's own choice, which wins (world list > Mods)
//     A mod neither file mentions is off, so a newly installed mod changes no world until it's
//     switched on. "base" and mods with "required = true" always run.
//   - The first time a game's defaults are needed they start from the old mods/mod_settings.txt
//     (every mod on unless switched off there), so existing worlds keep the mods they had.
// Opening a world whose mods (or game) differ from the ones loaded reloads everything in place.
// ---------------------------------------------------------------------------

inline std::string g_SessionWorld;                 // the world whose mods this session loaded ("" = the game's defaults)
inline std::set<std::string> g_LoadedGlobalMods;   // mods/ folder mods running this session

inline bool validModId(const std::string& id) {
    return !id.empty() && id.size() <= 128 && id.find('/') == std::string::npos &&
           id.find('\\') == std::string::npos && id.find("..") == std::string::npos && id.find('=') == std::string::npos;
}
inline bool validFolderName(const std::string& name) {
    return validModId(name) && name != "." && name.find(':') == std::string::npos;
}

// The mods in the mods/ folder that are real mods (a folder with .lua files, or a loose .lua)
inline std::vector<std::string> installedGlobalModIds() {
    std::vector<std::string> ids;
    const fs::path root = globalModsFolder();
    std::error_code ec;
    for (const auto& entry : fs::directory_iterator(root, ec)) {
        const std::string name = entry.path().filename().string();
        if (entry.is_directory(ec)) {
            if (name == "clientmods") continue;
            bool hasLua = false;
            for (const auto& f : fs::recursive_directory_iterator(entry.path(), ec)) {
                if (f.is_regular_file() && f.path().extension() == ".lua") { hasLua = true; break; }
            }
            if (hasLua) ids.push_back(name);
        } else if (entry.is_regular_file(ec) && entry.path().extension() == ".lua") {
            ids.push_back(name);
        }
    }
    std::sort(ids.begin(), ids.end());
    return ids;
}

inline std::map<std::string, bool> readOnOffFile(const fs::path& file) {
    std::map<std::string, bool> out;
    for (const auto& [key, val] : readConfFile(file)) {
        out[key] = !(val == "false" || val == "0" || val == "off" || val == "no");
    }
    return out;
}

inline bool writeOnOffFile(const fs::path& file, const std::map<std::string, bool>& values, const std::string& header) {
    std::error_code ec;
    fs::create_directories(file.parent_path(), ec);
    const fs::path tmp = file.string() + ".tmp";
    {
        std::ofstream out(tmp, std::ios::trunc);
        if (!out) return false;
        out << header;
        for (const auto& [id, on] : values) out << id << " = " << (on ? "true" : "false") << "\n";
        if (!out) return false;
    }
    if (!replaceFile(tmp, file, ec)) {
        std::cerr << "[Mods] Could not replace " << file.string() << ": " << ec.message() << std::endl;
        return false;
    }
    return true;
}

inline fs::path gameModsFile(const std::string& game) {
    return globalModsFolder() / ("game_mods_" + game + ".txt");
}

inline std::map<std::string, bool> loadGameModDefaults(const std::string& game) {
    const fs::path file = gameModsFile(game);
    std::error_code ec;
    if (fs::exists(file, ec)) return readOnOffFile(file);
    // First time: what the old global on/off list said (on unless switched off), written down
    // so that mods installed from now on start off
    std::map<std::string, bool> seeded;
    const auto legacy = loadModSettings();
    for (const auto& id : installedGlobalModIds()) {
        const auto it = legacy.find(id);
        seeded[id] = it == legacy.end() || it->second;
    }
    if (validFolderName(game)) {
        writeOnOffFile(file, seeded, "# Mods from the mods/ folder that worlds of '" + game + "' run, unless a world\n"
                                     "# chooses otherwise (saves/<world>/world_mods.txt). Set on the Mods screen.\n");
    }
    return seeded;
}

inline fs::path worldModsFile(const std::string& world) {
    return savesRoot() / world / "world_mods.txt";
}

inline std::map<std::string, bool> loadWorldModChoices(const std::string& world) {
    if (world.empty() || !validFolderName(world)) return {};
    return readOnOffFile(worldModsFile(world));
}

// Is a mods/ folder mod on for this game and world? (world = "" -> the game's default)
inline bool globalModOn(const std::string& game, const std::string& world, const std::string& id,
                 const std::map<std::string, bool>* gameDefaults,
                 const std::map<std::string, bool>* worldChoices) {
    if (modIsRequired(globalModsFolder() / id, id)) return true;
    std::map<std::string, bool> w, g;
    if (!worldChoices) { w = loadWorldModChoices(world); worldChoices = &w; }
    if (auto it = worldChoices->find(id); it != worldChoices->end()) return it->second;
    if (!gameDefaults) { g = loadGameModDefaults(game); gameDefaults = &g; }
    if (auto it = gameDefaults->find(id); it != gameDefaults->end()) return it->second;
    return false;
}

// Every mods/ folder mod found in ANY of the global mods folders (the exe's own mods/, ../mods, ../../mods ...), not just the one globalModsFolder()
// picks: with two mods folders (an empty one next to the exe, the real one two levels up) a single-folder scan could find nothing, and then
// every mod - the base mod too - counted as "off for this game" and no screen (Mods, Worlds, Settings ...) existed.
inline std::vector<std::string> installedGlobalModIdsAnywhere() {
    std::set<std::string> ids;
    for (const auto& r : modRoots()) {
        if (r.source != "Global") continue;
        std::error_code ec;
        for (const auto& entry : fs::directory_iterator(r.path, ec)) {
            const std::string name = entry.path().filename().string();
            if (entry.is_directory(ec)) {
                if (name == "clientmods") continue;
                for (const auto& f : fs::recursive_directory_iterator(entry.path(), ec)) {
                    if (f.is_regular_file() && f.path().extension() == ".lua") { ids.insert(name); break; }
                }
            } else if (entry.is_regular_file(ec) && entry.path().extension() == ".lua") {
                ids.insert(name);
            }
        }
    }
    return std::vector<std::string>(ids.begin(), ids.end());
}

inline std::set<std::string> resolveGlobalMods(const std::string& game, const std::string& world) {
    if (g_ServerMods.active && g_ServerMods.thin) return std::set<std::string>{ "base" };   // (the engine's own screens only)
    if (g_ServerMods.active) {           // everything in the server's mirror runs
        const auto ids = installedGlobalModIds();
        return std::set<std::string>(ids.begin(), ids.end());
    }
    if (product::kBuild && !product::kMods) {     // (what was packed into the game is what runs; there is no choosing)
        const auto ids = installedGlobalModIds();
        return std::set<std::string>(ids.begin(), ids.end());
    }
    const auto g = loadGameModDefaults(game);
    const auto w = loadWorldModChoices(world);
    std::set<std::string> on;
    for (const auto& id : installedGlobalModIdsAnywhere()) {
        if (globalModOn(game, world, id, &g, &w)) on.insert(id);
    }
    on.insert("base");   // the base mod holds every screen and library: it always runs (modIsRequired says the same)
    return on;
}

// The game a saved world belongs to ("" if it has no world.dat yet: the selected game)
std::string worldGame(const std::string& world);

// Opens the main mods folder in Explorer / Finder / the desktop file manager.
inline void openModsFolder() {
    auto roots = modRoots();
    fs::path target;
    for (const auto& r : roots) {
        if (r.source == "Global") { target = r.path; break; }
    }
    if (target.empty()) {
        std::error_code ec;
        fs::create_directories("mods", ec);
        target = "mods";
    }
    std::error_code ec;
    std::string abs = fs::absolute(target, ec).string();
    abs.erase(std::remove(abs.begin(), abs.end(), '"'), abs.end());   // keep the command well-formed

#if defined(_WIN32)
    const std::string cmd = "explorer \"" + abs + "\"";
#elif defined(__APPLE__)
    const std::string cmd = "open \"" + abs + "\"";
#else
    const std::string cmd = "xdg-open \"" + abs + "\" &";
#endif
    std::cout << "[Mods] Opening " << abs << std::endl;
    (void)std::system(cmd.c_str());
}

// Calls a Lua UI function if it exists. Returns true only if it returned true.
template <typename... Args>
inline bool callLuaUI(sol::state* lua, const char* fn, Args&&... args) {
    if (!lua) return false;
    try {
        sol::protected_function f = (*lua)[fn];
        if (!f.valid()) return false;
        sol::protected_function_result r = f(std::forward<Args>(args)...);
        if (!r.valid()) {
            sol::error err = r;
            std::cerr << "[Lua] " << fn << ": " << err.what() << std::endl;
            return false;
        }
        if (r.return_count() > 0 && r.get_type() == sol::type::boolean) return r.get<bool>();
    } catch (...) {}
    return false;
}

struct EngineContext {
    Player* player = nullptr;
    sol::state* lua = nullptr;
};

const int TEX_SIZE = 16;
// Layers for block pictures (animated pictures take one per frame): eight array textures of 2048 (BlockTextures.h),
// or one array of what the graphics card allows if it can't do 2048 (OpenGL 3.3 promises at least 256)
inline int MAX_TEXTURE_LAYERS = 256;
inline GLuint g_TextureArrayID = 0;
inline int g_NextTextureLayer = 0;
// Animated textures (TextureAnim.h): for each layer, frames and seconds a frame, as a 1-row
// texture the world shader reads (u_AnimTable, unit 4)
inline GLuint g_AnimTableTex = 0;

inline void uploadAnimTable() {
    if (!layerAnimationsChanged() && g_AnimTableTex != 0) return;
    layerAnimationsChanged() = false;
    std::vector<float> row(static_cast<size_t>(MAX_TEXTURE_LAYERS) * 4, 0.0f);   // frames, frame time, fluid, how it waves
    const auto& v = layerAnimations();
    for (size_t i = 0; i < v.size() && i < static_cast<size_t>(MAX_TEXTURE_LAYERS); ++i) {
        row[i * 4] = static_cast<float>(v[i].blend ? -v[i].frames : v[i].frames);   // (negative: fade into the next frame)
        row[i * 4 + 1] = v[i].frameTime;
    }
    {   // which layers are fluids
        const auto& fl = layerFluids();
        for (size_t i = 0; i < fl.size() && i < static_cast<size_t>(MAX_TEXTURE_LAYERS); ++i) row[i * 4 + 2] = fl[i] ? 1.0f : 0.0f;
    }
    {   // how each layer waves (TextureAnim.h)
        const auto& wv = layerWaves();
        for (size_t i = 0; i < wv.size() && i < static_cast<size_t>(MAX_TEXTURE_LAYERS); ++i) row[i * 4 + 3] = static_cast<float>(wv[i]);
    }
    {   // (a new table each time: the layer count can change)
        unsigned int old = g_AnimTableTex;
        const int wide = std::min(MAX_TEXTURE_LAYERS, 2048);           // (2048 to a row: a card may not do 16384 wide)
        g_AnimTableTex = rhi::createNativeTextureRGBA32F(wide, MAX_TEXTURE_LAYERS / wide, row.data());
        rhi::deleteNativeTexture(old);
    }
}

inline int g_BlockPageSize = 256;        // layers in each page
// The array holding `page`, made the first time it is needed
inline GLuint blockPage(int page) {
    if (!g_BlockPage[page]) {
        g_BlockPage[page] = rhi::createNativeTextureArray(TEX_SIZE, TEX_SIZE, g_BlockPageSize);
        rhi::setTextureArrayAnisotropy(g_BlockPage[page], g_Anisotropy > 0 ? (1 << g_Anisotropy) : 0);   // (v86: the saved choice, for a new array)
        if (page > 0) rhi::bindNativeTextureArray(kBlockPageUnit + page - 1, g_BlockPage[page]);
        if (page > 0 && g_BlockPage[0]) rhi::bindNativeTextureArray(0, g_BlockPage[0]);
    }
    return g_BlockPage[page];
}

inline void initTextureArray() {
    const int card = std::max(256, rhi::maxArrayTextureLayers());
    g_BlockPageSize = std::min(card, kBlockPageLayers);
    MAX_TEXTURE_LAYERS = card >= kBlockPageLayers ? kBlockPageLayers * kBlockPages : g_BlockPageSize;
    for (unsigned int& p : g_BlockPage) p = 0;
    g_TextureArrayID = blockPage(0);
}

// ===========================================================================
// Texture packs
//   texturepacks/<pack>/          one folder per pack
//   texturepacks/<pack>/pack.conf title, author, description (all optional)
//   Any image in a pack with the same file name as a game texture replaces it,
//   e.g. texturepacks/MyPack/stone.png (or .../textures/stone.png).
//   The chosen pack is saved in texturepacks/active_pack.txt.
// ===========================================================================

struct TextureSource {
    std::string requested;   // name the game asked for, e.g. "stone.png"
    std::string resolved;    // file it was found at without a pack ("" = not found)
    int frame = 0;           // an animated picture's frame (a vertical strip: 0 = the top one)
    int connMask = 0;        // connected glass: edge strips to clear (1 left, 2 right, 4 top, 8 bottom)
    std::string like;        // a texture variant's main picture: a pack that redraws only that one is used for this too
};

// Connected glass: clears the frame along the sides that touch the same glass. The frame is as
// thick as the picture's left edge (measured on the middle row); a corner goes only when both of
// its sides are joined.
inline void clearConnectedEdges(std::vector<unsigned char>& px, int S, int mask) {
    if (!mask) return;
    int t = 0;
    while (t < S / 2 && px[(static_cast<size_t>(S / 2) * S + t) * 4 + 3] > 127) ++t;
    if (t == 0) t = 1;
    auto clear = [&](int x0, int x1, int y0, int y1) {
        for (int y = y0; y < y1; ++y) for (int x = x0; x < x1; ++x) px[(static_cast<size_t>(y) * S + x) * 4 + 3] = 0;
    };
    const bool L = mask & 1, R = mask & 2, T = mask & 4, B = mask & 8;
    if (L) clear(0, t, T ? 0 : t, B ? S : S - t);
    if (R) clear(S - t, S, T ? 0 : t, B ? S : S - t);
    if (T) clear(L ? 0 : t, R ? S : S - t, 0, t);
    if (B) clear(L ? 0 : t, R ? S : S - t, S - t, S);
}

inline std::vector<TextureSource> g_LayerSources;                 // block texture layer -> source
inline std::map<GLuint, TextureSource> g_StandardTextureSources;  // 2D UI textures (hotbar, etc.)
inline std::string g_ActiveTexturePack;                           // the top pack ("" = default textures)
inline std::vector<std::string> g_TexturePackStack;               // every pack in use, the one that wins first

inline int g_TexturePackGeneration = 1;                           // counts the changes of packs
inline std::function<void()> g_OnTexturePacksChanged;             // (main sets it: the sounds follow the packs)

inline fs::path texturePacksRoot() {
    if (!fs::exists("texturepacks") && fs::exists("../../texturepacks")) return fs::path("../../texturepacks");
    return fs::path("texturepacks");
}

inline bool isSafeFolderName(const std::string& name) {
    return !name.empty() && name != "." && name != ".." &&
           name.find('/') == std::string::npos && name.find('\\') == std::string::npos &&
           name.find(':') == std::string::npos && name.find("..") == std::string::npos;
}

// A small logo: the configured file (inside the folder), else icon.png (a pack: also pack.png)
inline std::string resolveIconImage(const fs::path& folder, const std::string& configured, bool pack) {
    if (!configured.empty()) {
        const std::string found = resolvePreviewImage(folder, configured);
        if (!found.empty()) return found;
    }
    std::string found = resolvePreviewImage(folder, "icon.png");
    if (found.empty() && pack) found = resolvePreviewImage(folder, "pack.png");
    return found;
}

inline std::string resolvePreviewImage(const fs::path& folder, const std::string& configured) {
    const fs::path relative = configured.empty() ? fs::path("preview.png") : fs::path(configured);
    if (relative.is_absolute() || relative.has_root_name()) return "";
    for (const auto& part : relative) if (part == "..") return "";

    std::error_code ec;
    const fs::path root = fs::weakly_canonical(folder, ec);
    if (ec) return "";
    const fs::path image = fs::weakly_canonical(folder / relative, ec);
    if (ec || !fs::is_regular_file(image, ec) || ec) return "";
    const fs::path withinFolder = image.lexically_relative(root);
    if (withinFolder.empty() || withinFolder.is_absolute()) return "";
    for (const auto& part : withinFolder) if (part == "..") return "";
    return image.string();
}

// The file in `pack` that replaces `requested`, or "".
inline std::string packOverrideFor(const std::string& pack, const std::string& requested) {
    if (pack.empty() || requested.empty()) return "";
    const fs::path root = texturePacksRoot() / pack;
    const fs::path req(requested);
    if (requested.find("..") != std::string::npos) return "";
    // (a model's picture is asked for by its full path: a pack still replaces it by its file name)
    std::vector<fs::path> candidates = { root / "textures" / req.filename(), root / req.filename() };
    if (!req.is_absolute() && !req.has_root_name()) candidates.insert(candidates.begin(), root / req);
    for (const fs::path& c : candidates) {
        std::error_code ec;
        if (fs::is_regular_file(c, ec)) return c.string();
    }
    return "";
}

inline std::string packOverride(const std::string& requested) {
    for (const std::string& pack : g_TexturePackStack) {          // the first pack that has the picture wins
        std::string found = packOverrideFor(pack, requested);
        if (!found.empty()) return found;
    }
    return "";
}

// Loads an image as RGBA, resized (nearest neighbour) to size x size.
// Tall animation strips (frames stacked vertically) use their first frame, or `frame`.
inline bool loadImageScaled(const std::string& file, int size, std::vector<unsigned char>& out, int frame = 0) {
    int w = 0, h = 0, n = 0;
    stbi_set_flip_vertically_on_load(false);
    unsigned char* d = stbi_load(file.c_str(), &w, &h, &n, 4);
    if (!d) return false;

    int srcH = h, top = 0;
    if (h > w && w > 0 && h % w == 0) {           // an animation strip: one frame of it
        srcH = w;
        top = (std::max(frame, 0) % (h / w)) * w;
    }

    out.resize(static_cast<size_t>(size) * size * 4);
    for (int y = 0; y < size; ++y) {
        const int sy = top + y * srcH / size;
        for (int x = 0; x < size; ++x) {
            const int sx = x * w / size;
            const unsigned char* s = d + (static_cast<size_t>(sy) * w + sx) * 4;
            unsigned char* o = out.data() + (static_cast<size_t>(y) * size + x) * 4;
            o[0] = s[0]; o[1] = s[1]; o[2] = s[2]; o[3] = s[3];
        }
    }
    stbi_image_free(d);
    return true;
}

// Gives see-through pixels the colour of what is next to them (they stay see-through). Smaller mipmaps and
// filtering mix neighbouring colours, so a picture whose clear pixels are white gets a white rim, and a thin
// plant turns white at a distance.
inline void bleedIntoClear(std::vector<unsigned char>& px, int size) {
    std::vector<unsigned char> filled(static_cast<size_t>(size) * size, 0);
    bool anyClear = false, anySolid = false;
    for (size_t i = 0; i < filled.size(); ++i) {
        filled[i] = px[i * 4 + 3] != 0;
        (filled[i] ? anySolid : anyClear) = true;
    }
    if (!anyClear || !anySolid) return;
    for (bool more = true; more;) {
        more = false;
        std::vector<unsigned char> next = filled;
        for (int y = 0; y < size; ++y) for (int x = 0; x < size; ++x) {
            const size_t i = static_cast<size_t>(y) * size + x;
            if (filled[i]) continue;
            int sum[3] = { 0, 0, 0 }, n = 0;
            for (int dy = -1; dy <= 1; ++dy) for (int dx = -1; dx <= 1; ++dx) {
                const int nx = x + dx, ny = y + dy;
                if (nx < 0 || ny < 0 || nx >= size || ny >= size) continue;
                const size_t j = static_cast<size_t>(ny) * size + nx;
                if (!filled[j]) continue;
                for (int c = 0; c < 3; ++c) sum[c] += px[j * 4 + c];
                ++n;
            }
            if (!n) continue;
            for (int c = 0; c < 3; ++c) px[i * 4 + c] = static_cast<unsigned char>(sum[c] / n);
            next[i] = 1;
            more = true;
        }
        filled.swap(next);
    }
}

// (Re)uploads one block texture layer: pack image, else the original, else white.
inline void uploadLayer(int layer, const TextureSource& src) {
    std::vector<unsigned char> px;
    std::string override = packOverride(src.requested);
    if (override.empty() && !src.like.empty()) override = packOverride(src.like);
    bool ok = !override.empty() && loadImageScaled(override, TEX_SIZE, px, src.frame);
    if (!ok && !src.resolved.empty()) ok = loadImageScaled(src.resolved, TEX_SIZE, px, src.frame);
    if (!ok) px.assign(static_cast<size_t>(TEX_SIZE) * TEX_SIZE * 4, 255);   // missing texture: white
    if (src.connMask) clearConnectedEdges(px, TEX_SIZE, src.connMask);
    bleedIntoClear(px, TEX_SIZE);

    rhi::updateNativeTextureArrayLayer(blockPage(layer / g_BlockPageSize), layer % g_BlockPageSize, TEX_SIZE, TEX_SIZE, px.data());
}

// Every .png in the game's folder and the mods folders, by file name (lower case), like
// Luanti: a picture can be used by its name alone, whichever mod or subfolder it's in.
// Built when mods are about to load; used when the usual places don't have a file.
inline std::unordered_map<std::string, std::string> g_TextureIndex;
inline std::vector<std::string> g_TextureIndexRoots;

inline void buildTextureIndex() {
    g_TextureIndex.clear();
    g_TextureIndexRoots.clear();
    const std::vector<std::string> roots = {
        "games/" + g_ActiveGameFolder, "../../games/" + g_ActiveGameFolder,
        "mods", "../mods", "../../mods", "textures", "../../textures" };
    for (const auto& root : roots) {
        std::error_code ec;
        if (!fs::is_directory(root, ec)) continue;
        g_TextureIndexRoots.push_back(fs::absolute(root, ec).string());
        for (auto it = fs::recursive_directory_iterator(root, fs::directory_options::skip_permission_denied, ec);
             it != fs::recursive_directory_iterator(); it.increment(ec)) {
            if (ec) break;
            if (!it->is_regular_file(ec)) continue;
            std::string ext = it->path().extension().string();
            for (auto& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (ext != ".png") continue;
            std::string key = it->path().filename().string();
            for (auto& c : key) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            g_TextureIndex.emplace(key, fs::absolute(it->path(), ec).string());   // first one found wins
        }
    }
    std::cout << "[Texture] Indexed " << g_TextureIndex.size() << " pictures in the game and mod folders" << std::endl;
}

// A picture by file name from the index ("" if none)
inline std::string indexedTexture(const std::string& path) {
    std::string key = fs::path(path).filename().string();
    for (auto& c : key) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    const auto it = g_TextureIndex.find(key);
    return it == g_TextureIndex.end() ? std::string() : it->second;
}

inline std::string textureSearchHint() {
    std::string where;
    for (const auto& r : g_TextureIndexRoots) where += (where.empty() ? "" : ", ") + r;
    return where.empty() ? "no game or mods folder found" : where;
}

// Block textures no game, mod or pack had, so far (one warning lists them all)
inline std::vector<std::string> g_MissingTextures;
inline bool g_MissingTexturesReported = false;   // after that: each one as it's asked for
inline void reportMissingTextures() {
    g_MissingTexturesReported = true;
    if (g_MissingTextures.empty()) return;
    std::string list;
    for (size_t i = 0; i < g_MissingTextures.size(); ++i) list += (i ? ", " : "") + g_MissingTextures[i];
    std::cerr << "[Texture] " << g_MissingTextures.size() << " block texture(s) not found: " << list << std::endl;

}

// Animated: "picture.png\x1fanim=0.15" (BlockDefs.cpp adds it for blocks with `animation`): a
// vertical strip of square frames, each shown that many seconds
constexpr char kAnimMark[] = "\x1f" "anim=";

inline int loadTextureToLayer(const std::string& pathIn) {
    std::string path = pathIn;
    float animTime = 0.0f;
    bool animLength = false;
    std::vector<int> animOrder;            // animation = { frames = {...} }: which frame of the strip each step shows
    bool animBlend = false;                // animation = { interpolate = true }: fade between frames
    if (const size_t m = path.find(kAnimMark); m != std::string::npos) {
        std::string rest = path.substr(m + sizeof(kAnimMark) - 1);
        if (const size_t b = rest.find("\x1f" "blend"); b != std::string::npos) {
            animBlend = true;
            rest.erase(b, sizeof("\x1f" "blend") - 1);
        }
        if (const size_t o = rest.find("\x1f" "order="); o != std::string::npos) {
            animOrder = parseAnimOrder(rest.substr(o + 7));
            rest = rest.substr(0, o);
        }
        try { animTime = std::stof(rest); } catch (...) { animTime = 0.0f; }
        if (animTime < 0.0f) { animLength = true; animTime = -animTime; }   // animation = { length = s }: the whole strip takes that long
        path = path.substr(0, m);
    }
    std::string finalPath = path;

    std::vector<std::string> searchPaths = {
        path,
        "textures/" + path,
        "../../textures/" + path,
        g_CurrentModPath + "/" + path,
        g_CurrentModPath + "/textures/" + path,
        "../../" + g_CurrentModPath + "/" + path
    };

    bool found = false;
    for (const auto& p : searchPaths) {
        if (!p.empty() && fs::exists(p)) {
            finalPath = p;
            found = true;
            break;
        }
    }
    if (!found) {   // anywhere in the game or a mod, by name
        const std::string indexed = indexedTexture(path);
        if (!indexed.empty()) { finalPath = indexed; found = true; }
    }

    if (!found && packOverride(path).empty()) {
        // listed once, together, after the mods have loaded (reportMissingTextures)
        const std::string name = fs::path(path).filename().string();
        if (std::find(g_MissingTextures.begin(), g_MissingTextures.end(), name) == g_MissingTextures.end()) {
            g_MissingTextures.push_back(name);
            if (g_MissingTexturesReported) std::cerr << "[Texture] Missing block texture: " << path << std::endl;
        }
    }
    int frames = 1;
    {
        const std::string file = packOverride(path).empty() ? (found ? finalPath : std::string()) : packOverride(path);
        int w = 0, h = 0, n = 0;
        if (!file.empty() && !stbi_info(file.c_str(), &w, &h, &n)) {
            if (found && packOverride(path).empty()) return -1;   // unreadable image
        }
        // animated: as many frames as the strip has squares (2 to 64), or as many steps as `frames` lists
        if (animTime > 0.0f && w > 0 && h > w && h % w == 0) {
            frames = std::min(h / w, 64);
            if (!animOrder.empty()) {
                for (int& f : animOrder) f %= frames;          // (a number past the strip's last frame wraps round)
                frames = static_cast<int>(animOrder.size());
            }
        }
        if (animLength && frames > 1) animTime /= static_cast<float>(frames);
    }
    // The same picture file used by several blocks (or particles) shares one layer
    static std::unordered_map<std::string, int> layerOfFile;
    static int layerGen = -1;                       // (a mod reload starts the layers again)
    if (layerGen != g_SessionGeneration) { layerOfFile.clear(); layerGen = g_SessionGeneration; }
    std::string fileKey = found ? fs::path(finalPath).lexically_normal().generic_string() : ("?" + path);
    if (frames > 1) {
        fileKey += animBlend ? "#anim-blend" : "#anim";                  // (the same picture used still elsewhere: its own layer)
        for (int f : animOrder) fileKey += "," + std::to_string(f);
    }
    if (auto it = layerOfFile.find(fileKey); it != layerOfFile.end() && it->second < g_NextTextureLayer) return it->second;
    if (g_NextTextureLayer + frames > MAX_TEXTURE_LAYERS) {
        std::cerr << "[Texture] Out of texture layers (max " << MAX_TEXTURE_LAYERS << "): " << path << std::endl;
        return -1;
    }

    const int layer = g_NextTextureLayer;
    g_NextTextureLayer += frames;
    layerOfFile[fileKey] = layer;
    if (static_cast<int>(g_LayerSources.size()) < layer + frames) g_LayerSources.resize(layer + frames);
    for (int f = 0; f < frames; ++f) {
        g_LayerSources[layer + f] = TextureSource{ path, found ? finalPath : "", animOrder.empty() ? f : animOrder[f] };
        uploadLayer(layer + f, g_LayerSources[layer + f]);
    }
    setLayerAnimation(layer, frames, animTime, animBlend);
    if (frames > 1) std::cout << "[Texture] " << path << ": animated, " << frames << " frames of " << animTime << " s" << std::endl;
    return layer;
}

// The 16 connected variants of a block texture layer (layer + mask). Returns the first, -1 if out of layers.
inline int makeConnectedLayers(int layer) {
    if (layer < 0 || layer >= static_cast<int>(g_LayerSources.size())) return -1;
    if (auto it = g_ConnectedBase.find(layer); it != g_ConnectedBase.end() && it->second < g_NextTextureLayer) return it->second;
    if (g_NextTextureLayer + 16 > MAX_TEXTURE_LAYERS) {
        std::cerr << "[Texture] Out of texture layers: connected glass needs 16 more" << std::endl;
        return -1;
    }
    const int base = g_NextTextureLayer;
    g_NextTextureLayer += 16;
    if (static_cast<int>(g_LayerSources.size()) < base + 16) g_LayerSources.resize(base + 16);
    const TextureSource original = g_LayerSources[layer];
    for (int m = 0; m < 16; ++m) {
        g_LayerSources[base + m] = original;
        g_LayerSources[base + m].connMask = m;
        uploadLayer(base + m, g_LayerSources[base + m]);
    }
    g_ConnectedBase[layer] = base;
    return base;
}

// (Re)uploads a 2D texture at its own size: pack image, else the original.
inline bool uploadStandard(GLuint texID, const TextureSource& src) {
    std::string file = packOverride(src.requested);
    int width = 0, height = 0, nrChannels = 0;
    stbi_set_flip_vertically_on_load(false);
    unsigned char* data = file.empty() ? nullptr : stbi_load(file.c_str(), &width, &height, &nrChannels, 4);
    if (!data && !src.resolved.empty()) {
        file = src.resolved;
        data = stbi_load(file.c_str(), &width, &height, &nrChannels, 4);
    }
    if (!data) return false;

    rhi::uploadNativeTextureRGBA8Into(texID, width, height, data);
    stbi_image_free(data);

    std::cout << "[Texture] Loaded " << file << " (" << width << "x" << height << ")" << std::endl;
    return true;
}

// Every folder a mod was loaded from. Pictures asked for after loading (the HUD, items
// used later) are looked for in all of them, since by then the "current mod" is just
// whichever loaded last.
inline std::vector<std::string> g_ModFolders;

// Where a picture is. The calling mod's own folder comes first, so a mod always gets its
// own picture even if the game or another folder has a file with the same name.
// "" if nowhere.
inline std::string findTextureFile(const std::string& path) {
    std::vector<std::string> searchPaths = {
        g_CurrentModPath + "/textures/" + path,
        g_CurrentModPath + "/" + path,
        "../../" + g_CurrentModPath + "/textures/" + path,
        "../../" + g_CurrentModPath + "/" + path,
        path,
        "textures/" + path,
        "../../textures/" + path,
        "games/" + g_ActiveGameFolder + "/textures/" + path,
        "../../games/" + g_ActiveGameFolder + "/textures/" + path
    };
    for (const auto& dir : g_ModFolders) {
        searchPaths.push_back(dir + "/textures/" + path);
        searchPaths.push_back(dir + "/" + path);
    }
    for (const auto& p : searchPaths) {
        std::error_code ec;
        if (!p.empty() && fs::is_regular_file(p, ec)) return fs::absolute(p, ec).string();
    }
    return indexedTexture(path);   // anywhere in the game or a mod, by name
}

inline GLuint loadStandardTexture(const std::string& path) {
    std::string finalPath = path;
    std::vector<std::string> searchPaths = {
        path,
        "textures/" + path,
        "../../textures/" + path,
        g_CurrentModPath + "/" + path,
        g_CurrentModPath + "/textures/" + path,
        "../../" + g_CurrentModPath + "/" + path,
        "games/" + g_ActiveGameFolder + "/textures/" + path,
        "../../games/" + g_ActiveGameFolder + "/textures/" + path
    };
    for (const auto& dir : g_ModFolders) {   // any loaded mod's folder (see g_ModFolders)
        searchPaths.push_back(dir + "/textures/" + path);
        searchPaths.push_back(dir + "/" + path);
    }

    bool found = false;
    for (const auto& p : searchPaths) {
        if (!p.empty() && fs::exists(p)) {
            finalPath = fs::absolute(p).string();
            found = true;
            break;
        }
    }
    if (!found) {   // anywhere in the game or a mod, by name
        const std::string indexed = indexedTexture(path);
        if (!indexed.empty()) { finalPath = indexed; found = true; }
    }
    if (!found && packOverride(path).empty()) {
        std::cerr << "[Texture] NOT FOUND: " << path << " - no file with that name anywhere in "
                  << textureSearchHint() << std::endl;
        return 0;
    }

    GLuint texID = rhi::newNativeTextureHandle();
    const TextureSource src{ path, found ? finalPath : "" };
    if (!uploadStandard(texID, src)) {
        std::cerr << "[Texture] Failed to decode: " << (found ? finalPath : path) << std::endl;
        rhi::deleteNativeTexture(texID);
        return 0;
    }
    g_StandardTextureSources[texID] = src;
    return texID;
}

// Re-uploads every texture with the current pack. No restart needed.
inline void reloadAllTextures() {
    for (int i = 0; i < static_cast<int>(g_LayerSources.size()); ++i) uploadLayer(i, g_LayerSources[i]);
    for (const auto& [id, src] : g_StandardTextureSources) uploadStandard(id, src);
    std::cout << "[Texture] Reloaded " << g_LayerSources.size() << " block textures and "
              << g_StandardTextureSources.size() << " UI textures"
              << (g_TexturePackStack.empty() ? std::string(" (default)")
                  : " with " + std::to_string(g_TexturePackStack.size()) + " pack(s), '" + g_ActiveTexturePack + "' on top")
              << std::endl;
}

// active_pack.txt: one pack per line, the one that wins first
inline std::vector<std::string> readActiveTexturePacks() {
    texpacks::unpackZips(texturePacksRoot());
    bsvfs::ifstream in(texturePacksRoot() / "active_pack.txt");
    std::vector<std::string> packs;
    std::string name;
    while (std::getline(in, name)) {
        while (!name.empty() && (name.back() == '\r' || name.back() == ' ')) name.pop_back();
        std::error_code ec;
        if (!isSafeFolderName(name) || !fs::is_directory(texturePacksRoot() / name, ec)) continue;
        if (std::find(packs.begin(), packs.end(), name) == packs.end()) packs.push_back(name);
    }
    return packs;
}

struct TexturePackInfo {
    std::string id, title, author, description, path, image, icon, version;
    int images = 0;      // image files in the pack
    int replaces = 0;    // how many of the game's textures it replaces
};

// "Default" first, then every folder in texturepacks/.
inline std::vector<TexturePackInfo> listTexturePacks() {
    std::vector<TexturePackInfo> packs;
    TexturePackInfo def;
    def.title = "Default";
    def.description = "The game's own textures.";
    packs.push_back(def);

    const fs::path root = texturePacksRoot();
    std::error_code ec;
    fs::create_directories(root, ec);
    texpacks::unpackZips(root);

    std::vector<TexturePackInfo> found;
    for (const auto& entry : fs::directory_iterator(root, ec)) {
        if (!entry.is_directory()) continue;
        TexturePackInfo p;
        p.id = entry.path().filename().string();
        p.path = entry.path().string();
        p.image = resolvePreviewImage(entry.path(), "");
        p.icon = resolveIconImage(entry.path(), "", true);

        const fs::path conf = entry.path() / "pack.conf";
        if (fs::exists(conf, ec)) {
            auto kv = readConfFile(conf);
            p.title = kv.count("title") ? kv["title"] : kv["name"];
            p.author = kv["author"];
            p.description = kv["description"];
            p.image = resolvePreviewImage(entry.path(), kv["image"]);
            p.icon = resolveIconImage(entry.path(), kv["icon"], true);
            if (kv.count("version")) p.version = kv["version"];
        }
        if (p.title.empty()) p.title = p.id;

        for (const auto& f : fs::recursive_directory_iterator(entry.path(), ec)) {
            if (f.is_regular_file() && f.path().extension() == ".png") ++p.images;
        }

        std::set<std::string> counted;
        auto count = [&](const std::string& requested) {
            if (counted.insert(requested).second && !packOverrideFor(p.id, requested).empty()) ++p.replaces;
        };
        for (const auto& s : g_LayerSources) count(s.requested);
        for (const auto& [id, s] : g_StandardTextureSources) count(s.requested);

        found.push_back(p);
    }
    std::sort(found.begin(), found.end(),
              [](const TexturePackInfo& a, const TexturePackInfo& b) { return a.title < b.title; });
    packs.insert(packs.end(), found.begin(), found.end());
    return packs;
}

// Where the files of the packs in use are, the one that wins first: each pack's folder and its assets/<name>/ folders.
inline std::vector<std::string> packFolders() {
    std::vector<std::string> out;
    for (const std::string& pack : g_TexturePackStack) {
        const fs::path root = texturePacksRoot() / pack;
        out.push_back(root.string());
        std::error_code ec;
        std::vector<std::string> spaces;
        for (fs::directory_iterator d(root / "assets", ec), end; !ec && d != end; d.increment(ec))
            if (std::error_code e2; d->is_directory(e2)) spaces.push_back(d->path().string());
        std::sort(spaces.begin(), spaces.end());
        out.insert(out.end(), spaces.begin(), spaces.end());
    }
    return out;
}

// Uses these packs, the one that wins first (none = default), saves the choice and reloads every texture.
inline bool setTexturePacks(const std::vector<std::string>& ids, std::string& error) {
    std::error_code ec;
    std::vector<std::string> packs;
    for (const std::string& id : ids) {
        if (id.empty()) continue;
        if (!isSafeFolderName(id) || !fs::is_directory(texturePacksRoot() / id, ec)) {
            error = "Texture pack not found.";
            return false;
        }
        if (std::find(packs.begin(), packs.end(), id) == packs.end()) packs.push_back(id);
    }
    g_TexturePackStack = packs;
    g_ActiveTexturePack = packs.empty() ? std::string() : packs.front();

    fs::create_directories(texturePacksRoot(), ec);
    std::ofstream out(texturePacksRoot() / "active_pack.txt", std::ios::trunc);
    for (const std::string& id : packs) out << id << "\n";
    if (!out) std::cerr << "[Texture] Could not save the chosen texture packs" << std::endl;

    reloadAllTextures();
    ++g_TexturePackGeneration;
    if (g_OnTexturePacksChanged) g_OnTexturePacksChanged();
    return true;
}

// Switches to one pack alone ("" = default).
inline bool setTexturePack(const std::string& id, std::string& error) {
    return setTexturePacks({ id }, error);
}

inline void openFolder(const fs::path& folder) {
    std::error_code ec;
    fs::create_directories(folder, ec);
    std::string abs = fs::absolute(folder, ec).string();
    abs.erase(std::remove(abs.begin(), abs.end(), '"'), abs.end());
#if defined(_WIN32)
    const std::string cmd = "explorer \"" + abs + "\"";
#elif defined(__APPLE__)
    const std::string cmd = "open \"" + abs + "\"";
#else
    const std::string cmd = "xdg-open \"" + abs + "\"";
#endif
    std::system(cmd.c_str());
}

inline void openTexturePacksFolder() {
    std::error_code ec;
    fs::create_directories(texturePacksRoot(), ec);
    std::string abs = fs::absolute(texturePacksRoot(), ec).string();
    abs.erase(std::remove(abs.begin(), abs.end(), '"'), abs.end());
#if defined(_WIN32)
    const std::string cmd = "explorer \"" + abs + "\"";
#elif defined(__APPLE__)
    const std::string cmd = "open \"" + abs + "\"";
#else
    const std::string cmd = "xdg-open \"" + abs + "\" &";
#endif
    (void)std::system(cmd.c_str());
}

// ===========================================================================
// Models: finding model files, and models placed in the world from Lua
// ===========================================================================

// Finds a mod asset (model or texture). Tries the path as given, then the current
// mod's folder (and its models/ or textures/ subfolder), then the game folder.
inline std::string resolveAssetPath(const std::string& path, const std::string& subfolder) {
    if (path.empty()) return "";
    const std::string file = fs::path(path).filename().string();
    const std::vector<std::string> candidates = {
        path,
        "../../" + path,
        g_CurrentModPath + "/" + path,
        g_CurrentModPath + "/" + subfolder + "/" + file,
        "games/" + g_ActiveGameFolder + "/" + path,
        "../../games/" + g_ActiveGameFolder + "/" + path,
        subfolder + "/" + file,
        "../../" + subfolder + "/" + file,
    };
    for (const auto& p : candidates) {
        std::error_code ec;
        if (!p.empty() && fs::is_regular_file(p, ec)) return p;
    }
    // Asked for after loading (a command, a timer): by then the "current mod" is whichever loaded
    // last, so every mod's folder is looked in, as for pictures
    for (const std::string& folder : g_ModFolders) {
        for (const std::string& p : { folder + "/" + path, folder + "/" + subfolder + "/" + file }) {
            std::error_code ec;
            if (fs::is_regular_file(p, ec)) return p;
        }
    }
    return "";
}

// A model's pictures: `explicitTex` (load_model's texture / an entity's "texture") or the one the
// file names as its main texture, then any other picture a .bbmodel lists but doesn't hold inside
// (looked for by its file name, like the main one). Embedded ones are already loaded.
// A picture made from others, by name: "base.png#rrggbb+layer.png#rrggbb+top.png". "#rrggbb" colours the one
// before it; each "+" lays another of the same size on top ("+&layer.png": only where the picture under it is
// already solid, for markings on something with holes). Worn pictures and model textures may be named like this.
inline GLuint composePicture(const std::string& name) {
    unsigned char* px = nullptr;
    int w = 0, h = 0;
    size_t from = 0;
    while (from <= name.size()) {
        size_t plus = name.find('+', from);
        if (plus == std::string::npos) plus = name.size();
        const std::string part = name.substr(from, plus - from);
        from = plus + 1;
        const size_t hash = part.find('#');
        glm::vec3 colour(1.0f);
        if (hash != std::string::npos && !itemtint::parseHex(part, hash + 1, colour)) colour = glm::vec3(1.0f);
        const bool atop = !part.empty() && part[0] == '&';
        const size_t start = atop ? 1 : 0;
        const std::string file = findTextureFile(part.substr(start, hash == std::string::npos ? hash : hash - start));
        int lw = 0, lh = 0, n = 0;
        stbi_set_flip_vertically_on_load(false);
        unsigned char* layer = file.empty() ? nullptr : stbi_load(file.c_str(), &lw, &lh, &n, 4);
        if (layer && hash != std::string::npos)
            for (int i = 0; i < lw * lh; ++i)
                for (int k = 0; k < 3; ++k) layer[i * 4 + k] = static_cast<unsigned char>(std::lround(layer[i * 4 + k] * colour[k]));
        if (!px) {
            if (!layer) return 0;              // no base: nothing to show
            px = layer; w = lw; h = lh;
            continue;
        }
        if (layer && lw == w && lh == h)
            for (int i = 0; i < w * h; ++i) {
                const int a = atop && px[i * 4 + 3] == 0 ? 0 : layer[i * 4 + 3];
                for (int k = 0; k < 3; ++k) px[i * 4 + k] = static_cast<unsigned char>((layer[i * 4 + k] * a + px[i * 4 + k] * (255 - a)) / 255);
                px[i * 4 + 3] = static_cast<unsigned char>(std::max<int>(px[i * 4 + 3], a));
            }
        if (layer) stbi_image_free(layer);
    }
    if (!px) return 0;
    const GLuint t = rhi::uploadNativeTextureRGBA8(0, w, h, px);
    stbi_image_free(px);
    return t;
}

// Pictures made while the game runs (engine.set_picture), named "@...": a model texture may name one. The
// handle is made at its first mention, white until filled, and keeps its number when the picture changes.
inline std::map<std::string, GLuint> g_RuntimePictures;
inline GLuint runtimePicture(const std::string& name) {
    auto it = g_RuntimePictures.find(name);
    if (it != g_RuntimePictures.end()) return it->second;
    if (g_RuntimePictures.size() >= 512) return 0;
    const unsigned char white[4] = { 255, 255, 255, 255 };
    const GLuint t = rhi::newNativeTextureHandle();
    rhi::uploadNativeTextureRGBA8Into(t, 1, 1, white);
    g_RuntimePictures[name] = t;
    return t;
}

inline void loadModelTextures(AnimatedModel& model, const std::string& explicitTex) {
    const std::string tex = explicitTex.empty() ? model.textureHint : explicitTex;
    if (!tex.empty() && tex[0] == '@') {
        model.texture = runtimePicture(tex);
    } else if (!tex.empty() && tex.find_first_of("+#") != std::string::npos) {
        model.texture = composePicture(tex);
    } else if (!tex.empty()) {
        const std::string texPath = resolveAssetPath(tex, "textures");
        model.texture = loadStandardTexture(texPath.empty() ? tex : texPath);
    }
    for (size_t i = 1; i < model.textures.size(); ++i) {
        ModelTexture& t = model.textures[i];
        if (t.id || t.name.empty()) continue;
        const std::string texPath = resolveAssetPath(t.name, "textures");
        if (texPath.empty()) {
            std::cerr << "[Model] Texture " << t.name << " isn't in the model file or the mod's folder: "
                      << "its faces use the main texture" << std::endl;
            continue;
        }
        t.id = loadStandardTexture(texPath);
    }
    for (ModelTexture& t : model.textures) {       // animated ones: every frame's picture
        if (!t.frames.empty()) continue;
        for (const std::string& n : t.frameNames) {
            const std::string path = resolveAssetPath(n, "textures");
            const GLuint id = loadStandardTexture(path.empty() ? n : path);
            if (id) t.frames.push_back(id);
        }
    }
}

struct ModelInstance {
    std::shared_ptr<AnimatedModel> model;
    glm::vec3 position{0.0f};
    float yaw = 0.0f;        // degrees
    float scale = 1.0f;
    bool visible = true;
    // engine.set_model_transform: tipped up or down, stretched along its own axes, and lit by itself
    float pitch = 0.0f;              // degrees about its own x axis, after the yaw
    glm::vec3 stretch{1.0f};         // times scale
    bool glow = false;               // drawn at full brightness wherever it is
    bool translucent = false;        // blended by its texture's alpha, drawn after the solid things
    glm::vec4 tint{0.0f};            // rgb mixed into its colours, a = how much
};

inline std::map<int, ModelInstance> g_ModelInstances;   // models placed with engine.add_model

// Models by name (engine.register_model): a block or entity says model = "name" instead of a file
inline std::map<std::string, std::string> g_RegisteredModels;   // name -> JSON text, or a file path

// Loads a model from whatever a definition's `model` holds: a table's JSON ("inline:{...}"), a registered
// name, or a file (found in the mod's folder or its models/ folder). Says why on failure.
inline bool loadModelRef(AnimatedModel& m, const std::string& ref, const std::string& what) {
    std::string text;
    if (ref.rfind("inline:", 0) == 0) text = ref.substr(7);
    else {
        const auto it = g_RegisteredModels.find(ref);
        if (it != g_RegisteredModels.end()) {
            if (!it->second.empty() && (it->second[0] == '{' || it->second[0] == '[')) text = it->second;
            else { m.loadFromFile(it->second); return m.loaded; }
        }
    }
    if (!text.empty()) { m.loadFromJsonText(text, what); return m.loaded; }
    const std::string resolved = resolveAssetPath(ref, "models");
    if (resolved.empty()) {
        std::cerr << "[Model] " << what << ": model not found: " << ref << " (looked in the mod's folder and its models/ folder, and in engine.register_model names)" << std::endl;
        return false;
    }
    m.loadFromFile(resolved);
    return m.loaded;
}

struct PlacedModelBlock {
    glm::ivec3 pos;
    uint8_t meta = 0;
};
inline std::vector<PlacedModelBlock> g_CustomModelBlocks;

inline void recordPlacedModelBlock(const glm::ivec3& pos, uint8_t meta, const BlockProperty& prop) {
    if (prop.modelPath.empty()) return;
    for (auto& existing : g_CustomModelBlocks) {
        if (existing.pos == pos) {
            existing.meta = meta;
            return;
        }
    }
    g_CustomModelBlocks.push_back({ pos, meta });
}

struct BlockModelEntry {
    std::shared_ptr<AnimatedModel> model;
    glm::vec3 lo{0.0f}, hi{0.0f};   // the model's box in block units, as drawn (origin = middle of the floor)
    bool hasBox = false;
};

// The models of model blocks, by block id. Cleared when the mods reload (ids start again from 1 and the textures are
// deleted and made again: a kept model would show another block's shape, or draw with a texture that no longer exists).
struct BlockModelCacheT {
    std::unordered_map<uint32_t, BlockModelEntry> block, item;
    std::unordered_set<uint32_t> failedBlock, failedItem;
    std::unordered_map<std::string, BlockModelEntry> frame;   // engine.set_block_frames: the models of the frames, by name
    std::unordered_set<std::string> failedFrame;
};
inline BlockModelCacheT g_BlockModelCache;

// The block's model, loaded on first use (nullptr if it can't be loaded)
// A model written in a mod's code without the faces at its top (ends & 1) and bottom (ends & 2) of the block
inline std::string modelWithoutEnds(const std::string& model, int ends) {
    nlohmann::json j = nlohmann::json::parse(model.substr(7), nullptr, false);
    if (!j.is_object() || !j.contains("elements") || !j["elements"].is_array()) return model;
    for (auto& el : j["elements"]) {
        if (!el.is_object() || !el.contains("faces") || !el["faces"].is_object()) continue;
        auto at = [&](const char* k) { return el.contains(k) && el[k].is_array() && el[k].size() == 3 && el[k][1].is_number() ? el[k][1].get<double>() : 8.0; };
        if ((ends & 1) && at("to") >= 16.0) el["faces"].erase("up");
        if ((ends & 2) && at("from") <= 0.0) el["faces"].erase("down");
    }
    return "inline:" + j.dump();
}

inline BlockModelEntry* blockModelEntry(const BlockProperty& prop, const std::string& explicitTex = "", bool forItem = false, uint8_t meta = 0,
                                        const std::string* armPath = nullptr, int armSide = -1, int hideEnds = 0) {
    std::string path = forItem && !prop.itemModelPath.empty() ? prop.itemModelPath : prop.modelPath;
    if (armPath) { path = *armPath; forItem = false; }      // one arm of a neighbour-aware model (connect_model): cached under its own key
    forItem = forItem && !prop.itemModelPath.empty();     // (no item model: the block's own)
    // model_by_meta: this meta value has its own model (the others use `model`)
    if (!armPath && !forItem && meta < prop.modelByMeta.size() && !prop.modelByMeta[meta].empty()) path = prop.modelByMeta[meta];
    if (path.empty()) return nullptr;
    uint32_t key = (static_cast<uint32_t>(prop.id) << 8) | (prop.modelByMeta.empty() || forItem ? 0u : meta);
    if (armPath) key = 0x80000000u | (static_cast<uint32_t>(prop.id) << 7) | (static_cast<uint32_t>(hideEnds) << 5)
                       | static_cast<uint32_t>(armSide);   // (sides 0-5 are arms, 16+mask the centres; hideEnds: see connect_hide_between)
    if (hideEnds != 0 && path.rfind("inline:", 0) == 0) path = modelWithoutEnds(path, hideEnds);
    auto& s_BlockModels = g_BlockModelCache.block; auto& s_ItemModels = g_BlockModelCache.item;
    auto& s_FailedBlockModels = g_BlockModelCache.failedBlock; auto& s_FailedItemModels = g_BlockModelCache.failedItem;
    // (a stack's own picture: one more copy of the item's model for each picture met)
    if (forItem && !explicitTex.empty()) {
        static std::map<std::string, BlockModelEntry> s_Looks;
        static uint64_t s_LooksFor = 0;
        const uint64_t now = static_cast<uint64_t>(s_ItemModels.size());
        if (now == 0 && s_LooksFor != 0) s_Looks.clear();            // (the mods were reloaded)
        const std::string lk = std::to_string(prop.id) + "|" + explicitTex;
        if (const auto found = s_Looks.find(lk); found != s_Looks.end()) return &found->second;
        if (s_Looks.size() >= 256) s_Looks.clear();
        auto m = std::make_shared<AnimatedModel>();
        if (!loadModelRef(*m, path, "block '" + prop.name + "'")) return nullptr;
        loadModelTextures(*m, explicitTex);
        BlockModelEntry* plain = blockModelEntry(prop, "", true);
        if (!plain) return nullptr;
        BlockModelEntry e = *plain;
        e.model = std::move(m);
        s_LooksFor = static_cast<uint64_t>(s_ItemModels.size());
        return &(s_Looks[lk] = std::move(e));
    }
    auto& s_BlockModelsRef = forItem ? s_ItemModels : s_BlockModels;
    auto& s_FailedRef = forItem ? s_FailedItemModels : s_FailedBlockModels;
    if (s_FailedRef.count(key)) return nullptr;
    auto it = s_BlockModelsRef.find(key);
    if (it != s_BlockModelsRef.end()) return &it->second;

    auto loadedModel = std::make_shared<AnimatedModel>();
    if (!loadModelRef(*loadedModel, path, "block '" + prop.name + "'")) {
        s_FailedRef.insert(key);
        return nullptr;
    }
    std::string tex = explicitTex.empty() ? prop.modelTexture : explicitTex;
    if (tex.empty() && loadedModel->textureHint.empty() && !prop.name.empty()) tex = prop.name + ".png";
    loadModelTextures(*loadedModel, tex);

    BlockModelEntry e;
    glm::vec3 lo(1e9f), hi(-1e9f);
    bool any = false;
    std::function<void(const std::shared_ptr<Bone>&)> walk = [&](const std::shared_ptr<Bone>& b) {
        if (b->hasBounds) { lo = glm::min(lo, b->boundsMin); hi = glm::max(hi, b->boundsMax); any = true; }
        for (const auto& c : b->children) walk(c);
    };
    for (const auto& rb : loadedModel->rootBones) walk(rb);
    if (any) {
        const float sc = loadedModel->isB3D ? loadedModel->scale : 1.0f;
        lo *= sc; hi *= sc;
        if (!loadedModel->isB3D) { const float x0 = -hi.x, x1 = -lo.x; lo.x = x0; hi.x = x1; }
        e.lo = lo; e.hi = hi; e.hasBox = true;
        // The box you aim at and the outline wraps (ModelBlockBox.h)
        glm::vec3 mn = glm::clamp(glm::vec3(lo.x + 0.5f, lo.y, lo.z + 0.5f) - glm::vec3(0.01f), glm::vec3(0.0f), glm::vec3(1.0f));
        glm::vec3 mx = glm::clamp(glm::vec3(hi.x + 0.5f, hi.y, hi.z + 0.5f) + glm::vec3(0.01f), glm::vec3(0.0f), glm::vec3(1.0f));
        if (!forItem && mx.x - mn.x >= 0.05f && mx.y - mn.y >= 0.05f && mx.z - mn.z >= 0.05f)
            BlockRegistry::getInstance().setAutoSelectionBox(prop.id, mn, mx);
    }
    e.model = std::move(loadedModel);
    return &(s_BlockModelsRef[key] = std::move(e));
}

inline GLuint g_ModelShader = 0;   // the model shader (set by main), for items drawn outside the world pass

// Does a neighbour-aware block (connects_to) join this neighbour? The same block, a name in its list, "solid" (a full opaque
// block), or a block that carries one of the listed labels in `joins`.
inline bool blockConnectsTo(const BlockProperty& self, const BlockProperty& nb) {
    if (nb.id == self.id) return true;
    for (const std::string& c : self.connectsTo) {
        if (c == nb.name) return true;
        if (c == "solid") { if (nb.isWalkable && !nb.isTransparent && !nb.isCutout && nb.modelPath.empty() && nb.pattern == "cube") return true; }
        else if (!nb.joins.empty() && c == nb.joins) return true;
    }
    return false;
}

// How does a neighbour-aware block join on one of the four sides (0 north, 1 east, 2 south, 3 west)?
//   0 not joined   1 joined at the same height   2 joined one step UP (needs connect_steps)   3 joined one step DOWN (needs connect_steps)
// A flat join wins over a step. Used by the drawing code.
inline int blockConnectSide(const BlockProperty& prop, int bx, int by, int bz, int side, const std::function<BlockId(int, int, int)>& blockAt) {
    static const int kOffH[4][3] = { {0,0,-1}, {1,0,0}, {0,0,1}, {-1,0,0} };
    auto& reg = BlockRegistry::getInstance();
    const int sx = bx + kOffH[side][0], sz = bz + kOffH[side][2];
    const BlockId flat = blockAt(sx, by, sz);
    // the back of a stair is a whole face: what joins "solid" blocks joins it too
    if (flat != 0 && g_WorldInstance && shape::isStairs(reg.getBlock(flat)) &&
        std::find(prop.connectsTo.begin(), prop.connectsTo.end(), "solid") != prop.connectsTo.end() &&
        (g_WorldInstance->getMetadataAt({sx, by, sz}) & 3) == ((side + 2) & 3)) return 1;
    if (flat != 0 && blockConnectsTo(prop, reg.getBlock(flat))) {
        const BlockProperty& nb = reg.getBlock(flat);
        // (joins_sides_only: its front and back stay bare; meta 0 / 2 = its sides are east and west)
        if (!nb.joinsSidesOnly || !g_WorldInstance || ((side & 1) != (g_WorldInstance->getMetadataAt({sx, by, sz}) & 1))) return 1;
    }
    if (!prop.connectSteps) return 0;
    auto fullSolid = [&](BlockId id) {
        if (id == 0) return false;
        const BlockProperty& nb = reg.getBlock(id);
        return nb.isWalkable && !nb.isTransparent && !nb.isCutout && nb.modelPath.empty() && nb.pattern == "cube";
    };
    const BlockId upN = blockAt(sx, by + 1, sz);
    if (upN != 0 && blockConnectsTo(prop, reg.getBlock(upN)) && !fullSolid(blockAt(bx, by + 1, bz))) return 2;
    const BlockId dnN = blockAt(sx, by - 1, sz);
    if (dnN != 0 && blockConnectsTo(prop, reg.getBlock(dnN)) && !fullSolid(flat)) return 3;
    return 0;
}

// One frame of a block that has frames (api/BlockFrames.h): loaded on first use, kept until the mods reload
inline BlockModelEntry* blockFrameEntry(const BlockProperty& prop, const std::string& explicitTex, const std::string& modelName) {
    auto& c = g_BlockModelCache;
    if (c.failedFrame.count(modelName)) return nullptr;
    auto it = c.frame.find(modelName);
    if (it != c.frame.end()) return &it->second;
    auto m = std::make_shared<AnimatedModel>();
    if (!loadModelRef(*m, modelName, "frame of block '" + prop.name + "'")) { c.failedFrame.insert(modelName); return nullptr; }
    std::string tex = explicitTex;
    if (tex.empty() && m->textureHint.empty() && !prop.name.empty()) tex = prop.name + ".png";
    loadModelTextures(*m, tex);
    BlockModelEntry e; e.model = std::move(m);
    return &(c.frame[modelName] = std::move(e));
}

inline void loadAndDrawBlockModel(const BlockProperty& prop,
                                   int bx, int by, int bz,
                                   uint8_t meta,
                                   GLuint modelShaderProgram,
                                   const rhi::Uniform& localLight,
                                   const std::string& explicitTex = "",
                                   const std::function<BlockId(int, int, int)>* blockAt = nullptr) {
    // connect_center_models: the centre depends on which of the four sides are joined (a pane's post leaves out the faces an arm covers)
    int joinedMask = 0;
    if (prop.connects() && blockAt) {
        static const int kOffH[4][3] = { {0,0,-1}, {1,0,0}, {0,0,1}, {-1,0,0} };
        for (int side = 0; side < 4; ++side) {
            const std::string& ap = !prop.connectModels[side].empty() ? prop.connectModels[side] : prop.connectModel;
            if (ap.empty()) continue;
            if (blockConnectSide(prop, bx, by, bz, side, *blockAt) != 0) joinedMask |= 1 << side;
        }
    }
    // connect_hide_between: where the block above or below covers an end of the post or of an arm, that face is left
    // out, or the two lie in the same place and flicker. vertical(side): 1 = not the top face, 2 = not the bottom one.
    bool stackUp = false, stackDown = false;
    if (prop.connectHideBetween && blockAt) {
        auto& reg = BlockRegistry::getInstance();
        auto family = [&](BlockId id) { return id != 0 && (id == prop.id || (!prop.joins.empty() && reg.getBlock(id).joins == prop.joins
                                                                             && reg.getBlock(id).connectHideBetween)); };
        stackUp = family((*blockAt)(bx, by + 1, bz));
        stackDown = family((*blockAt)(bx, by - 1, bz));
    }
    auto vertical = [&](int side) {
        int f = 0;
        if (stackUp && (side < 0 || blockConnectSide(prop, bx, by + 1, bz, side, *blockAt) != 0)) f |= 1;
        if (stackDown && (side < 0 || blockConnectSide(prop, bx, by - 1, bz, side, *blockAt) != 0)) f |= 2;
        return f;
    };
    BlockModelEntry* e = nullptr;
    if (joinedMask != 0 && !prop.centerModels[joinedMask].empty())
        e = blockModelEntry(prop, explicitTex, false, 0, &prop.centerModels[joinedMask], 16 + joinedMask, vertical(-1));
    else if (joinedMask == 0 && !prop.centerModels[0].empty())
        e = blockModelEntry(prop, explicitTex, false, 0, &prop.centerModels[0], 16, vertical(-1));
    if (!e) e = blockModelEntry(prop, explicitTex, false, meta);
    if (!e) return;
    std::shared_ptr<AnimatedModel> model = e->model;
    if (blockframes::active()) {   // a moving texture (conveyor belt): the frame for this moment
        if (const std::string* fm = blockframes::current(prop.name)) { if (BlockModelEntry* fe = blockFrameEntry(prop, explicitTex, *fm)) model = fe->model; }
    }

    const glm::vec3 worldPos(
        static_cast<float>(bx) + 0.5f,
        static_cast<float>(by),
        static_cast<float>(bz) + 0.5f
    );
    if (localLight.valid()) {
        const glm::vec3 lit = modelLightAt(worldPos + glm::vec3(0.0f, 0.25f, 0.0f));
        localLight.setVec3(lit.r, lit.g, lit.b);
    }

    // Bedrock / Blockbench / Java model files are already in blocks (16 pixels each); b3d meshes are in their own units
    const float blockModelScale = model->isB3D ? 1.0f / 16.0f : 1.0f;
    glm::mat4 world = glm::translate(glm::mat4(1.0f), prop.randomOffset ? worldPos + shape::plantShift(bx, bz) : worldPos);
    if (blockspin::active()) blockspin::apply(world, bx, by, bz, prop.name);   // a spinning block (shaft, cog, fan): turned about its middle
    // rotation = "facing": the model's front (north, -z, in the file) turns to face the way the block was placed
    if (prop.rotation == 4 || (prop.rotation == 5 && meta <= 3))
        world = glm::rotate(world, glm::radians(-90.0f * static_cast<float>(meta & 3)), glm::vec3(0.0f, 1.0f, 0.0f));
    // rotation = "facing_all", meta 4 / 5: the front looks up / down (a tip about the cell's middle, front = north in the file)
    if (prop.rotation == 5 && (meta == 4 || meta == 5)) {
        world = glm::translate(world, glm::vec3(0.0f, 0.5f, 0.0f));
        world = glm::rotate(world, glm::radians(meta == 4 ? 90.0f : -90.0f), glm::vec3(1.0f, 0.0f, 0.0f));
        world = glm::translate(world, glm::vec3(0.0f, -0.5f, 0.0f));
    }
    world = glm::scale(world, glm::vec3(blockModelScale));
    model->draw(modelShaderProgram, world);

    // Neighbour-aware models (connects_to): an arm towards every side whose neighbour this block joins
    if (prop.connects() && blockAt) {
        static const int kOff[6][3] = { {0,0,-1}, {1,0,0}, {0,0,1}, {-1,0,0}, {0,1,0}, {0,-1,0} };   // north east south west up down
        auto& reg = BlockRegistry::getInstance();
        for (int side = 0; side < 6; ++side) {
            const std::string& armPath = !prop.connectModels[side].empty() ? prop.connectModels[side] : prop.connectModel;
            if (armPath.empty()) continue;
            int stepKind = 1;
            if (side < 4) { stepKind = blockConnectSide(prop, bx, by, bz, side, *blockAt); if (stepKind == 0) continue; }
            else {
                const BlockId nid = (*blockAt)(bx + kOff[side][0], by + kOff[side][1], bz + kOff[side][2]);
                if (nid == 0 || !blockConnectsTo(prop, reg.getBlock(nid))) continue;
            }
            if (stepKind == 2 && !prop.connectStepModel.empty()) {   // the climbing piece on the neighbour's wall
                if (BlockModelEntry* se = blockModelEntry(prop, explicitTex, false, 0, &prop.connectStepModel, 6 + side)) {
                    glm::mat4 sm = glm::rotate(glm::translate(glm::mat4(1.0f), worldPos), glm::radians(-90.0f * static_cast<float>(side)), glm::vec3(0.0f, 1.0f, 0.0f));
                    sm = glm::scale(sm, glm::vec3(se->model->isB3D ? 1.0f / 16.0f : 1.0f));
                    se->model->draw(modelShaderProgram, sm);
                }
            }
            BlockModelEntry* ae = blockModelEntry(prop, explicitTex, false, 0, &armPath, side, side < 4 ? vertical(side) : 0);
            if (!ae) continue;
            glm::mat4 am = glm::translate(glm::mat4(1.0f), worldPos);
            if (side < 4) am = glm::rotate(am, glm::radians(-90.0f * static_cast<float>(side)), glm::vec3(0.0f, 1.0f, 0.0f));
            else {   // up / down: tipped about the cell's middle, like facing_all
                am = glm::translate(am, glm::vec3(0.0f, 0.5f, 0.0f));
                am = glm::rotate(am, glm::radians(side == 4 ? 90.0f : -90.0f), glm::vec3(1.0f, 0.0f, 0.0f));
                am = glm::translate(am, glm::vec3(0.0f, -0.5f, 0.0f));
            }
            am = glm::scale(am, glm::vec3(ae->model->isB3D ? 1.0f / 16.0f : 1.0f));
            ae->model->draw(modelShaderProgram, am);
        }
    }
}

// Installs modelitem::g_draw (ModelItem.h): the model as an item - in the hand, hotbar, inventory
inline void installModelItemDrawing() {
    modelitem::g_draw = [](BlockId id, const glm::mat4& unit, const glm::mat4& view, const glm::mat4& proj) -> bool {
        if (!g_ModelShader || id == 0) return false;
        const BlockProperty& prop = BlockRegistry::getInstance().getBlock(id);
        BlockModelEntry* e = blockModelEntry(prop, prop.itemModelPath.empty() ? std::string() : modelitem::g_look, true);   // (an item_model if it has one)
        if (!e) return false;
        const auto& model = e->model;
        glm::vec3 lo = e->lo, hi = e->hi;
        if (!e->hasBox) { lo = glm::vec3(-0.5f, 0.0f, -0.5f); hi = glm::vec3(0.5f, 1.0f, 0.5f); }
        const glm::vec3 ext = hi - lo;
        const float biggest = std::max(0.05f, std::max(ext.x, std::max(ext.y, ext.z)));
        const float k = std::min(1.0f / biggest, 2.0f);
        const glm::vec3 centre = (lo + hi) * 0.5f;
        const float bms = model->isB3D ? 1.0f / 16.0f : 1.0f;
        glm::mat4 world = unit * glm::scale(glm::mat4(1.0f), glm::vec3(k)) * glm::translate(glm::mat4(1.0f), -centre)
                          * glm::scale(glm::mat4(1.0f), glm::vec3(bms));

        // Where a GL error comes from (reported once per place) - an error pending from before is cleared first so it isn't blamed on us
        auto glStage = [&](const char* where) {
            const unsigned int err = rhi::pendingDriverError();
            if (err == 0) return;
            static std::unordered_set<std::string> said;
            if (said.insert(where).second)
                std::cerr << "[ModelItem] GL error 0x" << std::hex << err << std::dec << " " << where << " (block " << prop.name << ")" << std::endl;
        };
        glStage("pending before the item was drawn (not from the item)");
        const unsigned int prog = rhi::currentProgram();
        const bool cullWas = rhi::cullEnabled(), depthWas = rhi::depthTestEnabled();
        rhi::useProgram(g_ModelShader);
        rhi::ProgramView(g_ModelShader).setMat4("view", glm::value_ptr(view));
        rhi::ProgramView(g_ModelShader).setMat4("projection", glm::value_ptr(proj));
        rhi::ProgramView(g_ModelShader).setVec3("u_LocalLight", modelitem::g_light.r, modelitem::g_light.g, modelitem::g_light.b);
        rhi::ProgramView(g_ModelShader).setVec3("u_LightDir", 0.35f, 0.9f, 0.4f);
        rhi::ProgramView(g_ModelShader).setFloat("u_UnderwaterAmount", 0.0f);
        rhi::ProgramView(g_ModelShader).setFloat("u_WeatherLight", 1.0f);
        glStage("setting the shader's uniforms");
        rhi::setCull(false);
        rhi::setDepthTest(true);
        if (!modelitem::g_inWorld) rhi::clearDepth();   // the HUD sits on top of the world: icons get their own depth
        glStage("glClear / state");
        model->draw(g_ModelShader, world);
        glStage("model->draw");
        if (cullWas) rhi::setCull(true);
        if (!depthWas) rhi::setDepthTest(false);
        rhi::useProgram(prog);
        glStage("restoring the program");
        return true;
    };
}

inline int g_NextModelInstance = 1;
inline bool g_ThirdPerson = false;                      // F5 camera (the player model is only drawn in third person)
inline bool g_ThirdPersonFront = false;
inline bool g_HudHidden = false;                        // F1: no HUD, crosshair or hand (screenshots)
inline bool g_ChunkBorders = false;                     // F3+G: the edges of the chunks about you
inline bool g_ThirdPersonCrosshair = true;             // engine.set_third_person_crosshair(false): none behind the player
inline bool g_MainHandViewHidden = false;             // engine.set_mainhand_view_hidden: the same for the main hand
inline bool g_OffhandViewHidden = false;              // engine.set_offhand_view_hidden: only the off hand's own view
inline bool g_HandHidden = false;                       // engine.set_hand_hidden: a game puts your hands out of sight
// The name of what's held (above the hotbar, for a moment after switching)
inline bool g_ShowBlockNames = true;                    // engine.set_block_name_display(false) hides it
inline BlockId g_HeldNameFor = 0;                       // the held item whose name is showing

inline int g_HeldNameSlot = -1;
inline double g_HeldNameSince = -100.0;                 // when it changed (the name fades after 2 s)                 // ...in front of the player, looking back at them (F5 twice)


// ===========================================================================
// Settings (settings.txt next to the mods folder) and key bindings
//   key_<action> = <GLFW key code>      e.g. key_forward = 87
//   fov = 70, render_distance = 10, vsync = 1
// ===========================================================================

// Mouse buttons can be bound to controls too: they're stored as kMouseKeyBase + the GLFW mouse
// button (1000 = left, 1001 = right, 1002 = middle, 1003+ = side buttons), next to the keyboard
// keys (GLFW key codes all lie below 1000).
constexpr int kMouseKeyBase = 1000;
constexpr int kMouseKeyLast = kMouseKeyBase + GLFW_MOUSE_BUTTON_LAST;
inline bool isMouseKey(int key) { return key >= kMouseKeyBase && key <= kMouseKeyLast; }

struct KeyAction {
    const char* id;
    const char* label;
    int defaultKey;
};

// Every rebindable action, in the order shown on the Controls tab.
// Controls mods added (engine.register_keybind): shown on the Controls tab under "Other"
inline std::vector<KeyAction>& modKeyActions() { static std::vector<KeyAction> v; return v; }
inline std::deque<std::string>& modKeyStrings() { static std::deque<std::string> d; return d; }

inline const std::vector<KeyAction>& keyActions() {
    static std::vector<KeyAction> all;
    static size_t builtWith = static_cast<size_t>(-1);
    static const std::vector<KeyAction> base = {
        { "forward",   "Walk Forward",   GLFW_KEY_W },
        { "back",      "Walk Backward",  GLFW_KEY_S },
        { "left",      "Strafe Left",    GLFW_KEY_A },
        { "right",     "Strafe Right",   GLFW_KEY_D },
        { "jump",      "Jump",           GLFW_KEY_SPACE },
        { "sneak",     "Sneak",          GLFW_KEY_LEFT_SHIFT },
        { "sprint",    "Sprint",         GLFW_KEY_LEFT_CONTROL },
        { "pick_block", "Pick Block",    kMouseKeyBase + GLFW_MOUSE_BUTTON_MIDDLE },
        { "drop",      "Drop Item",      GLFW_KEY_Q },
        { "swap_offhand", "Swap Hands",  GLFW_KEY_F },
        { "inventory", "Open Inventory", GLFW_KEY_E },
        { "chat",      "Open Chat",      GLFW_KEY_T },
        { "command",   "Open Command",   GLFW_KEY_SLASH },
        { "third_person", "Toggle Camera View", GLFW_KEY_F5 },
        { "cinematic",    "Cinematic Camera",   GLFW_KEY_UNKNOWN },     // (on/off; no key until the player gives it one)
        { "hide_hud",    "Hide HUD",       GLFW_KEY_F1 },
        { "debug_info",  "Show FPS / Network Info", GLFW_KEY_F3 },
        { "player_list", "List Players",  GLFW_KEY_TAB },
        { "hotbar1",   "Hotbar Slot 1",  GLFW_KEY_1 },
        { "hotbar2",   "Hotbar Slot 2",  GLFW_KEY_2 },
        { "hotbar3",   "Hotbar Slot 3",  GLFW_KEY_3 },
        { "hotbar4",   "Hotbar Slot 4",  GLFW_KEY_4 },
        { "hotbar5",   "Hotbar Slot 5",  GLFW_KEY_5 },
        { "hotbar6",   "Hotbar Slot 6",  GLFW_KEY_6 },
        { "hotbar7",   "Hotbar Slot 7",  GLFW_KEY_7 },
        { "hotbar8",   "Hotbar Slot 8",  GLFW_KEY_8 },
        { "hotbar9",   "Hotbar Slot 9",  GLFW_KEY_9 },
    };
    if (builtWith != modKeyActions().size()) {
        all = base;
        all.insert(all.end(), modKeyActions().begin(), modKeyActions().end());
        builtWith = modKeyActions().size();
    }
    return all;
}

inline std::map<std::string, std::string> g_Settings;

// ---- shader packs (ShaderPacks.h): the player's choice, kept in settings.txt ----
inline shaderpacks::Runner g_ShaderPacks;
inline std::string g_ShaderPackTried;            // what was last loaded (or failed to): "<id>|<game>"
inline bool saveSettings();
inline bool useShaderPack(const std::string& id) {
    if (id.empty()) { g_ShaderPacks.clear(); return true; }
    for (shaderpacks::Info p : shaderpacks::list(g_ActiveGameFolder)) {
        if (p.id != id) continue;
        for (auto& o : p.options) {
            const auto it = g_Settings.find("shaderpack." + p.id + "." + o.id);
            if (it != g_Settings.end()) o.value = std::clamp(std::strtof(it->second.c_str(), nullptr), o.toggle ? 0.0f : o.min, o.toggle ? 1.0f : o.max);
        }
        return g_ShaderPacks.select(p);
    }
    g_ShaderPacks.clear();
    return false;
}
// Called each frame in the world: loads the chosen pack when the choice (or the game) has changed
inline void syncShaderPack() {
    const auto it = g_Settings.find("shader_pack");
    const std::string want = it == g_Settings.end() ? std::string() : it->second;
    const std::string key = want + "|" + g_ActiveGameFolder;
    if (key == g_ShaderPackTried) return;
    g_ShaderPackTried = key;
    useShaderPack(want);
}
inline bool g_SettingsInGame = false;   // settings opened from the pause menu (vs the title screen)

inline fs::path settingsFile() {
    // Found once, at start-up: on a dedicated server the mods are the server's copies (cache/servermods/...),
    // and the player's own settings (name, keys, graphics) must not move there with them.
    static const fs::path file = [] {
        const fs::path mods = globalModsFolder();
        return (mods.has_parent_path() ? mods.parent_path() : fs::path(".")) / "settings.txt";
    }();
    return file;
}

inline void loadSettings() {
    g_Settings = readConfFile(settingsFile());
    if (const auto it = g_Settings.find("simulation_distance"); it != g_Settings.end()) {   // the player's Simulation Distance
        const int n = std::clamp(std::atoi(it->second.c_str()), 2, 12);
        g_BlockMods.randomTickRadius = n;
        g_BlockMods.activeRadius = std::min(n, 3);
    }
}

inline bool saveSettings() {
    const fs::path file = settingsFile();
    const fs::path tmp = file.string() + ".tmp";
    {
        std::ofstream out(tmp, std::ios::trunc);
        if (!out) {
            std::cerr << "[Settings] Could not write " << file.string() << std::endl;
            return false;
        }
        out << "# Game settings. Edited from the Settings screen.\n";
        for (const auto& [k, v] : g_Settings) out << k << " = " << v << "\n";
        // Close explicitly: buffered data is flushed here, so a full disk or a failed write
        // shows up in the stream state now, before the old file is replaced
        out.close();
        if (out.fail()) {
            std::error_code rm;
            fs::remove(tmp, rm);
            std::cerr << "[Settings] Could not finish writing " << file.string() << " (the old settings are kept)" << std::endl;
            return false;
        }
    }
    std::error_code ec;
    if (!replaceFile(tmp, file, ec)) {   // the old settings stay as they were
        std::cerr << "[Settings] Could not replace " << file.string() << ": " << ec.message() << std::endl;
        return false;
    }
    return true;
}

// Reads the saved host key. On Linux/macOS a key file that others can read (made by an older
// version, or copied) is tightened to owner-only first.
inline bool readHostKeyFile(const fs::path& file, std::string& secretKey, std::string& error) {
#ifndef _WIN32
    std::error_code pe;
    fs::permissions(file, fs::perms::owner_read | fs::perms::owner_write, fs::perm_options::replace, pe);
#endif
    bsvfs::ifstream in(file);
    std::getline(in, secretKey);
    if (!in && secretKey.empty()) {
        error = "Could not read the host encryption key " + file.string();
        return false;
    }
    return true;
}

// Writes the new key so that no one else can ever read it, not even for a moment: the file is
// made owner-only (mode 0600, whatever the umask - a umask only removes permissions) BEFORE any
// key byte goes in, written to a private temporary file, flushed to disk, then linked into place
// without replacing anything. Whoever links first wins; a loser deletes its copy and uses the
// winner's key, so the key is made once and every start (and every process) uses that one.
// Returns 1 = written, 0 = someone else's key is there now, -1 = failed.
inline int writeNewHostKeyFile(const fs::path& file, const std::string& secretKey, std::string& error) {
    const std::string text = secretKey + "\n";
#ifndef _WIN32
    const std::string tmp = file.string() + ".tmp." + std::to_string(static_cast<long>(::getpid()));
    ::unlink(tmp.c_str());   // (a leftover of a crashed start with the same pid)
    const int fd = ::open(tmp.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (fd < 0) { error = "Could not create the host encryption key " + tmp + ": " + std::strerror(errno); return -1; }
    ::fchmod(fd, 0600);   // (explicitly, in case the file system ignores the mode above)
    size_t done = 0;
    bool ok = true;
    while (done < text.size()) {
        const ssize_t n = ::write(fd, text.data() + done, text.size() - done);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { ok = false; break; }
        done += static_cast<size_t>(n);
    }
    if (ok && ::fsync(fd) != 0) ok = false;
    if (::close(fd) != 0) ok = false;
    if (!ok) { error = "Could not save the host encryption key " + tmp + ": " + std::strerror(errno); ::unlink(tmp.c_str()); return -1; }
    const int linked = ::link(tmp.c_str(), file.c_str());
    const int linkErr = errno;
    ::unlink(tmp.c_str());
    if (linked == 0) return 1;
    if (linkErr == EEXIST) return 0;
    error = "Could not save the host encryption key " + file.string() + ": " + std::strerror(linkErr);
    return -1;
#else
    // Windows: settings live in the user's own profile folder, which other accounts can't read
    // by default. Written to a temporary file, then moved into place without replacing.
    const fs::path tmp = file.string() + ".tmp";
    {
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (!out) { error = "Could not write the host encryption key " + tmp.string(); return -1; }
        out << text;
        out.close();
        if (out.fail()) {
            std::error_code rm; fs::remove(tmp, rm);
            error = "Could not save the host encryption key " + tmp.string();
            return -1;
        }
    }
    std::error_code ec;
    if (fs::exists(file, ec)) { fs::remove(tmp, ec); return 0; }
    fs::rename(tmp, file, ec);
    if (ec) { std::error_code rm; fs::remove(tmp, rm); error = "Could not save the host encryption key " + file.string() + ": " + ec.message(); return -1; }
    return 1;
#endif
}

inline bool loadOrCreateHostSigningKey(std::string& publicKey, std::string& secretKey, std::string& error) {
    const fs::path file = settingsFile().parent_path() / "host_server_identity.key";
    auto useSaved = [&]() {
        if (!readHostKeyFile(file, secretKey, error)) return false;
        if (!net::signingPublicKeyFromSecret(secretKey, publicKey)) {
            error = "The saved host encryption identity is invalid; restore host_server_identity.key or move it aside to create a new identity";
            return false;
        }
        return true;
    };
    std::error_code ec;
    if (fs::exists(file, ec)) return useSaved();   // made before: always reuse it
    std::string newPublic, newSecret;
    if (!net::generateSigningKeyPair(newPublic, newSecret)) {
        error = "Could not create the host encryption identity";
        return false;
    }
    fs::create_directories(file.parent_path(), ec);
    const int r = writeNewHostKeyFile(file, newSecret, error);
    if (r < 0) return false;
    if (r == 0) return useSaved();   // another start made it first: use that one
    publicKey = newPublic;
    secretKey = newSecret;
    std::cout << "[Server] Created an encryption identity (" << file.string()
              << "). Keep this file private and backed up." << std::endl;
    return true;
}

inline int settingInt(const std::string& name, int fallback) {
    const auto it = g_Settings.find(name);
    if (it == g_Settings.end()) return fallback;
    try { return std::stoi(it->second); } catch (...) { return fallback; }
}

// ===========================================================================
// Multiplayer: player name (settings.txt) and saved servers (servers.txt)
// ===========================================================================

inline std::string playerName() {
    const auto it = g_Settings.find("player_name");
    return it != g_Settings.end() ? it->second : std::string();
}

// Makes sure settings.txt always has a valid player name (a new one like "Player4821"
// is made and saved the first time). Returns the name.
inline std::string ensurePlayerName() {
    std::string name = playerName();
    if (net::validPlayerName(name)) return name;
    std::random_device rd;
    name = "Player" + std::to_string(1000 + rd() % 9000);
    g_Settings["player_name"] = name;
    saveSettings();
    std::cout << "[Settings] No player name set - using " << name << std::endl;
    return name;
}

// Changes the player name (settings.txt + chat). Not allowed while online, since the
// server already knows you by your old name.
inline bool changePlayerName(const std::string& name, std::string& error) {
    if (!net::validPlayerName(name)) {
        error = "Names are 1-16 letters, numbers, _ or -";
        return false;
    }
    if (name != playerName() && (g_Server.running() || g_Client.active())) {
        error = "You can't change your name while playing online";
        return false;
    }
    if (playerName() != name) {
        g_Settings["player_name"] = name;
        saveSettings();
    }
    if (g_ChatSystem) g_ChatSystem->setPlayerName(name);
    return true;
}

// Server settings (Settings > Server): what other players see in their server list.
inline std::string serverMotd() {
    const auto it = g_Settings.find("server_motd");
    return it != g_Settings.end() ? it->second : std::string("A BlockSmith server");
}
inline int serverMaxPlayers() { return std::clamp(settingInt("server_max_players", 50), 2, 200); }
inline int serverPort() {
    const int p = settingInt("server_port", net::kDefaultPort);
    return (p > 0 && p <= 65535) ? p : net::kDefaultPort;
}

// server_icon.png next to settings.txt: shown beside your server in other players' lists.
inline fs::path serverIconFile() { return settingsFile().parent_path() / "server_icon.png"; }

inline std::vector<uint8_t> loadServerIcon() {
    std::vector<uint8_t> bytes;
    std::error_code ec;
    const fs::path file = serverIconFile();
    if (!fs::exists(file, ec)) return bytes;
    if (fs::file_size(file, ec) > net::kMaxIconBytes) {
        std::cerr << "[Server] server_icon.png is too big (max " << net::kMaxIconBytes / 1024
                  << " KB - use a 64x64 image)" << std::endl;
        return bytes;
    }
    bsvfs::ifstream in(file, std::ios::binary);
    bytes.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
    return bytes;
}

// Server icons received from other servers, uploaded as textures (keyed by address).
struct ServerIconTexture { GLuint tex = 0; size_t bytes = 0; uint32_t hash = 0; bool failed = false; };
inline std::map<std::string, ServerIconTexture> g_ServerIcons;

inline uint32_t hashBytes(const std::vector<uint8_t>& b) {
    uint32_t h = 2166136261u;
    for (uint8_t c : b) { h ^= c; h *= 16777619u; }
    return h;
}

// Texture for a server's icon, or 0 if it has none / it couldn't be read.
inline GLuint serverIconTexture(const std::string& address, const std::vector<uint8_t>& png) {
    ServerIconTexture& t = g_ServerIcons[address];
    const uint32_t h = hashBytes(png);
    if (t.bytes == png.size() && t.hash == h) return t.failed ? 0 : t.tex;   // unchanged

    if (t.tex) rhi::deleteNativeTexture(t.tex);
    t = ServerIconTexture{};
    t.bytes = png.size();
    t.hash = h;
    if (png.empty()) { t.failed = true; return 0; }

    int w = 0, hgt = 0, n = 0;
    stbi_set_flip_vertically_on_load(false);
    unsigned char* d = stbi_load_from_memory(png.data(), static_cast<int>(png.size()), &w, &hgt, &n, 4);
    if (!d) { t.failed = true; return 0; }
    t.tex = rhi::uploadNativeTextureRGBA8(0, w, hgt, d);   // (nearest: keeps pixel art crisp)
    stbi_image_free(d);
    return t.tex;
}

// Draws a texture at pixel position (top-left x, y) with the textured UI shader.
inline void drawUITexture(GLuint program, GLuint tex, float x, float y, float w, float h, int fbW, int fbH) {
    static rhi::VertexBuffer& quad = *new rhi::VertexBuffer;   // (never freed: it outlives the window's context)
    if (!quad.valid()) quad.setLayout(4, { {0, 2, 0}, {1, 2, 2} });
    const float x0 = x / fbW * 2.0f - 1.0f, x1 = (x + w) / fbW * 2.0f - 1.0f;
    const float y0 = 1.0f - y / fbH * 2.0f, y1 = 1.0f - (y + h) / fbH * 2.0f;   // y0 = top
    const float v[24] = { x0, y0, 0, 0,  x1, y0, 1, 0,  x1, y1, 1, 1,
                          x0, y0, 0, 0,  x1, y1, 1, 1,  x0, y1, 0, 1 };
    rhi::useProgram(program);
    rhi::bindNativeTexture(0, tex);
    rhi::ProgramView(program).setInt("u_Texture", 0);
    quad.setData(v, 24, true);
    quad.drawTriangles();
}

inline fs::path serversFile() { return settingsFile().parent_path() / "servers.txt"; }

// ===========================================================================
// My Servers: dedicated servers set up from the game (servers/<name>/server.conf),
// run by BlockSmithServer in their own window.
// ===========================================================================
inline fs::path g_ExeDir;   // folder of the game's .exe (set in main)

// ---------------------------------------------------------------------------
// lua_api.txt: what this build of the engine (with the mods that loaded) offers modders.
// Written after the mods load, from what really exists in Lua, so it is never out of date.
// The full guide with explanations is docs/MODDING.md.
// ---------------------------------------------------------------------------
// Custom end marker (LUA): the Lua below contains a closing bracket followed by a quote,
// which would end a plain raw string early.
inline const char* kApiReferenceLua = R"LUA(
local out = {}
local function add(s) out[#out + 1] = s end
local function sorted_keys(t, want)
    local k = {}
    if type(t) ~= "table" then return k end
    -- next, not pairs: a table's own keys, without its __pairs (some engine objects - model
    -- animations - refuse to be listed that way)
    for name, v in next, t do
        if type(name) == "string" and want(v) then k[#k + 1] = name end
    end
    table.sort(k)
    return k
end
local is_fn = function(v) return type(v) == "function" end
local not_fn = function(v) return type(v) ~= "function" end

add("BlockSmith - Lua API reference (written by the engine at startup)")
add("Explanations and examples: docs/MODDING.md. Fluids: docs/FLUIDS.md")
add("")

-- 1. Engine tables
local engine_tables = { "engine", "world", "ui", "hotbar", "chat", "sky", "clouds", "fog", "underwater", "menu", "sound" }
local known = {}
local total = 0
add("=== Functions the engine gives you ===")
for _, tname in ipairs(engine_tables) do
    known[tname] = true
    local t = rawget(_G, tname)
    if type(t) == "table" then
        local fns = sorted_keys(t, is_fn)
        local vals = sorted_keys(t, not_fn)
        add("")
        add(tname .. " (" .. #fns .. " functions)")
        for _, f in ipairs(fns) do add("  " .. tname .. "." .. f .. "(...)"); total = total + 1 end
        for _, v in ipairs(vals) do add("  " .. tname .. "." .. v .. "  [" .. type(t[v]) .. "]") end
    end
end
add("")
add("Chunk (passed to generate_chunk): chunk:set_block(x, y, z, id), chunk:get_block(x, y, z),")
add("  chunk:set_block_with_meta(x, y, z, id, meta), chunk:set_metadata(x, y, z, meta), chunk:get_metadata(x, y, z)")

-- 2. Hooks: global functions the engine calls if a mod defines them
local hooks = {
    { "generate_chunk",           "(chunk, cx, cz)  build a new 16x16 chunk's terrain (runs on generator threads)" },
    { "set_world_seed",           "(seed)  the world's seed, before any generate_chunk" },
    { "on_update",                "(dt)  every frame" },
    { "on_chat_command",          "(text, player, is_operator, reply) -> true if handled  a /command" },
    { "on_player_drop",           "(item, count) -> true stops dropping it (Q / Ctrl+Q)" },
    { "can_pick_up_item",         "(item, count) -> false: the player can't pick items up now (dead...)" },
    { "on_item_picked_up",        "(player, item, count)  a player picked a dropped item up (where the world runs)" },
    { "on_chat_complete",         "(words, word) -> { ... }  Tab in chat: what fits `word` after the command words `words`" },
    { "on_server_action",         "(action, a, b) -> true if done  the server asks: give (item, count), clear, kill (reason)" },
    { "on_game_mode",             "(mode, is_operator)  the server set your game mode (mode nil = left the server)" },
    { "on_shared_changed",        "(key, value)  a shared value changed (engine.set_shared; e.g. the weather)" },
    { "render_hud",               "(W, H)  draw HUD pieces every frame in game (hearts, hunger...)" },
    { "render_hud_under",         "(W, H)  draw behind the hotbar and HUD (something held up to look at)" },
    { "on_player_click",          "(\"left\"|\"right\") -> true if used  before digging/placing (death screen...)" },
    { "on_entity_pick",           "(self, player) entity definition callback: pick block (middle mouse) was used on it" },
    { "on_pick_block",            "(x, y, z, item, meta, block) -> true if handled  pick block (middle mouse); else creative picks it" },
    { "handle_settings_mouse",    "(code) -> true if used  a mouse button while Settings is open (1000 + button, for keybinds)" },
    { "on_dig_block",             "(x, y, z, block, item) -> true if you handled the drops  (survival digging)" },
    { "get_dig_time",             "(block, item) -> seconds  override how long a block takes to dig" },
    { "on_right_click_block",     "(x, y, z, block, held_item, sneaking, repeat) -> true if handled" },
    { "on_block_broken",          "(x, y, z, block, meta, player)  a player broke a block (after it's gone)" },
    { "on_block_placed",          "(x, y, z, block, player)  a player placed a block" },
    { "can_edit_block",           "(player, x, y, z, old_block, new_block, old_meta, new_meta) -> false[, reason] to refuse  a player's change (block or metadata), on servers and LAN games" },
    { "on_player_join",           "(name, info)  someone joined (info: operator, mode, new_account)" },
    { "on_player_leave",          "(name, x, y, z)  someone left" },
    { "on_player_chat",           "(name, text) -> false to drop it, or new text  a chat line before everyone sees it" },
    { "on_server_start",          "()  the server started (in the game: you started hosting)" },
    { "on_server_stop",           "()  the server is stopping (in the game: you stopped hosting)" },
    { "on_use_hoe",               "(x, y, z, block) -> true if used  right-click with a hoe (tool_type \"hoe\")" },
    { "on_use_scythe",            "(x, y, z, block) -> true if it reaped (else it digs)  left-click with a scythe" },
    { "on_dimension_change",      "(to, from)  this game's player is now in another dimension (\"overworld\" or \"mod:name\")" },
    { "on_player_change_dimension", "(name, from, to)  a player went to another dimension (where the world runs)" },
    { "on_mod_message",           "(name, channel, data)  a player's game sent the server's mods a message (engine.send_to_server)" },
    { "on_server_message",        "(channel, data)  the server's mods sent this game a message (engine.send_to_player / send_to_all)" },
    { "on_player_harvest",        "(name, item, x, y, z)  a joined player's engine.request_harvest (the scythe): the server decides" },
    { "update_player_animation",  "(dt, is_moving, pitch)" },
    { "get_water_color",          "(x, z) -> { r, g, b, deep_r, deep_g, deep_b }  underwater fog colour here" },
    { "on_char_input",            "(codepoint)  typed text (unicode)" },
    { "on_scroll_input",          "(dx, dy)  mouse wheel" },
    { "toggle_main_inventory",    "() -> true if now open  the inventory key in survival (frees the mouse)" },
    { "handle_inventory_click",   "(mx, my, W, H, \"left\"|\"right\", shift)  click while your inventory is open" },
    { "handle_inventory_key",     "(key, action, mods) -> true if used  a key while your screen is open (before E / Escape)" },
    { "handle_inventory_scroll",  "(dy)  mouse wheel while your screen is open (instead of the hotbar)" },
    { "on_hotbar_full",           "(item, count) -> true if stored  a dug item didn't fit in the hotbar" },
    { "render_pause_menu",        "(W, H)  draw the pause menu" },
    { "handle_pause_click",       "(mx, my, W, H)" },
    { "render_settings",          "(W, H)  settings screen (also handle_settings_click/_key/_char/_scroll)" },
    { "render_world_select",      "(W, H)  world list (also handle_world_select_click/_key/_char/_scroll)" },
    { "render_multiplayer",       "(W, H)  server list (also handle_multiplayer_click/_key/_char/_scroll)" },
    { "render_mods",              "(W, H)  mods screen (also handle_mods_click/_key/_scroll)" },
    { "render_texture_packs",     "(W, H)  texture packs (also handle_texture_packs_click/_key/_scroll)" },
    { "render_language",          "(W, H)  language picker (also handle_language_click/_key/_scroll, on_language_opened)" },
    { "render_player_list",       "(W, H)  player list (hold Tab)" },
    { "render_creative_inventory","(W, H)  creative inventory (also handle_creative_click/_key/_char/_scroll)" },
    { "render_inventory",         "(W, H)  survival inventory" },
    { "on_settings_opened",       "()  also on_world_select_opened, on_multiplayer_opened, on_mods_opened," },
    { "on_creative_opened",       "()  on_texture_packs_opened, on_creative_closed" },
}
add("")
add("=== Hooks: functions YOU define; the engine calls them ===")
add("  [x] = a loaded mod defines it")
for _, h in ipairs(hooks) do
    local used = type(rawget(_G, h[1])) == "function" and "[x]" or "[ ]"
    add("  " .. used .. " " .. h[1] .. h[2])
end

-- 3. Tables mods made for other mods (e.g. buckets.register)
local lua_std = { _G = true, string = true, table = true, math = true, package = true, io = true,
                  os = true, coroutine = true, debug = true, utf8 = true, bit32 = true, jit = true }
local mod_tables = sorted_keys(_G, function(v) return type(v) == "table" end)
local any = false
for _, tname in ipairs(mod_tables) do
    if not known[tname] and not lua_std[tname] then
        local fns = sorted_keys(_G[tname], is_fn)
        if #fns > 0 then
            if not any then add(""); add("=== APIs that loaded mods offer to other mods ==="); any = true end
            for _, f in ipairs(fns) do add("  " .. tname .. "." .. f .. "(...)") end
        end
    end
end

-- 4. Fluids
if engine and engine.list_fluids then
    add("")
    add("=== Fluids ===")
    for _, f in ipairs(engine.list_fluids()) do
        add(string.format("  %s: source %s, flowing %s, spreads %d, step %.2f s%s", f.name, f.source,
            (f.flowing ~= "" and f.flowing) or "-", f.spread, f.tick, f.infinite and ", infinite" or ""))
    end
end
return table.concat(out, "\n"), total
)LUA";

// Writes lua_api.txt next to the game (or in the working folder). Returns the path, "" on failure.
inline std::string writeApiReference(sol::state& lua) {
    try {
        sol::protected_function_result r = lua.safe_script(kApiReferenceLua, sol::script_pass_on_error);
        if (!r.valid()) {
            sol::error err = r;
            std::cerr << "[API] Couldn't build lua_api.txt: " << err.what() << std::endl;
            return "";
        }
        std::string text = r.get<std::string>(0);
        const int functions = r.get<int>(1);

        // Every registered block (only C++ knows the full list)
        std::string blockList;
        int blocks = 0;
        auto& reg = BlockRegistry::getInstance();
        for (size_t id = 1; id < reg.getAllBlocks().size(); ++id) {
            const auto& b = reg.getBlock(static_cast<BlockId>(id));
            if (b.name.empty() || b.name == "air" || reg.getBlockId(b.name) != id) continue;
            blockList += "  " + std::to_string(id) + "  " + b.name + "  (" + (b.pattern.empty() ? "cube" : b.pattern)
                       + (b.isWalkable ? ", solid" : "") + (b.isTransparent ? ", transparent" : "")
                       + (b.inventoryImage.empty() ? "" : ", item") + ")\n";
            ++blocks;
        }
        {   // functions and APIs that engine modules / mods described (MODAPI_FUNCTION, engine.register_api)
            std::string docs;
            for (const auto& [name, doc] : modapi::docs()) if (!doc.empty()) docs += "  " + name + ": " + doc + "\n";
            if (!docs.empty()) text += "\n\n=== Described by engine modules and mods ===\n" + docs;
        }
        text += "\n\n=== Blocks (" + std::to_string(blocks) + " of " + std::to_string(kMaxBlockId) + ") ===\n" + blockList;

        fs::path path = (g_ExeDir.empty() ? fs::path(".") : g_ExeDir) / "lua_api.txt";
        std::ofstream f(path);
        if (!f) { path = "lua_api.txt"; f.open(path); }
        if (!f) return "";
        f << text << "\n";
        std::cout << "[API] " << functions << " Lua functions, " << blocks << " blocks - see " << path.string() << std::endl;
        return path.string();
    } catch (const std::exception& e) {
        std::cerr << "[API] Couldn't write lua_api.txt: " << e.what() << std::endl;
        return "";
    }
}

// ---------------------------------------------------------------------------
// World generator threads (see ChunkGenerator.h): each gets its own Lua with the same
// mod files, but only what a world generator needs. Drawing, sound, chat, the world and
// the player belong to the main thread, so everything else is a harmless no-op there.
// ---------------------------------------------------------------------------
inline const char* kWorkerNoopLua = R"(
local function noop_table()
    return setmetatable({}, {
        __index = function(_, _) return noop_table() end,
        __call = function() return nil end,
    })
end
for _, name in ipairs({ "ui", "hotbar", "sky", "clouds", "fog", "underwater", "menu", "chat",
                        "player", "inventory", "audio", "sound", "input", "settings", "net", "remote",
                        "entities", "creative" }) do
    if _G[name] == nil then _G[name] = noop_table() end
end
local function fallback(t)
    return setmetatable(t, { __index = function(_, _) return function() return nil end end })
end
fallback(engine)
fallback(world)
)";

// What mods' Lua may load (LuaSandbox.h): require / dofile / loadfile only inside the game's
// folder, the global mods folder and the shared module folders (lualib/ next to mods/, and
// games/<game>/lualib/). No native modules, no precompiled bytecode. Same rules as the server.
// Online content settings (settings.txt): remote_content = true|false (default true) and
// remote_domains = sites approved besides GitHub (comma separated; "*.example.com" or "example.com")
inline remote::Policy remotePolicyFromSettings() {
    remote::Policy p;
    const auto on = g_Settings.find("remote_content");
    p.enabled = product::kOnline && (on == g_Settings.end() || (on->second != "false" && on->second != "0"));
    const auto d = g_Settings.find("remote_domains");
    if (d != g_Settings.end()) {
        std::string item;
        std::stringstream ss(d->second);
        while (std::getline(ss, item, ',')) {
            item.erase(0, item.find_first_not_of(" \t"));
            item.erase(item.find_last_not_of(" \t\r") + 1);
            for (char& c : item) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            if (item.rfind("https://", 0) == 0) item = item.substr(8);
            if (item.rfind("*.", 0) == 0) item = item.substr(2);
            while (!item.empty() && item.back() == '/') item.pop_back();
            if (!item.empty()) p.extraDomains.push_back(item);
        }
    }
    return p;
}

inline void installModSandbox(sol::state& lua) {
    const std::string game = g_LoadedGameFolder.empty() ? g_ActiveGameFolder : g_LoadedGameFolder;
    std::vector<fs::path> gameRoots, modRoots, libs;
    auto existing = [](const std::string& p, std::vector<fs::path>& into) {
        for (const std::string& c : {p, "../" + p, "../../" + p}) {
            std::error_code ec;
            if (fs::is_directory(c, ec)) into.push_back(c);
        }
    };
    existing("games/" + game, gameRoots);
    existing("mods", modRoots);
    existing("games/" + game + "/mods", modRoots);
    modRoots.push_back(globalModsFolder());
    if (g_ServerMods.active) { modRoots.push_back(g_ServerMods.globalRoot); modRoots.push_back(g_ServerMods.gameRoot); }   // (the server's mods may load their own files)
    existing("lualib", libs);
    existing("games/" + game + "/lualib", libs);
    luasandbox::install(lua, gameRoots, modRoots, libs);
    luasandbox::installTimeLimitHook(lua);
}

inline std::unique_ptr<sol::state> makeWorldGenLua(
    const std::vector<fs::path>& modFiles, [[maybe_unused]] const std::unordered_map<std::string, std::string>& worldStorage) {
    auto lua = std::make_unique<sol::state>();
    lua->open_libraries(sol::lib::base, sol::lib::package, sol::lib::math, sol::lib::string, sol::lib::table,
                        sol::lib::coroutine, sol::lib::utf8);
    installModSandbox(*lua);
    (*lua)["print"] = [](sol::variadic_args) {};
    lua->new_usertype<ChunkData>("Chunk",
        "set_block", &ChunkData::setBlock, "setBlock", &ChunkData::setBlock,
        "get_block", &ChunkData::getLocalBlock, "getBlock", &ChunkData::getLocalBlock,
        "set_block_with_meta", &ChunkData::setBlockWithMeta, "keep_caves_out", &ChunkData::keepCavesOut, "keep", &ChunkData::keep,
        "skip_terrain_passes", &ChunkData::skipPasses, "set_terrain_tag", &ChunkData::setTerrainTag, "set_terrain_ore_scale", &ChunkData::setOreScale,
        "set_metadata", &ChunkData::setMetadata, "get_metadata", &ChunkData::getLocalMetadata,
            // chunk:set_tint(x, z, r, g, b [, "grass" | "foliage"]) - biome colour (0..255 or 0..1)
            "set_tint", [](ChunkData& c, int x, int z, float r, float g, float b, sol::optional<std::string> channel) {
                const bool bytes = r > 1.0f || g > 1.0f || b > 1.0f;
                auto to8 = [bytes](float v) { return static_cast<uint32_t>(std::clamp(bytes ? v : v * 255.0f, 0.0f, 255.0f)); };
                c.setColumnTint(x, z, (to8(r) << 16) | (to8(g) << 8) | to8(b), channel && *channel == "foliage" ? 1 : 0);
            }
    );
    auto engine = lua->create_named_table("engine");
    engine["register_block"] = [](sol::variadic_args) {};   // the main thread already did it
    engine["get_block_id"] = [](const std::string& name) { return BlockRegistry::getInstance().getBlockId(name); };
    engine["set_block"] = [](sol::variadic_args) {};
    engine["get_block_name"] = [](sol::variadic_args) { return std::string("air"); };
    engine["is_server"] = []() { return false; };
    engine["is_world_generator"] = []() { return true; };
    noiselua::install(*lua);
    // The world's storage as it is NOW (not as it was when this thread started: the world may be
    // opened after the threads are made, and another world may be opened later)
    engine["get_storage"] = [](const std::string& key, sol::this_state ts) -> sol::object {
        const auto current = std::atomic_load(&g_WorldGenStorage);
        const auto it = current->find(key);
        if (it == current->end()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, it->second);
    };
    engine["set_storage"] = [](sol::variadic_args) {};
    // The files the open world carries (read only), so generation can follow them: read_world_data,
    // list_world_data, and get_active_world to tell one world from another.
    worldfiles::install(engine, []() { return *std::atomic_load(&g_WorldGenDir); });
    engine["get_active_world"] = []() { return std::filesystem::path(*std::atomic_load(&g_WorldGenDir)).filename().string(); };
    engine["world_session"] = []() { return g_WorldGenSession.load(); };
    basic_mapgen::installLuaApi(*lua);
    auto world = lua->create_named_table("world");
    world["get_caves_enabled"] = []() { return CaveGenerator::isEnabled(); };
    world["set_caves_enabled"] = [](sol::variadic_args) {};   // the main thread's setting wins
    world["set_cave_settings"] = [](sol::variadic_args) {};   // same
    world["set_height"] = [](sol::variadic_args) {};
    world["set_terrain"] = [](sol::variadic_args) {};
    world["get_old_terrain"] = [](int cx, int cz, sol::this_state ts) { return terrain::oldTerrain(cx, cz, ts); };
    world["get_cave_settings"] = [](sol::this_state ts) { return caveSettingsTable(ts); };
    dims::installLua(*lua);   // (before the noop tables: dimensions.register is real here)
    structure::installData(*lua, true);   // structure.read_mod_file (JSON trees, structures, loot...) works on the generator threads too
    lua->script(kWorkerNoopLua);
    for (const auto& file : modFiles) {
        (*lua)["g_CurrentModPath"] = file.parent_path().string();
        // errors shown by the main thread (here, where only world generation works, they're noise)
        try {
            // (a mod file that never ends is stopped here too: it would keep this thread - and so every new chunk - waiting forever)
            const std::string limitName = "mod file " + file.parent_path().filename().string() + "/" + file.filename().string();
            luasandbox::TimeLimit limit(60.0, limitName.c_str());
            bsvfs::safeScriptFile(*lua, file.string());   // v44
        } catch (const std::exception&) {}
    }
    basic_mapgen::installSimpleMapgen(*lua, false);
    diag::installLuaTraceback(lua->lua_state());   // generating chunks: errors with their Lua stack
    return lua;
}

inline fs::path serverProfilesRoot() { return settingsFile().parent_path() / "servers"; }

inline int settingIntFrom(const std::map<std::string, std::string>& kv, const std::string& key, int fallback) {
    const auto it = kv.find(key);
    if (it == kv.end()) return fallback;
    try { return std::stoi(it->second); } catch (...) { return fallback; }
}

inline std::vector<std::string> listServerProfiles() {
    std::vector<std::string> out;
    std::error_code ec;
    for (const auto& e : fs::directory_iterator(serverProfilesRoot(), ec)) {
        if (e.is_directory() && fs::exists(e.path() / "server.conf")) out.push_back(e.path().filename().string());
    }
    std::sort(out.begin(), out.end());
    return out;
}

// Same settings, defaults and comments as BlockSmithServer's own server.conf.
struct ServerSettingInfo { const char* key; const char* defaultValue; const char* comment; };
inline const std::vector<ServerSettingInfo>& serverSettingInfo() {
    static const std::vector<ServerSettingInfo> info = {
        {"name", "My Server", "Shown on the LAN list"},
        {"motd", "{gold}{b}A BlockSmith server{/b}", "Description in server lists. {gold} {#ff8800} {b}bold{/b} {n} = 2nd line"},
        {"icon", "server_icon.png", "Icon file in this folder (PNG, 64x64)"},
        {"game", "craft_and_ruin", "Game to run (folder in games/)"},
        {"world", "server_world", "World folder in saves/"},
        {"seed", "", "Seed for a new world (empty = random)"},
        {"port", "30000", "UDP port players connect to"},
        {"max_players", "50", "Most players at once (up to 4000)"},
        {"view_distance", "8", "Furthest players may see, in chunks"},
        {"spawn", "8 8", "Where new players appear (x z)"},
        {"welcome", "Welcome to the server, {player}!", "Sent to each player who joins"},
        {"whitelist", "false", "Only players in whitelist.txt may join"},
        {"gamemode", "survival", "survival or creative. Only operators can change a player's mode (/gamemode)"},
        {"disabled_mods", "", "Mods this server doesn't load (comma separated mod folder names)"},
        {"tick_rate", "30", "Updates per second (20-60)"},
        {"autosave_seconds", "60", ""},
    };
    return info;
}

inline std::map<std::string, std::string> readServerProfile(const std::string& profile) {
    auto kv = readConfFile(serverProfilesRoot() / profile / "server.conf");
    for (const auto& s : serverSettingInfo()) {
        if (!kv.count(s.key)) kv[s.key] = s.defaultValue;
    }
    return kv;
}

inline bool writeServerProfile(const std::string& profile, const std::map<std::string, std::string>& values,
                        std::string& error) {
    const fs::path dir = serverProfilesRoot() / profile;
    std::error_code ec;
    fs::create_directories(dir, ec);
    std::ofstream out(dir / "server.conf", std::ios::trunc);
    if (!out) { error = "Could not write " + (dir / "server.conf").string(); return false; }
    out << "# BlockSmith dedicated server - set up from the game's My Servers screen.\n"
        << "# You can also edit this file by hand (then type 'reload' in the server window).\n\n";
    for (const auto& s : serverSettingInfo()) {
        auto it = values.find(s.key);
        std::string v = it != values.end() ? it->second : s.defaultValue;
        v.erase(std::remove_if(v.begin(), v.end(), [](char c) { return c == '\n' || c == '\r'; }), v.end());
        if (s.comment[0]) out << "# " << s.comment << "\n";
        out << s.key << " = " << v << "\n";
    }
    return true;
}

// A safe folder name for a new server ("My Server!" -> "My Server")
inline std::string serverProfileFolder(const std::string& raw) {
    std::string out;
    for (unsigned char c : raw) {
        if (std::isalnum(c) || c == ' ' || c == '-' || c == '_') out.push_back(static_cast<char>(c));
    }
    while (!out.empty() && out.back() == ' ') out.pop_back();
    while (!out.empty() && out.front() == ' ') out.erase(out.begin());
    if (out.size() > 32) out.resize(32);
    return out;
}

inline fs::path findGameDir(const std::string& game) {
    for (const std::string& base : {std::string("games/"), std::string("../../games/")}) {
        std::error_code ec;
        if (fs::is_directory(base + game, ec)) return fs::path(base + game);
    }
    return {};
}

// Every mod a server running `game` could load: the game's own mods and the global mods/ folder.
struct ServerModEntry {
    std::string id, title, description, source;
    bool required = false;
};
inline std::vector<ServerModEntry> listModsForGame(const std::string& game) {
    std::vector<ServerModEntry> out;
    std::set<std::string> seen;
    auto scan = [&](const fs::path& root, const std::string& source) {
        std::error_code ec;
        if (root.empty() || !fs::is_directory(root, ec)) return;
        std::vector<fs::directory_entry> entries;
        for (const auto& e : fs::directory_iterator(root, ec)) entries.push_back(e);
        std::sort(entries.begin(), entries.end(),
                  [](const auto& a, const auto& b) { return a.path().filename() < b.path().filename(); });
        for (const auto& e : entries) {
            ServerModEntry m;
            if (e.is_directory()) m.id = e.path().filename().string();
            else if (e.path().extension() == ".lua") m.id = e.path().stem().string();
            else continue;
            if (!seen.insert(m.id).second) continue;
            m.source = source;
            m.title = m.id;
            if (e.is_directory()) {
                auto conf = readConfFile(e.path() / "mod.conf");
                if (!conf["title"].empty()) m.title = conf["title"];
                else if (!conf["name"].empty()) m.title = conf["name"];
                m.description = conf["description"];
                m.required = modIsRequired(e.path(), m.id);
            } else {
                m.required = (m.id == "base");
            }
            out.push_back(m);
        }
    };
    const fs::path gameDir = findGameDir(game);
    if (!gameDir.empty()) scan(gameDir / "mods", "Game");
    scan(globalModsFolder(), "Global");
    return out;
}

// BlockSmithServer.exe is built next to the game's .exe; also check the usual build folders
// (and the server's old name, CraftRuinServer, from before the engine was named).
// Firewall updates Windows was still applying when asked (Firewall.h): rule -> the setting to
// record once it finishes. Polled from the main loop (pollFirewallUpdates).
inline std::map<std::string, std::string> g_FirewallWatch;

inline void reportFirewallResult(FirewallStatus st, const std::string& settingKey, const std::string& ruleName) {
    if (st == FirewallStatus::Allowed) {
        g_Settings[settingKey] = "1";
        saveSettings();
        std::cout << "[Network] Firewall rule added for " << ruleName << std::endl;
    } else if (st == FirewallStatus::Pending) {
        g_FirewallWatch[ruleName] = settingKey;   // recorded when Windows finishes, not before
        std::cout << "[Network] Windows is still updating the firewall for " << ruleName << std::endl;
        if (g_ChatSystem) {
            g_ChatSystem->addMessage("Windows is still updating the firewall for " + ruleName + "...",
                                     glm::vec3(1.0f, 1.0f, 0.4f));
        }
    } else if (st == FirewallStatus::Failed) {
        std::cout << "[Network] Firewall rule not added (declined) - other PCs may not be able to join" << std::endl;
        if (g_ChatSystem) {
            g_ChatSystem->addMessage("Firewall not changed - if friends can't join, allow " + ruleName +
                                     " in Windows Security > Firewall > Allow an app.", glm::vec3(1.0f, 0.7f, 0.4f));
        }
    }
}

// Once a second: did a pending firewall update finish?
inline void pollFirewallUpdates(float dt) {
    static float wait = 0.0f;
    if (g_FirewallWatch.empty() || (wait -= dt) > 0.0f) return;
    wait = 1.0f;
    for (auto it = g_FirewallWatch.begin(); it != g_FirewallWatch.end();) {
        const FirewallStatus st = firewallStatus(it->first);
        if (st == FirewallStatus::Pending) { ++it; continue; }
        const std::string rule = it->first, key = it->second;
        it = g_FirewallWatch.erase(it);
        if (st != FirewallStatus::Idle) reportFirewallResult(st, key, rule);
    }
}

// The first time something is hosted here, ask Windows Firewall to let other PCs in (one
// "allow" prompt). Without it the LAN list shows the game but joining it times out.
inline void askFirewallOnce(const std::string& settingKey, const std::string& program, const std::string& ruleName) {
#ifdef _WIN32
    if (g_Settings[settingKey] == "1") return;
    if (g_FirewallWatch.count(ruleName)) return;   // an update for it is still running: no second prompt
    if (g_ChatSystem) {
        g_ChatSystem->addMessage("Windows will ask to let " + ruleName + " through the firewall, so other PCs on your network can join.",
                                 glm::vec3(1.0f, 1.0f, 0.4f));
    }
    reportFirewallResult(allowThroughFirewall(program, ruleName), settingKey, ruleName);
#else
    (void)settingKey; (void)program; (void)ruleName;
#endif
}

inline fs::path findServerExe() {
#ifdef _WIN32
    const std::vector<std::string> names = {"BlockSmithServer.exe", "CraftRuinServer.exe"};
#else
    const std::vector<std::string> names = {"BlockSmithServer", "CraftRuinServer"};
#endif
    std::vector<fs::path> places = {g_ExeDir, ".", "build/Release", "build/Debug", "build", "../Release", "../Debug"};
    for (const auto& exe : names) {
        for (const auto& p : places) {
            std::error_code ec;
            if (!p.empty() && fs::exists(p / exe, ec)) return fs::absolute(p / exe, ec);
        }
    }
    return {};
}

// Starts a server in its own console window (it keeps running if the game is closed).
inline bool startServerProfile(const std::string& profile, std::string& error) {
    const fs::path exe = findServerExe();
    if (exe.empty()) {
        error = "BlockSmithServer isn't built yet - build the BlockSmithServer target";
        return false;
    }
    std::error_code ec;
    const fs::path dir = fs::absolute(serverProfilesRoot() / profile, ec);
    const fs::path conf = dir / "server.conf";
    if (!fs::exists(conf, ec)) { error = "That server has no settings file"; return false; }
    fs::remove(dir / "stop.request", ec);
    auto quoted = [](std::string s) {
        s.erase(std::remove(s.begin(), s.end(), '"'), s.end());
        return "\"" + s + "\"";
    };
    const std::string cwd = fs::current_path(ec).string();   // where games/ mods/ saves/ are found
#if defined(_WIN32)
    const std::string cmd = "start " + quoted("BlockSmith Server - " + profile) + " /D " + quoted(cwd) + " " +
                            quoted(exe.string()) + " --config " + quoted(conf.string());
#else
    const std::string cmd = quoted(exe.string()) + " --config " + quoted(conf.string()) + " > " +
                            quoted((dir / "server.log").string()) + " 2>&1 < /dev/null &";
#endif
    std::cout << "[Servers] Starting '" << profile << "': " << cmd << std::endl;
    if (std::system(cmd.c_str()) != 0) {
        error = "Couldn't start the server program";
        return false;
    }
    return true;
}

// Asks a running server to save and stop (it checks for this file every second).
inline void stopServerProfile(const std::string& profile) {
    std::ofstream(serverProfilesRoot() / profile / "stop.request") << "stop\n";
}

inline void openFolderInExplorer(const fs::path& folder) {
    std::error_code ec;
    fs::create_directories(folder, ec);
    std::string abs = fs::absolute(folder, ec).string();
    abs.erase(std::remove(abs.begin(), abs.end(), '"'), abs.end());
#if defined(_WIN32)
    const std::string cmd = "explorer \"" + abs + "\"";
#elif defined(__APPLE__)
    const std::string cmd = "open \"" + abs + "\"";
#else
    const std::string cmd = "xdg-open \"" + abs + "\" &";
#endif
    std::system(cmd.c_str());
}

struct SavedServer { std::string name, address; bool pinned = false; };

// servers.txt: one server per line, "name|address", or "name|address|pinned" for one pinned to the top
inline std::vector<SavedServer> loadServers() {
    std::vector<SavedServer> out;
    bsvfs::ifstream in(serversFile());
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        const size_t bar = line.find('|');
        if (line.empty() || line[0] == '#' || bar == std::string::npos) continue;
        std::string rest = line.substr(bar + 1);
        bool pinned = false;
        const size_t bar2 = rest.find('|');
        if (bar2 != std::string::npos) {
            pinned = rest.substr(bar2 + 1) == "pinned";
            rest = rest.substr(0, bar2);
        }
        out.push_back({line.substr(0, bar), rest, pinned});
    }
    return out;
}

inline void saveServers(const std::vector<SavedServer>& servers) {
    std::ofstream out(serversFile(), std::ios::trunc);
    if (!out) {
        std::cerr << "[Multiplayer] Could not write " << serversFile().string() << std::endl;
        return;
    }
    out << "# Saved servers (name|address, then |pinned if pinned to the top). Edited from the Multiplayer screen.\n";
    for (const auto& s : servers) {
        std::string name = s.name, address = s.address;
        for (auto* str : {&name, &address}) {
            str->erase(std::remove_if(str->begin(), str->end(),
                                      [](char ch) { return ch == '|' || ch == '\n' || ch == '\r'; }),
                       str->end());
        }
        out << name << "|" << address << (s.pinned ? "|pinned" : "") << "\n";
    }
}

inline const KeyAction* findKeyAction(const std::string& id) {
    for (const auto& a : keyActions()) if (id == a.id) return &a;
    return nullptr;
}

// Key currently bound to an action (GLFW_KEY_UNKNOWN if the action doesn't exist).
inline int keyForAction(const std::string& action) {
    const KeyAction* a = findKeyAction(action);
    if (!a) return GLFW_KEY_UNKNOWN;
    return settingInt("key_" + action, a->defaultKey);
}

// True while the key bound to `action` is held. Use this instead of glfwGetKey for game controls.
inline int settingInt(const std::string& name, int fallback);
// "Toggle" instead of "Hold" for sneak and sprint (settings toggle_sneak, toggle_sprint): a press flips a latch,
// which stays on while menus are open. updateHeldToggles() runs once a frame.
inline bool g_SneakLatch = false, g_SprintLatch = false;
inline bool actionKeyDown(GLFWwindow* window, const std::string& action);
inline bool isActionDown(GLFWwindow* window, const std::string& action) {
    if (action == "sneak" && settingInt("toggle_sneak", 0) != 0) return g_SneakLatch;
    if (action == "sprint" && settingInt("toggle_sprint", 0) != 0) return g_SprintLatch;
    return actionKeyDown(window, action);
}
inline void updateHeldToggles(GLFWwindow* window, bool playing) {
    static bool sneakWas = false, sprintWas = false;
    const bool sneak = actionKeyDown(window, "sneak"), sprint = actionKeyDown(window, "sprint");
    const bool listening = playing && glfwGetInputMode(window, GLFW_CURSOR) == GLFW_CURSOR_DISABLED;
    if (listening && sneak && !sneakWas) g_SneakLatch = !g_SneakLatch;
    if (listening && sprint && !sprintWas) g_SprintLatch = !g_SprintLatch;
    sneakWas = sneak;
    sprintWas = sprint;
    if (!playing) g_SneakLatch = g_SprintLatch = false;
}
inline bool actionKeyDown(GLFWwindow* window, const std::string& action) {
    if (gamepad::actionDown(action)) return true;   // a controller button bound to it (Gamepad.h)
    const int key = keyForAction(action);
    if (isMouseKey(key)) return glfwGetMouseButton(window, key - kMouseKeyBase) == GLFW_PRESS;
    return key >= GLFW_KEY_SPACE && key <= GLFW_KEY_LAST && glfwGetKey(window, key) == GLFW_PRESS;
}

inline std::string keyName(int key) {
    if (key == GLFW_KEY_UNKNOWN) return "None";
    if (isMouseKey(key)) {
        switch (key - kMouseKeyBase) {
            case GLFW_MOUSE_BUTTON_LEFT:   return "Left Mouse";
            case GLFW_MOUSE_BUTTON_RIGHT:  return "Right Mouse";
            case GLFW_MOUSE_BUTTON_MIDDLE: return "Middle Mouse";
            default: return "Mouse " + std::to_string(key - kMouseKeyBase + 1);
        }
    }
    if (const char* n = glfwGetKeyName(key, 0)) {
        std::string s(n);
        for (char& ch : s) ch = static_cast<char>(std::toupper(static_cast<unsigned char>(ch)));
        return s;
    }
    if (key >= GLFW_KEY_F1 && key <= GLFW_KEY_F25) return "F" + std::to_string(key - GLFW_KEY_F1 + 1);
    if (key >= GLFW_KEY_KP_0 && key <= GLFW_KEY_KP_9) return "Numpad " + std::to_string(key - GLFW_KEY_KP_0);
    switch (key) {
        case GLFW_KEY_SPACE:         return "Space";
        case GLFW_KEY_LEFT_SHIFT:    return "Left Shift";
        case GLFW_KEY_RIGHT_SHIFT:   return "Right Shift";
        case GLFW_KEY_LEFT_CONTROL:  return "Left Ctrl";
        case GLFW_KEY_RIGHT_CONTROL: return "Right Ctrl";
        case GLFW_KEY_LEFT_ALT:      return "Left Alt";
        case GLFW_KEY_RIGHT_ALT:     return "Right Alt";
        case GLFW_KEY_TAB:           return "Tab";
        case GLFW_KEY_ENTER:         return "Enter";
        case GLFW_KEY_KP_ENTER:      return "Numpad Enter";
        case GLFW_KEY_BACKSPACE:     return "Backspace";
        case GLFW_KEY_CAPS_LOCK:     return "Caps Lock";
        case GLFW_KEY_UP:            return "Up";
        case GLFW_KEY_DOWN:          return "Down";
        case GLFW_KEY_LEFT:          return "Left";
        case GLFW_KEY_RIGHT:         return "Right";
        case GLFW_KEY_INSERT:        return "Insert";
        case GLFW_KEY_DELETE:        return "Delete";
        case GLFW_KEY_HOME:          return "Home";
        case GLFW_KEY_END:           return "End";
        case GLFW_KEY_PAGE_UP:       return "Page Up";
        case GLFW_KEY_PAGE_DOWN:     return "Page Down";
        default:                     return "Key " + std::to_string(key);
    }
}

inline bool setKeybind(const std::string& action, int key, std::string& error) {
    if (!findKeyAction(action)) { error = "Unknown action."; return false; }
    if (key == GLFW_KEY_ESCAPE) { error = "Escape is reserved for menus."; return false; }
    if (isMouseKey(key)) {
        // Controls the game reads every frame can be on a mouse button; the rest (chat, inventory,
        // hotbar slots...) are keyboard-only
        static const std::set<std::string> mouseOk = { "forward", "back", "left", "right", "jump",
                                                       "sneak", "sprint", "pick_block" };
        if (!mouseOk.count(action)) { error = "That control needs a keyboard key."; return false; }
        const int b = key - kMouseKeyBase;
        if (b == GLFW_MOUSE_BUTTON_LEFT || b == GLFW_MOUSE_BUTTON_RIGHT) {
            error = "Left and right mouse dig and place.";
            return false;
        }
    } else if (key < GLFW_KEY_SPACE || key > GLFW_KEY_LAST) { error = "That key can't be used."; return false; }
    g_Settings["key_" + action] = std::to_string(key);
    saveSettings();
    return true;
}

inline void resetKeybinds() {
    for (auto it = g_Settings.begin(); it != g_Settings.end();) {
        if (it->first.rfind("key_", 0) == 0) it = g_Settings.erase(it);
        else ++it;
    }
    saveSettings();
}

// OpenGL errors explained by the graphics driver itself (KHR_debug, where the driver has it):
// which call failed and why, in the log as "[GL] ...". Only errors (and the first few of each),
// so it costs nothing in a normal frame. Loaded by hand: the GL loader here doesn't include it.
#ifndef APIENTRY
#define APIENTRY
#endif
inline void installGLErrorReporting() { rhi::installDriverDiagnostics(); }

// Video settings: value limits, current value, and applying them.
struct VideoSetting { const char* id; int minV, maxV, step; };
inline int g_AutoJumpDefault = -1;         // engine.enable_auto_jump(on): a mod offers the setting (-1: it has not)
// -1 when the game being played (or whose menu is open) has no auto-jump: then there is no setting and it is off.
// Otherwise what "auto_jump" is until the player chooses. From engine.enable_auto_jump, else the game's game.conf.
inline int gameAutoJump() {
    if (g_AutoJumpDefault >= 0) return g_AutoJumpDefault;
    static std::string game;
    static int declared = -1;
    if (game != g_ActiveGameFolder) {
        game = g_ActiveGameFolder;
        declared = -1;
        for (const char* root : { "games", "../../games" }) {
            const fs::path dir = fs::path(root) / game;
            if (fs::exists(dir / "game.conf")) { declared = parseGameConfig(dir).autoJump; break; }
        }
    }
    return declared;
}
inline bool g_AutoPerfDistance = false;   // v88: Auto Performance "Full" may also draw less of the view distance (the fog comes in); "Detail only" never does
const VideoSetting kVideoSettings[] = {
    { "fov",             30, 110, 5 },
    { "render_distance",  2,  16, 1 },
    { "vsync",            0,   1, 1 },
    { "renderer",         0,   1, 1 },   // graphics API: 0 = OpenGL, 1 = Vulkan; read at start-up (rhi::chooseApi), so it applies after a restart
    { "main_hand",        0,   1, 1 },   // 0 = right, 1 = left (left-handed players)
    { "auto_jump",        0,   1, 1 },   // 1 = walking into a ledge one block high jumps onto it
    { "toggle_sneak",     0,   1, 1 },   // 1 = a press of Sneak switches it on or off instead of holding
    { "toggle_sprint",    0,   1, 1 },   // 1 = the same for Sprint
    { "view_bobbing",     0,   1, 1 },   // 1 = the camera and hand sway while walking (Minecraft View Bobbing); 0 = steady
    { "brightness",       0, 100, 5 },   // 0 = moody, 50 = the game's own, 100 = bright (Minecraft's gamma)
    { "light_quality",    0,   2, 1 },   // traced lighting and BlockSmith Shaders: 0 off, 1 low, 2 high
    { "bloom",            0,   1, 1 },   // bright things glow
    { "sun_shine",        0, 200, 10 },  // the player's own multiplier of the shine around the sun (Shaders High), percent
    { "bloom_amount",     0, 200, 10 },  // the player's own multiplier of the glow, percent (100 = as the game set it)
    { "filmic",           0,   1, 1 },   // filmic exposure for Lighting Low/High (a film curve; the eye adjusts)
    { "mirrors",          0,   1, 1 },   // mirror blocks reflect (Mirrors.h); off: plain silvered glass
    { "waving",           0,   1, 1 },   // water, leaves and plants wave (vertex shader); 0 = still
    { "ambient_occlusion", 0,  1, 1 },   // dark corners where blocks meet, baked into the chunk meshes (ChunkMesh::ambientOcclusion); 0 = flat faces, meshes faster
    { "water_reflections", 0,  1, 1 },   // Lighting High: water also reflects the world (0 = the sky only: faster)
    { "anisotropic",      0,   4, 1 },   // v86: anisotropic filtering of block pictures: 0 off, 1 = 2x, 2 = 4x, 3 = 8x, 4 = 16x
    { "anti_aliasing",    0,   2, 1 },   // v86: smooths jagged edges (a post-process): 0 off, 1 = FXAA, 2 = FXAA high quality
    // Looks for speed, like Minecraft's Fast / Fancy switches (GraphicsOptions.h):
    { "auto_performance", 0,   2, 1 },   // 1 = the game lowers distant detail / draw distance by itself when it cannot hold 60 fps, and raises it again when it can
    { "distant_detail",   0,   1, 1 },   // 1 = chunks far from you are drawn with fewer vertices (flat light, no tiny plants); 0 = every chunk in full detail
    { "connected_glass",  0,   1, 1 },   // 1 = glass blocks join their neighbours (no frame between them); 0 = every block framed
    { "leaves",           0,   1, 1 },   // 0 = Fast (no faces between leaf blocks), 1 = Fancy
    { "particles",        0,   2, 1 },   // 0 = All, 1 = Decreased, 2 = Minimal
    { "clouds",           0,   2, 1 },   // 0 = Off, 1 = Fast, 2 = Fancy
    { "items_3d",         0,   1, 1 },   // 1 = a dropped flat item is as thick as a pixel; 0 = a flat card
    { "max_fps",         30, 260, 10 },  // frame limit while VSync is off; 260 = no limit
    { "udp_input",        0,   2, 1 },   // network input for client mods: 0 off, 1 this computer only, 2 the network
    { "smooth_lighting",  0,   1, 1 },   // 1 = light is smoothed across faces (ChunkMesh::smoothLighting); 0 = each face lit flat
    { "chat_scale",      50, 150, 10 },  // chat: text size, percent
    { "chat_width",      40, 100, 10 },  // chat: width of the box, percent
    { "chat_lines",       5,  20, 1 },   // chat: lines shown while it is open
    { "chat_opacity",    10, 100, 10 },  // chat: how solid it is drawn, percent
    { "chat_spacing",     0, 100, 10 },  // chat: extra room between lines, percent of a line
    { "chat_delay",       0,  60, 5 },   // chat: tenths of a second before what players say appears
    { "simulation_distance", 2, 12, 1 }, // chunks around a player in which random ticks and ABMs run
    { "autosave_indicator", 0, 1, 1 },   // 1 = a mark shows in the corner while the world is saved (singleplayer)
    { "lightning_flashes", 0, 1, 1 },    // 0 = the sky does not flash (sky.flash), for those who are troubled by flashing lights
    { "entity_distance", 50, 500, 25 },  // how far off creatures and items are still drawn, percent
    { "directional_audio", 0, 1, 1 },    // 1 = sounds are placed around the head, for headphones (HRTF)
    { "volume_master",    0, 100, 5 },
    { "volume_music",     0, 100, 5 },
    { "volume_effects",   0, 100, 5 },
    { "volume_ambient",   0, 100, 5 },
};

inline const VideoSetting* findVideoSetting(const std::string& id) {
    for (const auto& s : kVideoSettings) if (id == s.id) return &s;
    return nullptr;
}

// The ports client mods may listen on (settings.txt: udp_ports = 6454, 6455 - the player's list)
inline std::set<int> udpInputPorts() {
    std::set<int> out;
    const auto it = g_Settings.find("udp_ports");
    const std::string list = it == g_Settings.end() ? std::string("6454") : it->second;
    std::string cur;
    for (char c : list + ",") {
        if (c >= '0' && c <= '9') cur += c;
        else if (!cur.empty()) {
            const int p = std::atoi(cur.c_str());
            if (p >= 1 && p <= 65535) out.insert(p);
            cur.clear();
        }
    }
    return out;
}

inline int currentVideoSetting(const std::string& id) {
    if (id == "fov") return static_cast<int>(std::lround(g_FieldOfView));
    if (id == "render_distance") return g_WorldInstance ? g_WorldInstance->renderDistance() : settingInt(id, 10);
    if (id == "vsync") return settingInt(id, 1);
    if (id == "renderer") {   // (settings.txt may hold the words: renderer = vulkan)
        const auto it = g_Settings.find(id);
        if (it == g_Settings.end()) return 0;
        std::string v = it->second;
        for (auto& c : v) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        return (v == "vulkan" || v == "1") ? 1 : 0;
    }
    if (id == "anisotropic") return std::clamp(settingInt(id, 0), 0, 4);
    if (id == "anti_aliasing") return std::clamp(settingInt(id, 0), 0, 2);
    if (id == "main_hand") return settingInt(id, 0);
    if (id == "smooth_lighting") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "chat_scale") return std::clamp(settingInt(id, 100), 50, 150);
    if (id == "chat_width") return std::clamp(settingInt(id, 100), 40, 100);
    if (id == "chat_lines") return std::clamp(settingInt(id, 14), 5, 20);
    if (id == "chat_opacity") return std::clamp(settingInt(id, 100), 10, 100);
    if (id == "chat_spacing") return std::clamp(settingInt(id, 0), 0, 100);
    if (id == "chat_delay") return std::clamp(settingInt(id, 0), 0, 60);
    if (id == "simulation_distance") return std::clamp(settingInt(id, 6), 2, 12);
    if (id == "lightning_flashes") return settingInt(id, 1) != 0 ? 1 : 0;
    if (id == "autosave_indicator") return settingInt(id, 1) != 0 ? 1 : 0;
    if (id == "directional_audio") return settingInt(id, 0) != 0 ? 1 : 0;
    if (id == "entity_distance") return std::clamp(settingInt(id, 100), 50, 500);
    if (id == "view_bobbing") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "toggle_sneak" || id == "toggle_sprint") return std::clamp(settingInt(id, 0), 0, 1);
    if (id == "auto_jump") return gameAutoJump() < 0 ? 0 : std::clamp(settingInt(id, gameAutoJump()), 0, 1);
    if (id == "brightness") return settingInt(id, 50);
    // (never more than this graphics card can take: GpuCheck.h)
    // (Off unless the player chose a level: the standard look by default, the realistic one opt-in)
    if (id == "light_quality") return std::clamp(settingInt(id, 0), 0, g_GpuCaps.maxLightQuality);
    if (id == "bloom") return g_GpuCaps.bloom ? std::clamp(settingInt(id, 0), 0, 1) : 0;
    if (id == "bloom_amount") return std::clamp(settingInt(id, 100), 0, 200);
    if (id == "sun_shine") return std::clamp(settingInt(id, 100), 0, 200);
    if (id == "udp_input") return std::clamp(settingInt(id, 0), 0, 2);
    if (id == "mirrors") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "waving") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "ambient_occlusion") return std::clamp(settingInt(id, 1), 0, 1);
    // (World reflections need Shaders High: a card that can't run it is at "Sky only", which is what it gets)
    if (id == "water_reflections") return g_GpuCaps.maxLightQuality < 2 ? 0 : std::clamp(settingInt(id, 1), 0, 1);
    if (id == "auto_performance") return std::clamp(settingInt(id, 1), 0, 2);   // 0 off, 1 detail only (the view distance stays), 2 full
    if (id == "distant_detail") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "connected_glass") return std::clamp(settingInt(id, 0), 0, 1);
    if (id == "leaves") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "particles") return std::clamp(settingInt(id, 0), 0, 2);
    if (id == "clouds") return std::clamp(settingInt(id, 2), 0, 2);
    if (id == "items_3d") return std::clamp(settingInt(id, 1), 0, 1);
    if (id == "max_fps") return std::clamp(settingInt(id, 260), 30, 260);
    if (id == "filmic") return g_GpuCaps.maxLightQuality > 0 ? std::clamp(settingInt(id, 1), 0, 1) : 0;
    if (id == "volume_music") return settingInt(id, 60);
    if (id.rfind("volume_", 0) == 0) return settingInt(id, 100);
    return 0;
}

inline void applyVideoSetting(const std::string& id, int value) {
    if (id == "fov") g_FieldOfView = static_cast<float>(value);
    else if (id == "render_distance") { if (g_WorldInstance) g_WorldInstance->setRenderDistance(value); }
    else if (id == "vsync") rhi::setVsync(value != 0);
    else if (id == "brightness") g_LightSettings.playerBrightness = std::clamp(value, 0, 100) / 100.0f;
    else if (id == "light_quality") g_LightQuality = std::clamp(value, 0, g_GpuCaps.maxLightQuality);
    else if (id == "bloom") g_BloomOn = value != 0 && g_GpuCaps.bloom;
    else if (id == "bloom_amount") g_BloomAmount = std::clamp(value, 0, 200) / 100.0f;
    else if (id == "sun_shine") g_SunShineAmount = std::clamp(value, 0, 200) / 100.0f;
    else if (id == "filmic") g_FilmicOn = value != 0;
    else if (id == "mirrors") g_MirrorsOn = value != 0;
    else if (id == "waving") g_WavingOn = value != 0;
    else if (id == "ambient_occlusion") {
        const bool on = value != 0;
        if (on != ChunkMesh::ambientOcclusion) {
            ChunkMesh::ambientOcclusion = on;
            if (g_WorldInstance) g_WorldInstance->markAllDirty();   // every face is shaded again: mesh the world again
        }
    }
    else if (id == "water_reflections") g_WaterReflections = value;
    else if (id == "smooth_lighting") {
        const bool on = value != 0;
        if (on != ChunkMesh::smoothLighting) {
            ChunkMesh::smoothLighting = on;
            if (g_WorldInstance) g_WorldInstance->markAllDirty();
        }
    }
    else if (id == "chat_scale") ChatSystem::textSize = value / 100.0f;
    else if (id == "chat_width") ChatSystem::widthShare = value / 100.0f;
    else if (id == "chat_lines") ChatSystem::openLines = value;
    else if (id == "chat_opacity") ChatSystem::opacity = value / 100.0f;
    else if (id == "chat_spacing") ChatSystem::lineSpacing = value / 100.0f;
    else if (id == "chat_delay") ChatSystem::delaySeconds = value / 10.0f;
    else if (id == "simulation_distance") { g_BlockMods.randomTickRadius = std::clamp(value, 2, 12); g_BlockMods.activeRadius = std::clamp(value, 2, 3); }
    else if (id == "entity_distance") g_EntityDistance = value / 100.0f;
    else if (id == "anisotropic") { g_Anisotropy = std::clamp(value, 0, 4); for (unsigned int page : g_BlockPage) if (page) rhi::setTextureArrayAnisotropy(page, g_Anisotropy > 0 ? (1 << g_Anisotropy) : 0); }
    else if (id == "anti_aliasing") g_AntiAlias = std::clamp(value, 0, 2);
    else if (id == "auto_performance") { g_AutoPerf = value != 0; g_AutoPerfDistance = value >= 2; if (!g_AutoPerfDistance) g_PerfDrawScale = 1.0f; if (!g_AutoPerf) { g_PerfLodStart = 8; g_PerfDrawScale = 1.0f; } }
    else if (id == "distant_detail") g_DistantDetail = value != 0;   // (WorldRenderer sees it next frame and meshes the chunks that cross the line)
    else if (id == "connected_glass") {
        const bool on = value != 0;
        if (on != g_ConnectedGlass) {
            g_ConnectedGlass = on;
            if (g_WorldInstance) g_WorldInstance->markAllDirty();   // each glass face picks another picture: mesh the world again
        }
    }
    else if (id == "leaves") {
        const bool fast = value == 0;
        if (fast != g_FastLeaves) {
            g_FastLeaves = fast;
            if (g_WorldInstance) g_WorldInstance->markAllDirty();   // the leaves' faces change: mesh the world again
        }
    }
    else if (id == "particles") { g_ParticleKeep = particleKeepFor(value); g_WeatherKeep = weatherKeepFor(value); }
    else if (id == "clouds") g_CloudsMode = std::clamp(value, 0, 2);
    else if (id == "items_3d") g_Items3D = value != 0;
    else if (id == "max_fps") g_MaxFps = value >= 260 ? 0 : value;
    else if (id == "udp_input") g_UdpInput.setMode(static_cast<UdpInput::Mode>(std::clamp(value, 0, 2)), udpInputPorts());
    else if (id == "directional_audio") g_Audio.setDirectional(value != 0);
    else if (id.rfind("volume_", 0) == 0) g_Audio.setVolume(id.substr(7), value / 100.0f);   // master, music...
}

inline bool setVideoSetting(const std::string& id, int value, std::string& error) {
    const VideoSetting* s = findVideoSetting(id);
    if (!s) { error = "Unknown setting."; return false; }
    value = std::clamp(value, s->minV, s->maxV);
    // Lighting and visual effects are the player's own choice: only a click in their Settings changes them.
    // A game's or server's mods (which run in the player's game too) can't switch them on.
    // (network input opens a port: the player's choice only, too)
    if ((id == "light_quality" || id == "bloom" || id == "bloom_amount" || id == "sun_shine" || id == "filmic" ||
         id == "udp_input" || id == "mirrors" || id == "water_reflections" || id == "waving" ||
         id == "renderer" || id == "leaves" || id == "ambient_occlusion" || id == "connected_glass" || id == "particles" || id == "clouds" || id == "items_3d" || id == "max_fps") && !g_PlayerSettingsClick) {
        error = "Only the player can change this, in Settings";
        return false;
    }
    // What the graphics card can't take is refused, whoever asks (GpuCheck.h)
    if (id == "light_quality" && value > g_GpuCaps.maxLightQuality) {
        error = g_GpuCaps.lightReason.empty() ? "Not available on this graphics card" : g_GpuCaps.lightReason;
        return false;
    }
    if (id == "water_reflections" && value != 0 && g_GpuCaps.maxLightQuality < 2) {
        error = "Needs Shaders High, which this graphics card can't run";
        return false;
    }
    if (id == "filmic" && value != 0 && g_GpuCaps.maxLightQuality <= 0) {
        error = "Works with Shaders Low or High, which this graphics card can't run";
        return false;
    }
    if (id == "bloom" && value != 0 && !g_GpuCaps.bloom) {
        error = g_GpuCaps.bloomReason.empty() ? "Not available on this graphics card" : g_GpuCaps.bloomReason;
        return false;
    }
    g_Settings[id] = std::to_string(value);
    saveSettings();
    applyVideoSetting(id, value);
    return true;
}

// The graphics presets of Settings > Video (Fast / Balanced / Fancy): the value each setting
// gets. A setting this computer can't do (Shaders on a weak card) is refused by setVideoSetting
// and left as it was. The Lua settings screen reads this through engine.get_graphics_presets().
struct GraphicsPreset { const char* name; std::vector<std::pair<const char*, int>> values; };
inline const std::vector<GraphicsPreset>& graphicsPresets() {
    static const std::vector<GraphicsPreset> p = {
        // Low-end: for old laptops and integrated graphics. A short view, no traced lighting ("shadows"),
        // no baked corner shading (ambient occlusion), no bloom/filmic/reflections, no waving.
        { "Low-end",  { {"render_distance", 4},  {"leaves", 0}, {"particles", 2}, {"clouds", 0}, {"waving", 0},
                        {"light_quality", 0}, {"bloom", 0}, {"filmic", 0}, {"mirrors", 0}, {"water_reflections", 0},
                        {"ambient_occlusion", 0}, {"connected_glass", 0}, {"max_fps", 60}, {"anisotropic", 0}, {"anti_aliasing", 0}, {"items_3d", 0} } },
        { "Fast",     { {"render_distance", 6},  {"leaves", 0}, {"particles", 2}, {"clouds", 1}, {"waving", 0},
                        {"light_quality", 0}, {"bloom", 0}, {"filmic", 0}, {"mirrors", 0}, {"water_reflections", 0}, {"ambient_occlusion", 1}, {"anisotropic", 0}, {"anti_aliasing", 0}, {"items_3d", 0} } },
        { "Balanced", { {"render_distance", 10}, {"leaves", 1}, {"particles", 1}, {"clouds", 2}, {"waving", 1},
                        {"light_quality", 0}, {"bloom", 0}, {"filmic", 0}, {"mirrors", 1}, {"water_reflections", 0}, {"ambient_occlusion", 1}, {"anisotropic", 2}, {"anti_aliasing", 0}, {"items_3d", 1} } },
        { "Fancy",    { {"render_distance", 14}, {"leaves", 1}, {"particles", 0}, {"clouds", 2}, {"waving", 1},
                        {"light_quality", 2}, {"bloom", 1}, {"filmic", 1}, {"mirrors", 1}, {"water_reflections", 1}, {"ambient_occlusion", 1}, {"anisotropic", 3}, {"anti_aliasing", 1}, {"items_3d", 1} } },
    };
    return p;
}
// A computer whose graphics card can't run the Shaders (old, integrated or software drawing) gets
// the light settings the first time the game starts: Fast leaves, fewer particles, fewer clouds,
// a shorter view. Once only (settings.txt: graphics_defaults = 1); the player changes anything after.
inline void applyLowSpecDefaultsOnce() {
    if (g_Settings.count("graphics_defaults")) return;
    g_Settings["graphics_defaults"] = "1";
    if (g_GpuCaps.maxLightQuality > 0) { saveSettings(); return; }
    const char* ids[] = { "leaves", "particles", "clouds", "render_distance", "waving", "ambient_occlusion" };
    const int vals[]  = { 0,        1,           1,        6,                 0,        0 };
    for (int i = 0; i < 6; ++i) if (!g_Settings.count(ids[i])) g_Settings[ids[i]] = std::to_string(vals[i]);
    saveSettings();
    std::cout << "[Graphics] this graphics card can't run the Shaders: starting with the light settings (Fast leaves, fewer particles and clouds, view 6)" << std::endl;
}

// Re-applies saved video settings (after mods, so the player's choices win).
inline void applyStoredVideoSettings() {
    applyLowSpecDefaultsOnce();
    for (const auto& s : kVideoSettings) {
        if (g_Settings.count(s.id)) applyVideoSetting(s.id, std::clamp(settingInt(s.id, s.minV), s.minV, s.maxV));
    }
}

// What the player's client mods may do right now: no limits in singleplayer or as a LAN host;
// on a server, what it says (ClientModRules.h). Settings: client_mods = false turns them off.
inline ClientModRules currentClientModRules() {
    ClientModRules r = ClientModRules::unlimited();
    if (g_Client.state() == GameClient::State::Joined) {
        const std::string v = g_Client.getShared(ClientModRules::kSharedKey);
        r = v.empty() ? ClientModRules() : ClientModRules::decode(v);   // a server that doesn't say: defaults
    }
    return r;
}
// The rules a LAN host gives players who join (settings.txt: lan_client_mods, lan_client_mods_chat,
// lan_client_mods_players, lan_client_mods_block_range). Friends: no limits unless changed.
inline ClientModRules lanClientModRules() {
    return ClientModRules::fromConfig(g_Settings, "lan_client_mods", ClientModRules::unlimited());
}

// Engine functions for client mods that read the world, held to the server's rules
// (block range, other players). Added to the client state's `client` table before mods load.
// ".servermods yes | no | forget": the answer to what a server's client mods offer (kept per server in settings.txt)
inline void handleServerModsCommand(const std::string& text) {
    auto say = [](const std::string& t) { if (g_ChatSystem) g_ChatSystem->addMessage(t, glm::vec3(1.0f, 0.85f, 0.5f)); };
    std::string arg = text.size() > 10 ? text.substr(10) : "";
    arg.erase(0, arg.find_first_not_of(" \t"));
    arg.erase(arg.find_last_not_of(" \t") + 1);
    if (g_ServerModsKey.empty()) { say("[Server mods] You are not on a server."); return; }
    const std::string key = "servermods." + g_ServerModsKey;
    if (arg == "yes" || arg == "allow") {
        g_Settings[key] = "1"; saveSettings();
        if (g_ClientModSync.state() == cmsync::Client::State::Offered) { say("[Server mods] Loading this server's client mods..."); g_ClientModSync.accept(); }
        else say("[Server mods] This server's client mods are allowed (from the next time you join).");
    } else if (arg == "no" || arg == "deny") {
        g_Settings[key] = "0"; saveSettings();
        g_ClientModSync.decline();
        say("[Server mods] This server's client mods stay off. (.servermods forget makes it ask again.)");
    } else if (arg == "forget") {
        g_Settings.erase(key); saveSettings();
        say("[Server mods] Forgotten: it will ask again the next time you join.");
    } else {
        say("[Server mods] .servermods yes | no | forget   (the setting server_client_mods = ask | always | never decides for every server)");
    }
}

inline void addClientModWorldApi(ClientMods& cm) {
    sol::table client = cm.api();
    ClientMods* mods = &cm;
    // Voice chat for client mods (client.voice: capture, push to talk, who is speaking...) and the narrator
    voice::installClientProxy(client, g_Voice);
    client["narrate"] = [](const std::string& text, sol::optional<bool> interrupt) {
        if (!g_Lua) return false;
        sol::object n = (*g_Lua)["narrator"];
        if (!n.is<sol::table>()) return false;
        sol::table opts = g_Lua->create_table();
        opts["category"] = "event";
        opts["interrupt"] = interrupt.value_or(false);
        sol::protected_function say = n.as<sol::table>()["say"];
        auto r = say(text, opts);
        return r.valid() && r.get_type() == sol::type::boolean && r.get<bool>();
    };
    auto near3 = [mods](int x, int y, int z) {
        const int r = mods->rules().blockRange;
        if (r <= 0) return true;
        const glm::vec3 d = glm::vec3(x + 0.5f, y + 0.5f, z + 0.5f) - g_PlayerPosition;
        return glm::dot(d, d) <= static_cast<float>(r) * static_cast<float>(r);
    };
    auto near2 = [mods](int x, int z) {
        const int r = mods->rules().blockRange;
        if (r <= 0) return true;
        const float dx = x + 0.5f - g_PlayerPosition.x, dz = z + 0.5f - g_PlayerPosition.z;
        return dx * dx + dz * dz <= static_cast<float>(r) * static_cast<float>(r);
    };
    auto blockName = [](BlockId id) -> std::string {

        return id == 0 ? std::string("air") : BlockRegistry::getInstance().getBlock(id).name;
    };

    // client.get_block(x, y, z) -> name, meta  (nil when not loaded or out of the allowed range)
    client["get_block"] = [near3, blockName](int x, int y, int z, sol::this_state ts) {
        sol::state_view lv(ts);
        const glm::ivec3 p(x, y, z);
        if (!g_WorldInstance || !near3(x, y, z) || (g_WorldInstance->inHeight(y) && !g_WorldInstance->isLoaded(p))) {
            return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil));
        }
        return std::make_tuple(sol::make_object(lv, blockName(g_WorldInstance->getBlockAt(p))),
                               sol::make_object(lv, static_cast<int>(g_WorldInstance->getMetadataAt(p))));
    };
    // client.get_light_level(x, y, z) -> 0..15 like engine.get_light_level (nil out of range)
    client["get_light_level"] = [near3](int x, int y, int z, sol::this_state ts) -> sol::object {
        if (!g_WorldInstance || !near3(x, y, z)) return sol::make_object(ts, sol::lua_nil);
        const uint16_t l = g_WorldInstance->getLightAt(glm::ivec3(x, y, z));
        float day = 1.0f;
        if (g_LightingSystem) day = std::max(0.0f, std::min(1.0f, g_LightingSystem->getSunDirection().y * 2.0f + 0.5f));
        const int skyNow = std::max(0, light::sky(l) - static_cast<int>(std::lround((1.0f - day) * 11.0f)));
        return sol::make_object(ts, std::max(skyNow, std::max(light::red(l), std::max(light::green(l), light::blue(l)))));
    };
    // client.get_surface(x, z) -> y, name: the highest block in that column (for maps), or nil
    client["get_surface"] = [near2, blockName](int x, int z, sol::this_state ts) {
        sol::state_view lv(ts);
        const auto nil = std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil));
        if (!g_WorldInstance || !near2(x, z) || !g_WorldInstance->isLoaded(glm::ivec3(x, 0, z))) return nil;
        for (int y = g_WorldInstance->maxY(); y >= g_WorldInstance->minY(); --y) {
            const BlockId id = g_WorldInstance->getBlockAt(glm::ivec3(x, y, z));

            if (id != 0) return std::make_tuple(sol::make_object(lv, y), sol::make_object(lv, blockName(id)));
        }
        return nil;
    };
    // client.get_block_color(name) -> r, g, b (0..1): the average colour of its top picture,
    // tinted like the block (for maps). Worked out once per block.
    client["get_block_color"] = [](const std::string& name) {
        static std::map<std::string, glm::vec3> cache;
        static int cacheGen = -1;                   // (other mods, other blocks)
        if (cacheGen != g_SessionGeneration) { cache.clear(); cacheGen = g_SessionGeneration; }
        const auto it = cache.find(name);
        if (it != cache.end()) return std::make_tuple(it->second.r, it->second.g, it->second.b);
        glm::vec3 c(0.5f);
        auto& reg = BlockRegistry::getInstance();
        const BlockId id = reg.getBlockId(name);

        if (id != 0) {
            const BlockProperty& b = reg.getBlock(id);
            int layer = b.faces[2].baseLayer;
            for (int f : { 4, 0, 1, 5, 3 }) if (layer < 0) layer = b.faces[f].baseLayer;
            c = b.defaultTint;
            if (layer >= 0 && layer < static_cast<int>(g_LayerSources.size())) {
                const TextureSource& src = g_LayerSources[layer];
                std::string file = packOverride(src.requested);
                if (file.empty()) file = src.resolved;
                int w = 0, h = 0, n = 0;
                if (unsigned char* px = file.empty() ? nullptr : stbi_load(file.c_str(), &w, &h, &n, 4)) {
                    double sum[3] = { 0, 0, 0 };
                    long count = 0;
                    for (int i = 0; i < w * h; ++i) {
                        if (px[i * 4 + 3] < 128) continue;
                        for (int k = 0; k < 3; ++k) sum[k] += px[i * 4 + k];
                        ++count;
                    }
                    stbi_image_free(px);
                    if (count > 0) {
                        glm::vec3 avg(sum[0] / count / 255.0, sum[1] / count / 255.0, sum[2] / count / 255.0);
                        c = b.faces[2].tintBase || b.faces[2].baseLayer < 0 ? avg * b.defaultTint : avg;
                    }
                }
            }
        }
        cache[name] = c;
        return std::make_tuple(c.r, c.g, c.b);
    };
    // client.get_players() -> { { name, x, y, z, yaw }, ... } other players (empty if the server says no)
    client["get_players"] = [mods](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table list = lv.create_table();
        if (!mods->rules().players) return list;
        const net::PlayerMap& others = playersHere();
        int i = 1;
        for (const auto& [id, v] : others) {
            sol::table e = lv.create_table();
            e["name"] = v.name;
            e["x"] = v.position.x; e["y"] = v.position.y; e["z"] = v.position.z;
            e["yaw"] = v.yaw;
            list[i++] = e;
        }
        return list;
    };
    // client.get_server_info() -> { mode = "singleplayer" | "lan_host" | "server", address }
    client["get_server_info"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table t = lv.create_table();
        const bool joined = g_Client.state() == GameClient::State::Joined;
        t["mode"] = g_Server.running() ? "lan_host" : joined ? "server" : "singleplayer";
        if (joined) t["address"] = g_Client.address();
        else t["world"] = g_ActiveWorldName;
        return t;
    };
    // client.send_chat_message(text) -> true if sent: chat (or a /command) as if the player typed
    // it. Only if the server allows it.
    client["send_chat_message"] = [mods](const std::string& text) {
        if (!mods->rules().chat || !g_ChatSystem || text.empty()) return false;
        g_ChatSystem->sendText(text);
        return true;
    };
}

inline bool settingsOpen() {
    return g_CurrentGameState == GameState::SETTINGS ||
           (g_CurrentGameState == GameState::PLAYING && g_Paused && g_SettingsInGame);
}

inline void closeSettings() {
    if (g_CurrentGameState == GameState::SETTINGS) g_CurrentGameState = GameState::MENU;
    g_SettingsInGame = false;   // in-game: back to the pause menu
}


// engine.register_block(...): the shared definition (BlockDefs.cpp), with textures
// uploaded to the GPU here.
// Which mod registered each block / item (its folder's name), for ui.get_block_info(name).mod:
// the creative inventory uses it to give a mod's items a tab of their own
inline std::unordered_map<std::string, std::string> g_BlockMod;
std::string blockModOf(const std::string& name);

// The name players see: the block's description ("Oak Log"), or one made from its name
// (log_oak -> "Log Oak") when it has none
inline std::string blockDisplayName(const BlockProperty& b) {
    if (!b.description.empty()) return b.description;
    std::string out;
    bool up = true;
    for (char ch : b.name) {
        if (ch == '_' || ch == ':') { out += ' '; up = true; continue; }
        out += up ? static_cast<char>(std::toupper(static_cast<unsigned char>(ch))) : ch;
        up = false;
    }
    return out;
}
// "mod:name", item names: the mod that registered it, then its name
std::string blockFullName(const BlockProperty& b);

inline void registerBlockFromLua(const std::string& name, float r, float g, float b, sol::object texObj, sol::object overlayObj, sol::optional<sol::table> propsTable) {
    if (!g_CurrentModPath.empty()) g_BlockMod[name] = fs::path(g_CurrentModPath).filename().string();
    g_MakeConnectedLayers = [](int layer) { return makeConnectedLayers(layer); };
    g_AddTextureVariant = [](int base, int layer) {
        const int top = static_cast<int>(g_LayerSources.size());
        if (base < 0 || layer < 0 || base >= top || layer >= top) return;
        auto& list = g_LayerVariants[base];
        for (int v : list) if (v == layer) return;
        list.push_back(layer);
        g_LayerSources[layer].like = g_LayerSources[base].requested;
        uploadLayer(layer, g_LayerSources[layer]);
    };
    registerBlockDefinition(name, r, g, b, texObj, overlayObj, propsTable,
                            [](const std::string& path) { return loadTextureToLayer(path); });
}

// Your skin as PNG bytes: skins/<name>.png if settings.txt has ui_skin = <name>, else the picture the player mod publishes
// (g_PlayerSkinPath). Only files inside the game folder, only a valid small PNG ("" = the game's own skin).
namespace skins {          // (the rest is in Skins.h)
// engine.set_player_hidden: this player's body is shown to nobody (never saved; off again on leaving the world)
inline bool& hidden() { static bool h = false; return h; }
inline std::string clearSkin() {          // a 64x64 picture with nothing on it
    static const unsigned char png[] = { 137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,0,64,0,0,0,64,8,6,0,0,0,170,105,113,222,0,0,0,39,73,68,65,84,120,218,237,193,1,13,0,0,0,194,160,247,79,109,14,55,160,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,128,119,3,64,64,0,1,175,122,14,232,0,0,0,0,73,69,78,68,174,66,96,130 };
    return std::string(reinterpret_cast<const char*>(png), sizeof(png));
}
}
inline std::string localSkinPng(sol::state& lua) {
    if (skins::hidden()) return skins::clearSkin();
    std::vector<std::string> candidates;
    const auto it = g_Settings.find("ui_skin");
    if (it != g_Settings.end() && !it->second.empty() && it->second.size() <= 40) {
        bool ok = true;
        for (char ch : it->second) if (!(std::isalnum(static_cast<unsigned char>(ch)) || ch == '_' || ch == '-')) ok = false;
        if (ok) candidates.push_back("skins/" + it->second + ".png");
    }
    sol::object p = lua["g_PlayerSkinPath"];
    if (p.is<std::string>()) candidates.push_back(p.as<std::string>());
    std::error_code ec;
    const fs::path here = fs::weakly_canonical(fs::current_path(ec), ec);
    for (const std::string& path : candidates) {
        const fs::path full = fs::weakly_canonical(fs::path(path), ec);
        if (ec || full.empty()) continue;
        const std::string a = full.generic_string(), b = here.generic_string();
        if (a.compare(0, b.size(), b) != 0) continue;                        // inside the game folder only
        bsvfs::ifstream in(full, std::ios::binary);
        if (!in) continue;
        std::string bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
        if (net::validSkinPng(bytes)) return bytes;
    }
    return {};
}

inline BlockId getBlockIdLua(const std::string& name) {

    return BlockRegistry::getInstance().getBlockId(name);
}

inline bool isWaterBlockName(const std::string& name) {
    return name == "water" || name == "flowing_water";
}

// engine.register_item_use(item, fn): what right-clicking with an item does (buckets etc.)
inline std::unordered_map<std::string, sol::protected_function> g_ItemUseHandlers;
// engine.register_item_release(item, fn): called when right-click is let go (or the item is taken out of the hand)
inline std::unordered_map<std::string, sol::protected_function> g_ItemReleaseHandlers;
inline float g_ItemHoldSeconds = 0.0f;       // how long the current hold has lasted (engine.get_item_hold), 0 = not holding

// A player broke the block at pos: air - or, for a waterlogged slab or stairs, the water it
// held (a source) (BlockShape.h)
inline void clearBrokenBlock(World& world, const glm::ivec3& pos) {
    const BlockId id = world.getBlockAt(pos);

    if (id != 0 && shape::isWaterlogged(BlockRegistry::getInstance().getBlock(id), world.getMetadataAt(pos))) {
        FluidRegistry::get().ensureFresh();
        const FluidDef* water = FluidRegistry::get().byName("water");
        if (water && water->sourceId != 0) {
            world.setBlockWithMetaAt(pos, water->sourceId, 0);
            return;
        }
    }
    world.setBlockAt(pos, 0);
}

// Is the block at p a full source of any fluid (water, lava, modded fluids)?
inline bool isFluidSourceAt(const World& world, const glm::ivec3& p) {
    FluidRegistry::get().ensureFresh();
    return FluidRegistry::get().cell(world.getBlockAt(p), world.getMetadataAt(p)).source;
}

// Walks the ray block by block (the blocks the ray passes through, in order) and returns
// the first fluid block, or nothing if a solid block or the distance comes first.
struct FluidRayHit { bool hit = false; glm::ivec3 pos{0}; };
inline FluidRayHit raycastFluid(const glm::vec3& origin, const glm::vec3& dir, float maxDist, const World& world) {
    FluidRayHit out;
    glm::ivec3 cell(static_cast<int>(std::floor(origin.x)), static_cast<int>(std::floor(origin.y)),
                    static_cast<int>(std::floor(origin.z)));
    glm::ivec3 step;
    glm::vec3 tMax, tDelta;
    for (int a = 0; a < 3; ++a) {
        step[a] = dir[a] > 0 ? 1 : (dir[a] < 0 ? -1 : 0);
        tDelta[a] = dir[a] != 0 ? std::abs(1.0f / dir[a]) : 1e30f;
        const float edge = dir[a] > 0 ? std::floor(origin[a]) + 1.0f - origin[a] : origin[a] - std::floor(origin[a]);
        tMax[a] = dir[a] != 0 ? edge * tDelta[a] : 1e30f;
    }
    for (float t = 0.0f; t <= maxDist;) {
        const BlockId id = world.getBlockAt(cell);

        if (id != 0) {
            const auto& prop = BlockRegistry::getInstance().getBlock(id);
            if (FluidRegistry::get().forBlock(id)) { out.hit = true; out.pos = cell; return out; }
            if (prop.isSelectable || prop.isWalkable) return out;   // something solid in the way
        }
        const int a = (tMax.x < tMax.y) ? (tMax.x < tMax.z ? 0 : 2) : (tMax.y < tMax.z ? 1 : 2);
        t = tMax[a];
        tMax[a] += tDelta[a];
        cell[a] += step[a];
    }
    return out;
}

inline float underwaterDepth(const World& world, const glm::vec3& eye) {
    const int bx = static_cast<int>(std::floor(eye.x));
    const int bz = static_cast<int>(std::floor(eye.z));
    const int by = static_cast<int>(std::floor(eye.y));

    auto isWaterAt = [&](int y) {
        const BlockId id = world.getBlockAt(glm::ivec3(bx, y, bz));
        if (id == 0) return false;
        const BlockProperty& prop = BlockRegistry::getInstance().getBlock(id);
        return isWaterBlockName(prop.name) || shape::isWaterlogged(prop, world.getMetadataAt(glm::ivec3(bx, y, bz)));
    };

    if (!isWaterAt(by)) return -1.0f;

    int top = by;
    for (int y = by + 1; y < by + 128 && isWaterAt(y); ++y) {
        top = y;
    }

    const float surfaceY = static_cast<float>(top) + 1.0f;
    return glm::max(surfaceY - eye.y, 0.0f);
}

// The water block's own colour: the average of its top texture (what you see on the surface),
// times its tint colour if the texture is tinted. Worked out once (again after a texture pack
// change). Shallow = that colour, deep = a darker version of it.
inline WaterColors waterBlockColors() {
    static WaterColors cached{ g_Underwater.shallowColor, g_Underwater.deepColor };
    static int cachedLayer = -2;
    static size_t cachedSources = 0;
    auto& reg = BlockRegistry::getInstance();
    const BlockId id = reg.getBlockId("water");

    if (id == 0) return WaterColors{ g_Underwater.shallowColor, g_Underwater.deepColor };
    const BlockProperty& w = reg.getBlock(id);
    int layer = w.faces[2].baseLayer;
    for (int f = 0; layer < 0 && f < 6; ++f) layer = w.faces[f].baseLayer;
    if (layer == cachedLayer && cachedSources == g_LayerSources.size()) return cached;
    cachedLayer = layer;
    cachedSources = g_LayerSources.size();
    if (layer < 0 || layer >= static_cast<int>(g_LayerSources.size())) return cached;

    std::vector<unsigned char> px;
    const TextureSource& src = g_LayerSources[layer];
    const std::string override = packOverride(src.requested);
    bool ok = !override.empty() && loadImageScaled(override, TEX_SIZE, px);
    if (!ok && !src.resolved.empty()) ok = loadImageScaled(src.resolved, TEX_SIZE, px);
    if (!ok) return cached;
    glm::vec3 sum(0.0f);
    float weight = 0.0f;
    for (size_t i = 0; i + 3 < px.size(); i += 4) {
        const float a = px[i + 3] / 255.0f;
        sum += glm::vec3(px[i], px[i + 1], px[i + 2]) / 255.0f * a;
        weight += a;
    }
    if (weight <= 0.0f) return cached;
    glm::vec3 color = sum / weight;
    if (w.faces[2].tintBase) color *= w.defaultTint;
    cached = WaterColors{ color, color * 0.35f };
    std::cout << "[Underwater] Colour from the water block: " << color.r << ", " << color.g << ", " << color.b << std::endl;
    return cached;
}

inline WaterColors queryWaterColors(sol::state& lua, const glm::vec3& eye) {
    const WaterColors fallback = g_Underwater.colorsFromLua ? WaterColors{ g_Underwater.shallowColor, g_Underwater.deepColor }
                                                            : waterBlockColors();
    try {
        sol::function fn = lua["get_water_color"];
        if (!fn.valid()) return fallback;
        sol::table t = fn(static_cast<int>(std::floor(eye.x)), static_cast<int>(std::floor(eye.z)));
        if (t.size() < 6) return fallback;
        return WaterColors{
            glm::vec3(t.get<float>(1), t.get<float>(2), t.get<float>(3)),
            glm::vec3(t.get<float>(4), t.get<float>(5), t.get<float>(6))
        };
    } catch (...) {
        return fallback;
    }
}

inline void HeldLight::update(const World& w) {
    if (!g_LightingSystem) return;
    BlockId held = 0;

    if (g_LightSettings.heldLight && g_Hotbar && w.lighting()) {
        held = g_Hotbar->getActiveBlockId();
        // a torch in the offhand lights up too, whatever is in the main hand (the brighter of the two wins)
        const BlockId off = g_Hotbar->getOffhandBlockId();
        if (off != 0) {
            const light::BlockLight& a = light::blockLight(held);
            const light::BlockLight& b = light::blockLight(off);
            if (!a.emits() || std::max<int>(b.emit[0], std::max<int>(b.emit[1], b.emit[2])) >
                              std::max<int>(a.emit[0], std::max<int>(a.emit[1], a.emit[2]))) held = off;
        }
    }
    const light::BlockLight& bl = light::blockLight(held);
    if (!bl.emits()) {
        if (id >= 0) { g_LightingSystem->removePointLight(id); id = -1; }
        return;
    }
    const int level = std::max<int>(bl.emit[0], std::max<int>(bl.emit[1], bl.emit[2]));
    const glm::vec3 color(bl.emit[0] / 15.0f, bl.emit[1] / 15.0f, bl.emit[2] / 15.0f);
    const glm::vec3 pos = g_PlayerPosition + glm::vec3(0.0f, 1.2f, 0.0f);
    const float radius = 1.0f + level * 0.6f;
    const auto& all = g_LightingSystem->getPointLights();
    if (id >= static_cast<int>(all.size()) || (id >= 0 && !all[id].active)) id = -1;   // cleared by sky.reset
    if (id < 0) id = g_LightingSystem->addPointLight(pos, color, radius, 0.9f);
    else g_LightingSystem->updatePointLight(id, pos, color, radius, 0.9f);
}

// ---- Particles: pictures by name, block bits, and Lua's particle definitions ----
// A particle picture's texture layer by file name ("particle_flame.png"), -1 if there's no such
// picture. Loaded the first time it's asked for (from any mod's folder) and kept.
inline int particleTexture(const std::string& name) {
    static std::unordered_map<std::string, int> cache;
    static int cacheGen = -1;                       // (a mod reload starts the layers again)
    if (cacheGen != g_SessionGeneration) { cache.clear(); cacheGen = g_SessionGeneration; }
    if (name.empty() || name.size() > 128) return -1;
    auto it = cache.find(name);
    if (it != cache.end()) return it->second;
    int layer = -1;
    const std::string indexed = indexedTexture(name);
    if (!indexed.empty() || fs::exists(name)) layer = loadTextureToLayer(name);
    cache[name] = layer;
    return layer;
}
inline int particleSprite(const char* what) { return particleTexture(std::string("particle_") + what + ".png"); }
// The picture a block's bits show: its side (or any face it has)
inline int blockParticleLayer(BlockId id) {

    if (id == 0) return -1;
    const auto& prop = BlockRegistry::getInstance().getBlock(id);
    for (int f : { 4, 0, 2, 1, 5, 3 }) if (prop.faces[f].baseLayer >= 0) return prop.faces[f].baseLayer;
    return -1;
}

inline bool readParticleVec(const sol::object& o, glm::vec3& out, float limit) {
    if (!o.is<sol::table>()) return false;
    sol::table t = o.as<sol::table>();
    float v[3];
    const char* keys[3] = { "x", "y", "z" };
    for (int i = 0; i < 3; ++i) {
        sol::optional<float> n = t[keys[i]];
        if (!n) n = t.get<sol::optional<float>>(i + 1);
        if (!n || !std::isfinite(*n)) return false;
        v[i] = std::clamp(*n, -limit, limit);
    }
    out = glm::vec3(v[0], v[1], v[2]);
    return true;
}
// spread / velocity_spread: {x,y,z}, or one number for the same in every direction
inline bool readParticleSpread(const sol::object& o, glm::vec3& out, float limit) {
    if (o.is<double>()) {
        const double n = o.as<double>();
        if (!std::isfinite(n)) return false;
        out = glm::vec3(std::clamp(static_cast<float>(n), -limit, limit));
        return true;
    }
    return readParticleVec(o, out, limit);
}
inline bool readParticleColor(const sol::object& o, glm::vec3& out) {
    if (o.is<std::string>()) {
        std::string hex = o.as<std::string>();
        if (!hex.empty() && hex[0] == '#') hex = hex.substr(1);
        if (hex.size() != 6 || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos) return false;
        const unsigned long v = std::strtoul(hex.c_str(), nullptr, 16);
        out = glm::vec3(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f);
        return true;
    }
    glm::vec3 c;
    if (!readParticleVec(o, c, 255.0f)) return false;
    if (c.x > 1.0f || c.y > 1.0f || c.z > 1.0f) c /= 255.0f;
    out = glm::clamp(c, glm::vec3(0.0f), glm::vec3(1.0f));
    return true;
}
// A Lua particle definition (see particles.spawn) -> spec, how many, and the random spread
inline bool readParticleDef(sol::table def, ParticleSpec& s, int& amount, glm::vec3& spread, glm::vec3& velSpread) {
    sol::object posObj = def["pos"];
    if (!readParticleVec(posObj, s.pos, 1.0e7f)) {
        sol::optional<float> x = def["x"], y = def["y"], z = def["z"];
        if (!x || !y || !z || !std::isfinite(*x) || !std::isfinite(*y) || !std::isfinite(*z)) return false;
        s.pos = glm::vec3(*x, *y, *z);
    }
    s.sky = def.get_or("sky", false);                       // far-away effects: no fog, full bright, own budget, minimum screen size
    const float maxSize = s.sky ? 64.0f : 4.0f;
    readParticleVec(def["velocity"], s.vel, s.sky ? 600.0f : 100.0f);
    s.acc = glm::vec3(0.0f);
    if (!readParticleVec(def["acceleration"], s.acc, 200.0f)) {
        const float g = def.get_or("gravity", 0.0f);
        if (std::isfinite(g)) s.acc = glm::vec3(0.0f, -std::clamp(g, -200.0f, 200.0f), 0.0f);
    }
    auto num = [&](const char* key, float fallback, float lo, float hi) {
        const float v = def.get_or(key, fallback);
        return std::isfinite(v) ? std::clamp(v, lo, hi) : fallback;
    };
    s.drag = num("drag", 0.0f, 0.0f, 50.0f);
    s.life = num("life", 1.0f, 0.01f, 60.0f);
    s.size = num("size", 0.1f, 0.005f, maxSize);
    s.sizeEnd = def["size_end"].valid() ? num("size_end", s.size, 0.0f, maxSize) : -1.0f;
    s.minPixels = s.sky ? num("min_pixels", 2.0f, 0.0f, 16.0f) : 0.0f;
    readParticleColor(def["color"], s.color);
    glm::vec3 ce;
    if (readParticleColor(def["color_end"], ce)) s.colorEnd = ce;
    s.glow = def.get_or("glow", false);
    s.collide = def.get_or("collide", true);
    s.bounce = def.get_or("bounce", false);
    s.frames.clear();
    sol::object tex = def["texture"];
    if (tex.is<std::string>()) {
        const int l = particleTexture(tex.as<std::string>());
        if (l >= 0) s.frames.push_back(l);
    } else if (tex.is<sol::table>()) {
        for (const auto& kv : tex.as<sol::table>()) {
            if (!kv.second.is<std::string>() || s.frames.size() >= 32) continue;
            const int l = particleTexture(kv.second.as<std::string>());
            if (l >= 0) s.frames.push_back(l);
        }
    } else if (sol::optional<std::string> block = def["block"]) {
        const BlockId id = BlockRegistry::getInstance().getBlockId(*block);

        const int l = blockParticleLayer(id);
        if (l >= 0) {
            s.frames.push_back(l);
            s.piece = true;
            const auto& prop = BlockRegistry::getInstance().getBlock(id);
            for (const auto& f : prop.faces) if (f.baseLayer == l && f.tintBase) { s.color *= prop.defaultTint; break; }
        }
    }
    if (s.frames.empty()) return false;
    amount = std::clamp(def.get_or("amount", 1), 1, 512);
    readParticleSpread(def["spread"], spread, 64.0f);
    readParticleSpread(def["velocity_spread"], velSpread, 100.0f);
    spread = glm::abs(spread); velSpread = glm::abs(velSpread);
    return true;
}

// particles.register_ambient: Minecraft's "animate tick" - each frame some random blocks near
// the player are looked at, and those of these kinds run their action (smoke from torches...)
struct AmbientEffect {
    std::vector<std::string> names;
    sol::protected_function action;
    std::string label;
};
inline std::vector<AmbientEffect> g_AmbientEffects;
inline size_t g_AmbientResolvedFor = 0;
inline std::vector<std::vector<int>> g_AmbientByBlock;   // block id -> effects

inline void runAmbientEffects(const World& world, const glm::vec3& player, float dt) {
    if (g_AmbientEffects.empty() || dt <= 0.0f) return;
    auto& reg = BlockRegistry::getInstance();
    const size_t blocks = reg.getAllBlocks().size();
    if (g_AmbientResolvedFor != blocks || g_AmbientByBlock.size() != std::max<size_t>(256, blocks)) {
        g_AmbientResolvedFor = blocks;
        g_AmbientByBlock.assign(std::max<size_t>(256, blocks), {});
        for (size_t i = 0; i < g_AmbientEffects.size(); ++i) {
            for (const auto& n : g_AmbientEffects[i].names) {
                const BlockId id = reg.getBlockId(n);
                if (id != 0) g_AmbientByBlock[id].push_back(static_cast<int>(i));
            }
        }
    }
    static std::mt19937 rng(1234567u);
    static float owed = 0.0f;
    // about 3 looks a second at each block within 16 (33^3 blocks): ~110,000 a second, of which
    // this many each frame (it's cheap: the action only runs for the kinds that have one)
    owed += 110000.0f * std::min(dt, 0.1f);
    int samples = static_cast<int>(owed);
    owed -= static_cast<float>(samples);
    samples = std::min(samples, 12000);
    std::uniform_int_distribution<int> d(-16, 16);
    const glm::ivec3 c(glm::floor(player));
    int calls = 0;
    for (int i = 0; i < samples && calls < 64; ++i) {
        const glm::ivec3 p(c.x + d(rng), c.y + d(rng), c.z + d(rng));
        if (!world.inHeight(p.y)) continue;
        const BlockId id = world.getBlockAt(p);

        if (id == 0 || g_AmbientByBlock[id].empty()) continue;
        const std::string& name = reg.getBlock(id).name;
        for (int e : g_AmbientByBlock[id]) {
            ++calls;
            luasandbox::TimeLimit limit(0.05, "particles ambient");
            auto r = g_AmbientEffects[static_cast<size_t>(e)].action(p.x, p.y, p.z, name);
            if (!r.valid()) {
                static std::string lastError;
                sol::error err = r;
                if (lastError != err.what()) { lastError = err.what(); std::cerr << "[Particles] " << g_AmbientEffects[static_cast<size_t>(e)].label << ": " << err.what() << std::endl; }
            }
        }
    }
}

inline const char* vertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
layout (location = 1) in vec3 aTintColor;
layout (location = 2) in vec2 aTexCoord;
layout (location = 3) in float aBaseLayer;
layout (location = 4) in float aOverlayLayer;
layout (location = 5) in float aTintBase;
layout (location = 6) in float aTintOverlay;
layout (location = 7) in float aFaceShading;
layout (location = 8) in vec4 aLight;   // sunlight, red, green, blue (0..1), see Light.h
layout (location = 9) in float aChunkSlot;   // batched chunks only (ChunkMesh.h, chunkarena): this chunk's row in u_ChunkData; 0 elsewhere

out vec3 TintColor;
out vec4 VoxelLight;
out vec2 TexCoord;
out float BaseLayer;
out float OverlayLayer;
out vec3 SunColor;
out float TintBase;
out float TintOverlay;
out float LightIntensity;
out vec3 FragPos;
out vec3 WorldPos;
flat out float ChunkFade;     // 1 = fully there; below 1 the chunk is still fading in (dithered away in the fragment shader)

uniform mat4 model;
uniform mat4 view;
uniform mat4 projection;
uniform vec3 u_SunDir;
uniform int u_Unlit;
uniform float u_Time;
uniform vec4 u_ClipPlane;     // a mirror's reflection: what's behind the glass is cut away (Mirrors.h)
uniform sampler2D u_AnimTable;   // per texture layer: frames, frame time, fluid, how it waves (TextureAnim.h)
uniform int u_Batched;           // 1 = the chunk's origin and fade come from u_ChunkData (one draw call for many chunks); 0 = model / u_ChunkFade
uniform sampler2D u_ChunkData;   // batched drawing: per slot, rgb = the chunk's origin, a = fade
uniform float u_ChunkFade;
uniform float u_WaveStrength;    // 0 = everything still (Settings > Shaders > Waving, and everything that isn't the world)

// ---- Waving water, leaves and plants ------------------------------------------------------------------------
// Every wave is a smooth function of the WORLD position and the time only, so two vertices in the same place
// (a chunk border, two faces of one block, the two halves of a tall plant) always move together: no cracks, no
// gaps, no pieces drifting through each other, and the same coplanar faces stay coplanar (no z-fighting).
// Lighting, shadows and fog use the position the block really has; only the picture on screen moves.
//   water:  the surface only sinks (never rises above its block), the sides follow it; the bottom stays
//   leaves: the whole block drifts a few centimetres; trunks and neighbours are not touched
//   plants: the top sways, the base stays rooted in the ground (so nothing clips into the soil)
vec3 waveOffset(vec3 w, float kind, float v, float depth) {
    float t = u_Time;
    if (kind < 0.5) return vec3(0.0);
    if (kind < 1.5) {                                          // water surface
        if (fract(w.y + 0.001) < 0.02) return vec3(0.0);       // a vertex at the bottom of a block stays
        float h = sin(w.x * 1.7 + t * 1.3) * cos(w.z * 1.3 + t * 1.1) * 0.5
                + sin((w.x + w.z) * 2.9 + t * 2.1) * 0.25 + 0.75;          // 0 .. 1.5, never below 0
        return vec3(0.0, -h * 0.045, 0.0);                     // 0 .. -0.07 (a source's surface sits 1/9 below the top)
    }
    if (kind < 2.5) {                                          // leaves
        float a = t * 1.1 + w.x * 0.9 + w.y * 0.7 + w.z * 0.6;
        float b = t * 0.9 + w.z * 1.1 - w.x * 0.8 + w.y * 0.5;
        return vec3(sin(a), sin(a * 1.3 + b) * 0.5, sin(b)) * 0.03;
    }
    // plants: all of one plant moves together (its cell), so the quads never shear apart
    vec2 cell = floor(w.xz);
    float gust = sin(t * 0.55 + (cell.x + cell.y) * 0.35) * 0.5 + 0.5;            // slow gusts travelling over the land
    vec2 sway = vec2(sin(t * 1.7 + cell.x * 0.8 + cell.y * 0.6), cos(t * 1.4 + cell.y * 0.9 - cell.x * 0.5)) * (0.035 + 0.045 * gust);
    float top = 1.0 - v;                                       // 0 at the picture's bottom, 1 at its top
    float k = top * top;
    if (kind > 3.5) {                                          // a stalk: height above the ground in blocks (depth = blocks under it)
        float h = depth + top;                                 // the same number where one block ends and the next starts
        k = min(0.3 * h * h, 3.0);
    }
    return vec3(sway.x, 0.0, sway.y) * k;
}

void main() {
    vec3 pos = aPos;
    TintColor = aTintColor;
    TexCoord = aTexCoord;
    BaseLayer = aBaseLayer;
    OverlayLayer = aOverlayLayer;
    TintBase = aTintBase;
    TintOverlay = aTintOverlay;

    ChunkFade = u_ChunkFade;
    if (u_Batched == 1) {
        vec4 cd = texelFetch(u_ChunkData, ivec2(int(aChunkSlot + 0.5), 0), 0);
        pos += cd.xyz;                       // (model is the identity then)
        ChunkFade = cd.w;
    }
    WorldPos = (model * vec4(pos, 1.0)).xyz;

    if (u_Unlit == 1) {
        LightIntensity = 1.0f;
    } else {
        // Face direction and ambient occlusion; the light itself comes per corner (aLight)
        LightIntensity = clamp(aFaceShading, 0.2f, 1.0f);
    }
    VoxelLight = aLight;
    // the sunlight's colour (stained glass with filter_sunlight) comes above the tint flag: see ChunkMesh's packVertex.
    // It is a soft wash over what is there (blocks keep their own colours), a little dimmer than plain daylight,
    // and blends from corner to corner.
    float sunCode = floor(aTintBase * 0.5 + 0.01);
    TintBase = aTintBase - 2.0 * sunCode;
    float sunIndex = 124.0 - sunCode;
    vec3 glass = vec3(floor(sunIndex / 25.0), mod(floor(sunIndex / 5.0), 5.0), mod(sunIndex, 5.0)) / 4.0;
    float deep = 1.0 - min(glass.r, min(glass.g, glass.b));
    SunColor = mix(vec3(1.0), glass, 0.45) * (1.0 - 0.3 * deep);

    vec4 viewPos;
    if (u_WaveStrength > 0.0 && u_Unlit == 0 && aBaseLayer >= 0.0) {
        vec4 row = texelFetch(u_AnimTable, ivec2(int(aBaseLayer + 0.5) & 2047, int(aBaseLayer + 0.5) >> 11), 0);
        float kind = row.b > 0.5 ? 1.0 : row.a;               // (a fluid layer is water whatever else is set)
        vec3 off = waveOffset(WorldPos, kind, aTexCoord.y, aTintOverlay) * u_WaveStrength;
        viewPos = view * vec4(WorldPos + off, 1.0);          // (the model matrix of the world's chunks is a plain move)
    } else {
        viewPos = view * model * vec4(pos, 1.0);
    }
    FragPos = viewPos.xyz;
    gl_Position = projection * viewPos;
    gl_ClipDistance[0] = dot(vec4(WorldPos, 1.0), u_ClipPlane);
}
)";

inline const char* fragmentShaderSource = R"(
#version 330 core
in vec3 TintColor;
in vec2 TexCoord;
in float BaseLayer;
in float OverlayLayer;
in vec3 SunColor;
in float TintBase;
in float TintOverlay;
in float LightIntensity;
in vec3 FragPos;
in vec3 WorldPos;
flat in float ChunkFade;   // (from the vertex shader: this chunk's fade-in, per chunk even when many are drawn at once)
in vec4 VoxelLight;

out vec4 FragColorOut;
uniform sampler2DArray textureArray;
#define BS_PAGE0 textureArray
)" BLOCKSMITH_BLOCKTEX_GLSL R"(
// Animated pictures (TextureAnim.h): per layer, (frames, seconds a frame); 1 frame = still
uniform sampler2D u_AnimTable;
uniform int u_IsGUI;
uniform int u_Unlit;
uniform vec3 u_SunDir;
uniform float u_Time;

// Enchantment glint (ItemGlint.h): two diagonal sheens drifting in opposite directions, added over the item's picture
uniform int u_Glint;
uniform vec3 u_GlintColor;
uniform float u_GlintStrength;
uniform float u_GlintSpeed;
vec3 glintAdd(vec2 uv) {
    float t = u_Time * u_GlintSpeed;
    vec2 a = vec2(uv.x * 0.87 + uv.y * 0.5, uv.y * 0.87 - uv.x * 0.5) * 2.6 + vec2(t * 0.45, t * 0.12);
    vec2 b = vec2(uv.x * 0.6 - uv.y * 0.8, uv.y * 0.6 + uv.x * 0.8) * 1.9 - vec2(t * 0.20, t * 0.38);
    float sa = 0.5 + 0.5 * sin(a.x * 6.2831 + 0.9 * sin(a.y * 6.2831));
    float sb = 0.5 + 0.5 * sin(b.x * 6.2831 + 0.9 * sin(b.y * 6.2831));
    float streak = pow(max(sa, sb), 4.0);
    return u_GlintColor * u_GlintStrength * (0.35 + 1.1 * streak);
}

struct PointLight {
    vec3 position;
    vec3 color;
    float radius;
    float intensity;
};
uniform int u_NumPointLights;
uniform PointLight u_PointLights[16];

uniform int   u_FogEnabled;
uniform int   u_FogExp;
uniform float u_FogStart;
uniform float u_FogEnd;
uniform float u_FogDensity;
uniform vec3  u_FogColor;

uniform vec3  u_UnderwaterTint;
uniform float u_UnderwaterAmount;
uniform float u_WeatherLight;
uniform vec4  u_Ghost;            // a ghost (Ghost.h): rgb = the colour it leans toward, a = how solid it is (0 = not a ghost)
uniform int   u_TintPass;         // 1 = stained glass as a colour filter (multiply blending; WorldRenderer::drawTint)

// Block light (Light.h). Chunks carry light per corner; anything else drawn with this shader
// (other players, particles...) uses the light where the camera is.
uniform int   u_VoxelLight;       // 1 = use the vertex light (chunks)
uniform vec4  u_FallbackLight;    // sun, r, g, b (0..1) for everything else
uniform float u_MinLight;         // the darkest anything gets (sky.set_min_light)
uniform float u_Brightness;       // 0 = moody, 1 = bright (sky.set_brightness, like Minecraft's slider)
uniform float u_BlockLightScale;  // how strong block light is (sky.set_block_light_strength)
uniform float u_Gamma;            // the player's Brightness slider above "Default": 0..1 lift of the final light
uniform vec3  u_CameraPos;        // (spotlights: which way a face looks)
uniform int   u_TraceSteps;       // shadow rays' longest walk through the blocks (lighting quality)
uniform int   u_SunSteps;         // the sun's shadow rays (0 = the sun isn't traced)
uniform float u_ShadowFadeStart;
uniform float u_ShadowFadeEnd;
uniform vec3  u_MoonDir;          // toward the moon
uniform float u_MoonShadow;       // how much the moon's shadows show (0 = none: day, new moon, rain)
uniform int   u_Filmic;           // 1 = filmic exposure (Settings: the eye adjusts, a film curve)
uniform float u_SkyFog;           // 0..1: how much fog takes the colour of the sky behind it
uniform float u_CamWaterDepth;    // how deep the camera is under water (blocks; 0 = not under)
uniform float u_SkyBrightness;    // the sky's brightness (Skybox::brightness): fog matches it
uniform float u_SkyHalo;          // the sky's glow around the sun (0 = the standard look)
uniform vec4  u_WeatherTint;      // the weather's tint over the sky (rgb, how much): fog and reflections get it too
uniform int   u_SSR;              // 1 = water reflects the world (lighting High)
uniform vec3  u_AuroraLight;      // an aurora's glow on the land, from the open sky (sky.set_aurora)
uniform int   u_Detached;         // 1 = blocks drawn away from their cells (moving builds, falling sand):
                                  // the traced blocks around say nothing about what they are
uniform sampler2D u_SceneColor;   // the frame before water was drawn (SceneCopy.h)
uniform sampler2D u_SceneDepth;
uniform mat4  u_ViewProj;
)" BLOCKSMITH_VOXEL_TRACE_GLSL BLOCKSMITH_SPOT_GLSL BLOCKSMITH_SKY_GLSL R"(

// How much of the sky a face sees past the blocks around it (a few blocks out): crevices,
// corners and the ground under overhangs get less. With the mesher's own corner shading, this
// gives the soft contact darkening real light has.
float voxAO(vec3 p, vec3 n) {
    vec3 t1 = abs(n.y) > 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
    vec3 t2 = cross(n, t1);
    vec3 o = p + n * 0.5;
    float occ = 0.0;
    for (int i = 0; i < 8; ++i) {
        float a = float(i) * 0.785398;
        vec3 dir = t1 * cos(a) + t2 * sin(a);
        occ += min(voxOpacity(ivec3(floor(o + n * 0.4 + dir * 1.4))), 1.0) * 0.6;
        occ += min(voxOpacity(ivec3(floor(o + n * 1.5 + dir * 2.2))), 1.0) * 0.4;
    }
    occ += min(voxOpacity(ivec3(floor(o + n * 2.0))), 1.0) * 0.8;
    return 1.0 - 0.55 * clamp(occ / 8.8, 0.0, 1.0);
}

// Under water (Lighting Low/High): how much daylight is left in the water around the camera.
// Water swallows light: dimmer the deeper you are, and much darker when the sun is low.
float underwaterLight() {
    float dl = smoothstep(-0.15, 0.35, normalize(u_SunDir).y) * clamp(u_WeatherLight, 0.3, 1.0);
    return mix(0.12, 0.62, dl) * exp(-u_CamWaterDepth * 0.08);
}

// Depth buffer value -> distance (the projection's near 0.1, far 500)
float ssrLinZ(float d) { return 100.0 / (500.1 - (d * 2.0 - 1.0) * 499.9); }

// Light level (0..1) -> brightness: Minecraft's curve (each level ~20% dimmer), lifted by u_Brightness
float lightCurve(float l) {
    // Clamped: blending across a triangle can give a hair over 1, and pow() of a negative
    // number is NaN on most GPUs (drawn as black specks on brightly lit surfaces)
    l = clamp(l, 0.0, 1.0);
    float v = l / (4.0 - 3.0 * l);
    float inv = clamp(1.0 - v, 0.0, 1.0);
    float lifted = 1.0 - inv * inv * inv * inv;
    return mix(v, lifted, u_Brightness);
}

// The rippling net of light the sun makes on things under water (caustics): tiles every 4
// blocks, slowly moving with time
float waterCaustic(vec2 p, float t) {
    p = mod(p * 1.5707963, 6.2831853) - 250.0;
    vec2 i = p;
    float c = 1.0;
    const float inten = 0.005;
    for (int n = 0; n < 4; n++) {
        float tt = t * 0.45 * (1.0 - (3.5 / float(n + 1)));
        i = p + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
        c += 1.0 / length(vec2(p.x / (sin(i.x + tt) / inten), p.y / (cos(i.y + tt) / inten)));
    }
    c /= 4.0;
    c = 1.17 - pow(c, 1.4);
    return clamp(pow(abs(c), 8.0), 0.0, 2.0);
}

// The layer showing now: an animated picture's first layer + the frame it's on
float animLayer(float l) {
    if (l < 0.0) return l;
    vec2 a = texelFetch(u_AnimTable, ivec2(int(l + 0.5) & 2047, int(l + 0.5) >> 11), 0).rg;
    if (abs(a.x) > 1.5) l += mod(floor(u_Time / max(a.y, 0.001)), abs(a.x));
    return l;
}
// For a picture with interpolate = true (the table's frame count is negative): the NEXT frame's layer and how far we are into
// the current one (0..1), so the shader can fade between the two. Anything else: the same layer and 0.
float animNext(float l, out float t) {
    t = 0.0;
    if (l < 0.0) return l;
    vec2 a = texelFetch(u_AnimTable, ivec2(int(l + 0.5) & 2047, int(l + 0.5) >> 11), 0).rg;
    if (a.x < -1.5) {
        float n = -a.x, s = u_Time / max(a.y, 0.001);
        t = fract(s);
        return l + mod(floor(s) + 1.0, n);
    }
    return animLayer(l);
}

// 1 when the layer belongs to a fluid (water): only those slide like water, whatever a block's colour is
float layerFluid(float l) {
    if (l < 0.0) return 0.0;
    return texelFetch(u_AnimTable, ivec2(int(l + 0.5) & 2047, int(l + 0.5) >> 11), 0).b;
}

void main() {
    vec4 finalColor = vec4(TintColor, 1.0);
    // Distance LOD for far land (tall mountains seen from far off): 0 up close, 1 well into the
    // distance. It drives the averaged texture detail, the aerial haze and the soft colour
    // variation further down. (Reaches full a bit before the fog does.)
    float lodEndD = u_FogEnabled == 1 ? max(u_FogEnd, 64.0) : 220.0;
    float farLod = (u_IsGUI == 0 && u_Unlit == 0 && u_Detached == 0)
                 ? smoothstep(lodEndD * 0.30, lodEndD * 0.85, length(WorldPos - u_CameraPos)) : 0.0;
    // The surface's true direction (before anything can skip a pixel: screen-space slopes need
    // every pixel of the 2x2 block). Water uses it below to flow the right way.
    vec3 surfN = cross(dFdx(WorldPos), dFdy(WorldPos));
    surfN = dot(surfN, surfN) > 1e-12 ? normalize(surfN) : vec3(0.0, 1.0, 0.0);

    if (u_Unlit == 0 && u_IsGUI == 0 && ChunkFade < 1.0) {
        // (interleaved gradient noise: no sin(), and an even spread of dither across the screen)
        float threshold = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        if (threshold > ChunkFade) discard;
    }

    if (BaseLayer >= 0.0) {
        vec2 animatedUV = TexCoord;
        float baseL = animLayer(BaseLayer);
        float overL = animLayer(OverlayLayer);
        float baseT;
        float baseL2 = animNext(BaseLayer, baseT);

        if (TintColor.b > TintColor.r && TintColor.b > TintColor.g && BaseLayer > 0.0 && u_IsGUI == 0 && layerFluid(BaseLayer) > 0.5) {
            // Water moves the way water goes. (Texture v runs down a block's sides, and along +z
            // on its top; the pattern moves the way the coordinate it's sampled at moves back.)
            vec3 n = surfN.y < 0.0 ? -surfN : surfN;          // (the surface's upward side)
            if (abs(n.y) < 0.5) {
                // a side or a waterfall: down
                animatedUV.y -= u_Time * 0.6f;
            } else {
                // the top: downhill where the water slopes (flowing water), otherwise still.
                // Snapped to 8 directions at one speed, so both halves of a block's surface
                // (which can tilt a little differently) move together - no seam between them.
                vec2 slope = n.xz;
                if (length(slope) > 0.05) {
                    float a = round(atan(slope.y, slope.x) / 0.7853982) * 0.7853982;
                    animatedUV -= vec2(cos(a), sin(a)) * u_Time * 0.45f;
                }
            }
            animatedUV.x += sin(u_Time * 1.2f + WorldPos.z * 0.5f) * 0.02f;
        }

        vec4 baseTex = blockTex(animatedUV, baseL);
        if (baseT > 0.0) baseTex = mix(baseTex, blockTex(animatedUV, baseL2), baseT);
        // A mirror's front (MirrorShape.h, overlay layer -2): where its picture is see-through,
        // silvered glass (the reflection is laid over it afterwards: Mirrors.h); the rest is its frame
        if (OverlayLayer < -1.5) {
            // (sides where another mirror carries on: the middle of the picture to the edge, so
            // the frame goes round the group: -2 - those sides, MirrorShape.h)
            int joined = int(-OverlayLayer - 2.0 + 0.5);
            vec2 juv = TexCoord;
            if ((joined & 1) != 0) juv.x = max(juv.x, 0.5);
            if ((joined & 2) != 0) juv.x = min(juv.x, 0.5);
            if ((joined & 4) != 0) juv.y = min(juv.y, 0.5);
            if ((joined & 8) != 0) juv.y = max(juv.y, 0.5);
            baseTex = blockTex(juv, baseL);
            if (baseTex.a < 0.5) {
                vec3 V = normalize(u_CameraPos - WorldPos);
                float sheen = 0.5 + 0.5 * sin((WorldPos.x + WorldPos.z) * 1.7 + WorldPos.y * 0.9 + V.x * 2.0 + V.z * 2.0);
                // (the glass's colour comes in the vertex colour: register_block's mirror.glass)
                baseTex = vec4(min(TintColor * mix(1.05, 1.4, sheen * 0.6), vec3(1.0)), 1.0);
            } else {
                baseTex.a = 1.0;
            }
        }
        if (farLod > 0.0 && baseTex.a > 0.95 && OverlayLayer > -1.5 && layerFluid(BaseLayer) < 0.5) {
            // far off a block's texture is far smaller than a pixel: the average of a few taps
            // instead of one that shimmers (there are no mip levels on the block array)
            vec4 avg = 0.25 * (blockTex(vec2(0.25, 0.25), baseL)
                             + blockTex(vec2(0.75, 0.25), baseL)
                             + blockTex(vec2(0.25, 0.75), baseL)
                             + blockTex(vec2(0.75, 0.75), baseL));
            if (avg.a > 0.95) baseTex.rgb = mix(baseTex.rgb, avg.rgb, farLod * 0.85);
        }
        if (baseTex.a < 0.05) discard;

        vec3 baseRgb = (TintBase > 0.5) ? (baseTex.rgb * TintColor) : baseTex.rgb;
        finalColor = vec4(baseRgb, baseTex.a);

        if (OverlayLayer >= 0.0) {
            vec4 overlayTex = blockTex(TexCoord, overL);
            if (overlayTex.a > 0.05) {
                vec3 overlayRgb = (TintOverlay > 0.5) ? (overlayTex.rgb * TintColor) : overlayTex.rgb;
                finalColor.rgb = mix(finalColor.rgb, overlayRgb, overlayTex.a);
            }
        }
    }

    if (u_IsGUI == 1) {
        if (u_Glint == 1) finalColor.rgb += glintAdd(TexCoord) * finalColor.a;
        FragColorOut = finalColor;
        return;
    }

    // The face's direction, from how the position changes across the screen (flat faces), turned
    // toward the camera: for spotlights and shadows traced through the blocks (VoxelVolume.h)
    vec3 faceN = surfN;           // (the same direction as surfN above: no second cross product)
    if (dot(faceN, u_CameraPos - WorldPos) < 0.0) faceN = -faceN;
    // Block faces are all along the axes: snapped to the nearest one. (Far away a face is only a
    // pixel or two, and the screen-space estimate wobbles there: unsnapped, distant sunlit faces
    // could come out turned away from the sun and drawn dark.)
    {
        vec3 an = abs(faceN);
        faceN = (an.x > an.y && an.x > an.z) ? vec3(sign(faceN.x), 0.0, 0.0)
              : (an.y > an.z) ? vec3(0.0, sign(faceN.y), 0.0) : vec3(0.0, 0.0, sign(faceN.z));
    }

    // The light from the sky through the day: warm white by day, a warm glow (not an orange
    // wash: the sky and fog carry the sunset's colour) around sunset, blue moonlight at night
    vec3 dayLightColor = vec3(1.0f, 0.97f, 0.90f);
    vec3 sunsetLightColor = vec3(1.0f, 0.80f, 0.62f);
    vec3 nightLightColor = vec3(0.58f, 0.66f, 0.92f);

    vec3 currentSunLightColor = mix(sunsetLightColor, dayLightColor, smoothstep(-0.05f, 0.35f, u_SunDir.y));
    if (u_SunDir.y < 0.0f) {
        currentSunLightColor = mix(sunsetLightColor, nightLightColor, smoothstep(0.0f, 0.25f, -u_SunDir.y));
    }

    // ---- Lighting Low / High: light worked out the way it really behaves (simply) ----
    // Each surface gets: sunlight (if it faces the sun and a ray to the sun gets through the
    // blocks), the sky's light (bluish, less in corners and under overhangs), a little light
    // bounced off the ground, moonlight at night, and torches - added up as real amounts of light
    // (in linear colour, brighter than the screen can show), then brought to the screen like a
    // camera does: filmic exposure (Settings), or a plain one.
    bool realistic = u_Unlit == 0 && u_SunSteps > 0 && u_VoxEnabled == 1 && u_VoxelLight == 1;
    vec3 albedoW = finalColor.rgb;        // what lamps and spotlights multiply
    vec3 blkLight = vec3(0.0);            // (torch light here, for the night colour fade)
    vec3 shadedColor;
    if (realistic) {
        vec4 L = VoxelLight;
        vec3 albedo = pow(max(finalColor.rgb, vec3(0.0)), vec3(2.2));
        albedoW = albedo;
        // the mesher's fixed per-side shading taken back out (the sun does that now), its corner
        // darkening kept
        float faceConst = abs(faceN.y) > 0.5 ? (faceN.y > 0.0 ? 1.0 : 0.5) : (abs(faceN.x) > 0.5 ? 0.8 : 0.7);
        float vao = clamp(LightIntensity / faceConst, 0.0, 1.0);
        // what this face belongs to: leaves (light shines through them), plants (lit like the
        // ground they stand on, whichever way their crossed panels face)
        float selfO = voxOpacity(ivec3(floor(WorldPos - faceN * 0.02)));
        bool leaf = abs(selfO - 0.50196) < 0.002;
        // (the water's surface seen from below has air behind it: that's water, not a plant)
        bool waterFace = voxIsWater(ivec3(floor(WorldPos + faceN * 0.02))) || voxIsWater(ivec3(floor(WorldPos - faceN * 0.02)));
        bool plant = selfO < 0.01 && !waterFace && u_Detached == 0;
        vec3 n = plant ? vec3(0.0, 1.0, 0.0) : faceN;
        bool ready = voxColumnReady(ivec3(floor(WorldPos)));      // (asked once: the AO and the shadows below both need it)
        // The traced light (sun shadows, corner darkening) fades out with distance so land past the range
        // the volume covers matches the land inside it: no ring of "properly lit" ground that pops in as you walk up
        float near_ = ready ? 1.0 - smoothstep(u_ShadowFadeStart, u_ShadowFadeEnd, length(WorldPos - u_CameraPos)) : 0.0;
        float ao = vao;
        if (!plant && near_ > 0.0) ao = vao * mix(1.0, voxAO(WorldPos, faceN), near_);
        vec3 sd = normalize(u_SunDir);
        float sunUp = smoothstep(-0.02, 0.10, sd.y);
        float dayAmt = smoothstep(-0.18, 0.25, sd.y);
        float sky = lightCurve(L.x);                       // open to the sky here (0 deep underground)
        // (blocks here not traced yet - just joined, or just came into range: lit like far-off
        // land until they are, instead of flashing bright and then darkening: near_ is 0 for them, above)
        float clearSky = clamp(u_WeatherLight, 0.0, 1.0);
        clearSky = clearSky * clearSky * clearSky;         // (clouds and rain: hardly any direct sun)

        // Sunlight: warm, strong; orange and weaker when low
        float ndl = dot(n, sd);
        float wrap = leaf ? clamp(ndl * 0.6 + 0.4, 0.0, 1.0) : max(ndl, 0.0);
        float sunVis = 0.0;
        if (wrap > 0.0 && sunUp > 0.0) {
            float T = 1.0;
            if (near_ > 0.0) {
                g_VoxSoftFoliage = leaf ? 1.0 : 0.0;
                T = voxTransmittance(WorldPos + n * 0.05, WorldPos + sd * 90.0, u_SunSteps);
                g_VoxSoftFoliage = 0.0;
            }
            // (past the traced blocks, and to keep caves dark: open sky means sunlit)
            sunVis = mix(smoothstep(0.55, 0.95, sky), T * smoothstep(0.15, 0.55, sky), near_);
        }
        vec3 sunTint = mix(vec3(1.0, 0.55, 0.28), vec3(1.0, 0.94, 0.84), smoothstep(0.02, 0.4, sd.y));
        vec3 sunLight = sunTint * 3.3 * sunUp * clearSky;
        vec3 direct = sunLight * wrap * sunVis * mix(1.0, vao, 0.35) * SunColor;

        // The sky's light: blue by day, dusky at sunset, dim blue at night; grey in bad weather
        vec3 skyCol = mix(vec3(0.035, 0.045, 0.085),
                          mix(vec3(0.42, 0.36, 0.40), vec3(0.36, 0.42, 0.55), smoothstep(0.05, 0.4, sd.y)), dayAmt);
        skyCol = mix(vec3(dot(skyCol, vec3(0.333))), skyCol, clearSky * 0.7 + 0.3) * mix(0.55, 1.0, u_WeatherLight);
        float hemi = 0.62 + 0.38 * n.y;                    // tops see the whole sky, sides half
        vec3 ambient = skyCol * hemi * sky * ao * SunColor;
        // an aurora's glow, from the sky above (tops most, sides some)
        ambient += u_AuroraLight * 1.6 * (0.55 + 0.45 * n.y) * sky * ao;
        // sunlight bounced off the ground onto sides and undersides
        vec3 bounce = sunLight * 0.10 * sky * (0.5 - 0.5 * n.y) * ao * vec3(1.0, 0.92, 0.8) * SunColor;

        // Moonlight, with soft shadows (u_MoonShadow)
        vec3 moon = vec3(0.0);
        vec3 md = normalize(u_MoonDir);
        float moonUp = smoothstep(0.0, 0.2, md.y) * (1.0 - dayAmt);
        if (moonUp > 0.0) {
            float mdl = max(dot(n, md), 0.0);
            float mv = 1.0;
            if (u_MoonShadow > 0.0 && near_ > 0.0 && mdl > 0.0)
                mv = mix(1.0, voxTransmittance(WorldPos + n * 0.05, WorldPos + md * 90.0, u_SunSteps / 2), u_MoonShadow * near_);
            moon = vec3(0.06, 0.075, 0.13) * mdl * mv * moonUp * smoothstep(0.3, 0.8, sky) * clamp(u_WeatherLight, 0.0, 1.0);
        }

        // Torches and other block light (they flicker a little)
        vec3 blk = vec3(lightCurve(L.y), lightCurve(L.z), lightCurve(L.w)) * u_BlockLightScale;
        blk *= 1.0 + 0.025 * (sin(u_Time * 9.1) + sin(u_Time * 13.7 + 1.3)) * 0.5;
        vec3 blockL = blk * blk * 1.8 * mix(1.0, ao, 0.6);
        blkLight = blk;

        // Under water: bluer and dimmer with depth; the surface's ripples focus the sun into a
        // moving net of light (caustics)
        float wd = voxWaterDepth(WorldPos + faceN * 0.05);
        if (wd > 0.0) {
            vec2 q = WorldPos.xz + sd.xz / max(sd.y, 0.25) * wd;
            float c = waterCaustic(q, u_Time) * 0.6 + waterCaustic(q * 0.7 + 1.3, u_Time * 0.8) * 0.4;
            vec3 absorb = exp(-wd * vec3(0.10, 0.04, 0.03));
            direct *= absorb * (0.7 + c * 1.8 * exp(-wd * 0.12));
            ambient *= absorb;
        }

        float minL = mix(u_MinLight, max(u_MinLight, 0.08), u_Gamma);
        shadedColor = albedo * (direct + ambient + bounce + moon + blockL + vec3(minL * minL * 0.5 + 0.002));
    } else if (u_Unlit == 1) {
        shadedColor = finalColor.rgb * LightIntensity * currentSunLightColor;
    } else {
        vec4 L = (u_VoxelLight == 1) ? VoxelLight : u_FallbackLight;
        // Classic block lighting: daylight is neutral, and the face shading is already
        // in LightIntensity, so only the sky's overall level changes with time and weather.
        float daylight = mix(0.35f, 1.0f, smoothstep(-0.22f, 0.32f, u_SunDir.y));
        vec3 sunPart = vec3(lightCurve(L.x) * daylight * u_WeatherLight) * SunColor;
        vec3 blockPart = vec3(lightCurve(L.y), lightCurve(L.z), lightCurve(L.w)) * u_BlockLightScale;
        // Minecraft-style light levels: use the brighter of sky and block light.
        vec3 lightAmount = max(sunPart, min(blockPart, vec3(1.0f)));
        // The player's brightness (gamma), as in Minecraft: on the FINAL light, so dark caves
        // and nights come up too. The darkest anything gets rises a little (2% -> 8% at full),
        // then the whole range is lifted with Minecraft's curve: a pitch-black cave ends up
        // about 28% lit at "Bright", while daylight barely changes.
        // an aurora's glow, on whatever is open to the sky
        lightAmount += u_AuroraLight * lightCurve(L.x) * (0.6f + 0.4f * max(faceN.y, 0.0f));
        lightAmount *= 0.90f;  // slightly lower exposure for a less washed-out default look
        lightAmount = max(lightAmount, vec3(mix(u_MinLight, max(u_MinLight, 0.08f), u_Gamma)));
        vec3 inv = vec3(1.0f) - clamp(lightAmount, 0.0f, 1.0f);
        lightAmount = mix(lightAmount, vec3(1.0f) - inv * inv * inv * inv, u_Gamma);
        shadedColor = finalColor.rgb * LightIntensity * lightAmount;
    }

    vec3 pointLightContribution = vec3(0.0f);
    for(int i = 0; i < u_NumPointLights && i < 16; i++) {
        float dist = distance(WorldPos, u_PointLights[i].position);
        if(dist < u_PointLights[i].radius) {
            float attenuation = 1.0f - (dist / u_PointLights[i].radius);
            attenuation = attenuation * attenuation;
            // blocks in between cast shadows (traced through the blocks around the camera)
            attenuation *= voxTransmittance(WorldPos + faceN * 0.02, u_PointLights[i].position, u_TraceSteps / 2);
            pointLightContribution += u_PointLights[i].color * u_PointLights[i].intensity * attenuation;
        }
    }
    shadedColor += albedoW * pointLightContribution;

    // Spotlights (Spotlights.h): cone, gobo and traced shadows
    if (u_Unlit == 0 && u_NumSpots > 0) {
        vec3 spot = vec3(0.0);
        for (int i = 0; i < u_NumSpots && i < 16; ++i) spot += spotLightAt(WorldPos, faceN, i, u_TraceSteps);
        shadedColor += albedoW * spot;
    }

    // Realistic light onto the screen
    if (realistic) {
        float dayAmt = smoothstep(-0.18, 0.25, normalize(u_SunDir).y);
        // How open to the sky the camera is (u_FallbackLight.x: the sky light where it is): in
        // caves and closed rooms the exposure is set for torchlight, whatever the time of day
        float camSky = smoothstep(0.15, 0.7, u_FallbackLight.x);
        vec3 c;
        if (u_Filmic == 1) {
            // Filmic: the eye adjusts (more exposure at night, so moonlit land stays readable),
            // and a film curve: deep shadows, bright highlights that roll off softly
            float exposure = mix(0.65, mix(1.5, 0.30, dayAmt), camSky);
            vec3 x = shadedColor * exposure;
            c = clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
        } else {
            // Plain: a gentle curve, flatter and closer to the standard look
            float exposure = mix(0.8, mix(1.25, 0.47, dayAmt), camSky);
            c = vec3(1.0) - exp(-shadedColor * exposure);
        }
        c = pow(c, vec3(1.0 / 2.2));
        // (the curve takes a little colour out of bright parts: a touch back)
        float lum = dot(c, vec3(0.299, 0.587, 0.114));
        c = clamp(mix(vec3(lum), c, 1.12), 0.0, 1.0);
        // At night, out in the open, colours fade toward a cool blue-grey, as they do for the
        // eye by moonlight (torchlit places keep their colour)
        float nightSee = (1.0 - dayAmt) * camSky * (1.0 - smoothstep(0.0, 0.25, max(max(blkLight.r, blkLight.g), blkLight.b)));
        c = mix(c, lum * vec3(0.78, 0.9, 1.15), 0.6 * nightSee);
        vec3 inv = vec3(1.0) - c;
        shadedColor = mix(c, vec3(1.0) - inv * inv * inv, u_Gamma * 0.6);   // (the Brightness slider)
    }

    // The water's surface (lighting quality Low/High): it reflects the sky more the flatter you
    // look across it, and small moving waves catch the sun (or the moon) in bright glints
    if (u_Unlit == 0 && u_SunSteps > 0 && u_VoxEnabled == 1 && u_VoxelLight == 1 && abs(faceN.y) > 0.9) {
        ivec3 wc = ivec3(floor(WorldPos - faceN * 0.05));
        if (voxIsWater(wc) && !voxIsWater(wc + ivec3(0, 1, 0))) {
            vec3 V = normalize(u_CameraPos - WorldPos);
            vec2 wp = WorldPos.xz;
            float t = u_Time;
            // (High, with water reflections: calmer water, so the picture in it stays sharp like a mirror)
            float calm = u_SSR == 1 ? 0.45 : 1.0;
            vec3 n = normalize(vec3(calm * (0.05 * cos(wp.x * 1.7 + t * 1.3) + 0.035 * cos((wp.x + wp.y) * 2.9 + t * 1.9) +
                                    0.02 * cos(wp.x * 5.3 - wp.y * 1.1 + t * 2.7)),
                                    1.0,
                                    calm * (0.05 * sin(wp.y * 1.9 + t * 1.1) + 0.035 * sin((wp.x - wp.y) * 3.3 + t * 2.3) +
                                    0.02 * sin(wp.y * 4.7 + wp.x * 1.3 + t * 2.9))));
            float near_ = 1.0 - smoothstep(u_ShadowFadeStart, u_ShadowFadeEnd, length(WorldPos - u_CameraPos));
            if (faceN.y > 0.0) {
                float fres = u_SSR == 1 ? 0.08 + 0.92 * pow(1.0 - max(dot(n, V), 0.0), 3.0)   // (mirror-like from a wide range of angles)
                                        : 0.02 + 0.98 * pow(1.0 - max(dot(n, V), 0.0), 5.0);
                vec3 R = reflect(-V, n);
                vec3 sd = normalize(u_SunDir);
                // what it reflects: the sky in that direction, or (High) the world, found by
                // following the reflected ray across the picture drawn so far
                vec3 refl = blocksmithSky(normalize(vec3(R.x, max(R.y, 0.02), R.z)), sd, u_SkyHalo) * clamp(u_WeatherLight, 0.3, 1.0);
                if (u_WeatherTint.a > 0.0) refl = mix(refl, u_WeatherTint.rgb, u_WeatherTint.a);
                if (u_SSR == 1) {
                    vec3 pos = WorldPos, prev = WorldPos;
                    float stepL = 0.3;
                    const int maxSteps = 32;
                    const int refineSteps = 5;
                    const float stepGrow = 1.15;
                    for (int i = 0; i < maxSteps; ++i) {
                        prev = pos;
                        pos += R * stepL;
                        stepL *= stepGrow;
                        vec4 cp = u_ViewProj * vec4(pos, 1.0);
                        if (cp.w <= 0.01) break;
                        vec3 ndc = cp.xyz / cp.w;
                        vec2 suv = ndc.xy * 0.5 + 0.5;
                        if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) break;
                        float sdp = texture(u_SceneDepth, suv).r;
                        if (sdp >= 0.99999) continue;                 // (sky there)
                        float rz = ssrLinZ(ndc.z * 0.5 + 0.5), sz = ssrLinZ(sdp);
                        if (rz > sz + 0.02 && rz - sz < stepL + 1.0) {
                            vec3 a = prev, b = pos;                   // narrow it down
                            for (int j = 0; j < refineSteps; ++j) {
                                vec3 m = (a + b) * 0.5;
                                vec4 c2 = u_ViewProj * vec4(m, 1.0);
                                vec3 n2 = c2.xyz / c2.w;
                                if (ssrLinZ(n2.z * 0.5 + 0.5) > ssrLinZ(texture(u_SceneDepth, n2.xy * 0.5 + 0.5).r)) b = m;
                                else a = m;
                            }
                            vec4 c3 = u_ViewProj * vec4(b, 1.0);
                            vec2 huv = c3.xy / c3.w * 0.5 + 0.5;
                            vec2 e = smoothstep(vec2(0.0), vec2(0.08), huv) * (vec2(1.0) - smoothstep(vec2(0.92), vec2(1.0), huv));
                            refl = mix(refl, texture(u_SceneColor, huv).rgb, e.x * e.y);
                            break;
                        }
                    }
                }
                shadedColor = mix(shadedColor, refl, fres * (u_SSR == 1 ? 0.97 : 0.85));
                finalColor.a = mix(finalColor.a, 1.0, fres * 0.7);
                float sunUp = smoothstep(0.0, 0.15, sd.y);
                if (sunUp > 0.0 && dot(R, sd) > 0.9) {
                    float vis = voxTransmittance(WorldPos + vec3(0.0, 0.05, 0.0), WorldPos + sd * 90.0, u_SunSteps);
                    float rs = max(dot(R, sd), 0.0);
                    float spec = pow(rs, 400.0) * 5.0 + pow(rs, 40.0) * 0.35;
                    shadedColor += currentSunLightColor * spec * vis * sunUp * near_ * u_WeatherLight;
                    finalColor.a = max(finalColor.a, min(1.0, spec * vis));
                }
                vec3 md = normalize(u_MoonDir);
                if (u_MoonShadow > 0.0 && md.y > 0.0 && dot(R, md) > 0.95) {
                    float rs = max(dot(R, md), 0.0);
                    shadedColor += vec3(0.6, 0.7, 0.9) * pow(rs, 300.0) * 1.5 * u_MoonShadow * near_;
                }
            } else {
                // From under the water: the whole surface overhead is see-through (the sky and
                // anything above show through it, tinted by the water) and shimmers all over
                // with the light coming down through the moving waves - the same everywhere,
                // no window or edge
                vec3 sd = normalize(u_SunDir);
                float cosUp = clamp(-V.y, 0.0, 1.0);            // 1 = looking straight up at it
                float camDepth = max(u_CamWaterDepth, 0.0);
                float clarity = exp(-camDepth * 0.12);          // (deeper: more water in the way)
                vec3 below = u_FogColor * underwaterLight();
                float daylight_ = smoothstep(-0.1, 0.3, sd.y) * clamp(u_WeatherLight, 0.3, 1.0);
                // two layers of moving caustics, and sparkles where the waves catch the light
                // (a fine net of light, softened so it reads from a distance, over rolling bands
                // where the waves tilt toward the light)
                float sh1 = sqrt(clamp(waterCaustic(WorldPos.xz * 1.6, u_Time * 1.2), 0.0, 1.0));
                float sh2 = sqrt(clamp(waterCaustic(WorldPos.xz * 2.7 + 3.7, u_Time * 0.9), 0.0, 1.0));
                float waves = clamp(0.5 + 5.0 * (n.x * 0.8 + n.z * 0.6), 0.0, 1.0);
                float shimmer = clamp(sh1 * 0.45 + sh2 * 0.25 + waves * 0.45, 0.0, 1.2);
                float sparkle = pow(clamp(sh1 * sh2 * waves * 1.6, 0.0, 1.0), 2.0);
                vec3 lightCol = mix(below, vec3(0.8, 0.93, 1.0), 0.45) * (0.45 + 0.55 * daylight_);
                shadedColor = lightCol * (0.4 + 1.2 * shimmer) + vec3(0.9, 0.97, 1.0) * sparkle * 1.2 * daylight_ * near_;
                // see-through all over; only a little more solid looking across it, and more the
                // deeper you are
                float a = mix(0.42, 0.62, 1.0 - cosUp);
                a = mix(a, 0.85, 1.0 - clarity);
                finalColor.a = clamp(a + 0.22 * (shimmer - 0.4) + 0.3 * sparkle, 0.3, 0.92);
            }
        }
    }

    if (u_Unlit == 0) {
        shadedColor *= mix(vec3(1.0f), u_UnderwaterTint, u_UnderwaterAmount);
    }

    float dist = length(FragPos);
    float fogFactor = 1.0;
    if (u_FogEnabled == 1) {
        if (u_FogExp == 1) {
            float d = dist * u_FogDensity;
            fogFactor = exp(-d * d);
        } else {
            fogFactor = clamp((u_FogEnd - dist) / max(u_FogEnd - u_FogStart, 0.001), 0.0, 1.0);
        }
    }

    if (u_TintPass == 1) {
        // The glass's own colour, not lit (a filter works the same at night), stronger where the
        // picture is more opaque; clear or white parts let everything through. Fades with fog.
        vec3 filterRgb = mix(vec3(1.0), finalColor.rgb, clamp(finalColor.a * 2.2, 0.0, 1.0));
        FragColorOut = vec4(mix(vec3(1.0), filterRgb, fogFactor), 1.0);
        return;
    }

    // A light grade: a touch richer colour and a gentle contrast curve (before the fog, which
    // keeps its own colour)
    if (u_Unlit == 0 && !realistic) {
        float lum = dot(shadedColor, vec3(0.299f, 0.587f, 0.114f));
        shadedColor = max(mix(vec3(lum), shadedColor, 1.08f), vec3(0.0f));
        vec3 c = clamp(shadedColor, 0.0f, 1.0f);
        shadedColor = mix(shadedColor, c * c * (3.0f - 2.0f * c), 0.15f);
    }
    // The fog takes the colour of the sky behind it (so far-off land melts into the sunset
    // instead of a grey wall with a hard edge against the sky)
    vec3 fogC = u_FogColor;
    // under water, the water around you is only as bright as the light that reaches it
    if (realistic && u_CamWaterDepth > 0.0) fogC *= underwaterLight();
    if (u_SkyFog > 0.0 && fogFactor < 0.995) {          // (nearly no fog here: the sky behind it would change nothing)
        vec3 vd = normalize(WorldPos - u_CameraPos);
        vec3 sk = blocksmithSky(normalize(vec3(vd.x, max(vd.y, 0.0) * 0.6 + 0.01, vd.z)), normalize(u_SunDir), u_SkyHalo);
        if (u_SkyBrightness < 0.999) {
            float l = dot(sk, vec3(0.299, 0.587, 0.114));
            sk = max(mix(vec3(l), sk, 1.0 + (1.0 - u_SkyBrightness) * 1.2), vec3(0.0)) * u_SkyBrightness;
        }
        fogC = mix(u_FogColor, sk, u_SkyFog);
    }
    // Clouds, rain and storms grey the sky over (sky.set_sky_tint): the fog the same, so distant
    // land fades into the same dark grey instead of bright blue under a storm
    if (u_WeatherTint.a > 0.0) fogC = mix(fogC, u_WeatherTint.rgb, u_WeatherTint.a);
    if (farLod > 0.0 && u_Unlit == 0) {
        // Far land: pull the colour toward a calmer, hazier version of itself (distant mountains
        // read as blue-grey and soft, not as big flat blocks of orange), and break up wide flat
        // patches with a slow variation in the world, so a mountainside isn't one colour
        float lumF = dot(shadedColor, vec3(0.299, 0.587, 0.114));
        shadedColor = mix(shadedColor, mix(vec3(lumF), shadedColor, 0.55), farLod);
        vec2 mp = WorldPos.xz * 0.045 + WorldPos.y * 0.03;
        float macro = sin(mp.x * 1.7 + sin(mp.y * 1.3) * 1.5) * 0.5 + sin(mp.y * 2.1 - mp.x * 0.9) * 0.5;
        shadedColor *= 1.0 + macro * 0.07 * farLod;
        // (a little earlier haze on top of the fog: aerial perspective)
        fogFactor *= 1.0 - 0.30 * farLod * farLod;
    }
    vec3 finalRgb = mix(fogC, shadedColor, fogFactor);
    if (u_Glint == 1) finalRgb += glintAdd(TexCoord) * finalColor.a;
    if (u_Ghost.a > 0.0) {
        // a see-through preview: leans toward its colour, and shows through
        FragColorOut = vec4(mix(finalRgb, u_Ghost.rgb, 0.3), finalColor.a * u_Ghost.a);
        return;
    }
    FragColorOut = vec4(finalRgb, finalColor.a);
}
)";

inline const char* sunVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
layout (location = 1) in vec2 aTexCoord;
out vec2 TexCoord;
uniform mat4 model;
uniform mat4 view;
uniform mat4 projection;
void main() {
    TexCoord = aTexCoord;
    gl_Position = projection * view * model * vec4(aPos, 1.0);
}
)";

inline const char* sunFragmentShaderSource = R"(
#version 330 core
out vec4 FragColor;
in vec2 TexCoord;
uniform sampler2D u_Texture;
uniform int u_HasTexture;

void main() {
    if (u_HasTexture == 1) {
        vec4 texColor = texture(u_Texture, TexCoord);
        if (texColor.a < 0.1) discard;
        FragColor = texColor;
    } else {
        FragColor = vec4(1.0, 0.95, 0.6, 1.0);
    }
}
)";

inline const char* wireframeVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
uniform mat4 model;
uniform mat4 view;
uniform mat4 projection;
void main() {
    gl_Position = projection * view * model * vec4(aPos, 1.0);
}
)";

inline const char* wireframeFragmentShaderSource = R"(
#version 330 core
out vec4 FragColor;
uniform vec4 u_Color;   // outline: black; survival digging: a darkening box
void main() {
    FragColor = u_Color;
}
)";

inline const char* uiVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec2 aPos;
layout (location = 1) in vec4 aColor;
out vec4 FragColor;
void main() {
    FragColor = aColor;
    gl_Position = vec4(aPos, 0.0, 1.0);
}
)";

inline const char* uiFragmentShaderSource = R"(
#version 330 core
in vec4 FragColor;
out vec4 finalColor;
void main() {
    finalColor = FragColor;
}
)";

inline const char* texturedUIVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec2 aPos;
layout (location = 1) in vec2 aTexCoords;
out vec2 TexCoords;
void main() {
    TexCoords = aTexCoords;
    gl_Position = vec4(aPos, 0.0, 1.0);
}
)";

inline const char* texturedUIFragmentShaderSource = R"(
#version 330 core
in vec2 TexCoords;
out vec4 FragColor;
uniform sampler2D u_Texture;
uniform vec4 u_Tint;      // ui.draw_image's tint / alpha (set to white when the program is made)
void main() {
    vec4 texColor = texture(u_Texture, TexCoords) * u_Tint;
    if (texColor.a < 0.01) discard;
    FragColor = texColor;
}
)";

inline const char* fontVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec2 aPos;
layout (location = 1) in vec2 aTexCoords;
uniform mat4 projection;
out vec2 TexCoords;
void main() {
    TexCoords = aTexCoords;
    gl_Position = projection * vec4(aPos, 0.0, 1.0);
}
)";

inline const char* fontFragmentShaderSource = R"(
#version 330 core
in vec2 TexCoords;
out vec4 FragColor;
uniform sampler2D fontTexture;
uniform vec4 textColor;
void main() {
    float alpha = texture(fontTexture, TexCoords).r;
    if (alpha < 0.05) discard;
    FragColor = vec4(textColor.rgb, textColor.a * alpha);
}
)";

inline const char* modelVertexShaderSource = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
layout (location = 1) in vec3 aNormal;
layout (location = 2) in vec2 aTexCoords;

out vec2 TexCoords;
out vec3 Normal;
out vec3 FragPos;

uniform mat4 model;
uniform mat4 view;
uniform mat4 projection;
uniform vec4 u_ClipPlane;     // a mirror's reflection: what's behind the glass is cut away (Mirrors.h)
uniform float u_Inflate;       // worn armour (Equipment.h): every part drawn this many blocks bigger
uniform vec3 u_MeshCenter;

void main() {
    vec3 pos = aPos + sign(aPos - u_MeshCenter) * u_Inflate;
    FragPos = vec3(model * vec4(pos, 1.0));
    Normal = mat3(transpose(inverse(model))) * aNormal;
    TexCoords = aTexCoords;
    gl_Position = projection * view * vec4(FragPos, 1.0);
    gl_ClipDistance[0] = dot(vec4(FragPos, 1.0), u_ClipPlane);
}
)";

inline const char* modelFragmentShaderSource = R"(
#version 330 core
out vec4 FragColor;

in vec2 TexCoords;
in vec3 Normal;
in vec3 FragPos;

uniform sampler2D texture_diffuse1;
uniform vec3 u_LightDir;
uniform vec3  u_UnderwaterTint;
uniform float u_UnderwaterAmount;
uniform float u_WeatherLight;
uniform vec3  u_LocalLight;     // entities: the light where they stand (1 = full)
uniform vec4  u_Tint;           // entities: rgb, a = how much (the red flash when hit)
uniform vec4  u_OneSided;       // xyz = camera, w = 1: faces turned away from the camera are dropped (panes). Decided from the face's
                                // normal, not its winding, so it behaves the same on every graphics card and path

void main() {
    vec3 norm = normalize(Normal);
    if (u_OneSided.w > 0.5 && dot(norm, u_OneSided.xyz - FragPos) <= 0.0) discard;
    // Minecraft-like shading: tops brightest, sides a little darker, undersides darkest, and a
    // touch more on the side facing the sun. How bright it is overall is u_LocalLight (the
    // light where the model stands, and the time of day).
    float face = 0.78f + 0.22f * norm.y;
    float diff = face * (0.88f + 0.12f * max(dot(norm, -u_LightDir), 0.0f));
    vec4 texColor = texture(texture_diffuse1, TexCoords);
    if(texColor.a < 0.1) discard;

    vec3 litColor = texColor.rgb * diff * u_WeatherLight * u_LocalLight * mix(vec3(1.0f), u_UnderwaterTint, u_UnderwaterAmount);
    litColor = mix(litColor, u_Tint.rgb, u_Tint.a);
    FragColor = vec4(litColor, texColor.a);
}
)";

inline void framebuffer_size_callback(GLFWwindow* window, int width, int height) {
    if (width == 0 || height == 0) return;
    rhi::setViewportRect(0, 0, width, height);
}

inline void scroll_callback(GLFWwindow* window, double xoffset, double yoffset) {
    if (g_ChatSystem && g_ChatSystem->isOpen) {   // the wheel scrolls back through the chat
        g_ChatSystem->scrollLog(yoffset * 3.0);
        return;
    }
    uidraw::addScroll(xoffset, yoffset);          // ui.get_scroll(), for every screen
    EngineContext* ctx = static_cast<EngineContext*>(glfwGetWindowUserPointer(window));
    if (!ctx || !ctx->player) return;

    if (settingsOpen()) {
        callLuaUI(ctx->lua, "handle_settings_scroll", yoffset);
        return;
    }
    if (g_CurrentGameState == GameState::WORLD_SELECT) {
        callLuaUI(ctx->lua, "handle_world_select_scroll", yoffset);
        return;
    }
    if (g_CurrentGameState == GameState::MULTIPLAYER) {
        callLuaUI(ctx->lua, "handle_multiplayer_scroll", yoffset);
        return;
    }
    if (g_CurrentGameState == GameState::MODS) {
        callLuaUI(ctx->lua, "handle_mods_scroll", yoffset);
        return;
    }
    if (g_CurrentGameState == GameState::LANGUAGE) {
        callLuaUI(ctx->lua, "handle_language_scroll", yoffset);
    }
    if (g_CurrentGameState == GameState::TEXTURE_PACKS) {
        callLuaUI(ctx->lua, "handle_texture_packs_scroll", yoffset);
        return;
    }

    // A client mod's screen (client.open_screen) is open: the wheel is its
    if (g_CurrentGameState == GameState::PLAYING && g_Paused && g_ClientMods && g_ClientMods->screenOpen()) {
        g_ClientMods->screenScroll(static_cast<float>(yoffset));
        return;
    }

    // A mod's screen is open: the wheel is its (handle_inventory_scroll(dy)), not the hotbar's
    if (g_CurrentGameState == GameState::PLAYING && g_LuaInventoryOpen) {
        callLuaUI(ctx->lua, "handle_inventory_scroll", yoffset);
        return;
    }

    if (g_Inventory.isCreativeOpen()) {
        // Creative inventory open: scroll its item grid (handled in inventory.lua)
        g_Inventory.handleCreativeScroll(yoffset);

        try {
            sol::state* lua = ctx->lua;
            if (lua) {
                sol::function scrollLua = (*lua)["on_scroll_input"];
                if (scrollLua.valid()) scrollLua(xoffset, yoffset);
            }
        } catch (...) {}
        return;
    }

    if (g_Hotbar) {
        if (yoffset > 0) g_Hotbar->previousSlot();
        else if (yoffset < 0) g_Hotbar->nextSlot();
    }
}

// Puts OpenGL into a clean state for 2D UI and text (menus, loading screen, chat).
// Lua menu text (ui.draw_text / ui.text_width / ui.text_height) should follow the menus' own
// scale, not the window size. FontRenderer stretches text with the window (relative to its
// 1920x1080 base), so cancel that out here. kUiTextSize = how big scale 1.0 looks: the font
// is baked at 32 px, so 2/3 gives ~21 px text (capitals ~14 px, letters ~10 px wide).
constexpr float kUiTextSize = 2.0f / 3.0f;
constexpr float kFontBaseW = 1920.0f, kFontBaseH = 1080.0f;   // FontRenderer's base resolution

inline glm::vec2 uiTextScale(float scale, const Dimensions2D& fb) {
    const float w = fb.width > 0 ? static_cast<float>(fb.width) : kFontBaseW;
    const float h = fb.height > 0 ? static_cast<float>(fb.height) : kFontBaseH;
    return glm::vec2(scale * kUiTextSize * kFontBaseW / w, scale * kUiTextSize * kFontBaseH / h);
}

inline void resetUIRenderState() {
    rhi::setDepthTest(false);
    rhi::setCull(false);
    uidraw::applyClip();          // ui.push_clip (scissor off when there's no clip)
    rhi::setDepthWrite(true);
    rhi::setBlend(rhi::Blend::Alpha);
    rhi::bindNativeTexture(0, 0);
}

// How far around the spawn the loading screen waits for chunks (generated, meshed and uploaded) before the player
// is let in: the render distance, so the world is whole when you arrive. settings.txt: preload_radius = auto | 2..16
// (auto = the render distance; a smaller number lets you in sooner, with the far chunks still coming in)
inline int loadingRadius() {
    const int view = g_WorldInstance ? g_WorldInstance->renderDistance() : 10;
    int want = view;
    const auto it = g_Settings.find("preload_radius");
    if (it != g_Settings.end() && it->second != "auto") {
        try { want = std::stoi(it->second); } catch (...) { want = view; }
    }
    int radius = std::min(want, view);
    // On a server the game starts once the area around you is ready; the rest streams in while you play (the server has to
    // make and send every chunk of the render distance first: 1089 of them at 16).
    if (g_Client.active()) radius = std::min(radius, kServerLoadRadius);
    return std::clamp(radius, kSpawnReadyRadius, 16);
}

inline void drawLoadingScreen(GLuint uiProgram, GLuint fontProgram, float progress, int width, int height) {
    static rhi::VertexBuffer& quads = *new rhi::VertexBuffer;   // (never freed: it outlives the window's context)
    if (!quads.valid()) quads.setLayout(6, { {0, 2, 0}, {1, 4, 2} });

    // Everything below is laid out in pixels from the top-left; `u` scales it with the window (720 px high = 1)
    const float u = glm::clamp(height / 720.0f, 0.7f, 2.5f);
    const float W = static_cast<float>(width), H = static_cast<float>(height);
    auto box = [&](float x0, float y0, float x1, float y1, glm::vec4 top, glm::vec4 bottom) {
        const float X0 = x0 / W * 2.0f - 1.0f, X1 = x1 / W * 2.0f - 1.0f, Y0 = 1.0f - y0 / H * 2.0f, Y1 = 1.0f - y1 / H * 2.0f;
        const float v[36] = {
            X0, Y0, top.r, top.g, top.b, top.a,     X1, Y0, top.r, top.g, top.b, top.a,     X1, Y1, bottom.r, bottom.g, bottom.b, bottom.a,
            X0, Y0, top.r, top.g, top.b, top.a,     X1, Y1, bottom.r, bottom.g, bottom.b, bottom.a,  X0, Y1, bottom.r, bottom.g, bottom.b, bottom.a
        };
        quads.setData(v, 36, true);
        quads.drawTriangles();
    };
    auto flat = [&](float x0, float y0, float x1, float y1, glm::vec4 c) { box(x0, y0, x1, y1, c, c); };

    rhi::setBlend(rhi::Blend::Alpha);
    rhi::useProgram(uiProgram);
    box(0.0f, 0.0f, W, H, glm::vec4(0.10f, 0.13f, 0.19f, 1.0f), glm::vec4(0.03f, 0.04f, 0.06f, 1.0f));    // the sky behind
    box(0.0f, 0.0f, W, H * 0.2f, glm::vec4(0, 0, 0, 0.5f), glm::vec4(0, 0, 0, 0));                         // soft dark edges top and bottom
    box(0.0f, H * 0.75f, W, H, glm::vec4(0, 0, 0, 0), glm::vec4(0, 0, 0, 0.55f));

    // the bar: a dark card, a groove and a green fill with light on top
    const float barW = glm::clamp(W * 0.5f, 240.0f, 560.0f * u), barH = 14.0f * u;
    const float bx = (W - barW) * 0.5f, by = H * 0.40f;
    const float p = glm::clamp(progress, 0.0f, 1.0f);
    flat(bx - 5 * u, by - 5 * u, bx + barW + 5 * u, by + barH + 5 * u, glm::vec4(0.06f, 0.07f, 0.09f, 0.88f));
    flat(bx - 5 * u, by - 5 * u, bx + barW + 5 * u, by - 5 * u + std::max(1.0f, u), glm::vec4(1, 1, 1, 0.10f));
    flat(bx, by, bx + barW, by + barH, glm::vec4(0.02f, 0.03f, 0.04f, 1.0f));
    if (p > 0.0f) {
        box(bx, by, bx + barW * p, by + barH, glm::vec4(0.45f, 0.82f, 0.36f, 1.0f), glm::vec4(0.26f, 0.60f, 0.24f, 1.0f));
        flat(bx, by, bx + barW * p, by + std::max(1.0f, u), glm::vec4(1, 1, 1, 0.30f));
    }

    // what went wrong while the mods loaded: a card in the same style as the loading tips, amber on the left
    float cardTop = by + barH + 78.0f * u, cardBottom = cardTop;
    const bool problems = !g_LoadProblems.empty() && g_FontRenderer;
    const Dimensions2D screen{width, height};
    struct Row { std::string source, text; glm::vec3 chip; };
    std::vector<Row> rows;
    const float cardW = glm::clamp(W * 0.78f, 320.0f, 900.0f * u), cardX = (W - cardW) * 0.5f;
    const float rowH = 28.0f * u, headH = 34.0f * u;
    if (problems) {
        const size_t first = g_LoadProblems.size() > 4 ? g_LoadProblems.size() - 4 : 0;
        static const glm::vec3 palette[] = { {0.88f, 0.45f, 0.20f}, {0.30f, 0.55f, 0.90f}, {0.62f, 0.42f, 0.85f}, {0.25f, 0.70f, 0.60f}, {0.85f, 0.35f, 0.45f} };
        for (size_t i = first; i < g_LoadProblems.size(); ++i) {
            Row r;
            std::string line = g_LoadProblems[i];
            const size_t nl = line.find('\n');
            if (nl != std::string::npos) line = line.substr(0, nl);
            const size_t colon = line.find(": ");
            if (colon != std::string::npos && colon < 28) { r.source = line.substr(0, colon); r.text = line.substr(colon + 2); }
            else { r.source = "mods"; r.text = line; }
            size_t h = 0; for (char c : r.source.substr(0, r.source.find(' '))) h = h * 31 + static_cast<unsigned char>(c);
            r.chip = palette[h % 5];
            rows.push_back(std::move(r));
        }
        cardBottom = cardTop + headH + rowH * rows.size() + 12.0f * u;
        flat(cardX, cardTop, cardX + cardW, cardBottom, glm::vec4(0.06f, 0.07f, 0.09f, 0.86f));
        flat(cardX, cardTop, cardX + cardW, cardTop + std::max(1.0f, u), glm::vec4(1, 1, 1, 0.12f));
        flat(cardX, cardTop, cardX + 4 * u, cardBottom, glm::vec4(0.98f, 0.72f, 0.22f, 0.95f));
        flat(cardX + 4 * u, cardTop + headH - u, cardX + cardW, cardTop + headH, glm::vec4(1, 1, 1, 0.07f));
        // a warning badge in the header
        flat(cardX + 16 * u, cardTop + 9 * u, cardX + 34 * u, cardTop + 27 * u, glm::vec4(0.98f, 0.72f, 0.22f, 1.0f));
        float ry = cardTop + headH;
        for (size_t i = 0; i < rows.size(); ++i, ry += rowH) {
            if (i % 2 == 0) flat(cardX + 4 * u, ry, cardX + cardW, ry + rowH, glm::vec4(1, 1, 1, 0.035f));
            const float cw = g_FontRenderer->textWidth(rows[i].source, 0.5f * u, screen) + 16.0f * u;
            flat(cardX + 16 * u, ry + 5 * u, cardX + 16 * u + cw, ry + rowH - 5 * u, glm::vec4(rows[i].chip, 0.95f));
        }
    }

    if (g_FontRenderer) {
        rhi::useProgram(fontProgram);
        auto center = [&](const std::string& t, float y, float scale, glm::vec4 c) {
            g_FontRenderer->renderText(fontProgram, t, (W - g_FontRenderer->textWidth(t, scale, screen)) * 0.5f, y, scale, scale, c, screen);
        };
        center("Loading world...", H * 0.40f - 56.0f * u, 1.3f * u, glm::vec4(1.0f));
        if (!g_LoadingStatus.empty())
            center(g_LoadingStatus, H * 0.40f - 22.0f * u, 0.7f * u, glm::vec4(0.98f, 0.82f, 0.36f, 1.0f));
        center(std::to_string(static_cast<int>(p * 100.0f)) + "%", by + barH + 34.0f * u, 0.8f * u, glm::vec4(0.78f, 0.82f, 0.88f, 1.0f));

        if (problems) {
            const glm::vec4 amber(0.98f, 0.82f, 0.36f, 1.0f);
            g_FontRenderer->renderText(fontProgram, "!", cardX + 22.0f * u, cardTop + 24.0f * u, 0.7f * u, 0.7f * u, glm::vec4(0.1f, 0.08f, 0.02f, 1.0f), screen);
            const std::string head = std::to_string(g_LoadProblemCount) + (g_LoadProblemCount == 1 ? " problem" : " problems") +
                                     " while loading the mods - the game carries on without what failed";
            g_FontRenderer->renderText(fontProgram, head, cardX + 46.0f * u, cardTop + 24.0f * u, 0.62f * u, 0.62f * u, amber, screen);
            float ry = cardTop + headH;
            for (const Row& r : rows) {
                const float base = ry + rowH - 9.0f * u;
                g_FontRenderer->renderText(fontProgram, r.source, cardX + 24.0f * u, base, 0.5f * u, 0.5f * u, glm::vec4(1.0f), screen);
                const float tx = cardX + 16.0f * u + g_FontRenderer->textWidth(r.source, 0.5f * u, screen) + 16.0f * u + 12.0f * u;
                std::string t = r.text;
                const float maxW = cardX + cardW - 14.0f * u - tx;
                while (t.size() > 8 && g_FontRenderer->textWidth(t, 0.5f * u, screen) > maxW) t = t.substr(0, t.size() * 9 / 10 - 3) + "...";
                g_FontRenderer->renderText(fontProgram, t, tx, base, 0.5f * u, 0.5f * u, glm::vec4(0.88f, 0.90f, 0.94f, 1.0f), screen);
                ry += rowH;
            }
            if (g_LoadProblemCount > static_cast<int>(rows.size())) {
                const std::string more = "+ " + std::to_string(g_LoadProblemCount - static_cast<int>(rows.size())) + " more - everything is in the log";
                g_FontRenderer->renderText(fontProgram, more, cardX + cardW - g_FontRenderer->textWidth(more, 0.45f * u, screen) - 14.0f * u,
                                           cardTop + 23.0f * u + 0.0f, 0.45f * u, 0.45f * u, glm::vec4(0.7f, 0.74f, 0.8f, 1.0f), screen);
            }
        }
        if (g_SpawnChunkWaiting) {
            const glm::vec4 warn(1.0f, 0.8f, 0.4f, 1.0f);
            center("The ground where you are can't be loaded yet - still trying.", H * 0.90f - 14.0f * u, 0.7f * u, warn);
            center("Press Esc to go back to the menu.", H * 0.90f + 14.0f * u, 0.7f * u, warn);
        }
    }
}

// Between two sessions (see main): everything the old mods set up is forgotten, so the next
// session starts as if the game had just been started - with the next world's mods.
inline void resetForReload() {
    std::cout << "[Mods] Reloading for '" << g_Reload.world << "' (game " << g_Reload.game << ")" << std::endl;
    std::cout << "[ReloadDiag] resetForReload gen=" << g_SessionGeneration << " world='" << g_ActiveWorldName << "'" << std::endl; std::cout.flush();
    g_PlayerPhysics = PlayerPhysicsParams{};   // the next world starts with the engine's own movement numbers until its Lua sets them
    ++g_SessionGeneration;
    g_Spotlights.clear();                // (mods' spotlights go with the mods)
    g_BloomStrength = 0.6f;              // (and a game's bloom tuning)
    g_BloomParams = BloomParams{};
    g_SunShaftStrength = 0.8f;
    g_SunShaftParams = SunShaftParams{};   // (a game's sun-shaft look)
    g_BloomThreshold = 0.75f;
    g_Voxels.clear();
    VoxelVolume::invalidateOpacity();

    // Blocks, fluids and what's worked out from them
    resetBlockDefinitions();   // the registry, and ids start from 1 again
    FluidRegistry::get().reset();
    light::invalidateBlockLights();
    CaveGenerator::reset();
    worldheight::reset();
    terrain::reset();

    std::cout << "[ReloadDiag] resetForReload cleared block/fluid/light/cave" << std::endl; std::cout.flush();
    // Textures: the block texture array and every picture loaded by name
    for (int i = 1; i < kBlockPages; ++i) if (g_BlockPage[i]) rhi::deleteNativeTextureArray(g_BlockPage[i]);
    g_BlockPage[0] = 0;
    rhi::deleteNativeTextureArray(g_TextureArrayID);
    layerAnimations().clear(); layerFluids().clear(); layerWaves().clear();          // (the layers are given out again)
    layerAnimationsChanged() = true;
    g_NextTextureLayer = 0;
    g_LayerSources.clear();
    g_ConnectedBase.clear();
    g_LayerVariants.clear();
    g_BlockModelCache = BlockModelCacheT{};   // (before the pictures go: the models hold them)
    for (const auto& [tex, src] : g_StandardTextureSources) { unsigned int t = tex; rhi::deleteNativeTexture(t); }
    g_StandardTextureSources.clear();
    g_TextureIndex.clear();
    g_TextureIndexRoots.clear();
    rhi::deleteNativeTexture(g_CrackTexture);
    g_CrackStages = 10;

    // Which mods ran, and what they set
    g_ModFolders.clear();
    g_ModFileStatus.clear();
    g_LoadProblems.clear(); g_LoadProblemCount = 0;
    g_ModEnabledAtStartup.clear();
    g_CurrentModPath.clear();
    g_BlockMod.clear();
    g_ItemUseHandlers.clear();
    g_ItemReleaseHandlers.clear();
    attackcharge::speeds.clear();
    g_LocalPhysics = PhysicsMul{};
    g_ItemHoldSeconds = 0.0f;
    g_SharedValues.clear();
    g_SharedChanged.clear();
    g_ModToOwnGame.clear();
    g_ModToOwnServer.clear();
    g_ModStorage.clear();
    publishWorldGenStorage();
    publishWorldGenDir("");
    g_ModStorageDirty = false;
    g_ModelInstances.clear();
    g_CustomModelBlocks.clear();
    g_NextModelInstance = 1;
    structure::clearMoveCallbacks();     // (the old mods' on_done callbacks)
    g_Outlines.clear();
    g_MovingVisuals.clear();
    g_Ghosts.clear();
    g_EntityVisuals.clear();

    // Settings mods change, back to the engine's own
    g_FootstepDistance = 1.3f;
    g_FlyAllowed = true;
    dims::Registry::get().clear();   // the next mods register their dimensions again
    g_MoveKeyMask = 0xFF;   // every movement control back (a disabled mod may have frozen some: set_player_controls)
    g_PlaceRepeatSeconds = 0.2f;
    g_EntityReach = 4.5f;
    g_BlockReach = 6.0f;
    g_LuaInventoryOpen = false;
    g_FirstPerson = FirstPersonView{};
    g_LightSettings = LightSettings{};
    g_Aurora = AuroraState{};            // (mods set it again)
    g_SkyLook = SkyLook{};
    g_SkyLayers.clear();   // (each layer's picture frees itself)
    g_HeldLight = HeldLight{};
    g_Fog = FogSettings{};
    g_FogVeil = FogVeil{};
    g_Underwater = UnderwaterSettings{};
    g_UnderwaterBlend = 0.0f;
    g_Inventory = InventorySystem{};
    g_ThirdPerson = false;
    g_ThirdPersonFront = false;
    g_HudHidden = false;
    g_HandHidden = false;
    g_OffhandViewHidden = false;
    g_MainHandViewHidden = false;
    g_ThirdPersonCrosshair = true;
    g_AutoJumpDefault = -1;
    g_ItemPictureSwap.clear();
    g_ShowBlockNames = true;
    g_Paused = false;
    g_SettingsInGame = false;

    // The next session: this game, with this world's mods, opening it (main does that)
    g_ActiveGameFolder = g_Reload.game;
    g_SessionWorld = g_Reload.world;
    g_CurrentGameState = GameState::LOADING;
    g_LoadingProgress = 0.0f;
    g_LoadingTravel = false;
}

// Builds the server's blocks from the definitions it sent (no scripts of the server run). The mods' folders are
// searched for pictures and sounds, and each block is made as if its mod had registered it.
inline void applyServerDefs(sol::state& lua) {
    if (!g_ServerMods.active || !g_ServerMods.thin) return;
    std::string blob;
    const fs::path file = g_ServerMods.gameRoot.parent_path() / "_defs" / "defs.txt";
    if (!modsync::readFile(file, blob, modsync::kMaxFileBytes) || blob.size() < 8 || blob.compare(0, 4, "BSD1") != 0) {
        std::cerr << "[Server definitions] missing or not valid: " << file.string() << std::endl;
        return;
    }
    std::error_code ec;
    for (const fs::path& root : { g_ServerMods.gameRoot, g_ServerMods.globalRoot }) {
        for (const auto& e : fs::directory_iterator(root, ec)) {
            if (!e.is_directory(ec)) continue;
            const std::string dir = e.path().string();
            if (std::find(g_ModFolders.begin(), g_ModFolders.end(), dir) == g_ModFolders.end()) g_ModFolders.push_back(dir);
        }
    }
    size_t p = 4;
    uint32_t count = 0;
    if (!luacodec::getU32(blob, p, count)) return;
    auto readStr = [&](std::string& out) {
        uint32_t n = 0;
        if (!luacodec::getU32(blob, p, n) || p + n > blob.size()) return false;
        out = blob.substr(p, n);
        p += n;
        return true;
    };
    uint32_t made = 0;
    for (uint32_t i = 0; i < count; ++i) {
        std::string modId, name, payload;
        if (!readStr(modId) || !readStr(name) || !readStr(payload)) break;
        if (!modsync::validModId(modId)) continue;
        fs::path modDir = g_ServerMods.gameRoot / modId;
        if (!fs::is_directory(modDir, ec)) modDir = g_ServerMods.globalRoot / modId;
        g_CurrentModPath = modDir.string();
        lua["g_CurrentModPath"] = g_CurrentModPath;
        size_t q = 0;
        bool ok = true;
        sol::object r = luacodec::decode(lua, payload, q, ok), g = luacodec::decode(lua, payload, q, ok), b = luacodec::decode(lua, payload, q, ok);
        sol::object tex = luacodec::decode(lua, payload, q, ok), overlay = luacodec::decode(lua, payload, q, ok), props = luacodec::decode(lua, payload, q, ok);
        if (!ok || !r.is<double>() || !g.is<double>() || !b.is<double>()) continue;
        sol::optional<sol::table> propsTable;
        if (props.is<sol::table>()) propsTable = props.as<sol::table>();
        registerBlockFromLua(name, static_cast<float>(r.as<double>()), static_cast<float>(g.as<double>()),
                             static_cast<float>(b.as<double>()), tex, overlay, propsTable);
        ++made;
    }
    std::cout << "[Server definitions] " << made << " of " << count << " blocks built from the server's definitions (none of its scripts run)" << std::endl;
}

// ---------------------------------------------------------------------------
// Server-provided mods (ModSync.h): a server that sends its mods offers the list before it lets us
// in. What is already on this PC (same file, same hash) is copied into a mirror; what isn't is
// downloaded - after the player says yes - and checked against its hash; then the game reloads
// running the mirror and tells the server it is ready. Leaving the server brings the player's own
// mods back.
// ---------------------------------------------------------------------------
inline std::vector<fs::path> localModRoots(const std::string& source) {
    const std::string& sg = g_Client.modGame();     // (a copy of the server's game on this PC, if there is one)
    std::vector<std::string> rels = source == "game"
        ? std::vector<std::string>{ "games/" + sg + "/mods", "../../games/" + sg + "/mods" }
        : source == "gamefiles"
        ? std::vector<std::string>{ "games/" + sg, "../../games/" + sg }
        : source == "clientmods"
        ? std::vector<std::string>{ "clientmods", "../clientmods", "../../clientmods" }
        : std::vector<std::string>{ "mods", "../mods", "../../mods" };
    std::vector<fs::path> out;
    std::error_code ec;
    for (const auto& r : rels) if (fs::is_directory(r, ec)) out.emplace_back(r);
    return out;
}

// The mirror's folder for a kind of file: the game's mods, the player's mods/ ones, the game's own files
inline bool memOnlyFor(const modsync::Mod& mod) { return g_Client.modMemOnly() && mod.source != "clientmods"; }
inline const fs::path& mirrorFor(const std::string& source) {
    return source == "game" ? g_ModPlan.mirrorGame : source == "gamefiles" ? g_ModPlan.mirrorGameFiles : source == "clientmods" ? g_ModPlan.mirrorClientMods : source == "defs" ? g_ModPlan.mirrorGameFiles : g_ModPlan.mirrorGlobal;
}
inline fs::path gamesFolder() {
    std::error_code ec;
    for (const char* r : { "games", "../../games" }) if (fs::is_directory(r, ec)) return fs::absolute(r, ec);
    return fs::absolute("games", ec);
}

inline fs::path serverModsMirror(const std::string& address) {
    std::error_code ec;
    return fs::absolute(settingsFile().parent_path() / "cache" / "servermods" / modsync::cacheName(address), ec);
}

inline void analyseServerMods() {
    const modsync::Manifest& m = g_Client.modOffer();
    g_ModPlan = ModPlan{};
    if (g_Client.modMemOnly()) bsvfs::clearMemory();      // (a protected game: nothing of it is kept on this PC)
    g_ModPlan.analysed = true;
    g_ModPlan.digestHex = modsync::toHex(m.digest());
    const fs::path base = serverModsMirror(g_Client.address());
    g_ModPlan.mirrorGlobal = base / "mods";
    // The server's game lives in games/_servers/<server>/ like any game (so everything that looks for
    // a game's textures, models, sounds and lualib finds it), but only for that server
    g_ModPlan.gameId = "_servers/" + modsync::cacheName(g_Client.address());
    g_ModPlan.gameTitle = g_Client.modGameTitle();
    g_ModPlan.mirrorGameFiles = gamesFolder() / "_servers" / modsync::cacheName(g_Client.address());
    g_ModPlan.mirrorGame = g_ModPlan.mirrorGameFiles / "mods";
    std::error_code ec;
    fs::create_directories(g_ModPlan.mirrorGlobal, ec);
    fs::create_directories(g_ModPlan.mirrorGame, ec);
    g_ModPlan.mirrorClientMods = base / "clientmods";
    fs::create_directories(g_ModPlan.mirrorClientMods, ec);
    g_Client.setClientModsMirror(g_ModPlan.mirrorClientMods.string());
    g_Client.setModMirror(g_ModPlan.mirrorGame.string(), g_ModPlan.mirrorGlobal.string(), g_ModPlan.mirrorGameFiles.string());
    for (uint16_t mi = 0; mi < m.mods.size(); ++mi) {
        const modsync::Mod& mod = m.mods[mi];
        const fs::path& mirror = mirrorFor(mod.source);
        bool needsDownload = false;
        for (uint32_t fi = 0; fi < mod.files.size(); ++fi) {
            const modsync::File& f = mod.files[fi];
            if (modsync::fileMatches(f, mirror)) continue;                    // from an earlier visit
            bool found = false;
            for (const auto& local : localModRoots(mod.source)) {
                if (modsync::fileMatches(f, local)) { g_ModPlan.copies.push_back({ mi, fi, local }); found = true; break; }
            }
            if (found) continue;
            g_ModPlan.need.emplace_back(mi, fi);
            g_ModPlan.needBytes += f.size;
            needsDownload = true;
        }
        if (needsDownload && mod.id != modsync::kDefsId) g_ModPlan.names.push_back(mod.id);
    }
    // Nothing new to run (every file is one this PC already has): no question. Otherwise the player
    // decides, unless they said "remember" for exactly this set of mods.
    const auto pinned = g_Settings.find("server_mods_ok." + g_Client.address());
    // (what arrives is data - pictures, sounds, definitions - unless the game runs the server's scripts: then those, or the
    //  server's client mods, are what the player is asked about)
    bool needsCode = false;
    for (const auto& n : g_ModPlan.need) if (!g_Client.modThin() || m.mods[n.first].source == "clientmods") needsCode = true;
    // Automatic (the default): the server's mods run for everyone who joins. Switched off in Settings > Network: ask first.
    const auto autoIt = g_Settings.find("ui_auto_server_mods");
    const bool autoRun = autoIt == g_Settings.end() || autoIt->second != "0";
    g_ModPlan.prompt = needsCode && !autoRun && !(pinned != g_Settings.end() && pinned->second == g_ModPlan.digestHex);
    g_ModPlan.accepted = !g_ModPlan.prompt;
    std::cout << "[Mods] The server runs " << m.mods.size() << " mods: " << g_ModPlan.need.size() << " files to download ("
              << g_ModPlan.needBytes / 1024 << " KB), " << g_ModPlan.copies.size() << " from this PC"
              << (g_ModPlan.prompt ? " - asking the player" : "") << std::endl;
}

inline void applyServerMods() {
    const modsync::Manifest& m = g_Client.modOffer();
    auto fail = [&](const std::string& why) { g_NetError = "Could not set up the server's mods: " + why; g_Client.disconnect(); g_ModPlan.applied = true; };
    for (const auto& c : g_ModPlan.copies) {
        const modsync::Mod& mod = m.mods[c.mod];
        const modsync::File& f = mod.files[c.file];
        std::string bytes;
        if (!modsync::readFile(c.from / fs::path(f.path), bytes) || !(memOnlyFor(mod) ? modsync::storeMemory(mirrorFor(mod.source), f, bytes) : modsync::store(mirrorFor(mod.source), f, bytes))) {
            fail("could not copy " + f.path); return;
        }
    }
    if (!g_Client.modMemOnly()) {
        modsync::pruneMirror(g_ModPlan.mirrorGlobal, m, "global");
        modsync::pruneMirror(g_ModPlan.mirrorGame, m, "game");
        modsync::pruneMirror(g_ModPlan.mirrorGameFiles, m, "gamefiles");
    }
    modsync::pruneMirror(g_ModPlan.mirrorClientMods, m, "clientmods");
    {   // the server's client mods all run (the server chose them; there is no per-player switch for them)
        std::ofstream conf(g_ModPlan.mirrorClientMods / "mods.conf", std::ios::trunc);
        conf << "# The client mods this server gives everyone (written by the game each time you join)\n";
        for (const auto& mod : m.mods) if (mod.source == "clientmods") conf << "load_mod_" << mod.id << " = true\n";
    }
    for (const auto& mod : m.mods) {                                         // the mirror is the server's set, exactly
        if (!modsync::matches(mod, mirrorFor(mod.source))) { fail(mod.id + " is incomplete"); return; }
    }
    if (!g_ServerMods.active) g_ServerMods.prevGame = g_LoadedGameFolder;       // (back to it when we leave)
    g_ServerMods.active = true;
    g_ServerMods.gameId = g_ModPlan.gameId;
    g_ServerMods.clientModsRoot = g_ModPlan.mirrorClientMods;
    g_ServerMods.thin = g_Client.modThin();
    g_ServerMods.globalRoot = g_ModPlan.mirrorGlobal;
    g_ServerMods.gameRoot = g_ModPlan.mirrorGame;
    g_ServerMods.address = g_Client.address();
    g_ServerMods.digest = g_ModPlan.digestHex;
    g_ModPlan.applied = true;
    g_ModsReadyPending = true;
    g_Reload = ReloadRequest{ true, "", g_ModPlan.gameId };                  // the next session runs the server's game and mods
}

inline void serverModsStep() {
    using Phase = GameClient::ModPhase;
    const Phase ph = g_Client.modPhase();
    // Left the server (or it never let us in): the player's own mods come back
    if (g_ServerMods.active && g_Client.state() == GameClient::State::Idle && ph == Phase::None && !g_Reload.pending) {
        const std::string backTo = g_ServerMods.prevGame.empty() ? g_LoadedGameFolder : g_ServerMods.prevGame;
        bsvfs::clearMemory();
        g_ServerMods = ServerMods{};
        g_ModPlan = ModPlan{};
        g_ModsReadyPending = false;
        g_ModsRestoring = true;
        g_Reload = ReloadRequest{ true, "", backTo };
        return;
    }
    if (ph == Phase::None && g_Client.state() == GameClient::State::Idle && !g_ServerMods.active) g_ModPlan = ModPlan{};
    if (ph == Phase::Offered && !g_ModPlan.analysed) analyseServerMods();
    if (ph == Phase::Offered && g_ModPlan.analysed && g_ModPlan.accepted) g_Client.requestMods(g_ModPlan.need);
    if (ph == Phase::Downloaded && !g_ModPlan.applied && !g_Reload.pending) applyServerMods();
}


// What the engine.* Lua API needs from main(): the Lua state, the window and the two UI shaders it draws with.
struct EngineLuaCtx {
    sol::state& lua;
    GLFWwindow* window;
    GLuint texturedUIProgram;
    GLuint fontProgram;
    sol::table engineTable;      // filled in by registerEngineLua (main() adds the world-dependent functions to it)
};
// EngineLua.cpp: defines the ui.*, sky.*, chat.*, sound.*, engine.* ... tables mods call.
void registerEngineLua(EngineLuaCtx& c);
