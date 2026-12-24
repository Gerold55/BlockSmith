// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <string>
#include <map>
#include <optional>
#include <vector>

struct CloudSettings {
    glm::vec3 color       = glm::vec3(1.0f);
    glm::vec3 nightColor = glm::vec3(0.25f, 0.28f, 0.35f);
    float     opacity    = 1.0f;    // 1.0 = solid; lower values are not used by the depth-tested path
    float     height     = 150.0f;   // base height in blocks
    float     thickness  = 2.0f;    // layer thickness in blocks
    float     cellSize   = 2.0f;    // width of one cloud cell in blocks
    float     threshold  = 0.56f;    // coverage: higher = fewer clouds
    float     scrollSpeed = 0.6f;    // base drift, blocks per second (Minecraft: 0.03 a tick = 0.6). Set by Lua; weather never changes it
    float     speedScale = 1.0f;     // the weather look's own factor on top (storms a bit faster); this is what fades between looks
    float     fadeStart  = 250.0f;   // distance where fog fade begins
    float     fadeEnd    = 450.0f;   // distance where clouds fully fade to fog
    float     darken     = 0.0f;    // 0..1, multiplies color for storm darkening
    float     clump      = 0.0f;    // 0 = scattered puffs, 1 = bunched into big masses (snow, storms)
    std::string texturePath;            // optional; empty = flat color
};

// A named look the weather can fade to ("cloudy", "storm"...). Only the fields a look gives are changed; the
// rest stay as they are. Looks are DATA registered by Lua (clouds.register_look, see mods/base/clouds.lua); the
// engine has none built in.
struct CloudLook {
    std::optional<glm::vec3> color, nightColor;
    std::optional<float> speedScale, opacity, height, thickness, cellSize, threshold, scrollSpeed, fadeStart, fadeEnd, darken, clump;
    void applyTo(CloudSettings& s) const {
        if (color) s.color = *color;               if (nightColor) s.nightColor = *nightColor;
        if (opacity) s.opacity = *opacity;         if (height) s.height = *height;
        if (thickness) s.thickness = *thickness;   if (cellSize) s.cellSize = *cellSize;
        if (threshold) s.threshold = *threshold;   if (scrollSpeed) s.scrollSpeed = *scrollSpeed;
        if (speedScale) s.speedScale = *speedScale;
        if (fadeStart) s.fadeStart = *fadeStart;   if (fadeEnd) s.fadeEnd = *fadeEnd;
        if (darken) s.darken = *darken;            if (clump) s.clump = *clump;
    }
};

