// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Shader packs: a folder or .zip in shaderpacks/ (or a game's own games/<game>/shaderpacks/) whose shaders run over
// the finished 3D picture, before the HUD. The player chooses one. See docs/SHADER_PACKS.md. Header only.
#pragma once
#include "Vfs.h"   // v44: the game pack

#include "ModPackage.h"
#include "ShaderCompile.h"
#include "ShaderPackWorld.h"
#include "rhi/Rhi.h"

#include <algorithm>
#include <cstdlib>
#include <deque>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

namespace shaderpacks {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

constexpr int kMaxPasses = 4, kMaxOptions = 16;

struct Option {
    std::string id, label;
    bool toggle = false;
    float min = 0.0f, max = 1.0f, def = 0.0f, value = 0.0f;
};

struct Info {
    std::string id, title, author, description, version, source;   // source: "" = shaderpacks/, else the game's name
    fs::path path;
    std::vector<std::string> passes;
    std::vector<Option> options;
    int lighting = 0;                       // 1 = needs shadows (at least Shaders Low), 2 = needs High
    bool waving = false, water = false, shadows = false;      // which world files it has
};

inline std::string trimmed(std::string s) {
    s.erase(0, s.find_first_not_of(" \t\r"));
    const size_t e = s.find_last_not_of(" \t\r");
    s.erase(e == std::string::npos ? 0 : e + 1);
    return s;
}

inline bool safeName(const std::string& n) {
    if (n.empty() || n[0] == '.' || n.find("..") != std::string::npos) return false;
    for (const char c : n) if (c == '/' || c == '\\' || c == ':') return false;
    return true;
}

inline bool isOptionId(const std::string& n) {
    if (n.empty() || n.size() > 32) return false;
    for (const char c : n) if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '_')) return false;
    return true;
}

inline bool readText(const fs::path& file, std::string& out) {
    bsvfs::ifstream in(file, std::ios::binary);
    if (!in) return false;
    std::ostringstream s;
    s << in.rdbuf();
    out = s.str();
    return out.size() <= 256 * 1024;
}

// pack.conf: title, author, description, version, passes = a.glsl, b.glsl,
// option.<id> = Label | min | max | default,  toggle.<id> = Label | on
inline bool readInfo(const fs::path& dir, Info& p) {
    bsvfs::ifstream in(dir / "pack.conf");
    std::error_code ec;
    p.waving = fs::exists(dir / "waving.glsl", ec);
    p.water = fs::exists(dir / "water.glsl", ec);
    p.shadows = fs::exists(dir / "shadows.glsl", ec);
    if (p.shadows) p.lighting = 1;
    if (!in && !fs::exists(dir / "effect.glsl", ec) && !p.waving && !p.water && !p.shadows) return false;
    p.id = dir.filename().string();
    p.path = dir;
    std::string line;
    while (in && std::getline(in, line)) {
        const size_t eq = line.find('=');
        if (line.empty() || line[0] == '#' || eq == std::string::npos) continue;
        const std::string key = trimmed(line.substr(0, eq)), value = trimmed(line.substr(eq + 1));
        std::vector<std::string> parts;
        std::stringstream ss(value);
        const bool isOption = key.rfind("option.", 0) == 0, isToggle = key.rfind("toggle.", 0) == 0;
        for (std::string part; std::getline(ss, part, isOption || isToggle ? '|' : ',');) parts.push_back(trimmed(part));
        if (key == "title") p.title = value;
        else if (key == "author") p.author = value;
        else if (key == "description") p.description = value;
        else if (key == "version") p.version = value;
        else if (key == "lighting") p.lighting = value == "high" ? 2 : (value == "low" ? 1 : 0);
        else if (key == "passes") {
            for (const auto& f : parts) if (safeName(f) && static_cast<int>(p.passes.size()) < kMaxPasses) p.passes.push_back(f);
        } else if ((isOption || isToggle) && static_cast<int>(p.options.size()) < kMaxOptions) {
            Option o;
            o.id = key.substr(7);
            if (!isOptionId(o.id) || parts.empty()) continue;
            o.label = parts[0];
            o.toggle = isToggle;
            if (isToggle) o.def = (parts.size() > 1 && (parts[1] == "on" || parts[1] == "true" || parts[1] == "1")) ? 1.0f : 0.0f;
            else {
                if (parts.size() < 4) continue;
                o.min = std::strtof(parts[1].c_str(), nullptr);
                o.max = std::strtof(parts[2].c_str(), nullptr);
                o.def = std::strtof(parts[3].c_str(), nullptr);
                if (!(o.max > o.min)) continue;
                o.def = std::clamp(o.def, o.min, o.max);
            }
            o.value = o.def;
            p.options.push_back(o);
        }
    }
    if (p.title.empty()) p.title = p.id;
    // (a pack that only changes the world needs no pass over the picture)
    if (p.passes.empty() && (fs::exists(dir / "effect.glsl", ec) || (!p.waving && !p.water && !p.shadows))) p.passes.push_back("effect.glsl");
    return true;
}

