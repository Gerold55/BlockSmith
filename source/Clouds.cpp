// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Clouds.h"
#include "GraphicsOptions.h"
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <stb_image.h>
#include "VfsStb.h"   // (stbi_load reads from the game pack too)
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <vector>

namespace {

int tileOf(const CloudShape& sh) { return std::clamp(static_cast<int>(std::lround(sh.tileCells)), 16, 256); }
int wrapCell(int v, int tile) { return ((v % tile) + tile) % tile; }
int groupOf(float g) { return std::max(1, static_cast<int>(std::lround(g))); }

float hash01(int x, int z, int salt) {
    uint32_t h = static_cast<uint32_t>(x) * 374761393u
               ^ static_cast<uint32_t>(z) * 668265263u
               ^ static_cast<uint32_t>(salt) * 1274126177u;
    h = (h ^ (h >> 13)) * 1103515245u;
    h ^= h >> 16;
    return (h & 0xFFFFu) / 65535.0f;
}

float blockNoise(int x, int z, int cellsPerGroup, int salt) {
    return hash01(x / cellsPerGroup, z / cellsPerGroup, salt);
}

// How "cloudy" a cell is (0..1); it's filled when this is above the threshold, so as the
// threshold moves, cells appear or vanish one by one in a fixed random order (clouds forming
// and dissolving). `clump` weights the big blobs: 1 = clouds bunch into large masses.
// Every number comes from the CloudShape (Lua: clouds.set_shape); the defaults are the classic pattern.
float cellValue(int x, int z, float clump, const CloudShape& sh) {
    const int tile = tileOf(sh);
    x = wrapCell(x, tile);
    z = wrapCell(z, tile);
    const int seedSalt = static_cast<int>(std::lround(sh.seed)) * 101;
    // Classic Minecraft anisotropic scaling: stretch the noise horizontally along X
    // using block noise for sharp, crisp voxel edges instead of smooth interpolation.
    const float large = blockNoise(x * std::max(1, static_cast<int>(std::lround(sh.stretchX))), z, groupOf(sh.largeGroup), 1 + seedSalt);
    const float medium = blockNoise(x, z, groupOf(sh.mediumGroup), 3 + seedSalt);
    const float small = blockNoise(x, z, groupOf(sh.smallGroup), 2 + seedSalt);
    const float scattered = sh.scatterLarge * large + sh.scatterSmall * small;
    const float bunched = sh.bunchLarge * large + sh.bunchMedium * medium + sh.bunchSmall * small;
    return scattered + (bunched - scattered) * clump;
}

bool isFilled(int x, int z, float threshold, float clump, const CloudShape& sh) {
    return cellValue(x, z, clump, sh) > threshold;
}

void addQuad(std::vector<float>& out,
             const glm::vec3& a, const glm::vec3& b,
             const glm::vec3& c, const glm::vec3& d, float shade) {
    const glm::vec3 verts[6] = { a, b, c, a, c, d };
    for (const auto& p : verts) {
        out.push_back(p.x);
        out.push_back(p.y);
        out.push_back(p.z);
        out.push_back(shade);
    }
}

// Builds one tile. Geometry depends on height, thickness, cell size, threshold and the shape.
std::vector<float> buildTileVertices(float cellBlocks, float baseY, float thickness, float threshold, float clump, const CloudShape& sh) {
    std::vector<float> out;
    const float T  = cellBlocks;
    const float y0 = baseY;
    const float y1 = baseY + thickness;
    const int tile = tileOf(sh);

    for (int i = 0; i < tile; ++i) {
        for (int k = 0; k < tile; ++k) {
            if (!isFilled(i, k, threshold, clump, sh)) continue;

            const float x0 = i * T,  x1 = (i + 1) * T;
            const float z0 = k * T,  z1 = (k + 1) * T;

            addQuad(out, {x0, y1, z0}, {x1, y1, z0}, {x1, y1, z1}, {x0, y1, z1}, sh.shadeTop);
            addQuad(out, {x0, y0, z0}, {x0, y0, z1}, {x1, y0, z1}, {x1, y0, z0}, sh.shadeBottom);

            if (!isFilled(i + 1, k, threshold, clump, sh)) addQuad(out, {x1, y0, z0}, {x1, y1, z0}, {x1, y1, z1}, {x1, y0, z1}, sh.shadeEastWest);
            if (!isFilled(i - 1, k, threshold, clump, sh)) addQuad(out, {x0, y0, z1}, {x0, y1, z1}, {x0, y1, z0}, {x0, y0, z0}, sh.shadeEastWest);
            if (!isFilled(i, k + 1, threshold, clump, sh)) addQuad(out, {x0, y0, z1}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z1}, sh.shadeNorthSouth);
            if (!isFilled(i, k - 1, threshold, clump, sh)) addQuad(out, {x1, y0, z0}, {x0, y0, z0}, {x0, y1, z0}, {x1, y1, z0}, sh.shadeNorthSouth);
        }
    }
    return out;
}

