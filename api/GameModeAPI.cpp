// GameModeAPI.cpp

#include "GameModeAPI.h"

static GameMode g_Mode = GameMode::Creative;

namespace gamemode {

GameMode get() {
    return g_Mode;
}

void set(GameMode mode) {
    g_Mode = mode;
}

bool isCreative() {
    return g_Mode == GameMode::Creative;
}

bool isSurvival() {
    return g_Mode == GameMode::Survival;
}

bool canFly() {
    return g_Mode == GameMode::Creative ||
           g_Mode == GameMode::Spectator;
}

bool instantBreak() {
    return g_Mode == GameMode::Creative;
}

bool consumeItems() {
    return g_Mode != GameMode::Creative;
}

}