// shaderpacks/<name>.zip -> shaderpacks/<name>/, once: only the shaders and the pack's notes
inline void unpackZips(const fs::path& root) {
    std::error_code ec;
    std::vector<fs::path> zips;
    for (fs::directory_iterator d(root, ec), end; !ec && d != end; d.increment(ec))
        if (modpkg::lower(d->path().extension().string()) == ".zip") zips.push_back(d->path());
    for (const fs::path& zip : zips) {
        const fs::path to = root / zip.stem();
        if (zip.stem().empty() || fs::exists(to, ec)) continue;
        std::string bytes;
        if (!modpkg::readWholeFile(zip, bytes, 16u * 1024 * 1024)) continue;
        const modpkg::Zip z = modpkg::openZip(bytes);
        if (!z.error.empty()) { std::cerr << "[ShaderPack] " << zip.string() << ": " << z.error << std::endl; continue; }
        for (const modpkg::Entry& e : z.entries) {
            // the files at the top of the pack, or of the one folder it was zipped in
            const std::string name = e.name.substr(e.name.find('/') == std::string::npos ? 0 : e.name.find('/') + 1);
            const std::string low = modpkg::lower(name);
            const bool wanted = low == "pack.conf" || (low.size() > 5 && low.compare(low.size() - 5, 5, ".glsl") == 0);
            if (!wanted || !safeName(name) || e.usize > 256u * 1024) continue;
            try {
                const std::string data = modpkg::extractEntry(z, e);
                fs::create_directories(to, ec);
                std::ofstream o(to / name, std::ios::binary);
                o.write(data.data(), static_cast<std::streamsize>(data.size()));
            } catch (const std::exception& ex) { std::cerr << "[ShaderPack] " << zip.string() << ": " << ex.what() << std::endl; }
        }
    }
}

inline fs::path root() {
    if (!fs::exists("shaderpacks") && fs::exists("../../shaderpacks")) return fs::path("../../shaderpacks");
    return fs::path("shaderpacks");
}

// The player's packs, then the ones the game brought
inline std::vector<Info> list(const std::string& game) {
    std::vector<Info> out;
    std::error_code ec;
    fs::create_directories(root(), ec);
    unpackZips(root());
    auto scan = [&](const fs::path& dir, const std::string& source) {
        std::vector<Info> found;
        for (fs::directory_iterator d(dir, ec), end; !ec && d != end; d.increment(ec)) {
            std::error_code e2;
            Info p;
            if (!d->is_directory(e2) || !readInfo(d->path(), p)) continue;
            p.source = source;
            if (!source.empty()) p.id = source + ":" + p.id;
            found.push_back(std::move(p));
        }
        ec.clear();
        std::sort(found.begin(), found.end(), [](const Info& a, const Info& b) { return a.title < b.title; });
        out.insert(out.end(), found.begin(), found.end());
    };
    scan(root(), "");
    if (safeName(game)) scan(fs::path("games") / game / "shaderpacks", game);
    return out;
}

// ---- the shader around a pack's text --------------------------------------------------------------------------------
// The same names on both renderers: only how they are declared differs.
inline std::string vertexText(bool vulkan) {
    const std::string body =
        "const vec2 P[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));\n";
    if (vulkan)
        return "#version 450\n" + body + "layout(location = 0) out vec2 bs_uv;\n"
               "void main() { vec2 p = P[gl_VertexIndex]; bs_uv = p * 0.5 + 0.5; gl_Position = vec4(p, 0.0, 1.0); }\n";
    return "#version 330 core\n" + body + "out vec2 bs_uv;\n"
           "void main() { vec2 p = P[gl_VertexID]; bs_uv = p * 0.5 + 0.5; gl_Position = vec4(p, 0.0, 1.0); }\n";
}

