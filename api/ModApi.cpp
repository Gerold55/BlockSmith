#include "ModApi.h"
#include <algorithm>
#include <iostream>
#include <set>

namespace modapi {

Host& host() { static Host h; return h; }

namespace {
struct Pending { std::string name; Installer fn; };
std::vector<Pending>& pendingModules() { static std::vector<Pending> v; return v; }
std::vector<ModuleInfo>& installed() { static std::vector<ModuleInfo> v; return v; }
std::vector<std::function<void(float)>>& frameHooks() { static std::vector<std::function<void(float)>> v; return v; }

// Calls the global Lua function `name` if a mod defined it. onResult gets its first result. Returns false if there is none.
template <typename Fn, typename... Args>
bool callHook(const char* name, Fn&& onResult, Args&&... args) {
    sol::state* lua = host().lua;
    if (!lua) return false;
    sol::object o = (*lua)[name];
    if (o.get_type() != sol::type::function) return false;
    sol::protected_function f = o.as<sol::protected_function>();
    sol::protected_function_result r = f(std::forward<Args>(args)...);
    if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] " << name << ": " << err.what() << std::endl; return true; }
    onResult(r);
    return true;
}
}   // namespace

Registrar::Registrar(const char* name, Installer install) { pendingModules().push_back({ name, std::move(install) }); }

void installAll(sol::table& engine) {
    auto& list = pendingModules();
    std::sort(list.begin(), list.end(), [](const Pending& a, const Pending& b) { return a.name < b.name; });
    installed().clear();
    for (auto& m : list) {
        std::set<std::string> before;
        for (auto& kv : engine) if (kv.first.is<std::string>()) before.insert(kv.first.as<std::string>());
        try { m.fn(engine, host()); }
        catch (const std::exception& e) { std::cerr << "[ModApi] module " << m.name << " failed: " << e.what() << std::endl; }
        ModuleInfo info; info.name = m.name;
        for (auto& kv : engine)
            if (kv.first.is<std::string>() && !before.count(kv.first.as<std::string>())) info.functions.push_back(kv.first.as<std::string>());
        std::sort(info.functions.begin(), info.functions.end());
        installed().push_back(std::move(info));
    }
}
const std::vector<ModuleInfo>& modules() { return installed(); }

void addFrameHook(std::function<void(float)> fn) { frameHooks().push_back(std::move(fn)); }
void frame(float dt) { for (auto& f : frameHooks()) f(dt); }

void onKey(int key, int action, int mods, bool playing) {
    if (!playing) return;
    callHook("on_key", [](sol::protected_function_result&) {}, key, action, mods);
}
void onMouseButton(int button, int action, int mods, bool playing) {
    if (!playing) return;
    callHook("on_mouse_button", [](sol::protected_function_result&) {}, button, action, mods);
}
bool allowDig(int x, int y, int z, const std::string& block, const std::string& item) {
    bool allow = true;
    callHook("can_dig_block", [&](sol::protected_function_result& r) {
        if (r.get_type() == sol::type::boolean && !r.get<bool>()) allow = false;
    }, x, y, z, block, item);
    return allow;
}

std::vector<glm::ivec3>& digQueue() { static std::vector<glm::ivec3> q; return q; }

}   // namespace modapi
