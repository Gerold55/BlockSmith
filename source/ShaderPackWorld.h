// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// The parts of a shader pack that live inside the world shader: waving.glsl, water.glsl and shadows.glsl. The engine's
// own world shader is never changed: a copy of it is built with the pack's functions spliced in. On Vulkan that copy is
// also translated here, keeping every uniform and sampler where the engine's own compiled version has it. Header only.
#pragma once

#include "ShaderCompile.h"
#include "rhi/Rhi.h"

#include <algorithm>
#include <cctype>
#include <deque>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace shaderpacks {

struct WorldHooks {
    std::string waving, water, shadows;          // the files' text ("" = not in this pack)
    bool any() const { return !waving.empty() || !water.empty() || !shadows.empty(); }
};

namespace worlddetail {

inline bool insertBefore(std::string& s, const std::string& anchor, const std::string& text) {
    const size_t at = s.find(anchor);
    if (at == std::string::npos) return false;
    s.insert(at, text);
    return true;
}
inline bool replaceOnce(std::string& s, const std::string& from, const std::string& to) {
    const size_t at = s.find(from);
    if (at == std::string::npos) return false;
    s.replace(at, from.size(), to);
    return true;
}
inline void replaceAll(std::string& s, const std::string& from, const std::string& to) {
    for (size_t at = s.find(from); at != std::string::npos; at = s.find(from, at + to.size())) s.replace(at, from.size(), to);
}

// The names a pack may use, defined only around its own text so they can't disturb the engine's
inline std::string around(const std::string& source, const std::vector<std::string>& optionIds) {
    std::string open = "#define time (u_Time)\n#define sunDir (normalize(u_SunDir))\n#define sunHeight (normalize(u_SunDir).y)\n"
                       "#define rain (bs_env.x)\n";
    std::string close = "#undef time\n#undef sunDir\n#undef sunHeight\n#undef rain\n";
    static const char* kPart[4] = { ".x", ".y", ".z", ".w" };
    for (size_t i = 0; i < optionIds.size() && i < 16; ++i) {
        open += "#define option_" + optionIds[i] + " (bs_opt" + std::to_string(i / 4) + kPart[i % 4] + ")\n";
        close += "#undef option_" + optionIds[i] + "\n";
    }
    return open + "#line 1\n" + source + "\n" + close;
}

const char* const kUniforms = "uniform vec4 bs_env;\nuniform vec4 bs_opt0;\nuniform vec4 bs_opt1;\nuniform vec4 bs_opt2;\nuniform vec4 bs_opt3;\n";

}  // namespace worlddetail

// The engine's world shader with the pack's functions in it. False if the engine's text no longer has the places.
inline bool splice(std::string& vs, std::string& fs, const WorldHooks& hooks, const std::vector<std::string>& optionIds) {
    using namespace worlddetail;
    bool ok = true;
    std::string vertexPart = kUniforms;
    if (!hooks.waving.empty()) {
        vertexPart += "vec3 engineWave(vec3 pos, int kind, float top, float height) { return waveOffset(pos, float(kind), 1.0 - top, height - top); }\n";
        vertexPart += around(hooks.waving, optionIds);
        ok = replaceOnce(vs, "vec3 off = waveOffset(WorldPos, kind, aTexCoord.y, aTintOverlay) * u_WaveStrength;",
                         "float bs_top = 1.0 - aTexCoord.y;\n        vec3 off = (kind < 0.5 ? vec3(0.0) : wave(WorldPos, int(kind + 0.5), bs_top, "
                         "kind > 3.5 ? aTintOverlay + bs_top : bs_top)) * u_WaveStrength;") && ok;
    }
    ok = insertBefore(vs, "void main() {", vertexPart) && ok;
    std::string fragmentPart = kUniforms;
    if (!hooks.shadows.empty()) {
        fragmentPart += around(hooks.shadows, optionIds);
        ok = insertBefore(fs, "float hemi = 0.62 + 0.38 * n.y;",
                          "shadows(sunLight, skyCol, sunVis, WorldPos);\n        direct = sunLight * wrap * sunVis * mix(1.0, vao, 0.35) * SunColor;\n        ") && ok;
    }
    if (!hooks.water.empty()) {
        fragmentPart += around(hooks.water, optionIds);
        ok = insertBefore(fs, "if (u_Unlit == 0) {\n        shadedColor *= mix(vec3(1.0f), u_UnderwaterTint",
            "if (u_Unlit == 0 && u_Detached == 0 && BaseLayer >= 0.0 && texelFetch(u_AnimTable, ivec2(int(BaseLayer + 0.5) & 2047, int(BaseLayer + 0.5) >> 11), 0).b > 0.5) {\n"
            "        vec3 bs_raw = blockTex(vec2(0.3, 0.3), BaseLayer).rgb * (TintBase > 0.5 ? TintColor : vec3(1.0));\n"
            "        if (bs_raw.b > bs_raw.r) {          // (water; lava flows too, but it is red)\n"
            "            vec3 bs_eye = normalize(u_CameraPos - WorldPos);\n"
            "            vec3 bs_r = reflect(-bs_eye, faceN);\n"
            "            vec3 bs_sky = blocksmithSky(normalize(vec3(bs_r.x, max(bs_r.y, 0.02), bs_r.z)), normalize(u_SunDir), u_SkyHalo) * clamp(u_WeatherLight, 0.3, 1.0);\n"
            "            vec4 bs_w = water(vec4(shadedColor, finalColor.a), WorldPos, faceN, bs_eye, bs_sky);\n"
            "            shadedColor = bs_w.rgb;\n            finalColor.a = clamp(bs_w.a, 0.0, 1.0);\n        }\n    }\n\n    ") && ok;
    }
    ok = insertBefore(fs, "void main() {", fragmentPart) && ok;
    return ok;
}

