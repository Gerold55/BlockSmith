// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// RHI: the "rendering hardware interface". A small layer between the game's drawing code and the
// graphics API, so the same drawing code runs on OpenGL and on Vulkan.
//
// STATUS: both back ends live here. OpenGL is the default and is header-only (inline) on purpose: no CMakeLists.txt
// change. Vulkan (VkCore.h / VkDraw.h, started by rhi::createWindow when settings.txt says "renderer = vulkan", the environment
// has BS_RENDERER=vulkan or the command line has --renderer vulkan) answers the very same calls; every class and function below
// has a `vk::usingVulkan()` branch. A ported module must draw exactly the same picture on both (tests/render/rhi_equivalence.sh).
//
// Rules for code that uses this layer (so it runs on both):
//   * No raw gl* calls in the module. Everything goes through rhi::.
//   * Shaders are looked up by uniform NAME through Program::set* (Vulkan keeps one uniform block per program).
//   * Render state is described, not toggled: PassState + StateScope instead of glEnable/glDisable.
//   * Textures and render targets are objects; nobody holds a raw GLuint outside rhi/. A "handle" (unsigned int) is a GL name
//     on OpenGL and a table index on Vulkan: pass it around, never interpret it.
//   * A shader's GLSL text changing needs tools/vulkan_shaders.py run again (the Vulkan side uses SPIR-V made from the exact text).
//
// See docs/guides/rhi.md and docs/guides/vulkan_backend.md.

#include "RhiTypes.h"
#include <glad/glad.h>
#include <GLFW/glfw3.h>
#include "VkDraw.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <initializer_list>
#include <iostream>
#include <string>
#include <unordered_map>
#include <utility>

namespace rhi {

// True while the Vulkan back end is the one drawing (after rhi::createWindow succeeded with it)
inline bool vulkan() { return vk::usingVulkan(); }

// ---- shaders ------------------------------------------------------------------------------

// A fingerprint of a program's two GLSL texts (FNV-1a, 64 bit). The Vulkan backend finds the SPIR-V compiled from exactly
// these texts by it (tools/vulkan_shaders.py makes the table), so a changed shader text needs that tool run again.
inline unsigned long long shaderHash(const char* vertexSrc, const char* fragmentSrc) {
    unsigned long long h = 1469598103934665603ull;
    auto mix = [&h](const char* s) { for (; *s; ++s) { h ^= static_cast<unsigned char>(*s); h *= 1099511628211ull; } h ^= 0xFF; h *= 1099511628211ull; };
    mix(vertexSrc); mix(fragmentSrc);
    return h;
}
// BS_DUMP_SHADERS=<folder>: every program the engine builds writes its two texts there (<hash>.vert, <hash>.frag, <hash>.name),
// the input of tools/vulkan_shaders.py. Off unless the variable is set.
inline void dumpShaderSources(const char* name, const char* vertexSrc, const char* fragmentSrc) {
    static const char* dir = std::getenv("BS_DUMP_SHADERS");
    if (!dir || !*dir) return;
    char base[600];
    std::snprintf(base, sizeof(base), "%s/%016llx", dir, shaderHash(vertexSrc, fragmentSrc));
    auto write = [&](const char* ext, const char* text) {
        std::FILE* f = std::fopen((std::string(base) + ext).c_str(), "wb");
        if (!f) return;
        std::fwrite(text, 1, std::strlen(text), f);
        std::fclose(f);
    };
    write(".vert", vertexSrc);
    write(".frag", fragmentSrc);
    write(".name", name ? name : "shader");
}

// What the driver said the last time a shader failed to build
inline std::string& lastShaderError() { static std::string e; return e; }

class Program {
public:
    Program() = default;
    Program(const Program&) = delete;
    Program& operator=(const Program&) = delete;
    Program(Program&& o) noexcept { *this = std::move(o); }
    Program& operator=(Program&& o) noexcept {
        if (this != &o) { destroy(); m_id = o.m_id; m_loc = std::move(o.m_loc); m_name = std::move(o.m_name); o.m_id = 0; }
        return *this;
    }
    ~Program() { destroy(); }

    // Compiles and links GLSL (Vulkan: finds the SPIR-V made from this exact text). `name` is only used in error messages.
    // False (and a message on stderr) if it fails; the program then stays empty.
    bool create(const char* name, const char* vertexSrc, const char* fragmentSrc) {
        destroy();
        m_name = name ? name : "shader";
        dumpShaderSources(m_name.c_str(), vertexSrc, fragmentSrc);
        if (vk::usingVulkan()) { m_id = vk::programCreate(m_name.c_str(), shaderHash(vertexSrc, fragmentSrc)); return m_id != 0; }
        const GLuint vs = compile(GL_VERTEX_SHADER, vertexSrc), fs = compile(GL_FRAGMENT_SHADER, fragmentSrc);
        if (!vs || !fs) { if (vs) glDeleteShader(vs); if (fs) glDeleteShader(fs); return false; }
        GLuint p = glCreateProgram();
        glAttachShader(p, vs);
        glAttachShader(p, fs);
        glLinkProgram(p);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint ok = 0;
        glGetProgramiv(p, GL_LINK_STATUS, &ok);
        if (!ok) {
            char log[1024];
            glGetProgramInfoLog(p, sizeof(log), nullptr, log);
            std::cerr << "[" << m_name << "] link: " << log << std::endl;
            lastShaderError() = log;
            glDeleteProgram(p);
            return false;
        }
        m_id = p;
        return true;
    }
    bool valid() const { return m_id != 0; }
    void use() const { if (vk::usingVulkan()) vk::useProgram(m_id); else glUseProgram(m_id); }
    // Forget the GPU object without freeing it (the window's context is already gone: freeing would be an error).
    void abandon() { m_id = 0; m_loc.clear(); }

    // Uniforms by name (the location is looked up once and remembered). A name the shader doesn't
    // have is ignored, like glUniform with location -1.
    void setInt(const char* n, int v) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, &v, 1, 1, true); else glUniform1i(loc(n), v); }
    void setFloat(const char* n, float v) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, &v, 1, 1, false); else glUniform1f(loc(n), v); }
    void setVec2(const char* n, float x, float y) const { if (vk::usingVulkan()) { const float a[2] = { x, y }; vk::setNamed(m_id, n, a, 2, 1, false); } else glUniform2f(loc(n), x, y); }
    void setVec3(const char* n, float x, float y, float z) const { if (vk::usingVulkan()) { const float a[3] = { x, y, z }; vk::setNamed(m_id, n, a, 3, 1, false); } else glUniform3f(loc(n), x, y, z); }
    void setVec4(const char* n, float x, float y, float z, float w) const { if (vk::usingVulkan()) { const float a[4] = { x, y, z, w }; vk::setNamed(m_id, n, a, 4, 1, false); } else glUniform4f(loc(n), x, y, z, w); }
    void setMat4(const char* n, const float* m16) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, m16, 16, 1, false); else glUniformMatrix4fv(loc(n), 1, GL_FALSE, m16); }
    void setVec4v(const char* n, const float* xyzw) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyzw, 4, 1, false); else glUniform4fv(loc(n), 1, xyzw); }
    void setIVec3(const char* n, int x, int y, int z) const { if (vk::usingVulkan()) { const int a[3] = { x, y, z }; vk::setNamed(m_id, n, a, 3, 1, true); } else glUniform3i(loc(n), x, y, z); }
    void setIntArray(const char* n, const int* v, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, v, 1, count, true); else glUniform1iv(loc(n), count, v); }
    void setVec3Array(const char* n, const float* xyz, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyz, 3, count, false); else glUniform3fv(loc(n), count, xyz); }
    void setVec4Array(const char* n, const float* xyzw, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyzw, 4, count, false); else glUniform4fv(loc(n), count, xyzw); }

    // The program's handle (a GL name on OpenGL, a table index on Vulkan): for code that passes programs around as plain numbers.
    unsigned int nativeGL() const { return m_id; }

private:
    unsigned int m_id = 0;
    mutable std::unordered_map<std::string, GLint> m_loc;
    std::string m_name;

    GLint loc(const char* n) const {
        auto it = m_loc.find(n);
        if (it != m_loc.end()) return it->second;
        const GLint l = glGetUniformLocation(m_id, n);
        m_loc.emplace(n, l);
        return l;
    }
    GLuint compile(GLenum type, const char* src) const {
        GLuint s = glCreateShader(type);
        glShaderSource(s, 1, &src, nullptr);
        glCompileShader(s);
        GLint ok = 0;
        glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[1024];
            glGetShaderInfoLog(s, sizeof(log), nullptr, log);
            std::cerr << "[" << m_name << "] shader: " << log << std::endl;
            lastShaderError() = log;
            glDeleteShader(s);
            return 0;
        }
        return s;
    }
    void destroy() {
        if (m_id) { if (vk::usingVulkan() || vk::alive()) vk::programDestroy(m_id); else glDeleteProgram(m_id); m_id = 0; }
        m_loc.clear();
    }
};

