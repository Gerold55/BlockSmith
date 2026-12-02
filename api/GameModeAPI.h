#pragma once

#include <string>

enum class GameMode {
    Survival,
    Creative,
    Spectator
};

namespace gamemode {

GameMode get();
void set(GameMode mode);

bool isCreative();
bool isSurvival();
bool canFly();
bool instantBreak();
bool consumeItems();

inline GameMode parse(const std::string& s, GameMode fallback = GameMode::Survival) {
    if (s == "creative")  return GameMode::Creative;
    if (s == "survival")  return GameMode::Survival;
    if (s == "spectator") return GameMode::Spectator;
    return fallback;
}

inline const char* toString(GameMode mode) {
    switch (mode) {
        case GameMode::Creative:  return "creative";
        case GameMode::Spectator: return "spectator";
        case GameMode::Survival:
        default:                  return "survival";
    }
}

} // namespace gamemode