// Linear blend of two settings for weather transitions.
CloudSettings lerpSettings(const CloudSettings& a, const CloudSettings& b, float t) {
    CloudSettings r = b;
    r.color      = glm::mix(a.color, b.color, t);
    r.nightColor = glm::mix(a.nightColor, b.nightColor, t);
    r.opacity    = glm::mix(a.opacity, b.opacity, t);
    r.speedScale = glm::mix(a.speedScale, b.speedScale, t);   // (scrollSpeed, the base, is the game's and stays as it is)
    r.darken     = glm::mix(a.darken, b.darken, t);
    r.fadeStart  = glm::mix(a.fadeStart, b.fadeStart, t);
    r.fadeEnd    = glm::mix(a.fadeEnd, b.fadeEnd, t);
    // The shape changes smoothly too (the mesh is rebuilt as it goes; see Clouds::update)
    r.height    = glm::mix(a.height, b.height, t);
    r.thickness = glm::mix(a.thickness, b.thickness, t);
    r.threshold = glm::mix(a.threshold, b.threshold, t);
    r.clump     = glm::mix(a.clump, b.clump, t);
    r.cellSize  = t >= 0.5f ? b.cellSize : a.cellSize;   // (a different grid can't blend)
    return r;
}

const char* kCloudVS = R"(
#version 330 core
layout (location = 0) in vec3 aPos;
layout (location = 1) in float aShade;
uniform mat4 model;
uniform mat4 view;
uniform mat4 projection;
uniform vec2 u_Scroll;
out float vShade;
out vec3 vWorld;
void main() {
    vec4 world = model * vec4(aPos, 1.0);
    world.xz -= u_Scroll;
    vWorld = world.xyz;
    vShade = aShade;
    gl_Position = projection * view * world;
}
)";

// Updated Fragment Shader with enhanced night-sky reflection & deep atmospheric tinting
const char* kCloudFS = R"(
#version 330 core
in float vShade;
in vec3 vWorld;
out vec4 FragColor;
uniform vec3  u_Color;
uniform vec3  u_NightColor;
uniform vec3  u_Fog;
uniform vec3  u_CamPos;
uniform float u_DayAmount;     // 1.0 for full day, 0.0 for full night
uniform float u_FadeStart;
uniform float u_FadeEnd;
uniform sampler2D u_Tex;
uniform int   u_UseTex;
uniform float u_TexScale;
void main() {
    // Blend smoothly between daytime cloud color and deep midnight night color
    vec3 base = mix(u_NightColor, u_Color, u_DayAmount);
    
    if (u_UseTex == 1) {
        base *= texture(u_Tex, fract(vWorld.xz / u_TexScale)).rgb;
    }
    
    // Apply voxel shading
    vec3 lit = base * vShade;
    
    // At night, subtly pull colors toward the dark background fog/night sky tone for atmospheric immersion
    vec3 nightTint = mix(lit, u_Fog * 0.8f, (1.0f - u_DayAmount) * 0.4f);
    vec3 finalBaseColor = mix(nightTint, lit, u_DayAmount);

    float dist = distance(vWorld.xz, u_CamPos.xz);
    float fade = clamp((u_FadeEnd - dist) / max(u_FadeEnd - u_FadeStart, 1.0), 0.0, 1.0);
    
    vec3 finalColor = mix(u_Fog, finalBaseColor, fade);
    FragColor = vec4(finalColor, fade);
}
)";

} // namespace