// ---- GLSL 330 (OpenGL) -> GLSL 450 (Vulkan) -------------------------------------------------------------------------
struct Layout {
    std::vector<rhi::ShaderUniform> uniforms;
    std::vector<rhi::ShaderSampler> samplers;
    int size = 0;
    std::deque<std::string> names;                // (the added uniforms' names live here)
    std::map<std::string, int> varyings;
};

namespace worlddetail {

inline std::string withoutComments(const std::string& in) {
    std::string out;
    out.reserve(in.size());
    for (size_t i = 0; i < in.size(); ++i) {
        if (in[i] == '/' && i + 1 < in.size() && in[i + 1] == '/') {
            while (i < in.size() && in[i] != '\n') ++i;
            out += '\n';
        } else if (in[i] == '/' && i + 1 < in.size() && in[i + 1] == '*') {
            for (i += 2; i + 1 < in.size() && !(in[i] == '*' && in[i + 1] == '/'); ++i) if (in[i] == '\n') out += '\n';
            ++i;
        } else out += in[i];
    }
    return out;
}

inline std::vector<std::string> words(const std::string& s) {
    std::istringstream in(s);
    std::vector<std::string> out;
    for (std::string w; in >> w;) out.push_back(w);
    return out;
}

// Where a uniform sits in the block: the engine's own place for it, or a new one at the end
inline int place(Layout& layout, const std::string& type, const std::string& name, int count) {
    for (const auto& u : layout.uniforms) {
        const std::string n = u.name;
        if (n == name || n.rfind(name + "[0].", 0) == 0) return u.offset;
    }
    const int size = type == "mat4" ? 64 : 16;
    const int offset = (layout.size + 15) / 16 * 16;
    layout.names.push_back(name);
    const int kind = (type == "int" || type == "bool" || type.rfind("ivec", 0) == 0) ? 1 : (type.rfind("mat", 0) == 0 ? 2 : 0);
    layout.uniforms.push_back({ layout.names.back().c_str(), kind, count, offset, count ? 16 : 0, "" });
    layout.size = offset + size * std::max(count, 1);
    return offset;
}

inline std::string translate(const std::string& source, bool vertex, Layout& layout) {
    const std::string text = withoutComments(source);
    std::istringstream in(text);
    std::string line, body, structs, pending;
    struct Member { int offset; std::string decl; };
    std::vector<Member> block;
    int depth = 0, location = 0;
    bool inStruct = false;
    while (std::getline(in, line)) {
        const std::vector<std::string> w = words(line);
        const std::string first = w.empty() ? std::string() : w[0];
        if (first == "#version") continue;
        if (depth == 0 && (inStruct || first == "struct")) {          // structures go above the block that uses them
            structs += line + "\n";
            inStruct = line.find("};") == std::string::npos;
            body += "\n";
            continue;
        }
        if (depth == 0 && (first == "uniform" || !pending.empty())) {
            pending += " " + line;
            body += "\n";
            const size_t semi = pending.find(';');
            if (semi == std::string::npos) continue;
            std::string decl = pending.substr(0, semi);
            pending.clear();
            std::istringstream d(decl);
            std::string u, type, rest, one;
            d >> u >> type;
            std::getline(d, rest);
            std::stringstream names(rest);
            while (std::getline(names, one, ',')) {
                std::string name;
                for (const char c : one) if (!std::isspace(static_cast<unsigned char>(c))) name += c;
                int count = 0;
                const size_t bracket = name.find('[');
                if (bracket != std::string::npos) { count = std::atoi(name.c_str() + bracket + 1); name.resize(bracket); }
                if (type.find("sampler") != std::string::npos) {
                    for (const auto& s : layout.samplers)
                        if (name == s.name) body += "layout(set = 1, binding = " + std::to_string(s.binding) + ") uniform " + type + " " + name + ";\n";
                } else {
                    block.push_back({ place(layout, type, name, count), type + " " + name + (count ? "[" + std::to_string(count) + "]" : "") + ";" });
                }
            }
            continue;
        }
        if (depth == 0 && (first == "out" || first == "in" || first == "flat")) {
            const bool flat = first == "flat";
            const std::string dir = flat ? w[1] : first;
            std::string name = w[flat ? 3 : 2];
            name.resize(std::min(name.find(';'), name.size()));
            int at = 0;
            if (vertex && dir == "out") { at = location++; layout.varyings[name] = at; }
            else if (!vertex && dir == "in") at = layout.varyings.count(name) ? layout.varyings[name] : 31;
            else if (vertex) { body += line + "\n"; continue; }
            body += "layout(location = " + std::to_string(at) + ") " + line.substr(line.find(first)) + "\n";
            continue;
        }
        if (first.empty() || first[0] != '#')
            for (const char c : line) depth += c == '{' ? 1 : (c == '}' ? -1 : 0);
        body += line + "\n";
    }
    std::string head = "#version 450\n";
    if (vertex) {
        block.push_back({ place(layout, "int", "bs_ClipOn", 0), "int bs_ClipOn;" });
        replaceOnce(body, "gl_ClipDistance[0] = ", "gl_ClipDistance[0] = bs_ClipOn == 0 ? 1.0 : ");
        replaceAll(body, "gl_VertexID", "gl_VertexIndex");
        replaceOnce(body, "void main()", "void bs_main()");
        body += "void main() { bs_main(); gl_Position.z = (gl_Position.z + gl_Position.w) * 0.5; }\n";
    } else if (body.find("gl_FragCoord") != std::string::npos) {
        replaceAll(body, "gl_FragCoord", "bs_FragCoord");
        head += "layout(push_constant) uniform BsPush { float add; float mul; } bs_pc;\n"
                "#define bs_FragCoord vec4(gl_FragCoord.x, bs_pc.add + bs_pc.mul * gl_FragCoord.y, gl_FragCoord.z, gl_FragCoord.w)\n";
    }
    std::sort(block.begin(), block.end(), [](const Member& a, const Member& b) { return a.offset < b.offset; });
    head += structs + "layout(std140, set = 0, binding = 0) uniform BsBlock {\n";
    for (const Member& m : block) head += "    layout(offset = " + std::to_string(m.offset) + ") " + m.decl + "\n";
    head += "};\n";
    return head + body;
}

}  // namespace worlddetail