// One uniform of a program, found once by ProgramView::find(). The program must be the one in use when it is set.
// A name the shader doesn't have gives an invalid uniform that ignores every set (like glUniform with location -1).
struct Uniform {
    int loc = -1;
    bool valid() const { return loc >= 0; }
    void setInt(int v) const { if (vk::usingVulkan()) vk::setLoc(vk::st().program, loc, &v, 1, 1, true); else glUniform1i(loc, v); }
    void setFloat(float v) const { if (vk::usingVulkan()) vk::setLoc(vk::st().program, loc, &v, 1, 1, false); else glUniform1f(loc, v); }
    void setVec2(float x, float y) const { if (vk::usingVulkan()) { const float a[2] = { x, y }; vk::setLoc(vk::st().program, loc, a, 2, 1, false); } else glUniform2f(loc, x, y); }
    void setVec3(float x, float y, float z) const { if (vk::usingVulkan()) { const float a[3] = { x, y, z }; vk::setLoc(vk::st().program, loc, a, 3, 1, false); } else glUniform3f(loc, x, y, z); }
    void setVec4(float x, float y, float z, float w) const { if (vk::usingVulkan()) { const float a[4] = { x, y, z, w }; vk::setLoc(vk::st().program, loc, a, 4, 1, false); } else glUniform4f(loc, x, y, z, w); }
    void setVec4v(const float* xyzw) const { if (vk::usingVulkan()) vk::setLoc(vk::st().program, loc, xyzw, 4, 1, false); else glUniform4fv(loc, 1, xyzw); }
    void setMat4(const float* m16) const { if (vk::usingVulkan()) vk::setLoc(vk::st().program, loc, m16, 16, 1, false); else glUniformMatrix4fv(loc, 1, GL_FALSE, m16); }
};

// A program somebody else owns (a handle from createProgramHandle): lets code set uniforms on it by name.
// Looks the location up on each call.
class ProgramView {
public:
    explicit ProgramView(unsigned int id) : m_id(id) {}
    void use() const { if (vk::usingVulkan()) vk::useProgram(m_id); else glUseProgram(m_id); }
    void setInt(const char* n, int v) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, &v, 1, 1, true); else glUniform1i(glGetUniformLocation(m_id, n), v); }
    void setFloat(const char* n, float v) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, &v, 1, 1, false); else glUniform1f(glGetUniformLocation(m_id, n), v); }
    void setVec2(const char* n, float x, float y) const { if (vk::usingVulkan()) { const float a[2] = { x, y }; vk::setNamed(m_id, n, a, 2, 1, false); } else glUniform2f(glGetUniformLocation(m_id, n), x, y); }
    void setVec3(const char* n, float x, float y, float z) const { if (vk::usingVulkan()) { const float a[3] = { x, y, z }; vk::setNamed(m_id, n, a, 3, 1, false); } else glUniform3f(glGetUniformLocation(m_id, n), x, y, z); }
    void setVec4(const char* n, float x, float y, float z, float w) const { if (vk::usingVulkan()) { const float a[4] = { x, y, z, w }; vk::setNamed(m_id, n, a, 4, 1, false); } else glUniform4f(glGetUniformLocation(m_id, n), x, y, z, w); }
    void setMat4(const char* n, const float* m16) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, m16, 16, 1, false); else glUniformMatrix4fv(glGetUniformLocation(m_id, n), 1, GL_FALSE, m16); }
    // A uniform looked up once (use it while this program is in use): set it per draw without another lookup
    Uniform find(const char* n) const { return Uniform{ vk::usingVulkan() ? vk::uniformLoc(m_id, n) : glGetUniformLocation(m_id, n) }; }
    void setVec4v(const char* n, const float* xyzw) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyzw, 4, 1, false); else glUniform4fv(glGetUniformLocation(m_id, n), 1, xyzw); }
    void setIVec3(const char* n, int x, int y, int z) const { if (vk::usingVulkan()) { const int a[3] = { x, y, z }; vk::setNamed(m_id, n, a, 3, 1, true); } else glUniform3i(glGetUniformLocation(m_id, n), x, y, z); }
    void setIntArray(const char* n, const int* v, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, v, 1, count, true); else glUniform1iv(glGetUniformLocation(m_id, n), count, v); }
    void setVec3Array(const char* n, const float* xyz, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyz, 3, count, false); else glUniform3fv(glGetUniformLocation(m_id, n), count, xyz); }
    void setVec4Array(const char* n, const float* xyzw, int count) const { if (vk::usingVulkan()) vk::setNamed(m_id, n, xyzw, 4, count, false); else glUniform4fv(glGetUniformLocation(m_id, n), count, xyzw); }
    // What an int uniform holds now (to put it back after changing it for one draw); 0 if it isn't there
    int getInt(const Uniform& u) const {
        if (vk::usingVulkan()) return u.valid() ? vk::getIntLoc(m_id, u.loc) : 0;
        GLint v = 0; if (u.valid()) glGetUniformiv(m_id, u.loc, &v); return v;
    }
private:
    unsigned int m_id;
};

// ---- textures and render targets ----------------------------------------------------------

// A 3D texture of one 8-bit channel (read as .r): the voxel volume. Nearest filtering, repeats on all axes.
class Texture3D {
public:
    Texture3D() = default;
    Texture3D(const Texture3D&) = delete;
    Texture3D& operator=(const Texture3D&) = delete;
    ~Texture3D() { if (m_id) { if (vk::usingVulkan() || vk::alive()) vk::imageRelease(m_id); else glDeleteTextures(1, &m_id); } }
    // Creates the texture at w x h x d from tightly packed bytes (x fastest, then y, then z)
    void allocateR8(int w, int h, int d, const unsigned char* data) {
        if (vk::usingVulkan()) {
            m_id = vk::createImage(2, w, h, d, VK_FORMAT_R8_UNORM, false, 0, m_id);
            vk::setImageSampling(m_id, 0, 1, 1, 1);
            if (m_id && data) vk::uploadImageBox(m_id, 0, 0, 0, 0, w, h, d, data, size_t(w) * h * d, 0, 0);
            return;
        }
        if (!m_id) glGenTextures(1, &m_id);
        glBindTexture(GL_TEXTURE_3D, m_id);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_S, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_T, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_R, GL_REPEAT);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage3D(GL_TEXTURE_3D, 0, GL_R8, w, h, d, 0, GL_RED, GL_UNSIGNED_BYTE, data);
        glBindTexture(GL_TEXTURE_3D, 0);
    }
    // Replaces a box inside it. `data` points at the box's first byte inside a bigger array whose rows are
    // `rowLength` bytes and whose layers are `layerHeight` rows (the same layout as the texture's source).
    void updateR8(int x, int y, int z, int w, int h, int d, const unsigned char* data, int rowLength, int layerHeight) {
        if (vk::usingVulkan()) {
            const size_t span = (size_t(d - 1) * layerHeight + size_t(h - 1)) * rowLength + size_t(w);
            vk::uploadImageBox(m_id, x, y, z, 0, w, h, d, data, span, rowLength, layerHeight);
            return;
        }
        glBindTexture(GL_TEXTURE_3D, m_id);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, rowLength);
        glPixelStorei(GL_UNPACK_IMAGE_HEIGHT, layerHeight);
        glTexSubImage3D(GL_TEXTURE_3D, 0, x, y, z, w, h, d, GL_RED, GL_UNSIGNED_BYTE, data);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        glPixelStorei(GL_UNPACK_IMAGE_HEIGHT, 0);
        glBindTexture(GL_TEXTURE_3D, 0);
    }
    // Makes it the texture of `unit` (the active unit goes back to 0 afterwards)
    void bind(int unit) const {
        if (vk::usingVulkan()) { vk::bindTextureUnit(2, unit, m_id); return; }
        glActiveTexture(GL_TEXTURE0 + unit);
        glBindTexture(GL_TEXTURE_3D, m_id);
        glActiveTexture(GL_TEXTURE0);
    }
    bool valid() const { return m_id != 0; }
    void abandon() { m_id = 0; }
private:
    unsigned int m_id = 0;
};


class Texture2D {
public:
    Texture2D() = default;
    Texture2D(const Texture2D&) = delete;
    Texture2D& operator=(const Texture2D&) = delete;
    Texture2D(Texture2D&& o) noexcept { *this = std::move(o); }
    Texture2D& operator=(Texture2D&& o) noexcept {
        if (this != &o) { freeId(); m_id = o.m_id; m_w = o.m_w; m_h = o.m_h; o.m_id = 0; o.m_w = o.m_h = 0; }
        return *this;
    }
    ~Texture2D() { freeId(); }