// The SHAPE of the sky: how the cloud pattern is made and drawn. Every number is data set from Lua
// (clouds.set_shape{...}; mods/base/clouds.lua lists them all with the engine's defaults). Looks (CloudLook) change the
// weather; the shape changes what the clouds are made of. A change marks the mesh dirty (rebuilt next frame).
struct CloudShape {
    float seed = 0;                 // changes the pattern (0 = the classic one)
    float tileCells = 128;          // cells per tile edge: the pattern repeats every tile (16..256)
    float largeGroup = 24;          // cells per big blob of the noise (1..128)
    float mediumGroup = 16;
    float smallGroup = 8;
    float stretchX = 2;             // pattern stretched along X: 1 = round blobs, 2+ = long streaks (1..8)
    float scatterLarge = 0.45f;     // scattered puffs: how much the big blobs count ...
    float scatterSmall = 0.55f;     // ... and the small ones
    float bunchLarge = 0.6f;        // bunched masses (look "clump" = 1): big, medium, small
    float bunchMedium = 0.3f;
    float bunchSmall = 0.1f;
    float shadeTop = 1.0f;          // brightness of each face (0..1.5)
    float shadeBottom = 0.65f;
    float shadeEastWest = 0.85f;
    float shadeNorthSouth = 0.75f;
    float windX = 1.0f;             // drift direction (any length: only the direction counts); 0,0 = no drift
    float windZ = 0.0f;
    float textureScale = 16.0f;     // blocks per repeat of a clouds.set_texture picture
    float daySlope = 2.0f;          // how fast the clouds go from night colour to day colour as the sun rises ...
    float dayOffset = 0.5f;         // ... dayAmount = clamp(sunHeight * slope + offset, 0, 1)
    float fancyRadius = 3;          // tiles drawn around you at Settings > Clouds: Fancy (1..6)
    float fastRadius = 1;           // ... and at Fast
};
struct CloudShapeField { const char* name; float CloudShape::*member; float lo, hi; bool rebuild; };
inline const std::vector<CloudShapeField>& cloudShapeFields() {
    static const std::vector<CloudShapeField> f = {
        {"seed", &CloudShape::seed, -100000, 100000, true},
        {"tile_cells", &CloudShape::tileCells, 16, 256, true},
        {"large_group", &CloudShape::largeGroup, 1, 128, true},
        {"medium_group", &CloudShape::mediumGroup, 1, 128, true},
        {"small_group", &CloudShape::smallGroup, 1, 128, true},
        {"stretch_x", &CloudShape::stretchX, 1, 8, true},
        {"scatter_large", &CloudShape::scatterLarge, 0, 2, true},
        {"scatter_small", &CloudShape::scatterSmall, 0, 2, true},
        {"bunch_large", &CloudShape::bunchLarge, 0, 2, true},
        {"bunch_medium", &CloudShape::bunchMedium, 0, 2, true},
        {"bunch_small", &CloudShape::bunchSmall, 0, 2, true},
        {"shade_top", &CloudShape::shadeTop, 0, 1.5f, true},
        {"shade_bottom", &CloudShape::shadeBottom, 0, 1.5f, true},
        {"shade_east_west", &CloudShape::shadeEastWest, 0, 1.5f, true},
        {"shade_north_south", &CloudShape::shadeNorthSouth, 0, 1.5f, true},
        {"wind_x", &CloudShape::windX, -1000, 1000, false},
        {"wind_z", &CloudShape::windZ, -1000, 1000, false},
        {"texture_scale", &CloudShape::textureScale, 1, 512, false},
        {"day_slope", &CloudShape::daySlope, 0, 10, false},
        {"day_offset", &CloudShape::dayOffset, -5, 5, false},
        {"fancy_radius", &CloudShape::fancyRadius, 1, 6, false},
        {"fast_radius", &CloudShape::fastRadius, 1, 6, false},
    };
    return f;
}

class Clouds {
public:
    Clouds() = default;
    ~Clouds();

    void init();   // call after the GL context exists

    // Lua-facing setters. Geometry-affecting values mark the mesh dirty.
    void setSettings(const CloudSettings& s);
    const CloudSettings& settings() const { return m_settings; }
    // Fades to a registered look (the base mod registers clear, cloudy, rain, thunder/storm, snow, blizzard). Changes fade over transitionSeconds:
    // clouds form or dissolve cell by cell. False for an unknown name.
    bool setWeather(const std::string& name, float transitionSeconds);
    // The shape (see CloudShape): Lua clouds.set_shape / get_shape / reset_shape.
    void setShape(const CloudShape& sh, bool rebuild) { m_shape = sh; if (rebuild) m_meshDirty = true; }
    const CloudShape& shape() const { return m_shape; }
    // The looks setWeather knows. Registered by Lua; clearLooks() runs when the mods reload.
    void registerLook(const std::string& name, const CloudLook& look) { m_looks[name] = look; }
    const std::map<std::string, CloudLook>& looks() const { return m_looks; }
    void clearLooks() { m_looks.clear(); }
    // Puts the clouds exactly like this now, ending any weather fade still running (which would write over it)
    void snapTo(const CloudSettings& s) { setSettings(s); m_transition = 1.0f; }

    void update(float dt);   // advances weather interpolation
    void render(const glm::mat4& view, const glm::mat4& proj,
                const glm::vec3& camPos, float timeSeconds,
                float sunDirY, const glm::vec3& fogColor);

private:
    void rebuildMesh();
    bool loadTexture(const std::string& path);

    CloudSettings m_settings;
    std::map<std::string, CloudLook> m_looks;
    CloudSettings m_from;     // weather transition start
    CloudSettings m_to;       // weather transition target
    float m_scrollX = 0.0f, m_scrollZ = 0.0f;   // how far the clouds have drifted (blocks): the speed is added up each frame, so changing it never makes them jump
    float m_transition = 1.0f;
    float m_transitionTime = 0.0f;
    float m_transitionDuration = 0.0f;
    bool  m_meshDirty = true;

    CloudShape m_shape;
    rhi::Program m_program;
    rhi::VertexBuffer m_mesh;
    rhi::Texture2D m_texture;
    bool m_ready = false;
};
