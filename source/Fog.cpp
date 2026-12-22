// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55
// Part of the BlockSmith engine

#include "Fog.h"

#include <algorithm>
#include <cmath>

namespace {

float finiteOr(float value, float fallback)
{
    return std::isfinite(value) ? value : fallback;
}

}

// --------------------------------------------------
// Fog color
// --------------------------------------------------

glm::vec3 fogColorForSun(
    const FogSettings& f,
    float sunDirY
) {
    sunDirY = finiteOr(sunDirY, 1.0f);

    glm::vec3 color = glm::mix(
        f.sunsetColor,
        f.dayColor,
        glm::clamp(
            sunDirY + 0.2f,
            0.0f,
            1.0f
        )
    );

    if (sunDirY < 0.0f) {
        color = glm::mix(
            f.sunsetColor,
            f.nightColor,
            glm::clamp(
                -sunDirY * 2.0f,
                0.0f,
                1.0f
            )
        );
    }

    return color;
}

// --------------------------------------------------
// Rain-adjusted fog distance
// --------------------------------------------------

float effectiveFogEnd(
    const FogSettings& f,
    float rainIntensity
) {
    const float rain = glm::clamp(
        finiteOr(rainIntensity, 0.0f),
        0.0f,
        1.0f
    );

    const float rainScale = glm::clamp(
        finiteOr(f.rainScale, 0.0f),
        0.0f,
        1.0f
    );

    const float baseEnd = std::max(
        1.0f,
        finiteOr(f.end, 60.0f)
    );

    return std::max(
        1.0f,
        baseEnd * (1.0f - rainScale * rain)
    );
}

// --------------------------------------------------
// Fog start distance
// --------------------------------------------------

float effectiveFogStart(
    const FogSettings& f,
    float fogEnd
) {
    const float end = std::max(
        1.0f,
        finiteOr(fogEnd, 60.0f)
    );

    const float start = std::max(
        0.0f,
        finiteOr(f.start, 30.0f)
    );

    return std::max(
        0.0f,
        std::min(start, end - 1.0f)
    );
}

// --------------------------------------------------
// Resolve fog distances
// --------------------------------------------------

FogRange resolveFogRange(
    const FogSettings& f,
    float renderDistanceBlocks,
    float rainIntensity
) {
    FogRange result;

    float start = std::max(
        0.0f,
        finiteOr(f.start, 30.0f)
    );

    float end = std::max(
        1.0f,
        finiteOr(f.end, 60.0f)
    );

    const float distance = finiteOr(
        renderDistanceBlocks,
        0.0f
    );

    // Only use relative fog when the actual
    // render distance is valid.
    if (distance > 0.0f) {

        if (std::isfinite(f.relStart) &&
            f.relStart >= 0.0f) {

            start = distance * f.relStart;
        }

        if (std::isfinite(f.relEnd) &&
            f.relEnd >= 0.0f) {

            end = distance * f.relEnd;
        }
    }

    // Weather adjustments
    const float rain = glm::clamp(
        finiteOr(rainIntensity, 0.0f),
        0.0f,
        1.0f
    );

    const float rainScale = glm::clamp(
        finiteOr(f.rainScale, 0.0f),
        0.0f,
        1.0f
    );

    end *= 1.0f - rainScale * rain;

    // Prevent invalid fog ranges.
    end = std::max(1.0f, end);

    start = glm::clamp(
        start,
        0.0f,
        end - 1.0f
    );

    result.start = start;
    result.end = end;

    return result;
}