    // (Re)allocates storage of w x h, empty. Clamp-to-edge. Depth24 textures are plain depth
    // (no comparison mode), readable in shaders as a float.
    void allocate(int w, int h, Format f, Filter filter, Wrap wrap = Wrap::Clamp) {
        if (vk::usingVulkan()) {
            const VkFormat fmt = vk::formatFor(f);
            if (!(m_id && m_w == w && m_h == h && vk::S().images[m_id].format == fmt))
                m_id = vk::createImage(0, w, h, 1, fmt, f == Format::Depth24, f == Format::Depth24 ? 0 : 1, m_id);
            vk::setImageSampling(m_id, filter == Filter::Linear ? 1 : 0, wrap == Wrap::Clamp || f == Format::Depth24 ? 0 : 1, wrap == Wrap::Repeat ? 1 : 0, 0);
            m_w = w; m_h = h;
            return;
        }
        if (!m_id) glGenTextures(1, &m_id);
        glBindTexture(GL_TEXTURE_2D, m_id);
        if (f == Format::Depth24)
            glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, w, h, 0, GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, nullptr);
        else
            glTexImage2D(GL_TEXTURE_2D, 0, f == Format::RGBA16F ? GL_RGBA16F : GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        const GLint fl = filter == Filter::Linear ? GL_LINEAR : GL_NEAREST;
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, fl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, fl);
        if (f == Format::Depth24) glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_NONE);
        else {
            const GLint wr = wrap == Wrap::Repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE;
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wr);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wr);
        }
        m_w = w; m_h = h;
    }
    // Creates the texture from w x h RGBA8 pixels (4 bytes each, rows tightly packed).
    void uploadRGBA8(int w, int h, const unsigned char* pixels, Filter filter, Wrap wrap) {
        if (vk::usingVulkan()) {
            makeVk(w, h, VK_FORMAT_R8G8B8A8_UNORM, filter, wrap, true);
            if (m_id && pixels) vk::uploadImageBox(m_id, 0, 0, 0, 0, w, h, 1, pixels, size_t(w) * h * 4, 0, 0);
            return;
        }
        if (!m_id) glGenTextures(1, &m_id);
        glBindTexture(GL_TEXTURE_2D, m_id);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        const GLint fl = filter == Filter::Linear ? GL_LINEAR : GL_NEAREST;
        const GLint wr = wrap == Wrap::Clamp ? GL_CLAMP_TO_EDGE : GL_REPEAT;
        const GLint wt = wrap == Wrap::Repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE;
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, fl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, fl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wr);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wt);
        glBindTexture(GL_TEXTURE_2D, 0);
        m_w = w; m_h = h;
    }
    // A single 8-bit channel (a font atlas: coverage 0..255; a shader reads it as .r). False if the driver refused
    // (the texture is then left empty).
    bool uploadR8(int w, int h, const unsigned char* pixels, Filter filter, Wrap wrap) {
        if (vk::usingVulkan()) {
            makeVk(w, h, VK_FORMAT_R8_UNORM, filter, wrap, false);
            if (!m_id) return false;
            if (pixels) vk::uploadImageBox(m_id, 0, 0, 0, 0, w, h, 1, pixels, size_t(w) * h, 0, 0);
            return true;
        }
        while (glGetError() != GL_NO_ERROR) {}
        if (!m_id) glGenTextures(1, &m_id);
        glBindTexture(GL_TEXTURE_2D, m_id);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RED, w, h, 0, GL_RED, GL_UNSIGNED_BYTE, pixels);
        const GLint fl = filter == Filter::Linear ? GL_LINEAR : GL_NEAREST;
        const GLint wr = wrap == Wrap::Clamp ? GL_CLAMP_TO_EDGE : GL_REPEAT;
        const GLint wt = wrap == Wrap::Repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE;
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, fl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, fl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wr);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wt);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        if (glGetError() != GL_NO_ERROR) { release(); return false; }
        m_w = w; m_h = h;
        return true;
    }
    bool valid() const { return m_id != 0; }
    // Gives up ownership: returns the handle and leaves this object empty (the caller frees it). Transitional.
    unsigned int detach() { const unsigned int id = m_id; m_id = 0; m_w = m_h = 0; return id; }
    void release() { freeId(); m_w = m_h = 0; }
    // Makes this texture the one the shader reads from sampler slot `unit` (0, 1, ...).
    void bind(int unit = 0) const {
        if (vk::usingVulkan()) { vk::bindTextureUnit(0, unit, m_id); return; }
        glActiveTexture(GL_TEXTURE0 + unit);
        glBindTexture(GL_TEXTURE_2D, m_id);
    }
    // Copies the lower-left w x h of the currently bound render target (the screen, normally) in.
    // Returns false if the driver refuses (some can't copy depth).
    bool copyFromTarget(int w, int h) {
        if (vk::usingVulkan()) return vk::copyFromTarget(m_id, w, h);
        while (glGetError() != GL_NO_ERROR) {}
        glBindTexture(GL_TEXTURE_2D, m_id);
        glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, w, h);
        return glGetError() == GL_NO_ERROR;
    }
    // A w x h table of 4 floats a texel (read with texelFetch): nearest, clamped. updateRGBA32F rewrites all of it.
    void uploadRGBA32F(int w, int h, const float* texels) {
        if (vk::usingVulkan()) {
            makeVk(w, h, VK_FORMAT_R32G32B32A32_SFLOAT, Filter::Nearest, Wrap::Clamp, false);
            if (m_id && texels) vk::uploadImageBox(m_id, 0, 0, 0, 0, w, h, 1, texels, size_t(w) * h * 16, 0, 0);
            return;
        }
        if (!m_id) glGenTextures(1, &m_id);
        glBindTexture(GL_TEXTURE_2D, m_id);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA32F, w, h, 0, GL_RGBA, GL_FLOAT, texels);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        m_w = w; m_h = h;
    }
    void updateRGBA32F(int w, int h, const float* texels) {
        if (vk::usingVulkan()) { vk::uploadImageBox(m_id, 0, 0, 0, 0, w, h, 1, texels, size_t(w) * h * 16, 0, 0); return; }
        glBindTexture(GL_TEXTURE_2D, m_id);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, w, h, GL_RGBA, GL_FLOAT, texels);
    }
    int width() const { return m_w; }
    int height() const { return m_h; }
    // The handle (a GL name on OpenGL, a table index on Vulkan)
    unsigned int nativeGL() const { return m_id; }

private:
    unsigned int m_id = 0;
    int m_w = 0, m_h = 0;
    void freeId() { if (m_id) { if (vk::usingVulkan() || vk::alive()) vk::imageRelease(m_id); else glDeleteTextures(1, &m_id); m_id = 0; } }
    void makeVk(int w, int h, VkFormat fmt, Filter filter, Wrap wrap, bool colorTarget) {
        if (!(m_id && m_w == w && m_h == h && vk::S().images[m_id].format == fmt)) m_id = vk::createImage(0, w, h, 1, fmt, false, colorTarget ? 1 : 0, m_id);
        vk::setImageSampling(m_id, filter == Filter::Linear ? 1 : 0, wrap == Wrap::Clamp ? 0 : 1, wrap == Wrap::Repeat ? 1 : 0, 0);
        m_w = w; m_h = h;
    }
};

// A set of textures to draw into (one colour image here; more come when a module needs them).
class RenderTarget {
public:
    RenderTarget() = default;
    RenderTarget(const RenderTarget&) = delete;
    RenderTarget& operator=(const RenderTarget&) = delete;
    ~RenderTarget() { if (m_id && !vk::usingVulkan()) glDeleteFramebuffers(1, &m_id); }

    void setColor(const Texture2D& t) {
        if (vk::usingVulkan()) { m_img = t.nativeGL(); m_w = t.width(); m_h = t.height(); return; }
        if (!m_id) glGenFramebuffers(1, &m_id);
        glBindFramebuffer(GL_FRAMEBUFFER, m_id);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t.nativeGL(), 0);
        m_w = t.width(); m_h = t.height();
    }
    // A depth picture for this target (a Format::Depth24 texture): 3D drawing into it can then depth-test.
    void setDepth(const Texture2D& t) {
        if (vk::usingVulkan()) { m_depthImg = t.nativeGL(); return; }
        if (!m_id) glGenFramebuffers(1, &m_id);
        glBindFramebuffer(GL_FRAMEBUFFER, m_id);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, t.nativeGL(), 0);
    }
    // Can the card draw into this? (OpenGL checks the framebuffer; Vulkan was checked when its formats were picked)
    bool complete() const {
        if (vk::usingVulkan()) return m_img != 0;
        GLint prev = 0; glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prev);
        glBindFramebuffer(GL_FRAMEBUFFER, m_id);
        const bool ok = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
        glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prev));
        return ok;
    }
    // Draw into this target; the viewport is set to cover all of it.
    void bind() const {
        if (vk::usingVulkan()) { vk::setTargetImage(m_img, m_depthImg); vk::st().vp[0] = 0; vk::st().vp[1] = 0; vk::st().vp[2] = m_w; vk::st().vp[3] = m_h; return; }
        glBindFramebuffer(GL_FRAMEBUFFER, m_id);
        glViewport(0, 0, m_w, m_h);
    }
    // Draw to the screen again (the viewport is left to StateScope / the caller).
    static void bindScreen() { if (vk::usingVulkan()) vk::setTargetScreen(); else glBindFramebuffer(GL_FRAMEBUFFER, 0); }

private:
    GLuint m_id = 0;
    unsigned int m_img = 0, m_depthImg = 0;
    int m_w = 0, m_h = 0;
};

// Transitional (textures still handed around as plain handles, e.g. in SubgameInfo): make and free one.
inline unsigned int createNativeTextureRGBA8(int w, int h, const unsigned char* pixels, Filter filter, Wrap wrap) {
    Texture2D t;
    t.uploadRGBA8(w, h, pixels, filter, wrap);
    return t.detach();   // the handle now belongs to the caller
}
inline void deleteNativeTexture(unsigned int& handle) {
    if (!handle) return;
    if (vk::usingVulkan() || vk::alive()) { vk::imageRelease(handle); return; }
    GLuint g = handle; glDeleteTextures(1, &g); handle = 0;
}

// The biggest texture side the graphics card takes.
inline int maxTextureSize() {
    if (vk::usingVulkan()) return int(vk::S().props.limits.maxImageDimension2D);
    GLint v = 0; glGetIntegerv(GL_MAX_TEXTURE_SIZE, &v); return static_cast<int>(v);
}

// ---- render state -------------------------------------------------------------------------

struct PassState {
    bool depthTest = false;
    bool depthWrite = false;
    bool cull = false;
    Blend blend = Blend::None;
};

inline void setBlend(Blend b);
inline void apply(const PassState& s) {
    if (vk::usingVulkan()) {
        vk::GfxState& g = vk::st();
        g.depthTest = s.depthTest; g.cull = s.cull; g.depthWrite = s.depthWrite; g.blend = s.blend;
        return;
    }
    s.depthTest ? glEnable(GL_DEPTH_TEST) : glDisable(GL_DEPTH_TEST);
    s.cull ? glEnable(GL_CULL_FACE) : glDisable(GL_CULL_FACE);
    glDepthMask(s.depthWrite ? GL_TRUE : GL_FALSE);
    setBlend(s.blend);
}