inline std::string fragmentText(bool vulkan, const std::string& source, const std::vector<Option>& options) {
    std::string s;
    if (vulkan)
        s = "#version 450\n"
            "layout(std140, set = 0, binding = 0) uniform BsBlock { vec4 bs_a; vec4 bs_b; vec4 bs_opt[4]; vec4 bs_c; };\n"
            "layout(set = 1, binding = 0) uniform sampler2D bs_depth;\n"
            "layout(set = 1, binding = 1) uniform sampler2D bs_original;\n"
            "layout(set = 1, binding = 2) uniform sampler2D bs_scene;\n"
            "layout(set = 1, binding = 3) uniform sampler2D bs_hand;\n"
            "layout(location = 0) in vec2 bs_uv;\nlayout(location = 0) out vec4 bs_color;\n";
    else
        s = "#version 330 core\n"
            "uniform vec4 bs_a; uniform vec4 bs_b; uniform vec4 bs_opt[4]; uniform vec4 bs_c;\n"
            "uniform sampler2D bs_depth; uniform sampler2D bs_original; uniform sampler2D bs_scene; uniform sampler2D bs_hand;\n"
            "in vec2 bs_uv;\nout vec4 bs_color;\n";
    s += "#define screenSize (bs_a.xy)\n#define time (bs_a.z)\n#define sunHeight (bs_a.w)\n"
         "#define rain (bs_b.x)\n#define underwater (bs_b.y)\n"
         "vec3 scene(vec2 uv) { return texture(bs_scene, uv).rgb; }\n"
         "vec3 original(vec2 uv) { return texture(bs_original, uv).rgb; }\n"
         // (where the hand is, that is what's in front: right up at the eye, so nothing behind it shows through)
         "float depthAt(vec2 uv) { if (bs_c.x > 0.5 && texture(bs_hand, uv).r < 1.0) return 0.0; return texture(bs_depth, uv).r; }\n"
         "float distanceAt(vec2 uv) { float n = bs_b.z, f = bs_b.w; return 2.0 * n * f / (f + n - (depthAt(uv) * 2.0 - 1.0) * (f - n)); }\n";
    static const char* kPart[4] = { ".x", ".y", ".z", ".w" };
    for (size_t i = 0; i < options.size(); ++i)
        s += "#define option_" + options[i].id + " (bs_opt[" + std::to_string(i / 4) + "]" + kPart[i % 4] + ")\n";
    s += "#line 1\n" + source + "\nvoid main() { bs_color = vec4(clamp(effect(bs_uv), 0.0, 1.0), 1.0); }\n";
    return s;
}

// A program from a pack's text, on whichever renderer runs. False and the compiler's words if it will not build.
inline bool build(rhi::Program& program, const std::string& name, const std::string& source,
                  const std::vector<Option>& options, std::string& error) {
    const bool vulkan = rhi::vk::usingVulkan();
    const std::string vs = vertexText(vulkan), fsText = fragmentText(vulkan, source, options);
    if (vulkan) {
        struct Blob { std::vector<uint32_t> vert, frag; std::string name; };
        static std::deque<Blob> kept;                              // (the renderer keeps pointers into these)
        const unsigned long long hash = rhi::shaderHash(vs.c_str(), fsText.c_str());
        if (!rhi::findShaderBlob(hash)) {
            Blob b;
            b.name = name;
            if (!shadercompile::toSpirv(vs, false, b.vert, error) || !shadercompile::toSpirv(fsText, true, b.frag, error)) return false;
            kept.push_back(std::move(b));
            const Blob& k = kept.back();
            static const rhi::ShaderUniform kUniforms[] = {
                { "bs_a", 0, 0, 0, 0, "vec4" }, { "bs_b", 0, 0, 16, 0, "vec4" }, { "bs_opt", 0, 4, 32, 16, "vec4" }, { "bs_c", 0, 0, 96, 0, "vec4" } };
            static const rhi::ShaderSampler kSamplers[] = { { "bs_depth", 0, 0 }, { "bs_original", 0, 1 }, { "bs_scene", 0, 2 }, { "bs_hand", 0, 3 } };
            rhi::addShaderBlob({ hash, k.name.c_str(), k.vert.data(), static_cast<int>(k.vert.size()), k.frag.data(),
                                 static_cast<int>(k.frag.size()), kUniforms, 4, kSamplers, 4, 112, 0, 0, 1, 0u });
        }
    }
    rhi::lastShaderError().clear();
    if (!program.create(name.c_str(), vs.c_str(), fsText.c_str())) {
        error = rhi::lastShaderError().empty() ? "the graphics card refused this shader" : rhi::lastShaderError();
        return false;
    }
    return true;
}