Clouds::~Clouds() = default;

void Clouds::init() {
    if (!m_program.create("Clouds", kCloudVS, kCloudFS)) std::cerr << "[Clouds] shader failed: no clouds" << std::endl;
    m_mesh.setLayout(4, { {0, 3, 0}, {1, 1, 3} });   // position (xyz) + face shade
    m_ready = true;
    m_meshDirty = true;
}

bool Clouds::loadTexture(const std::string& path) {
    m_texture.release();
    if (path.empty()) return false;

    int w, h, n;
    stbi_set_flip_vertically_on_load(false);
    unsigned char* data = stbi_load(path.c_str(), &w, &h, &n, 4);
    if (!data) {
        std::cerr << "[Clouds] Could not load texture: " << path << std::endl;
        return false;
    }
    m_texture.uploadRGBA8(w, h, data, rhi::Filter::Nearest, rhi::Wrap::Repeat);
    stbi_image_free(data);
    return true;
}

void Clouds::rebuildMesh() {
    const auto verts = buildTileVertices(m_settings.cellSize, m_settings.height,
                                         m_settings.thickness, m_settings.threshold, m_settings.clump, m_shape);
    m_mesh.setData(verts.data(), verts.size());
    m_meshDirty = false;
}

void Clouds::setSettings(const CloudSettings& s) {
    const bool geometryChanged =
        s.height != m_settings.height || s.thickness != m_settings.thickness ||
        s.cellSize != m_settings.cellSize || s.threshold != m_settings.threshold ||
        s.clump != m_settings.clump;
    const bool textureChanged = s.texturePath != m_settings.texturePath;

    m_settings = s;
    if (geometryChanged) m_meshDirty = true;
    if (textureChanged) loadTexture(s.texturePath);
}

bool Clouds::setWeather(const std::string& name, float transitionSeconds) {
    const auto it = m_looks.find(name);
    if (it == m_looks.end()) {
        std::cerr << "[Clouds] Unknown weather: " << name << " (register it with clouds.register_look)" << std::endl;
        return false;
    }
    CloudSettings target = m_settings;
    it->second.applyTo(target);
    target.scrollSpeed = m_settings.scrollSpeed;   // weather changes the look, not the base speed the game chose

    m_from = m_settings;
    m_to = target;
    m_transitionTime = 0.0f;
    m_transitionDuration = transitionSeconds > 0.0f ? transitionSeconds : 0.0001f;
    m_transition = 0.0f;
    return true;
}

void Clouds::update(float dt) {
    // Drift: add up speed * time (the old code multiplied the clock by the speed, so every speed change - a weather
    // look, or a mod calling set_scroll_speed - moved the whole sky by (new - old) * time: a jump)
    if (std::isfinite(dt) && dt > 0.0f) {
        const float wind = std::sqrt(m_shape.windX * m_shape.windX + m_shape.windZ * m_shape.windZ);
        const float tileWorld = static_cast<float>(tileOf(m_shape)) * m_settings.cellSize;
        const float step = dt * m_settings.scrollSpeed * m_settings.speedScale;
        if (wind > 1e-6f) {   // (each axis wraps by itself: a diagonal drift never jumps when the pattern repeats)
            m_scrollX = std::fmod(m_scrollX + step * m_shape.windX / wind, tileWorld);
            m_scrollZ = std::fmod(m_scrollZ + step * m_shape.windZ / wind, tileWorld);
        }
    }
    if (m_transition >= 1.0f) return;
    m_transitionTime += dt;
    m_transition = glm::clamp(m_transitionTime / m_transitionDuration, 0.0f, 1.0f);

    // eased (slow start, slow end): a straight blend made the clouds pop in and out within a few seconds
    const float eased = m_transition * m_transition * (3.0f - 2.0f * m_transition);
    CloudSettings blended = lerpSettings(m_from, m_to, eased);
    blended.scrollSpeed = m_settings.scrollSpeed;   // (a mod may change the base during a fade: its value wins at once)
    // The shape: rebuilt only when it has changed enough to show (a few times a second during
    // a change, not every frame); exactly the target at the end
    if (m_transition < 1.0f &&
        std::fabs(blended.threshold - m_settings.threshold) < 0.006f &&
        std::fabs(blended.clump - m_settings.clump) < 0.03f &&
        std::fabs(blended.thickness - m_settings.thickness) < 0.25f &&
        std::fabs(blended.height - m_settings.height) < 0.5f) {
        blended.threshold = m_settings.threshold;
        blended.clump = m_settings.clump;
        blended.thickness = m_settings.thickness;
        blended.height = m_settings.height;
    }
    setSettings(blended);
}