// Remembers the state a post-effect pass is about to change (program, viewport, depth/blend/cull,
// render target 0) and puts it back when it goes out of scope. After it, the engine's normal 3D
// state is restored: alpha blend function, depth writes on, texture unit 0 active, no VAO.
class StateScope {
public:
    StateScope() {
        if (vk::usingVulkan()) { m_vkSaved = vk::st(); return; }
        GLint p = 0;
        glGetIntegerv(GL_CURRENT_PROGRAM, &p);
        m_program = static_cast<GLuint>(p);
        glGetIntegerv(GL_VIEWPORT, m_vp);
        m_depth = glIsEnabled(GL_DEPTH_TEST); m_blend = glIsEnabled(GL_BLEND); m_cull = glIsEnabled(GL_CULL_FACE);
    }
    StateScope(const StateScope&) = delete;
    StateScope& operator=(const StateScope&) = delete;
    ~StateScope() {
        if (vk::usingVulkan()) {
            vk::setTargetScreen();
            vk::GfxState& g = vk::st();
            for (int i = 0; i < 4; ++i) g.vp[i] = m_vkSaved.vp[i];
            g.blend = m_vkSaved.blend != Blend::None ? Blend::Alpha : Blend::None;
            g.depthTest = m_vkSaved.depthTest; g.cull = m_vkSaved.cull; g.depthWrite = true; g.program = m_vkSaved.program;
            return;
        }
        RenderTarget::bindScreen();
        glViewport(m_vp[0], m_vp[1], m_vp[2], m_vp[3]);
        glBindVertexArray(0);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        if (!m_blend) glDisable(GL_BLEND); else glEnable(GL_BLEND);
        if (m_depth) glEnable(GL_DEPTH_TEST); else glDisable(GL_DEPTH_TEST);
        if (m_cull) glEnable(GL_CULL_FACE); else glDisable(GL_CULL_FACE);
        glDepthMask(GL_TRUE);
        glUseProgram(m_program);
    }
    void setViewport(int x, int y, int w, int h) const {
        if (vk::usingVulkan()) { int* v = vk::st().vp; v[0] = x; v[1] = y; v[2] = w; v[3] = h; return; }
        glViewport(x, y, w, h);
    }
    void restoreViewport() const {
        if (vk::usingVulkan()) { for (int i = 0; i < 4; ++i) vk::st().vp[i] = m_vkSaved.vp[i]; return; }
        glViewport(m_vp[0], m_vp[1], m_vp[2], m_vp[3]);
    }

private:
    GLuint m_program = 0;
    GLint m_vp[4] = {};
    GLboolean m_depth = GL_FALSE, m_blend = GL_FALSE, m_cull = GL_FALSE;
    vk::GfxState m_vkSaved;
};

// Single switches for passes that only need one thing changed (and put it back themselves).
inline void getViewport(int v[4]) {
    if (vk::usingVulkan()) { for (int i = 0; i < 4; ++i) v[i] = vk::st().vp[i]; return; }
    GLint a[4]; glGetIntegerv(GL_VIEWPORT, a); for (int i = 0; i < 4; ++i) v[i] = a[i];
}
inline void setScissor(bool on) { if (vk::usingVulkan()) vk::st().scissorOn = on; else on ? glEnable(GL_SCISSOR_TEST) : glDisable(GL_SCISSOR_TEST); }
inline void setScissorRect(int x, int y, int w, int h) {   // from the bottom-left, in pixels
    if (vk::usingVulkan()) { int* s = vk::st().sc; s[0] = x; s[1] = y; s[2] = w; s[3] = h; return; }
    glScissor(x, y, w, h);
}
inline void setStencil(bool on) { if (!vk::usingVulkan()) on ? glEnable(GL_STENCIL_TEST) : glDisable(GL_STENCIL_TEST); }   // (no stencil buffer is used on Vulkan)
// Transitional (the shared picture loaders hand out plain handles): bind one as a 2D array texture, read a 2D one's size.
inline void bindNativeTextureArray(int unit, unsigned int handle) {
    if (vk::usingVulkan()) { vk::bindTextureUnit(1, unit, handle); return; }
    glActiveTexture(GL_TEXTURE0 + unit); glBindTexture(GL_TEXTURE_2D_ARRAY, handle);
}
// Is this still a picture the card has? (a handle that was deleted, or never made, is not)
inline bool isNativeTexture(unsigned int handle) {
    if (!handle) return false;
    if (vk::usingVulkan()) return vk::alive() && handle < vk::S().images.size() && vk::S().images[handle].alive;
    return glIsTexture(handle) == GL_TRUE;
}
inline bool nativeTextureSize(unsigned int handle, int& w, int& h) {
    if (!handle) return false;
    if (vk::usingVulkan()) {
        if (!vk::alive() || handle >= vk::S().images.size() || !vk::S().images[handle].alive) return false;
        w = vk::S().images[handle].w; h = vk::S().images[handle].h; return w > 0 && h > 0;
    }
    GLint prev = 0, tw = 0, th = 0;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &prev);
    glBindTexture(GL_TEXTURE_2D, handle);
    glGetTexLevelParameteriv(GL_TEXTURE_2D, 0, GL_TEXTURE_WIDTH, &tw);
    glGetTexLevelParameteriv(GL_TEXTURE_2D, 0, GL_TEXTURE_HEIGHT, &th);
    glBindTexture(GL_TEXTURE_2D, static_cast<GLuint>(prev));
    if (tw <= 0 || th <= 0) return false;
    w = tw; h = th;
    return true;
}
inline bool depthTestEnabled() { return vk::usingVulkan() ? vk::st().depthTest : glIsEnabled(GL_DEPTH_TEST) == GL_TRUE; }
// Pulls what is drawn next toward (negative) or away from the camera in depth, so text on a board doesn't fight it
inline void setPolygonOffset(bool on, float factor = 0.0f, float units = 0.0f) {
    if (vk::usingVulkan()) { vk::GfxState& g = vk::st(); g.polyOffset = on; g.polyFactor = factor; g.polyUnits = units; return; }
    if (on) { glEnable(GL_POLYGON_OFFSET_FILL); glPolygonOffset(factor, units); } else glDisable(GL_POLYGON_OFFSET_FILL);
}
// Face culling as the caller left it (switch, winding, which side) so a pass can change it and put it back.
struct CullState { bool enabled; bool clockwiseFront; int mode; };
inline CullState saveCull() {
    if (vk::usingVulkan()) { const vk::GfxState& g = vk::st(); return { g.cull, g.frontCW, g.cullMode }; }
    GLint f = GL_CCW, m = GL_BACK;
    glGetIntegerv(GL_FRONT_FACE, &f); glGetIntegerv(GL_CULL_FACE_MODE, &m);
    return { glIsEnabled(GL_CULL_FACE) == GL_TRUE, f == GL_CW, m };
}
inline void restoreCull(const CullState& c) {
    if (vk::usingVulkan()) { vk::GfxState& g = vk::st(); g.cull = c.enabled; g.frontCW = c.clockwiseFront; g.cullMode = c.mode; return; }
    if (c.enabled) glEnable(GL_CULL_FACE); else glDisable(GL_CULL_FACE);
    glFrontFace(c.clockwiseFront ? GL_CW : GL_CCW);
    glCullFace(static_cast<GLenum>(c.mode));
}
// Culls the backs of faces wound the way the caller's current winding says (a mirror's reflection flips it)
inline void cullBackFaces(const CullState& current) {
    if (vk::usingVulkan()) { vk::GfxState& g = vk::st(); g.cull = true; g.frontCW = current.clockwiseFront; g.cullMode = 0x0405; return; }
    glEnable(GL_CULL_FACE);
    glFrontFace(current.clockwiseFront ? GL_CW : GL_CCW);
    glCullFace(GL_BACK);
}
// Which winding counts as the front of a face (clockwise or counter-clockwise)
inline void setFrontFaceClockwise(bool clockwise) { if (vk::usingVulkan()) vk::st().frontCW = clockwise; else glFrontFace(clockwise ? GL_CW : GL_CCW); }
inline void setViewportRect(int x, int y, int w, int h) {
    if (vk::usingVulkan()) { int* v = vk::st().vp; v[0] = x; v[1] = y; v[2] = w; v[3] = h; return; }
    glViewport(x, y, w, h);
}
inline bool blendEnabled() { return vk::usingVulkan() ? vk::st().blend != Blend::None : glIsEnabled(GL_BLEND) == GL_TRUE; }
inline bool cullEnabled() { return vk::usingVulkan() ? vk::st().cull : glIsEnabled(GL_CULL_FACE) == GL_TRUE; }
inline void setCull(bool on) { if (vk::usingVulkan()) vk::st().cull = on; else on ? glEnable(GL_CULL_FACE) : glDisable(GL_CULL_FACE); }
inline void setDepthFuncLessEqual(bool on) { if (vk::usingVulkan()) vk::st().depthLEqual = on; else glDepthFunc(on ? GL_LEQUAL : GL_LESS); }   // (on: passes at the far plane too: skies)
inline void setBlend(Blend b) {
    if (vk::usingVulkan()) { vk::st().blend = b; return; }
    if (b == Blend::None) { glDisable(GL_BLEND); return; }
    glEnable(GL_BLEND);
    switch (b) {
        case Blend::Alpha:    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA); break;
        case Blend::Additive: glBlendFunc(GL_ONE, GL_ONE); break;
        case Blend::Screen:   glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_COLOR); break;
        case Blend::AlphaAdd: glBlendFunc(GL_SRC_ALPHA, GL_ONE); break;
        case Blend::ConstAlphaAdd: glBlendFunc(GL_CONSTANT_ALPHA, GL_ONE); break;
        case Blend::Multiply: glBlendFunc(GL_DST_COLOR, GL_ZERO); break;
        case Blend::ModulateConst: glBlendFunc(GL_ZERO, GL_CONSTANT_COLOR); break;
        default: break;
    }
}
inline void setBlendConstant(float r, float g, float b, float a) {
    if (vk::usingVulkan()) { float* c = vk::st().blendConst; c[0] = r; c[1] = g; c[2] = b; c[3] = a; return; }
    glBlendColor(r, g, b, a);
}
inline void clear(bool color, bool depth, float r = 0.0f, float g = 0.0f, float b = 0.0f, float a = 1.0f);
// Empties the depth buffer (the first-person hand draws over everything already there)
inline void clearDepth() { if (vk::usingVulkan()) vk::clear(false, true, 0, 0, 0, 1); else glClear(GL_DEPTH_BUFFER_BIT); }
inline void setDepthTest(bool on) { if (vk::usingVulkan()) vk::st().depthTest = on; else on ? glEnable(GL_DEPTH_TEST) : glDisable(GL_DEPTH_TEST); }
// Makes `unit` the active texture unit (what the next bind or upload applies to)
inline void selectTextureUnit(int unit) { if (vk::usingVulkan()) vk::st().activeUnit = unit; else glActiveTexture(GL_TEXTURE0 + unit); }
// Transitional: binds a texture somebody else still owns as a plain handle (the shared picture loader is not ported yet).
inline void bindNativeTexture(int unit, unsigned int handle) {
    if (vk::usingVulkan()) { vk::bindTextureUnit(0, unit, handle); return; }
    glActiveTexture(GL_TEXTURE0 + unit); glBindTexture(GL_TEXTURE_2D, handle);
}
inline void setDepthWrite(bool on) { if (vk::usingVulkan()) vk::st().depthWrite = on; else glDepthMask(on ? GL_TRUE : GL_FALSE); }