// ---- the pack in use -------------------------------------------------------------------------------------------------
class Runner {
public:
    ~Runner() { for (auto& p : m_programs) p.abandon(); m_scene.detach(); m_original.detach(); m_depth.detach(); m_handDepth.detach(); m_pass.abandon(); }

    // The engine's world shader, and what a fresh copy of it needs set once (which picture unit is which)
    void setWorldShader(const char* vs, const char* fs, std::function<void(unsigned int)> setup) {
        m_worldVs = vs; m_worldFs = fs; m_worldSetup = std::move(setup);
    }
    unsigned int worldProgram() const { return m_world; }        // 0 = draw with the engine's own
    bool wantsWaving() const { return m_world && m_info.waving; }
    int lightingWanted() const { return active() ? m_info.lighting : 0; }
    // Once a frame in the world, before anything is drawn with worldProgram()
    void worldFrame(float rain) {
        if (!m_world) return;
        const rhi::ProgramView p(m_world);
        p.use();
        p.setVec4("bs_env", rain, 0.0f, 0.0f, 0.0f);
        float o[kMaxOptions] = {};
        for (size_t i = 0; i < m_info.options.size() && i < kMaxOptions; ++i) o[i] = m_info.options[i].value;
        static const char* kNames[4] = { "bs_opt0", "bs_opt1", "bs_opt2", "bs_opt3" };
        for (int i = 0; i < 4; ++i) p.setVec4(kNames[i], o[i * 4], o[i * 4 + 1], o[i * 4 + 2], o[i * 4 + 3]);
    }

    const std::string& id() const { return m_info.id; }
    const std::string& error() const { return m_error; }
    bool active() const { return !m_programs.empty() || m_world != 0; }
    std::vector<Option>& options() { return m_info.options; }

    void clear() { m_programs.clear(); rhi::deleteProgramHandle(m_world); m_info = Info{}; m_error.clear(); m_depthReady = m_handReady = false; }

    // Loads and compiles. On failure nothing is in use and error() says why.
    bool select(const Info& info) {
        clear();
        if (std::getenv("BS_NO_SHADERPACKS")) { m_error = "shader packs are switched off (BS_NO_SHADERPACKS)"; return false; }
        m_info = info;
        std::vector<rhi::Program> programs;
        for (const std::string& file : info.passes) {
            std::string source, error;
            if (!readText(info.path / file, source)) error = "can't read it (missing, or over 256 KB)";
            else {
                rhi::Program p;
                if (build(p, "ShaderPack " + info.id + "/" + file, source, info.options, error)) { programs.push_back(std::move(p)); continue; }
            }
            m_error = file + ": " + error;
            std::cerr << "[ShaderPack] " << info.title << ": " << m_error << std::endl;
            return false;
        }
        if (!buildWorld(info)) return false;
        m_programs = std::move(programs);
        std::cout << "[ShaderPack] Using " << info.title << std::endl;
        return true;
    }

    bool wantsDepth() const { return !m_programs.empty(); }

    // Where the first-person hand was drawn: a depth buffer holding the hand and nothing else
    void captureHandDepth(int w, int h) {
        if (m_programs.empty() || w <= 0 || h <= 0) return;
        resize(w, h);
        m_handReady = m_handDepth.copyFromTarget(w, h);
    }

    // The world's depth, kept before the hand is drawn over it
    void captureDepth(int w, int h) {
        m_depthReady = false;
        m_handReady = false;
        if (m_programs.empty() || w <= 0 || h <= 0) return;
        resize(w, h);
        m_depthReady = m_depth.copyFromTarget(w, h);
    }