void Clouds::render(const glm::mat4& view, const glm::mat4& proj,
                    const glm::vec3& camPos, float timeSeconds,
                    float sunDirY, const glm::vec3& fogColor) {
    if (g_CloudsMode <= 0) return;           // Settings > Video > Clouds: Off
    if (!m_ready || !m_program.valid()) return;
    if (m_meshDirty) rebuildMesh();
    if (m_mesh.vertexCount() == 0) return;

    // How much it's day (1) or night (0): from the sun's height (the curve is the shape's: Lua clouds.set_shape)
    const float dayAmount = glm::clamp(sunDirY * m_shape.daySlope + m_shape.dayOffset, 0.0f, 1.0f);

    const float kTileWorld = static_cast<float>(tileOf(m_shape)) * m_settings.cellSize;

    const bool wasCull = rhi::cullEnabled();

    m_program.use();
    m_program.setMat4("view", glm::value_ptr(view));
    m_program.setMat4("projection", glm::value_ptr(proj));
    m_program.setVec2("u_Scroll", m_scrollX, m_scrollZ);
    m_program.setVec3("u_CamPos", camPos.x, camPos.y, camPos.z);

    // Pass colors and night reflection weights to the shader
    m_program.setVec3("u_Color", m_settings.color.r, m_settings.color.g, m_settings.color.b);
    m_program.setVec3("u_NightColor", m_settings.nightColor.r, m_settings.nightColor.g, m_settings.nightColor.b);
    m_program.setVec3("u_Fog", fogColor.r, fogColor.g, fogColor.b);
    m_program.setFloat("u_DayAmount", dayAmount);

    m_program.setFloat("u_FadeStart", m_settings.fadeStart);
    m_program.setFloat("u_FadeEnd", m_settings.fadeEnd);
    m_program.setFloat("u_TexScale", m_shape.textureScale);

    const bool useTex = m_texture.valid();
    m_program.setInt("u_UseTex", useTex ? 1 : 0);
    if (useTex) {
        m_texture.bind(0);
        m_program.setInt("u_Tex", 0);
    }

    rhi::setDepthWrite(true);
    rhi::setCull(false);

    const int tx = static_cast<int>(std::floor(camPos.x / kTileWorld));
    const int tz = static_cast<int>(std::floor(camPos.z / kTileWorld));

    // Fancy draws the tiles around you out to fancy_radius, Fast only out to fast_radius (the engine's 7x7 / 3x3)
    const int renderRadius = std::clamp(static_cast<int>(std::lround(g_CloudsMode == 1 ? m_shape.fastRadius : m_shape.fancyRadius)), 1, 6);

    for (int dz = -renderRadius; dz <= renderRadius; ++dz) {
        for (int dx = -renderRadius; dx <= renderRadius; ++dx) {
            glm::mat4 model = glm::translate(glm::mat4(1.0f),
                glm::vec3((tx + dx) * kTileWorld, 0.0f, (tz + dz) * kTileWorld));
            m_program.setMat4("model", glm::value_ptr(model));
            m_mesh.drawTriangles();
        }
    }

    if (wasCull) rhi::setCull(true);
}