// ---- drawing ------------------------------------------------------------------------------

// A static list of triangles: floats in interleaved attributes (position, shade, ...). Uploaded in one go,
// drawn in one call. `attributes` lists, per shader input location, how many floats it has and where
// in the vertex it starts (in floats): {location, components, offsetFloats}.
struct VertexAttribute { int location; int components; int offsetFloats; };
struct VertexAttributeRaw { int location; int components; AttrType type; bool normalized; size_t byteOffset; };

class VertexBuffer {
public:
    VertexBuffer() = default;
    VertexBuffer(const VertexBuffer&) = delete;
    VertexBuffer& operator=(const VertexBuffer&) = delete;
    VertexBuffer(VertexBuffer&& o) noexcept { *this = std::move(o); }
    VertexBuffer& operator=(VertexBuffer&& o) noexcept {
        if (this != &o) {
            release();
            m_vao = o.m_vao; m_vbo = o.m_vbo; m_ebo = o.m_ebo; m_strideBytes = o.m_strideBytes; m_count = o.m_count; m_indexCount = o.m_indexCount;
            m_vk = std::move(o.m_vk);
            o.m_vao = o.m_vbo = o.m_ebo = 0; o.m_strideBytes = o.m_count = o.m_indexCount = 0; o.m_vk = vk::VB{};
        }
        return *this;
    }
    ~VertexBuffer() { release(); }

