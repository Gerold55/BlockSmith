// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55
// Part of the BlockSmith engine

#pragma once

#include <glm/glm.hpp>

struct FogSettings {
    bool enabled = true;
    bool exponential = false;

    // Linear fog distances in blocks
    float start = 30.0f;
    float end = 60.0f;

    // Exponential fog density
    float density = 0.012f;

    // Relative fog distances
    // Negative values disable relative fog.
    float relStart = -1.0f;
    float relEnd = -1.0f;

    // Weather influence
    float rainScale = 0.5f;

    // Fog colors
    glm::vec3 dayColor =
        glm::vec3(0.55f, 0.78f, 0.92f);

    glm::vec3 sunsetColor =
        glm::vec3(0.82f, 0.48f, 0.30f);

    glm::vec3 nightColor =
        glm::vec3(0.04f, 0.06f, 0.12f);
};

// Effective fog distances used by the renderer.
struct FogRange {
    float start = 30.0f;
    float end = 60.0f;
};

// Calculate fog color based on sun position.
glm::vec3 fogColorForSun(
    const FogSettings& fog,
    float sunDirY
);

// Apply rain to fog distance.
float effectiveFogEnd(
    const FogSettings& fog,
    float rainIntensity
);

// Calculate where fog begins.
float effectiveFogStart(
    const FogSettings& fog,
    float fogEnd
);

// Resolve relative distances and weather together.
// renderDistanceBlocks must be the actual render
// distance expressed in world blocks.
FogRange resolveFogRange(
    const FogSettings& fog,
    float renderDistanceBlocks,
    float rainIntensity
);