    void apply(int w, int h, float time, float sunHeight, float rain, float underwater, float nearZ, float farZ) {
        if (m_programs.empty() || w <= 0 || h <= 0) return;
        resize(w, h);
        if (!m_original.copyFromTarget(w, h)) return;
        rhi::StateScope scope;
        scope.restoreViewport();
        rhi::setDepthTest(false);
        rhi::setBlend(rhi::Blend::None);
        rhi::setCull(false);
        rhi::setScissor(false);
        rhi::setDepthWrite(false);
        float opt[kMaxOptions] = {};
        for (size_t i = 0; i < m_info.options.size() && i < kMaxOptions; ++i) opt[i] = m_info.options[i].value;
        for (auto& p : m_programs) {
            if (!m_scene.copyFromTarget(w, h)) return;          // each pass reads what the one before drew
            p.use();
            m_depth.bind(2);
            (m_handReady ? m_handDepth : m_depth).bind(3);
            m_original.bind(1);
            m_scene.bind(0);
            p.setInt("bs_depth", 2);
            p.setInt("bs_hand", 3);
            p.setInt("bs_original", 1);
            p.setInt("bs_scene", 0);
            p.setVec4("bs_a", static_cast<float>(w), static_cast<float>(h), time, sunHeight);
            p.setVec4("bs_b", rain, underwater, nearZ, farZ);
            p.setVec4Array("bs_opt", opt, 4);
            p.setVec4("bs_c", m_handReady ? 1.0f : 0.0f, 0.0f, 0.0f, 0.0f);
            m_pass.begin();
            m_pass.draw();
            m_pass.end();
        }
        rhi::selectTextureUnit(0);
    }

private:
    bool buildWorld(const Info& info) {
        WorldHooks hooks;
        const std::pair<const char*, std::string*> files[] = { { "waving.glsl", &hooks.waving }, { "water.glsl", &hooks.water }, { "shadows.glsl", &hooks.shadows } };
        const bool has[] = { info.waving, info.water, info.shadows };
        for (int i = 0; i < 3; ++i)
            if (has[i] && !readText(info.path / files[i].first, *files[i].second)) return fail(info, std::string(files[i].first) + ": can't read it (or over 256 KB)");
        if (!hooks.any()) return true;
        if (!m_worldVs) return fail(info, "this build can't change the world's shader");
        std::vector<std::string> ids;
        for (const Option& o : info.options) ids.push_back(o.id);
        std::string error;
        m_world = buildWorldProgram("ShaderPack " + info.id + "/world", m_worldVs, m_worldFs, hooks, ids, error);
        if (!m_world) {
            // which file is at fault: each on its own
            std::string culprit = "world shader";
            for (int i = 0; i < 3 && culprit == "world shader"; ++i) {
                if (files[i].second->empty()) continue;
                WorldHooks one;
                (i == 0 ? one.waving : i == 1 ? one.water : one.shadows) = *files[i].second;
                std::string why;
                unsigned int h = buildWorldProgram("ShaderPack " + info.id + "/" + files[i].first, m_worldVs, m_worldFs, one, ids, why);
                if (h) rhi::deleteProgramHandle(h);
                else { culprit = files[i].first; error = why; }
            }
            return fail(info, culprit + ": " + error);
        }
        if (m_worldSetup) m_worldSetup(m_world);
        return true;
    }
    bool fail(const Info& info, const std::string& why) {
        m_error = why;
        std::cerr << "[ShaderPack] " << info.title << ": " << why << std::endl;
        return false;
    }

    void resize(int w, int h) {
        if (w == m_w && h == m_h) return;
        m_w = w; m_h = h;
        m_scene.allocate(w, h, rhi::Format::RGBA8, rhi::Filter::Linear);
        m_original.allocate(w, h, rhi::Format::RGBA8, rhi::Filter::Linear);
        m_depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
        m_handDepth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
        m_depthReady = m_handReady = false;
    }

    Info m_info;
    std::string m_error;
    const char* m_worldVs = nullptr;
    const char* m_worldFs = nullptr;
    std::function<void(unsigned int)> m_worldSetup;
    unsigned int m_world = 0;
    std::vector<rhi::Program> m_programs;
    rhi::Texture2D m_scene, m_original, m_depth, m_handDepth;
    bool m_handReady = false;
    rhi::FullscreenPass m_pass;
    int m_w = 0, m_h = 0;
    bool m_depthReady = false;
};

}  // namespace shaderpacks