    // Index buffer: triangles drawn by index (a quad as 4 vertices + 6 indices). Call after setLayout.
    void setIndices(const unsigned int* indices, int count) {
        if (vk::usingVulkan()) { vk::vbSetIndices(m_vk, indices, count); m_indexCount = count; return; }
        glBindVertexArray(m_vao);
        if (!m_ebo) glGenBuffers(1, &m_ebo);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, m_ebo);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER, static_cast<GLsizeiptr>(count) * sizeof(unsigned int), indices, GL_STATIC_DRAW);
        glBindVertexArray(0);
        m_indexCount = count;
    }
    // `count` indices from the start of the index buffer, as triangles
    void drawIndexedTriangles(int count) const {
        if (vk::usingVulkan()) { vk::vbDrawIndexed(const_cast<vk::VB&>(m_vk), count); return; }
        glBindVertexArray(m_vao);
        glDrawElements(GL_TRIANGLES, count, GL_UNSIGNED_INT, nullptr);
        glBindVertexArray(0);
    }
    // `count` vertices from `first`, as separate line segments (two vertices each)
    void drawLines(int first, int count) const {
        if (vk::usingVulkan()) { vk::vbDraw(const_cast<vk::VB&>(m_vk), 1, first, count); return; }
        glBindVertexArray(m_vao);
        glDrawArrays(GL_LINES, first, count);
        glBindVertexArray(0);
    }

    void setLayout(int strideFloats, std::initializer_list<VertexAttribute> attributes) {
        if (vk::usingVulkan()) {
            std::vector<vk::VAttr> a;
            for (const auto& at : attributes) a.push_back({ at.location, vk::attrFormat(AttrType::Float, false, at.components), uint32_t(at.offsetFloats) * 4u });
            m_strideBytes = strideFloats * static_cast<int>(sizeof(float));
            vk::vbSetLayout(m_vk, m_strideBytes, a);
            return;
        }
        if (!m_vao) { glGenVertexArrays(1, &m_vao); glGenBuffers(1, &m_vbo); }
        glBindVertexArray(m_vao);
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        for (const auto& a : attributes) {
            glVertexAttribPointer(a.location, a.components, GL_FLOAT, GL_FALSE, strideFloats * sizeof(float),
                                  reinterpret_cast<void*>(static_cast<size_t>(a.offsetFloats) * sizeof(float)));
            glEnableVertexAttribArray(a.location);
        }
        glBindVertexArray(0);
        m_strideBytes = strideFloats * static_cast<int>(sizeof(float));
    }
    // Same as setLayout, for vertices packed with other types (the chunk meshes). The stride and offsets are in BYTES.
    void setLayoutBytes(int strideBytes, std::initializer_list<VertexAttributeRaw> attributes) {
        if (vk::usingVulkan()) {
            std::vector<vk::VAttr> a;
            for (const auto& at : attributes) a.push_back({ at.location, vk::attrFormat(at.type, at.normalized, at.components), uint32_t(at.byteOffset) });
            m_strideBytes = strideBytes;
            vk::vbSetLayout(m_vk, strideBytes, a);
            return;
        }
        if (!m_vao) { glGenVertexArrays(1, &m_vao); glGenBuffers(1, &m_vbo); }
        glBindVertexArray(m_vao);
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        for (const auto& a : attributes) {
            GLenum t = GL_FLOAT;
            switch (a.type) {
                case AttrType::Float: t = GL_FLOAT; break;
                case AttrType::UByte: t = GL_UNSIGNED_BYTE; break;
                case AttrType::Short: t = GL_SHORT; break;
                case AttrType::UShort: t = GL_UNSIGNED_SHORT; break;
                case AttrType::Half: t = GL_HALF_FLOAT; break;
            }
            glVertexAttribPointer(a.location, a.components, t, a.normalized ? GL_TRUE : GL_FALSE, strideBytes,
                                  reinterpret_cast<void*>(a.byteOffset));
            glEnableVertexAttribArray(a.location);
        }
        glBindVertexArray(0);
        m_strideBytes = strideBytes;
    }
    // Replaces the contents with raw bytes (a whole number of vertices of the layout's stride)
    void setDataBytes(const void* data, size_t bytes, bool stream = false) {
        if (vk::usingVulkan()) { vk::vbSetData(m_vk, data, bytes, stream); m_count = m_strideBytes > 0 ? static_cast<int>(bytes / static_cast<size_t>(m_strideBytes)) : 0; return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(bytes), data, stream ? GL_STREAM_DRAW : GL_STATIC_DRAW);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        m_count = m_strideBytes > 0 ? static_cast<int>(bytes / static_cast<size_t>(m_strideBytes)) : 0;
    }
    // Reserves `bytes` (dynamic: written to in pieces with updateBytes)
    void allocateBytes(size_t bytes) {
        if (vk::usingVulkan()) { vk::vbSetData(m_vk, nullptr, bytes, false); m_count = m_strideBytes > 0 ? static_cast<int>(bytes / static_cast<size_t>(m_strideBytes)) : 0; return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(bytes), nullptr, GL_DYNAMIC_DRAW);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        m_count = m_strideBytes > 0 ? static_cast<int>(bytes / static_cast<size_t>(m_strideBytes)) : 0;
    }
    void updateBytes(size_t byteOffset, const void* data, size_t bytes) {
        if (vk::usingVulkan()) { vk::vbUpdate(m_vk, byteOffset, data, bytes); return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferSubData(GL_ARRAY_BUFFER, static_cast<GLintptr>(byteOffset), static_cast<GLsizeiptr>(bytes), data);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
    }
    // Several ranges (first vertex, vertex count) in ONE call
    void drawTrianglesMulti(const int* firsts, const int* counts, int n) const {
        if (vk::usingVulkan()) { vk::vbDrawMulti(const_cast<vk::VB&>(m_vk), firsts, counts, n); return; }
        glBindVertexArray(m_vao);
        glMultiDrawArrays(GL_TRIANGLES, firsts, counts, n);
        glBindVertexArray(0);
    }
    bool valid() const { return vk::usingVulkan() ? m_vk.valid() : m_vao != 0; }
    // Replaces the contents (rarely: the data is static between rebuilds).
    // `stream`: the data is replaced every frame (a hint to the driver).
    void setData(const float* data, size_t floatCount, bool stream = false) {
        if (vk::usingVulkan()) { vk::vbSetData(m_vk, data, floatCount * sizeof(float), stream); m_count = m_strideBytes > 0 ? static_cast<int>(floatCount * sizeof(float) / static_cast<size_t>(m_strideBytes)) : 0; return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferData(GL_ARRAY_BUFFER, floatCount * sizeof(float), data, stream ? GL_STREAM_DRAW : GL_STATIC_DRAW);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        m_count = m_strideBytes > 0 ? static_cast<int>(floatCount * sizeof(float) / static_cast<size_t>(m_strideBytes)) : 0;
    }
    // Reserves room for `floatCount` floats without filling them (then updateData() writes into it).
    void allocate(size_t floatCount, bool stream = true) {
        if (vk::usingVulkan()) { vk::vbSetData(m_vk, nullptr, floatCount * sizeof(float), stream); m_count = m_strideBytes > 0 ? static_cast<int>(floatCount * sizeof(float) / static_cast<size_t>(m_strideBytes)) : 0; return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferData(GL_ARRAY_BUFFER, floatCount * sizeof(float), nullptr, stream ? GL_STREAM_DRAW : GL_STATIC_DRAW);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        m_count = m_strideBytes > 0 ? static_cast<int>(floatCount * sizeof(float) / static_cast<size_t>(m_strideBytes)) : 0;
    }
    // Overwrites `floatCount` floats starting at float `floatOffset` (inside what allocate()/setData() made).
    void updateData(size_t floatOffset, const float* data, size_t floatCount) {
        if (vk::usingVulkan()) { vk::vbUpdate(m_vk, floatOffset * sizeof(float), data, floatCount * sizeof(float)); return; }
        glBindBuffer(GL_ARRAY_BUFFER, m_vbo);
        glBufferSubData(GL_ARRAY_BUFFER, floatOffset * sizeof(float), floatCount * sizeof(float), data);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
    }
    int vertexCount() const { return m_count; }
    void drawTriangles() const { drawTriangles(0, m_count); }
    // `count` vertices from vertex `first`
    void drawTriangles(int first, int count) const {
        if (vk::usingVulkan()) { vk::vbDraw(const_cast<vk::VB&>(m_vk), 0, first, count); return; }
        glBindVertexArray(m_vao);
        glDrawArrays(GL_TRIANGLES, first, count);
        glBindVertexArray(0);
    }
    void abandon() { m_vao = m_vbo = m_ebo = 0; m_vk = vk::VB{}; }
    void release() {
        if (vk::usingVulkan()) { vk::vbRelease(m_vk); m_indexCount = 0; return; }
        if (m_vbo) glDeleteBuffers(1, &m_vbo);
        if (m_ebo) glDeleteBuffers(1, &m_ebo);
        if (m_vao) glDeleteVertexArrays(1, &m_vao);
        m_vbo = m_vao = m_ebo = 0;
        m_indexCount = 0;
    }

private:
    GLuint m_vao = 0, m_vbo = 0, m_ebo = 0;
    int m_strideBytes = 0, m_count = 0, m_indexCount = 0;
    vk::VB m_vk;
};

// Remembers EVERYTHING a UI pass might disturb (program, vertex array, array buffer, bound 2D / 2D-array texture on unit 0,
// the active texture unit, blend function, depth func and mask, depth/cull/blend/scissor switches) and puts it all back
// when it goes out of scope. (On Vulkan: the whole state struct.)
class FullStateGuard {
public:
    FullStateGuard() {
        if (vk::usingVulkan()) { m_vk = vk::st(); return; }
        glGetIntegerv(GL_CURRENT_PROGRAM, &program);
        glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vao);
        glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &arrayBuffer);
        glGetIntegerv(GL_ACTIVE_TEXTURE, &activeTex);
        glActiveTexture(GL_TEXTURE0);
        glGetIntegerv(GL_TEXTURE_BINDING_2D_ARRAY, &tex2DArray);
        glGetIntegerv(GL_TEXTURE_BINDING_2D, &tex2D);
        glGetIntegerv(GL_BLEND_SRC_RGB, &blendSrcRGB);
        glGetIntegerv(GL_BLEND_DST_RGB, &blendDstRGB);
        glGetIntegerv(GL_BLEND_SRC_ALPHA, &blendSrcA);
        glGetIntegerv(GL_BLEND_DST_ALPHA, &blendDstA);
        depth   = glIsEnabled(GL_DEPTH_TEST);
        cull    = glIsEnabled(GL_CULL_FACE);
        blend   = glIsEnabled(GL_BLEND);
        scissor = glIsEnabled(GL_SCISSOR_TEST);
        glGetIntegerv(GL_DEPTH_FUNC, &depthFunc);
        glGetBooleanv(GL_DEPTH_WRITEMASK, &depthMask);
    }
    FullStateGuard(const FullStateGuard&) = delete;
    FullStateGuard& operator=(const FullStateGuard&) = delete;
    ~FullStateGuard() {
        if (vk::usingVulkan()) {
            vk::GfxState& g = vk::st();
            for (int i = 0; i < 4; ++i) m_vk.vp[i] = g.vp[i];   // (the viewport was never part of what this guards)
            g = m_vk;
            return;
        }
        glUseProgram(program);
        glBindVertexArray(vao);
        glBindBuffer(GL_ARRAY_BUFFER, arrayBuffer);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D_ARRAY, tex2DArray);
        glBindTexture(GL_TEXTURE_2D, tex2D);
        glActiveTexture(activeTex);
        glBlendFuncSeparate(blendSrcRGB, blendDstRGB, blendSrcA, blendDstA);
        glDepthFunc(depthFunc);
        glDepthMask(depthMask);
        depth   ? glEnable(GL_DEPTH_TEST)   : glDisable(GL_DEPTH_TEST);
        cull    ? glEnable(GL_CULL_FACE)    : glDisable(GL_CULL_FACE);
        blend   ? glEnable(GL_BLEND)        : glDisable(GL_BLEND);
        scissor ? glEnable(GL_SCISSOR_TEST) : glDisable(GL_SCISSOR_TEST);
    }
private:
    GLint program = 0, vao = 0, arrayBuffer = 0, activeTex = 0, tex2DArray = 0, tex2D = 0;
    GLint depthFunc = GL_LESS;
    GLint blendSrcRGB = 0, blendDstRGB = 0, blendSrcA = 0, blendDstA = 0;
    GLboolean depth = GL_FALSE, cull = GL_FALSE, blend = GL_FALSE, scissor = GL_FALSE;
    GLboolean depthMask = GL_TRUE;
    vk::GfxState m_vk;
};

// The layout of block / item icon vertices (what the world's block shader reads): position(3), normal(3), uv(2),
// then five single floats (layer, shade, ...): 13 floats per vertex, attributes 0..7.
inline void setVoxelIconLayout(VertexBuffer& b) {
    b.setLayout(13, { {0, 3, 0}, {1, 3, 3}, {2, 2, 6}, {3, 1, 8}, {4, 1, 9}, {5, 1, 10}, {6, 1, 11}, {7, 1, 12} });
}

// One triangle that covers the whole target. The vertex shader makes the corners itself from
// gl_VertexID, so there is no vertex data (the OpenGL core profile still needs a VAO bound).
class FullscreenPass {
public:
    FullscreenPass() = default;
    FullscreenPass(const FullscreenPass&) = delete;
    FullscreenPass& operator=(const FullscreenPass&) = delete;
    ~FullscreenPass() { if (m_vao) glDeleteVertexArrays(1, &m_vao); }
    void abandon() { m_vao = 0; }   // (the window's context is gone: forget it without freeing)
    void begin() { if (vk::usingVulkan()) return; if (!m_vao) glGenVertexArrays(1, &m_vao); glBindVertexArray(m_vao); }
    void draw() const { if (vk::usingVulkan()) vk::drawFullscreenTriangle(); else glDrawArrays(GL_TRIANGLES, 0, 3); }
    void end() const { if (!vk::usingVulkan()) glBindVertexArray(0); }
private:
    GLuint m_vao = 0;
};

// ---- by-handle objects (programs, pictures) and loose commands -------------------------------
// Older code hands programs and pictures around as plain unsigned ints ("handles"). They are an
// OpenGL name today and a table index on a backend that has no such names; either way they are
// opaque: create, bind, delete through these, never interpret the number.

// Compiles + links; 0 (and a message on stderr) if the driver refuses.
inline unsigned int createProgramHandle(const char* name, const char* vertexSrc, const char* fragmentSrc) {
    Program p;
    if (!p.create(name, vertexSrc, fragmentSrc)) return 0;
    const unsigned int id = p.nativeGL();
    p.abandon();   // the caller owns it now
    return id;
}
// The biggest 3D picture side the card takes
inline int maxTexture3DSize() {
    if (vk::usingVulkan()) return int(vk::S().props.limits.maxImageDimension3D);
    GLint v = 0; glGetIntegerv(GL_MAX_3D_TEXTURE_SIZE, &v); return static_cast<int>(v);
}
// Waits until the card has finished everything asked of it so far (for timing; never in a normal frame)
inline void waitForGpu() { if (vk::usingVulkan()) vk::waitForGpu(); else glFinish(); }
inline void useProgram(unsigned int handle) { if (vk::usingVulkan()) vk::useProgram(handle); else glUseProgram(handle); }
inline void deleteProgramHandle(unsigned int& handle) {
    if (!handle) return;
    if (vk::usingVulkan()) vk::programDestroy(handle); else { glDeleteProgram(handle); handle = 0; }
}

