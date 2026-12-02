#pragma once
// ModApi - how the engine offers Lua APIs without anyone editing main.cpp.
//
//   A feature is one file in api/modules/ (*.cpp). It registers itself:
//
//       #include "ModApi.h"
//       MODAPI_MODULE(my_feature, [](sol::table& engine, modapi::Host& host) {
//           engine["my_function"] = [&host](int x) { ... host.world() ... };
//       });
//
//   CMake picks up every api/modules/*.cpp by itself: no other file changes. engine.api_modules() lists what every
//   module added, engine.has_api("name") asks for one function.
//
//   Besides installing functions, modules can listen: addFrameHook(fn) runs every frame, and the engine calls these
//   Lua hooks for every game mod that defines them (see ModApi.cpp):
//       on_key(key, action, mods)               while playing (mouse captured)
//       on_mouse_button(button, action, mods)   the same
//       can_dig_block(x, y, z, block, item)     -> false stops the block being dug (by a player, or engine.dig_block)
//
// The only way into the engine's insides is Host: main.cpp fills it once.

#include <sol/sol.hpp>
#include <glm/glm.hpp>
#include <deque>
#include <functional>
#include <string>
#include <vector>

struct GLFWwindow;
class World;
class Player;
class Hotbar;

namespace modapi {

struct Host {
    sol::state* lua = nullptr;
    GLFWwindow* window = nullptr;
    std::function<World*()> world;       // the world the player is in (nullptr in menus)
    std::function<Player*()> player;     // this game's player
    std::function<Hotbar*()> hotbar;
    // Controls of mods in Settings > Controls ("Other")
    std::function<bool(const std::string& id, const std::string& label, int defaultKey)> registerKeybind;
    std::function<bool(const std::string& id)> isKeybindDown;
};
Host& host();

using Installer = std::function<void(sol::table& engine, Host& host)>;
struct Registrar { Registrar(const char* name, Installer install); };

#define MODAPI_MODULE(ident, ...) static ::modapi::Registrar modapi_registrar_##ident(#ident, __VA_ARGS__)

// Called once by the engine after its own functions exist
void installAll(sol::table& engine);

struct ModuleInfo { std::string name; std::vector<std::string> functions; };
const std::vector<ModuleInfo>& modules();

// ---- frame / events (called by the engine) ----
void addFrameHook(std::function<void(float dt)> fn);
void frame(float dt);
void onKey(int key, int action, int mods, bool playing);
void onMouseButton(int button, int action, int mods, bool playing);
bool allowDig(int x, int y, int z, const std::string& block, const std::string& item);

// engine.dig_block(): blocks waiting to be dug; the engine's main loop digs them the way the player's own digging works
std::vector<glm::ivec3>& digQueue();

}   // namespace modapi