// Builds the world program for a pack; 0 and the compiler's words in `error` if it can't.
inline unsigned int buildWorldProgram(const std::string& name, const std::string& engineVs, const std::string& engineFs,
                                      const WorldHooks& hooks, const std::vector<std::string>& optionIds, std::string& error) {
    std::string vs = engineVs, fs = engineFs;
    if (!splice(vs, fs, hooks, optionIds)) { error = "this engine's world shader no longer has the places packs plug into"; return 0; }
    if (rhi::vk::usingVulkan()) {
        const unsigned long long hash = rhi::shaderHash(vs.c_str(), fs.c_str());
        if (!rhi::findShaderBlob(hash)) {
            const rhi::ShaderBlob* engine = rhi::findShaderBlob(rhi::shaderHash(engineVs.c_str(), engineFs.c_str()));
            if (!engine) { error = "the engine's own world shader has no Vulkan version to work from"; return 0; }
            struct Kept { std::string name; std::vector<uint32_t> vert, frag; Layout layout; };
            static std::deque<Kept> kept;              // (the renderer keeps pointers into these)
            Kept k;
            k.name = name;
            k.layout.uniforms.assign(engine->uniforms, engine->uniforms + engine->uniformCount);
            k.layout.samplers.assign(engine->samplers, engine->samplers + engine->samplerCount);
            k.layout.size = engine->blockSize;
            kept.push_back(std::move(k));
            Kept& v = kept.back();                     // (translated in place: the added names must not move afterwards)
            const std::string vv = worlddetail::translate(vs, true, v.layout), vf = worlddetail::translate(fs, false, v.layout);
            if (!shadercompile::toSpirv(vv, false, v.vert, error) || !shadercompile::toSpirv(vf, true, v.frag, error)) { kept.pop_back(); return 0; }
            rhi::ShaderBlob blob = *engine;
            blob.hash = hash;
            blob.name = v.name.c_str();
            blob.vert = v.vert.data(); blob.vertWords = static_cast<int>(v.vert.size());
            blob.frag = v.frag.data(); blob.fragWords = static_cast<int>(v.frag.size());
            blob.uniforms = v.layout.uniforms.data(); blob.uniformCount = static_cast<int>(v.layout.uniforms.size());
            blob.blockSize = (v.layout.size + 15) / 16 * 16;
            rhi::addShaderBlob(blob);
        }
    }
    rhi::lastShaderError().clear();
    const unsigned int handle = rhi::createProgramHandle(name.c_str(), vs.c_str(), fs.c_str());
    if (!handle) error = rhi::lastShaderError().empty() ? "the graphics card refused this shader" : rhi::lastShaderError();
    return handle;
}

}  // namespace shaderpacks