// The block texture atlas: a stack of w x h RGBA8 layers, nearest, repeating. v86: with a full mip chain (made on the CPU for each
// layer in updateNativeTextureArrayLayer); it is only sampled while Anisotropic Filtering is on (setTextureArrayAnisotropy).
inline int mipLevelsFor(int w, int h) {
    int n = 1;
    while (w > 1 || h > 1) { w = w > 1 ? w / 2 : 1; h = h > 1 ? h / 2 : 1; ++n; }
    return n;
}
// One mip level from the one above it: 2x2 averages, colours weighted by alpha. Where any of the four is mostly solid the alpha
// stays the strongest of them, so cut-out pictures (leaves, plants, grids) do not fade away with distance.
inline void mipDownRGBA8(const unsigned char* s, int w, int h, unsigned char* d) {
    const int nw = w > 1 ? w / 2 : 1, nh = h > 1 ? h / 2 : 1;
    for (int y = 0; y < nh; ++y) for (int x = 0; x < nw; ++x) {
        float r = 0, g = 0, b = 0, sa = 0; int amax = 0;
        for (int j = 0; j < 2; ++j) for (int i = 0; i < 2; ++i) {
            const int sx = (2 * x + i < w) ? 2 * x + i : w - 1, sy = (2 * y + j < h) ? 2 * y + j : h - 1;
            const unsigned char* p = s + (size_t(sy) * w + sx) * 4;
            r += p[0] * p[3]; g += p[1] * p[3]; b += p[2] * p[3]; sa += p[3]; if (p[3] > amax) amax = p[3];
        }
        unsigned char* o = d + (size_t(y) * nw + x) * 4;
        if (sa > 0) { o[0] = (unsigned char)(r / sa + 0.5f); o[1] = (unsigned char)(g / sa + 0.5f); o[2] = (unsigned char)(b / sa + 0.5f); }
        else { o[0] = o[1] = o[2] = 0; }
        o[3] = amax >= 128 ? (unsigned char)amax : (unsigned char)(sa / 4 + 0.5f);
    }
}
inline unsigned int createNativeTextureArray(int w, int h, int layers) {
    const int levels = mipLevelsFor(w, h);
    if (vk::usingVulkan()) {
        const unsigned idx = vk::createImage(1, w, h, layers, VK_FORMAT_R8G8B8A8_UNORM, false, 0, 0, levels);
        vk::setImageSampling(idx, 0, 1, 1, 0);
        return idx;
    }
    GLuint t = 0;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D_ARRAY, t);
    for (int l = 0, lw = w, lh = h; l < levels; ++l, lw = lw > 1 ? lw / 2 : 1, lh = lh > 1 ? lh / 2 : 1)
        glTexImage3D(GL_TEXTURE_2D_ARRAY, l, GL_RGBA8, lw, lh, layers, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_BASE_LEVEL, 0);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MAX_LEVEL, levels - 1);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_S, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_WRAP_T, GL_REPEAT);
    return t;
}
inline void updateNativeTextureArrayLayer(unsigned int handle, int layer, int w, int h, const unsigned char* rgba) {
    const int levels = mipLevelsFor(w, h);
    if (!vk::usingVulkan()) { glBindTexture(GL_TEXTURE_2D_ARRAY, handle); glPixelStorei(GL_UNPACK_ALIGNMENT, 1); }
    std::vector<unsigned char> cur(rgba, rgba + size_t(w) * h * 4), next;
    for (int l = 0, lw = w, lh = h; l < levels; ++l) {
        if (vk::usingVulkan()) vk::uploadImageBox(handle, 0, 0, 0, layer, lw, lh, 1, cur.data(), size_t(lw) * lh * 4, 0, 0, l);
        else glTexSubImage3D(GL_TEXTURE_2D_ARRAY, l, 0, 0, layer, lw, lh, 1, GL_RGBA, GL_UNSIGNED_BYTE, cur.data());
        if (lw == 1 && lh == 1) break;
        const int nw = lw > 1 ? lw / 2 : 1, nh = lh > 1 ? lh / 2 : 1;
        next.assign(size_t(nw) * nh * 4, 0);
        mipDownRGBA8(cur.data(), lw, lh, next.data());
        cur.swap(next); lw = nw; lh = nh;
    }
}
// Settings > Video > Anisotropic Filtering. level: 0 = off (the block picture as it always was: nearest, no mips), else 2, 4, 8 or 16
// (what the card allows). On: far-off and steep block faces are sampled through the mip chain, sharp along the view direction.
inline int maxAnisotropy() {
    if (vk::usingVulkan()) return vk::S().anisoOk ? int(vk::S().anisoMax) : 1;
    static int cached = -1;
    if (cached < 0) {
        cached = 1;
        const char* ext = reinterpret_cast<const char*>(glGetString(GL_EXTENSIONS));
        GLint nExt = 0; glGetIntegerv(0x821D /*GL_NUM_EXTENSIONS*/, &nExt);
        bool has = ext && std::strstr(ext, "GL_EXT_texture_filter_anisotropic");
        for (GLint i = 0; i < nExt && !has; ++i) {
            const char* e = reinterpret_cast<const char*>(glGetStringi(GL_EXTENSIONS, GLuint(i)));
            if (e && (std::strcmp(e, "GL_EXT_texture_filter_anisotropic") == 0 || std::strcmp(e, "GL_ARB_texture_filter_anisotropic") == 0)) has = true;
        }
        if (has) { GLfloat m = 1.0f; glGetFloatv(0x84FF /*GL_MAX_TEXTURE_MAX_ANISOTROPY*/, &m); cached = m < 1.0f ? 1 : int(m); glGetError(); }
    }
    return cached;
}
inline void setTextureArrayAnisotropy(unsigned int handle, int level) {
    if (vk::usingVulkan()) { vk::setAnisotropy(level); return; }
    if (!handle) return;
    glBindTexture(GL_TEXTURE_2D_ARRAY, handle);
    if (level <= 0) {
        glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        if (maxAnisotropy() > 1) glTexParameterf(GL_TEXTURE_2D_ARRAY, 0x84FE /*GL_TEXTURE_MAX_ANISOTROPY*/, 1.0f);
        return;
    }
    glTexParameteri(GL_TEXTURE_2D_ARRAY, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    if (maxAnisotropy() > 1) glTexParameterf(GL_TEXTURE_2D_ARRAY, 0x84FE, float(level < maxAnisotropy() ? level : maxAnisotropy()));
}
inline void deleteNativeTextureArray(unsigned int& handle) { deleteNativeTexture(handle); }
// The most layers one array texture can have
inline int maxArrayTextureLayers() {
    if (vk::usingVulkan()) return int(vk::S().props.limits.maxImageArrayLayers);
    GLint v = 256; glGetIntegerv(GL_MAX_ARRAY_TEXTURE_LAYERS, &v); return static_cast<int>(v);
}
// (Re)makes a picture of w x h RGBA8 pixels under an existing handle (0: makes a new handle). Nearest, clamped.
inline unsigned int uploadNativeTextureRGBA8(unsigned int handle, int w, int h, const unsigned char* pixels) {
    Texture2D t;
    t.uploadRGBA8(w, h, pixels, Filter::Nearest, Wrap::Clamp);
    const unsigned int fresh = t.detach();
    if (handle) { unsigned int old = handle; deleteNativeTexture(old); }
    return fresh;
}
// A w x h table of 4 floats a texel (nearest, clamped) as a handle
inline unsigned int createNativeTextureRGBA32F(int w, int h, const float* texels) {
    Texture2D t;
    t.uploadRGBA32F(w, h, texels);
    return t.detach();
}
inline void updateNativeTextureRGBA32F(unsigned int handle, int w, int h, const float* texels) {
    if (vk::usingVulkan()) { vk::uploadImageBox(handle, 0, 0, 0, 0, w, h, 1, texels, size_t(w) * h * 16, 0, 0); return; }
    glBindTexture(GL_TEXTURE_2D, handle);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, w, h, GL_RGBA, GL_FLOAT, texels);
}

// Clears the target being drawn to (colour and/or depth)
inline void clear(bool color, bool depth, float r, float g, float b, float a) {
    if (vk::usingVulkan()) { vk::clear(color, depth, r, g, b, a); return; }
    if (color) glClearColor(r, g, b, a);
    glClear((color ? GL_COLOR_BUFFER_BIT : 0) | (depth ? GL_DEPTH_BUFFER_BIT : 0));
}
// Width of lines drawn with drawLines (drivers may only do 1)
inline void setLineWidth(float w) { if (vk::usingVulkan()) vk::st().lineWidth = w; else glLineWidth(w); }
// The mirror's cut plane: while on, what the vertex shader puts in clip distance 0 hides what is behind it
inline void setClipPlane(bool on) { if (vk::usingVulkan()) vk::st().clipPlane = on; else on ? glEnable(GL_CLIP_DISTANCE0) : glDisable(GL_CLIP_DISTANCE0); }
// Reads the picture on screen, as RGB with the bottom row first (what glReadPixels gives)
inline bool readScreenRGB(int w, int h, unsigned char* out) {
    if (vk::usingVulkan()) return vk::readScreenRGB(w, h, out);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, w, h, GL_RGB, GL_UNSIGNED_BYTE, out);
    return true;
}
// Vsync (1 frame per screen refresh) or not
inline void setVsync(bool on) { if (vk::usingVulkan()) vk::S().vsync = on; else glfwSwapInterval(on ? 1 : 0); }
inline void presentFrame(GLFWwindow* window) { if (vk::usingVulkan()) vk::present(); else glfwSwapBuffers(window); }
// What the graphics card and driver call themselves
inline std::string driverVendor() {
    if (vk::usingVulkan()) return vk::S().vendor;
    const char* s = reinterpret_cast<const char*>(glGetString(GL_VENDOR)); return s ? s : "";
}
inline std::string driverRenderer() {
    if (vk::usingVulkan()) return vk::S().renderer;
    const char* s = reinterpret_cast<const char*>(glGetString(GL_RENDERER)); return s ? s : "";
}
inline std::string driverVersion() {
    if (vk::usingVulkan()) return vk::S().version;
    const char* s = reinterpret_cast<const char*>(glGetString(GL_VERSION)); return s ? s : "";
}
inline const char* apiName() { return vk::usingVulkan() ? "Vulkan" : "OpenGL"; }

