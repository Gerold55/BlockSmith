// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Moving textures on model blocks: a block with a "model" can be drawn with a list of models in turn (the frames), switching by the clock.
// The conveyor belt is the case: eight or sixteen models that differ only in how far the tread texture is shifted.
//
//   engine.set_block_frames("mod:belt", { "belt_f0", "belt_f1", ... }, frames_per_second)   names from engine.register_model
//   engine.clear_block_frames("mod:belt")      engine.clear_all_block_frames()
//   engine.get_block_frames("mod:belt") -> fps, count | nil
//
// It is the client's picture only (nothing is sent or saved), so a mod calls it when it loads, in every game. No shader is touched (the Vulkan
// renderer's shaders are precompiled); the frames are ordinary models, so facing / rotation work as they always did. The frame is a function of the
// clock: every belt shows the same frame, and a belt drawn twice in a frame (reflections) agrees with itself.

#include <sol/sol.hpp>
#include <chrono>
#include <cmath>
#include <string>
#include <unordered_map>
#include <vector>

namespace blockframes {

struct Frames { std::vector<std::string> models; double fps = 0.0; };

inline std::unordered_map<std::string, Frames>& all() { static std::unordered_map<std::string, Frames> m; return m; }
inline bool active() { return !all().empty(); }
inline double now() {
    static const auto start = std::chrono::steady_clock::now();
    return std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
}
// the model name to draw block `name` with right now (nullptr: the block's own)
inline const std::string* current(const std::string& name) {
    const auto it = all().find(name);
    if (it == all().end() || it->second.models.empty()) return nullptr;
    const Frames& f = it->second;
    const long long n = static_cast<long long>(f.models.size());
    long long i = static_cast<long long>(std::floor(now() * f.fps)) % n;
    if (i < 0) i += n;
    return &f.models[static_cast<size_t>(i)];
}

inline void install(sol::table& engineTable) {
    engineTable["set_block_frames"] = [](const std::string& block, sol::table list, double fps) {
        if (!std::isfinite(fps)) throw sol::error("engine.set_block_frames: fps is not a finite number");
        Frames f; f.fps = fps;
        for (size_t i = 1; i <= list.size() && i <= 256; ++i) {
            sol::optional<std::string> s = list[i];
            if (!s || s->empty()) throw sol::error("engine.set_block_frames: frame " + std::to_string(i) + " is not a model name");
            f.models.push_back(*s);
        }
        if (f.models.empty() || fps == 0.0) { all().erase(block); return; }
        all()[block] = std::move(f);
    };
    engineTable["clear_block_frames"] = [](const std::string& block) { all().erase(block); };
    engineTable["clear_all_block_frames"] = []() { all().clear(); };
    engineTable["get_block_frames"] = [](const std::string& block, sol::this_state ts) {
        sol::state_view lv(ts);
        const auto it = all().find(block);
        if (it == all().end()) return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil));
        return std::make_tuple(sol::make_object(lv, it->second.fps), sol::make_object(lv, static_cast<int>(it->second.models.size())));
    };
}

}  // namespace blockframes