// ---- choosing the graphics API and making the window ------------------------------------------
// Which API to start with: "opengl" (the default), "vulkan", or "auto" (OpenGL for now: Vulkan is opt-in until it has had more
// testing on real cards). Order of precedence: --renderer on the command line, BS_RENDERER, then `renderer = ...` in settings.txt.
inline std::string& requestedApi() { static std::string r = "opengl"; return r; }
inline void chooseApi(int argc, char** argv, const std::string& settingsPath) {
    std::string pick;
    { bsvfs::ifstream in(settingsPath); std::string line;
      while (std::getline(in, line)) {
          if (line.empty() || line[0] == '#') continue;
          const size_t eq = line.find('=');
          if (eq == std::string::npos) continue;
          std::string k = line.substr(0, eq), v = line.substr(eq + 1);
          auto trim = [](std::string& t) { size_t a = t.find_first_not_of(" \t\r"), b = t.find_last_not_of(" \t\r"); t = a == std::string::npos ? "" : t.substr(a, b - a + 1); };
          trim(k); trim(v);
          if (k == "renderer") pick = v;
      } }
    if (const char* e = std::getenv("BS_RENDERER")) if (*e) pick = e;
    for (int i = 1; i + 1 < argc; ++i) if (std::string(argv[i]) == "--renderer") pick = argv[i + 1];
    for (auto& c : pick) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    requestedApi() = (pick == "vulkan" || pick == "1") ? "vulkan" : "opengl";   // ("1" / "0": what the Settings screen saves)
}
inline void windowHintsForApi() {
    glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 3);
    glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 3);
    glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_CORE_PROFILE);
}
// Makes the window with the API asked for; if Vulkan was asked for and cannot start (no driver, too old, ...) a fresh OpenGL window is
// made instead and a line on stderr says why.
inline GLFWwindow* createWindow(int w, int h, const char* title) {
    if (requestedApi() == "vulkan") {
        glfwWindowHint(GLFW_CLIENT_API, GLFW_NO_API);
        GLFWwindow* win = glfwCreateWindow(w, h, title, nullptr, nullptr);
        if (win && vk::init(win)) return win;
        std::cerr << "[Graphics] Vulkan could not start (" << (vk::S().failReason.empty() ? "window failed" : vk::S().failReason) << "): using OpenGL instead" << std::endl;
        if (win) glfwDestroyWindow(win);
        vk::S().active = false; vk::S().alive = false;
        glfwDefaultWindowHints();
    }
    windowHintsForApi();
    return glfwCreateWindow(w, h, title, nullptr, nullptr);
}
inline bool initGraphicsOnWindow(GLFWwindow* window) {
    if (vk::usingVulkan()) return true;   // (started by createWindow)
    glfwMakeContextCurrent(window);
    glfwSwapInterval(1);
    return gladLoadGLLoader(reinterpret_cast<GLADloadproc>(glfwGetProcAddress)) != 0;
}
// Frees the graphics API's own objects (before the window goes). OpenGL needs nothing: the context dies with the window.
// Called before the window closes. Some objects live in globals and are destroyed after main() returns, when OpenGL
// (and with it the driver's library) has gone: from here on their "delete" calls do nothing.
inline void APIENTRY ignoreDelete(GLsizei, const GLuint*) {}
inline void APIENTRY ignoreDeleteOne(GLuint) {}
inline void shutdownGraphics() {
    if (vk::usingVulkan()) { vk::shutdown(); return; }
    glad_glDeleteBuffers = ignoreDelete; glad_glDeleteTextures = ignoreDelete; glad_glDeleteVertexArrays = ignoreDelete;
    glad_glDeleteFramebuffers = ignoreDelete; glad_glDeleteProgram = ignoreDeleteOne; glad_glDeleteShader = ignoreDeleteOne;
}

// Driver debug messages (the first few of each kind) on stderr, if the driver has them
inline void APIENTRY driverDebugReport(GLenum, GLenum type, GLuint id, GLenum, GLsizei, const GLchar* message, const void*) {
    if (type != 0x824C /* GL_DEBUG_TYPE_ERROR */) return;
    static std::unordered_map<GLuint, int> seen;
    if (++seen[id] > 3 || seen.size() > 40) return;
    std::cerr << "[GL] " << message << std::endl;
}
inline void installDriverDiagnostics() {
    if (vk::usingVulkan()) return;   // (the validation layer does this job: BS_VK_VALIDATION=1)
    typedef void (APIENTRY* DebugProc)(GLenum, GLenum, GLuint, GLenum, GLsizei, const GLchar*, const void*);
    typedef void (APIENTRY* DebugCallbackFn)(DebugProc callback, const void* userParam);
    auto cb = reinterpret_cast<DebugCallbackFn>(glfwGetProcAddress("glDebugMessageCallback"));
    if (!cb) cb = reinterpret_cast<DebugCallbackFn>(glfwGetProcAddress("glDebugMessageCallbackARB"));
    if (!cb) return;
    glEnable(0x92E0);   // GL_DEBUG_OUTPUT
    glEnable(0x8242);   // GL_DEBUG_OUTPUT_SYNCHRONOUS: reported during the call that failed
    cb(driverDebugReport, nullptr);
    while (glGetError() != GL_NO_ERROR) {}
}
inline unsigned int currentProgram() {
    if (vk::usingVulkan()) return vk::st().program;
    GLint p = 0; glGetIntegerv(GL_CURRENT_PROGRAM, &p); return static_cast<unsigned int>(p);
}
// A picture handle with nothing in it yet (fill it with uploadNativeTextureRGBA8Into)
inline unsigned int newNativeTextureHandle() {
    if (vk::usingVulkan()) return vk::createImage(0, 1, 1, 1, VK_FORMAT_R8G8B8A8_UNORM, false, 1);
    GLuint t = 0; glGenTextures(1, &t); return t;
}
inline void uploadNativeTextureRGBA8Into(unsigned int handle, int w, int h, const unsigned char* pixels) {
    if (vk::usingVulkan()) {
        vk::createImage(0, w, h, 1, VK_FORMAT_R8G8B8A8_UNORM, false, 1, handle);
        vk::setImageSampling(handle, 0, 0, 0, 0);
        if (pixels) vk::uploadImageBox(handle, 0, 0, 0, 0, w, h, 1, pixels, size_t(w) * h * 4, 0, 0);
        return;
    }
    glBindTexture(GL_TEXTURE_2D, handle);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
}
inline void clearDriverErrors() { if (!vk::usingVulkan()) while (glGetError() != GL_NO_ERROR) {} }
inline unsigned int pendingDriverError() { return vk::usingVulkan() ? 0u : glGetError(); }


// The graphics card's own time for one stretch of drawing: begin() ... end(). The result of a stretch arrives a few
// frames later (end() returns the oldest finished one in milliseconds, or -1), so nothing waits on the card.
class GpuTimerQuery {
public:
    void begin() {
        if (vk::usingVulkan()) { m_vk.begin(); return; }
        if (!fn()) return;
        if (!q[0]) glGenQueries(kRing, q);
        if (busy[head]) return;                     // (no free query: skip this frame's sample)
        glBeginQuery(0x88BF /* GL_TIME_ELAPSED */, q[head]);
        open = true;
    }
    double end() {
        if (vk::usingVulkan()) return m_vk.end();
        if (!fn() || !open) return poll();
        glEndQuery(0x88BF);
        busy[head] = true;
        head = (head + 1) % kRing;
        open = false;
        return poll();
    }
private:
    // (this glad build has no ARB_timer_query: the one function needed is looked up by hand)
    using PfnGetQueryU64 = void (APIENTRY*)(GLuint, GLenum, unsigned long long*);
    static PfnGetQueryU64 fn() {
        static PfnGetQueryU64 f = reinterpret_cast<PfnGetQueryU64>(glfwGetProcAddress("glGetQueryObjectui64v"));
        return f;
    }
    double poll() {
        double r = -1.0;
        for (int i = 0; i < kRing; ++i) {
            const int k = (head + i) % kRing;
            if (!busy[k]) continue;
            GLuint ok = 0;
            glGetQueryObjectuiv(q[k], GL_QUERY_RESULT_AVAILABLE, &ok);
            if (!ok) continue;
            unsigned long long ns = 0;
            if (auto f = fn()) f(q[k], GL_QUERY_RESULT, &ns);
            busy[k] = false;
            r = double(ns) / 1.0e6;
        }
        return r;
    }
    static constexpr int kRing = 4;
    GLuint q[kRing] = {0, 0, 0, 0};
    bool busy[kRing] = {false, false, false, false};
    int head = 0;
    bool open = false;
    vk::GpuTimer m_vk;
};

} // namespace rhi
