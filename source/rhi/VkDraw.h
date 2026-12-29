// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// VkDraw.h - the Vulkan backend, part 2: the "set state, bind, draw" machine on top of VkCore.h.
//
// The engine draws the way OpenGL taught it: switch things on and off, bind a program, set uniforms by name, bind textures to units,
// draw. Vulkan wants all of that decided up front. This file keeps the OpenGL-style state in one plain struct (GfxState) and, at each
// draw, finds or builds the matching pipeline, uploads the uniform block, binds the textures and records the draw:
//
//   state ----> PipeKey ----> VkPipeline (cache, saved to disk)        uniforms ----> per-frame ring + dynamic-offset descriptor
//   textures --> descriptor set (cache per frame)                       vertices ----> device-local buffer, or the per-frame ring
//
// How this is arranged (picture upright, GL winding, depth range, gl_FragCoord) is explained in docs/guides/vulkan_backend.md.

#include "VkCore.h"
#include <cmath>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <unordered_set>

namespace rhi { namespace vk {

// ---- OpenGL-style state ------------------------------------------------------------------------------------------------------
struct GfxState {
    unsigned program = 0;
    int vp[4] = { 0, 0, 1, 1 };                    // viewport as OpenGL means it: x, y from the BOTTOM-left, w, h
    bool scissorOn = false; int sc[4] = { 0, 0, 0, 0 };
    bool depthTest = false, depthWrite = true, depthLEqual = false;
    bool cull = false, frontCW = false; int cullMode = 0x0405;   // 0x0404 front, 0x0405 back, 0x0408 both (the OpenGL numbers)
    Blend blend = Blend::None; float blendConst[4] = { 0, 0, 0, 0 };
    bool polyOffset = false; float polyFactor = 0, polyUnits = 0;
    float lineWidth = 1.0f; bool clipPlane = false;
    unsigned tex2D[16] = {}, texArr[16] = {}, tex3D[16] = {};
    int activeUnit = 0;
};

struct ProgramObj {
    bool alive = false; const ShaderBlob* blob = nullptr; std::string name;
    VkShaderModule vs = VK_NULL_HANDLE, fs = VK_NULL_HANDLE;
    std::vector<uint8_t> shadow;                              // the uniform block as the engine has set it so far
    std::unordered_map<std::string, int> members, samplerIdx; // name -> index in blob->uniforms / blob->samplers
    int unit[16] = {};                                         // texture unit each sampler reads (what setInt("sampler", n) sets)
    bool dirty = true; uint64_t ringSerial = 0; VkBuffer ringBuf = VK_NULL_HANDLE; VkDeviceSize ringOff = 0; VkDescriptorSet ringSet = VK_NULL_HANDLE;
    int clipMember = -1;
};
struct VAttr { int loc; VkFormat fmt; uint32_t off; };
struct VLayout { int stride = 0; std::vector<VAttr> attrs; };
struct PipeKey {
    uint32_t program, layout, colorFmt, depthFmt;
    uint8_t topo, blend, depthTest, depthWrite, depthLEqual, cull, frontCW, pad;
    bool operator==(const PipeKey& o) const { return std::memcmp(this, &o, sizeof(*this)) == 0; }
};
struct PipeKeyHash { size_t operator()(const PipeKey& k) const { uint64_t h = 1469598103934665603ull; const uint8_t* p = reinterpret_cast<const uint8_t*>(&k); for (size_t i = 0; i < sizeof(k); ++i) { h ^= p[i]; h *= 1099511628211ull; } return size_t(h); } };
struct Pipe { VkPipeline pipeline = VK_NULL_HANDLE; bool dummy = false; };

struct Draw {
    GfxState st;
    std::vector<ProgramObj> programs;
    std::vector<unsigned> freePrograms;
    std::vector<VLayout> layouts;                            // index 0 = "no vertex buffer"
    std::unordered_map<PipeKey, Pipe, PipeKeyHash> pipes;
    // what is bound in the open command buffer (so repeats cost nothing); cleared whenever a command buffer or render pass begins
    VkPipeline lastPipeline = VK_NULL_HANDLE; VkBuffer lastUboBuf = VK_NULL_HANDLE; VkDeviceSize lastUboOff = ~0ull; VkDescriptorSet lastTexSet = VK_NULL_HANDLE; uint32_t lastLayoutN = 99;
    bool dynValid = false; VkViewport lastVp{}; VkRect2D lastSc{}; float lastBlend[4] = {-1, -1, -1, -1}; float lastBias[2] = {1e9f, 1e9f}; float lastLine = -1;
    VkQueryPool timerPool = VK_NULL_HANDLE; int timerNext = 0;
    // v87: pipelines the game needed last time (and this time), built while a program is created (the loading screen) so that nothing compiles mid-play
    std::vector<std::string> warmLines;                      // one saved pipeline per line: see warmLine()
    std::unordered_set<std::string> warmSeen;
    std::string warmPath;
};
inline Draw& D() { static Draw d; return d; }
inline GfxState& st() { return D().st; }
inline void resetCachesForNewCommandBuffer() {
    Draw& d = D(); d.lastPipeline = VK_NULL_HANDLE; d.lastUboBuf = VK_NULL_HANDLE; d.lastUboOff = ~0ull; d.lastTexSet = VK_NULL_HANDLE; d.lastLayoutN = 99; d.dynValid = false;
}

// ---- objects every draw needs --------------------------------------------------------------------------------------------------
inline bool createCommonObjects() {
    State& s = S();
    VkDescriptorSetLayoutBinding ub{ 0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 1, VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, nullptr };
    VkDescriptorSetLayoutCreateInfo li{ VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO }; li.bindingCount = 1; li.pBindings = &ub;
    BS_VK_CHECK(vkCreateDescriptorSetLayout(s.dev, &li, nullptr, &s.uboLayout));
    for (int n = 0; n <= 16; ++n) {
        VkDescriptorSetLayoutBinding b[16];
        for (int i = 0; i < n; ++i) b[i] = { uint32_t(i), VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, nullptr };
        VkDescriptorSetLayoutCreateInfo tl{ VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO }; tl.bindingCount = uint32_t(n); tl.pBindings = n ? b : nullptr;
        BS_VK_CHECK(vkCreateDescriptorSetLayout(s.dev, &tl, nullptr, &s.texLayouts[n]));
        VkDescriptorSetLayout sets[2] = { s.uboLayout, s.texLayouts[n] };
        VkPushConstantRange pc{ VK_SHADER_STAGE_FRAGMENT_BIT, 0, 8 };
        VkPipelineLayoutCreateInfo pl{ VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO };
        pl.setLayoutCount = 2; pl.pSetLayouts = sets; pl.pushConstantRangeCount = 1; pl.pPushConstantRanges = &pc;
        BS_VK_CHECK(vkCreatePipelineLayout(s.dev, &pl, nullptr, &s.pipeLayouts[n]));
    }
    // the pipeline cache lives on disk, so the second run does not rebuild every pipeline
    s.pipelineCachePath = pipelineCacheFile();
    std::vector<char> blob;
    { bsvfs::ifstream in(s.pipelineCachePath, std::ios::binary); if (in) blob.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()); }
    VkPipelineCacheCreateInfo pci{ VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO };
    if (!blob.empty()) { pci.initialDataSize = blob.size(); pci.pInitialData = blob.data(); }
    if (vkCreatePipelineCache(s.dev, &pci, nullptr, &s.pipelineCache) != VK_SUCCESS) { pci.initialDataSize = 0; pci.pInitialData = nullptr; BS_VK_CHECK(vkCreatePipelineCache(s.dev, &pci, nullptr, &s.pipelineCache)); }
    { // v87: the pipelines the last runs needed
        const size_t slash = s.pipelineCachePath.find_last_of("/\\");
        D().warmPath = (slash == std::string::npos ? std::string() : s.pipelineCachePath.substr(0, slash + 1)) + "vulkan_pipekeys.txt";
        { std::error_code ec; if (slash != std::string::npos) std::filesystem::create_directories(s.pipelineCachePath.substr(0, slash), ec); }
        bsvfs::ifstream in(D().warmPath); std::string line;
        while (in && std::getline(in, line)) { if (!line.empty() && line.size() < 400 && D().warmSeen.insert(line).second) D().warmLines.push_back(line); }
    }
    // a vertex input nobody feeds reads (0,0,0,1), like an OpenGL attribute whose array is off
    if (!createBuffer(16, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, true, s.zeroBuffer)) return false;
    const float one[4] = { 0, 0, 0, 1 }; std::memcpy(s.zeroBuffer.mapped(), one, 16);
    // textures for a sampler nothing was bound to: black (what OpenGL gives an incomplete texture)
    const unsigned char black[4] = { 0, 0, 0, 255 };
    s.dummy2D = createImage(0, 1, 1, 1, VK_FORMAT_R8G8B8A8_UNORM, false, 0);
    s.dummyArray = createImage(1, 1, 1, 1, VK_FORMAT_R8G8B8A8_UNORM, false, 0);
    s.dummy3D = createImage(2, 1, 1, 1, VK_FORMAT_R8_UNORM, false, 0);
    if (!s.dummy2D || !s.dummyArray || !s.dummy3D) return false;
    s.alive = true;
    uploadImageBox(s.dummy2D, 0, 0, 0, 0, 1, 1, 1, black, 4, 0, 0);
    uploadImageBox(s.dummyArray, 0, 0, 0, 0, 1, 1, 1, black, 4, 0, 0);
    uploadImageBox(s.dummy3D, 0, 0, 0, 0, 1, 1, 1, black, 1, 0, 0);
    st().vp[2] = int(s.scW); st().vp[3] = int(s.scH);
    s.shutdownHooks.push_back([]() {
        State& s = S(); Draw& d = D();
        if (s.pipelineCache) {   // keep what was compiled for the next run
            size_t n = 0; vkGetPipelineCacheData(s.dev, s.pipelineCache, &n, nullptr);
            if (n) {
                std::vector<char> data(n);
                if (vkGetPipelineCacheData(s.dev, s.pipelineCache, &n, data.data()) == VK_SUCCESS) {
                    const size_t slash = s.pipelineCachePath.find_last_of("/\\");
                    if (slash != std::string::npos) { std::string dir = s.pipelineCachePath.substr(0, slash); std::string cmdline = "mkdir -p \"" + dir + "\" 2>/dev/null"; (void)!std::system(cmdline.c_str()); }
                    std::ofstream out(s.pipelineCachePath, std::ios::binary | std::ios::trunc); out.write(data.data(), std::streamsize(n));
                }
            }
        }
        if (!d.warmPath.empty() && !d.warmLines.empty()) {
            std::ofstream out(d.warmPath, std::ios::trunc);
            const size_t first = d.warmLines.size() > 600 ? d.warmLines.size() - 600 : 0;
            for (size_t i = first; i < d.warmLines.size(); ++i) out << d.warmLines[i] << "\n";
        }
        for (auto& kv : d.pipes) if (kv.second.pipeline) vkDestroyPipeline(s.dev, kv.second.pipeline, nullptr);
        d.pipes.clear();
        for (auto& p : d.programs) if (p.alive) { vkDestroyShaderModule(s.dev, p.vs, nullptr); vkDestroyShaderModule(s.dev, p.fs, nullptr); p = ProgramObj{}; }
        if (d.timerPool) vkDestroyQueryPool(s.dev, d.timerPool, nullptr);
        d.timerPool = VK_NULL_HANDLE;
        if (s.pipelineCache) vkDestroyPipelineCache(s.dev, s.pipelineCache, nullptr);
        for (int n = 0; n <= 16; ++n) { if (s.pipeLayouts[n]) vkDestroyPipelineLayout(s.dev, s.pipeLayouts[n], nullptr); if (s.texLayouts[n]) vkDestroyDescriptorSetLayout(s.dev, s.texLayouts[n], nullptr); }
        if (s.uboLayout) vkDestroyDescriptorSetLayout(s.dev, s.uboLayout, nullptr);
    });
    return true;
}

// ---- programs and uniforms -------------------------------------------------------------------------------------------------------
inline const Pipe* getPipeline(const PipeKey& key, ProgramObj& prog);
inline ProgramObj* programAt(unsigned idx);
inline int internLayout(int stride, const std::vector<VAttr>& attrs);
// "hash stride nAttrs {loc fmt off}... colorFmt depthFmt topo blend depthTest depthWrite depthLEqual cull frontCW"
inline std::string warmLine(unsigned long long hash, const VLayout& l, const PipeKey& k) {
    std::ostringstream o; o << hash << ' ' << l.stride << ' ' << l.attrs.size();
    for (const VAttr& a : l.attrs) o << ' ' << a.loc << ' ' << int(a.fmt) << ' ' << a.off;
    o << ' ' << k.colorFmt << ' ' << k.depthFmt << ' ' << int(k.topo) << ' ' << int(k.blend) << ' ' << int(k.depthTest) << ' ' << int(k.depthWrite) << ' ' << int(k.depthLEqual) << ' ' << int(k.cull) << ' ' << int(k.frontCW);
    return o.str();
}
inline void warmProgram(unsigned idx) {
    Draw& d = D(); ProgramObj* p = programAt(idx); if (!p || d.warmLines.empty()) return;
    int built = 0;
    for (const std::string& line : d.warmLines) {
        std::istringstream in(line); unsigned long long h = 0; int stride = 0; size_t na = 0;
        if (!(in >> h >> stride >> na) || h != p->blob->hash || na > 16) continue;
        std::vector<VAttr> attrs; bool ok = true;
        for (size_t i = 0; i < na && ok; ++i) { int loc, fmt; uint32_t off; if (in >> loc >> fmt >> off) attrs.push_back({ loc, VkFormat(fmt), off }); else ok = false; }
        uint32_t cf, df; int topo, blend, dt, dw, dl, cull, cw;
        if (!ok || !(in >> cf >> df >> topo >> blend >> dt >> dw >> dl >> cull >> cw)) continue;
        PipeKey k; std::memset(&k, 0, sizeof(k));
        k.program = idx; k.layout = na ? uint32_t(internLayout(stride, attrs)) : 0u; k.colorFmt = cf; k.depthFmt = df;
        k.topo = uint8_t(topo); k.blend = uint8_t(blend); k.depthTest = uint8_t(dt); k.depthWrite = uint8_t(dw); k.depthLEqual = uint8_t(dl); k.cull = uint8_t(cull); k.frontCW = uint8_t(cw);
        if (getPipeline(k, *p)) ++built;
    }
    if (built && stats().on) std::cerr << "[VkStats] warmed " << built << " pipelines for " << p->name << std::endl;
}
inline unsigned programCreate(const char* name, unsigned long long hash) {
    State& s = S(); Draw& d = D();
    if (!s.alive) return 0;
    const ShaderBlob* b = findShaderBlob(hash);
    if (!b) { report(std::string("[") + name + "] no compiled Vulkan version of this shader (its text changed? run tools/vulkan_shaders.py)"); return 0; }
    ProgramObj p; p.blob = b; p.name = name;
    VkShaderModuleCreateInfo mi{ VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO };
    mi.codeSize = size_t(b->vertWords) * 4; mi.pCode = b->vert;
    if (vkCreateShaderModule(s.dev, &mi, nullptr, &p.vs) != VK_SUCCESS) return 0;
    mi.codeSize = size_t(b->fragWords) * 4; mi.pCode = b->frag;
    if (vkCreateShaderModule(s.dev, &mi, nullptr, &p.fs) != VK_SUCCESS) { vkDestroyShaderModule(s.dev, p.vs, nullptr); return 0; }
    p.shadow.assign(size_t(std::max(b->blockSize, 16)), 0);
    for (int i = 0; i < b->uniformCount; ++i) if (b->uniforms[i].name) p.members[b->uniforms[i].name] = i;
    for (int i = 0; i < b->samplerCount; ++i) if (b->samplers[i].name) p.samplerIdx[b->samplers[i].name] = i;
    auto it = p.members.find("bs_ClipOn"); if (it != p.members.end()) p.clipMember = it->second;
    p.alive = true;
    unsigned idx;
    if (!d.freePrograms.empty()) { idx = d.freePrograms.back(); d.freePrograms.pop_back(); }
    else { if (d.programs.empty()) d.programs.emplace_back(); d.programs.emplace_back(); idx = unsigned(d.programs.size() - 1); }
    d.programs[idx] = std::move(p);
    warmProgram(idx);
    return idx;
}
inline void programDestroy(unsigned& idx) {
    State& s = S(); Draw& d = D();
    if (!idx) return;
    if (!s.alive || idx >= d.programs.size() || !d.programs[idx].alive) { idx = 0; return; }
    ProgramObj& p = d.programs[idx];
    VkShaderModule v = p.vs, f = p.fs;
    // pipelines built from it are dropped with it (the card may still be drawing with them: later)
    std::vector<VkPipeline> dead;
    for (auto it = d.pipes.begin(); it != d.pipes.end();) { if (it->first.program == idx) { dead.push_back(it->second.pipeline); it = d.pipes.erase(it); } else ++it; }
    later([v, f, dead]() { vkDestroyShaderModule(S().dev, v, nullptr); vkDestroyShaderModule(S().dev, f, nullptr); for (VkPipeline pl : dead) if (pl) vkDestroyPipeline(S().dev, pl, nullptr); });
    p = ProgramObj{};
    if (d.st.program == idx) d.st.program = 0;
    d.freePrograms.push_back(idx);
    idx = 0;
}
inline ProgramObj* programAt(unsigned idx) { Draw& d = D(); return (idx && idx < d.programs.size() && d.programs[idx].alive) ? &d.programs[idx] : nullptr; }
inline void useProgram(unsigned idx) { st().program = idx; }

// A uniform's place: loc >= 0 is an index into the program's block; a sampler is -(2 + its binding)
inline int uniformLoc(unsigned prog, const char* n) {
    ProgramObj* p = programAt(prog); if (!p) return -1;
    auto it = p->members.find(n); if (it != p->members.end()) return it->second;
    auto sit = p->samplerIdx.find(n); if (sit != p->samplerIdx.end()) return -(2 + sit->second);
    return -1;
}
inline void setLoc(unsigned prog, int loc, const void* src, int comps, int count, bool isInt) {
    ProgramObj* p = programAt(prog); if (!p || loc == -1) return;
    if (loc <= -2) { if (isInt && comps == 1) { int sIdx = -(2 + loc); if (sIdx < 16) p->unit[sIdx] = *static_cast<const int*>(src); } return; }
    if (loc >= p->blob->uniformCount) return;
    const ShaderUniform& u = p->blob->uniforms[loc];
    const int n = u.count ? std::min(count, u.count) : 1;
    const int stride = u.count ? u.stride : comps * 4;
    for (int i = 0; i < n; ++i) {
        const size_t off = size_t(u.offset) + size_t(i) * stride;
        if (off + size_t(comps) * 4 > p->shadow.size()) break;
        std::memcpy(p->shadow.data() + off, static_cast<const uint8_t*>(src) + size_t(i) * comps * 4, size_t(comps) * 4);
    }
    p->dirty = true;
}
inline void setNamed(unsigned prog, const char* n, const void* src, int comps, int count, bool isInt) { setLoc(prog, uniformLoc(prog, n), src, comps, count, isInt); }
inline int getIntLoc(unsigned prog, int loc) {
    ProgramObj* p = programAt(prog); if (!p) return 0;
    if (loc <= -2) { int sIdx = -(2 + loc); return sIdx < 16 ? p->unit[sIdx] : 0; }
    if (loc < 0 || loc >= p->blob->uniformCount) return 0;
    int v = 0; std::memcpy(&v, p->shadow.data() + p->blob->uniforms[loc].offset, 4); return v;
}

// ---- vertex layouts and formats ----------------------------------------------------------------------------------------------------
inline VkFormat attrFormat(AttrType t, bool norm, int comps) {
    static const VkFormat f32[] = { VK_FORMAT_R32_SFLOAT, VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT };
    static const VkFormat u8n[] = { VK_FORMAT_R8_UNORM, VK_FORMAT_R8G8_UNORM, VK_FORMAT_R8G8B8_UNORM, VK_FORMAT_R8G8B8A8_UNORM };
    static const VkFormat u8s[] = { VK_FORMAT_R8_USCALED, VK_FORMAT_R8G8_USCALED, VK_FORMAT_R8G8B8_USCALED, VK_FORMAT_R8G8B8A8_USCALED };
    static const VkFormat s16n[] = { VK_FORMAT_R16_SNORM, VK_FORMAT_R16G16_SNORM, VK_FORMAT_R16G16B16_SNORM, VK_FORMAT_R16G16B16A16_SNORM };
    static const VkFormat s16s[] = { VK_FORMAT_R16_SSCALED, VK_FORMAT_R16G16_SSCALED, VK_FORMAT_R16G16B16_SSCALED, VK_FORMAT_R16G16B16A16_SSCALED };
    static const VkFormat u16n[] = { VK_FORMAT_R16_UNORM, VK_FORMAT_R16G16_UNORM, VK_FORMAT_R16G16B16_UNORM, VK_FORMAT_R16G16B16A16_UNORM };
    static const VkFormat u16s[] = { VK_FORMAT_R16_USCALED, VK_FORMAT_R16G16_USCALED, VK_FORMAT_R16G16B16_USCALED, VK_FORMAT_R16G16B16A16_USCALED };
    static const VkFormat h16[] = { VK_FORMAT_R16_SFLOAT, VK_FORMAT_R16G16_SFLOAT, VK_FORMAT_R16G16B16_SFLOAT, VK_FORMAT_R16G16B16A16_SFLOAT };
    const int c = std::max(1, std::min(comps, 4)) - 1;
    switch (t) {
        case AttrType::Float: return f32[c];
        case AttrType::UByte: return norm ? u8n[c] : u8s[c];
        case AttrType::Short: return norm ? s16n[c] : s16s[c];
        case AttrType::UShort: return norm ? u16n[c] : u16s[c];
        case AttrType::Half: return h16[c];
    }
    return f32[c];
}
inline int internLayout(int stride, const std::vector<VAttr>& attrs) {
    Draw& d = D();
    if (d.layouts.empty()) d.layouts.emplace_back();   // 0 = none
    for (size_t i = 1; i < d.layouts.size(); ++i) {
        const VLayout& l = d.layouts[i];
        if (l.stride != stride || l.attrs.size() != attrs.size()) continue;
        bool same = true;
        for (size_t k = 0; k < attrs.size() && same; ++k) same = l.attrs[k].loc == attrs[k].loc && l.attrs[k].fmt == attrs[k].fmt && l.attrs[k].off == attrs[k].off;
        if (same) return int(i);
    }
    VLayout l; l.stride = stride; l.attrs = attrs; d.layouts.push_back(l);
    return int(d.layouts.size() - 1);
}

// ---- pipelines ----------------------------------------------------------------------------------------------------------------------
inline void blendFactors(Blend b, VkBlendFactor& src, VkBlendFactor& dst) {
    switch (b) {
        case Blend::Alpha:          src = VK_BLEND_FACTOR_SRC_ALPHA;       dst = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA; break;
        case Blend::Additive:       src = VK_BLEND_FACTOR_ONE;             dst = VK_BLEND_FACTOR_ONE; break;
        case Blend::Screen:         src = VK_BLEND_FACTOR_ONE;             dst = VK_BLEND_FACTOR_ONE_MINUS_SRC_COLOR; break;
        case Blend::AlphaAdd:       src = VK_BLEND_FACTOR_SRC_ALPHA;       dst = VK_BLEND_FACTOR_ONE; break;
        case Blend::ConstAlphaAdd:  src = VK_BLEND_FACTOR_CONSTANT_ALPHA;  dst = VK_BLEND_FACTOR_ONE; break;
        case Blend::Multiply:       src = VK_BLEND_FACTOR_DST_COLOR;       dst = VK_BLEND_FACTOR_ZERO; break;
        case Blend::ModulateConst:  src = VK_BLEND_FACTOR_ZERO;            dst = VK_BLEND_FACTOR_CONSTANT_COLOR; break;
        default:                    src = VK_BLEND_FACTOR_ONE;             dst = VK_BLEND_FACTOR_ZERO; break;
    }
}
inline const Pipe* getPipeline(const PipeKey& key, ProgramObj& prog) {
    State& s = S(); Draw& d = D();
    auto it = d.pipes.find(key);
    if (it != d.pipes.end()) return it->second.pipeline ? &it->second : nullptr;
    Pipe out;
    VkPipelineShaderStageCreateInfo stages[2] = { { VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO }, { VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO } };
    stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT; stages[0].module = prog.vs; stages[0].pName = "main";
    stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT; stages[1].module = prog.fs; stages[1].pName = "main";
    VkVertexInputBindingDescription binds[2]; uint32_t nb = 0;
    std::vector<VkVertexInputAttributeDescription> attrs;
    uint32_t supplied = 0;
    if (key.layout) {
        const VLayout& l = d.layouts[key.layout];
        binds[nb++] = { 0, uint32_t(l.stride), VK_VERTEX_INPUT_RATE_VERTEX };
        for (const VAttr& a : l.attrs) { attrs.push_back({ uint32_t(a.loc), 0, a.fmt, a.off }); supplied |= 1u << a.loc; }
    }
    for (uint32_t loc = 0; loc < 32; ++loc) {   // inputs the shader reads that no buffer supplies: the constant (0,0,0,1)
        if ((prog.blob->vertInputMask & (1u << loc)) && !(supplied & (1u << loc))) {
            if (!out.dummy) { binds[nb++] = { 1, 0, VK_VERTEX_INPUT_RATE_VERTEX }; out.dummy = true; }
            attrs.push_back({ loc, 1, VK_FORMAT_R32G32B32A32_SFLOAT, 0 });
        }
    }
    VkPipelineVertexInputStateCreateInfo vi{ VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
    vi.vertexBindingDescriptionCount = nb; vi.pVertexBindingDescriptions = binds; vi.vertexAttributeDescriptionCount = uint32_t(attrs.size()); vi.pVertexAttributeDescriptions = attrs.data();
    VkPipelineInputAssemblyStateCreateInfo ia{ VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO };
    ia.topology = key.topo == 1 ? VK_PRIMITIVE_TOPOLOGY_LINE_LIST : VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
    VkPipelineViewportStateCreateInfo vp{ VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO }; vp.viewportCount = 1; vp.scissorCount = 1;
    VkPipelineRasterizationStateCreateInfo rs{ VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO };
    rs.polygonMode = VK_POLYGON_MODE_FILL; rs.lineWidth = 1.0f; rs.depthBiasEnable = VK_TRUE;
    rs.cullMode = key.cull == 0 ? VK_CULL_MODE_NONE : key.cull == 1 ? VK_CULL_MODE_BACK_BIT : key.cull == 2 ? VK_CULL_MODE_FRONT_BIT : VK_CULL_MODE_FRONT_AND_BACK;
    rs.frontFace = key.frontCW ? VK_FRONT_FACE_CLOCKWISE : VK_FRONT_FACE_COUNTER_CLOCKWISE;
    VkPipelineMultisampleStateCreateInfo ms{ VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO }; ms.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;
    VkPipelineDepthStencilStateCreateInfo ds{ VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO };
    ds.depthTestEnable = key.depthTest ? VK_TRUE : VK_FALSE; ds.depthWriteEnable = key.depthWrite ? VK_TRUE : VK_FALSE;
    ds.depthCompareOp = key.depthLEqual ? VK_COMPARE_OP_LESS_OR_EQUAL : VK_COMPARE_OP_LESS;
    VkPipelineColorBlendAttachmentState ba{}; ba.colorWriteMask = 0xF;
    if (key.blend != uint8_t(Blend::None)) {
        ba.blendEnable = VK_TRUE;
        VkBlendFactor sf, df; blendFactors(Blend(key.blend), sf, df);
        ba.srcColorBlendFactor = ba.srcAlphaBlendFactor = sf; ba.dstColorBlendFactor = ba.dstAlphaBlendFactor = df;
        ba.colorBlendOp = ba.alphaBlendOp = VK_BLEND_OP_ADD;
    }
    VkPipelineColorBlendStateCreateInfo cb{ VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO }; cb.attachmentCount = 1; cb.pAttachments = &ba;
    const VkDynamicState dyn[] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR, VK_DYNAMIC_STATE_BLEND_CONSTANTS, VK_DYNAMIC_STATE_DEPTH_BIAS, VK_DYNAMIC_STATE_LINE_WIDTH };
    VkPipelineDynamicStateCreateInfo dy{ VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO }; dy.dynamicStateCount = 5; dy.pDynamicStates = dyn;
    VkFormat cf = VkFormat(key.colorFmt);
    VkPipelineRenderingCreateInfo ri{ VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO };
    ri.colorAttachmentCount = 1; ri.pColorAttachmentFormats = &cf; ri.depthAttachmentFormat = VkFormat(key.depthFmt);
    VkGraphicsPipelineCreateInfo gi{ VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO }; gi.pNext = &ri;
    gi.stageCount = 2; gi.pStages = stages; gi.pVertexInputState = &vi; gi.pInputAssemblyState = &ia; gi.pViewportState = &vp; gi.pRasterizationState = &rs;
    gi.pMultisampleState = &ms; gi.pDepthStencilState = &ds; gi.pColorBlendState = &cb; gi.pDynamicState = &dy;
    gi.layout = s.pipeLayouts[std::min(prog.blob->samplerCount, 16)];
    const double pt0 = stats().on ? nowMs() : 0.0;
    VkResult r = vkCreateGraphicsPipelines(s.dev, s.pipelineCache, 1, &gi, nullptr, &out.pipeline);
    if (stats().on) { const double dt = nowMs() - pt0; ++stats().pipes; stats().pipeMs += dt; stats().pipeWorst = std::max(stats().pipeWorst, dt); }
    if (r != VK_SUCCESS) { report("[" + prog.name + "] cannot build a pipeline (" + std::to_string(int(r)) + ")"); out.pipeline = VK_NULL_HANDLE; }
    if (out.pipeline) {   // remember it for the next start (see warmProgram)
        const std::string line = warmLine(prog.blob->hash, d.layouts[key.layout], key);
        if (d.warmSeen.insert(line).second) {
            d.warmLines.push_back(line);
            if (!d.warmPath.empty()) { std::ofstream app(d.warmPath, std::ios::app); app << line << "\n"; }   // at once: a crash or a closed window loses nothing
        }
    }
    auto ins = d.pipes.emplace(key, out);
    return out.pipeline ? &ins.first->second : nullptr;
}

// ---- render passes -------------------------------------------------------------------------------------------------------------------
inline bool ensureRendering() {
    State& s = S();
    if (s.rendering) return true;
    if (!s.frameOpen) beginFrame();
    if (!s.alive) return false;
    const bool screen = s.target.screen;
    if (screen && !s.screenOK) return false;
    const unsigned colorIdx = screen ? screenImage() : s.target.image;
    if (!colorIdx || !s.images[colorIdx].alive) return false;
    flushDirty();
    toLayout(colorIdx, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    const unsigned depthIdx = screen ? s.depthImage : (s.target.depth && s.target.depth < s.images.size() && s.images[s.target.depth].alive ? s.target.depth : 0);
    if (depthIdx) toLayout(depthIdx, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL);
    flushBarriers();
    Image& ci = s.images[colorIdx];
    bool& pendC = screen ? s.pendClearScreenC : ci.pendClearC;
    float* cc = screen ? s.clearScreen : ci.clearColor;
    VkRenderingAttachmentInfo ca{ VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO };
    ca.imageView = ci.view; ca.imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL; ca.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    ca.loadOp = pendC ? VK_ATTACHMENT_LOAD_OP_CLEAR : VK_ATTACHMENT_LOAD_OP_LOAD;
    for (int i = 0; i < 4; ++i) ca.clearValue.color.float32[i] = cc[i];
    VkRenderingAttachmentInfo da{ VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO };
    if (depthIdx) {
        da.imageView = s.images[depthIdx].view; da.imageLayout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL; da.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        da.loadOp = (screen ? s.pendClearScreenD : s.images[depthIdx].pendClearD) ? VK_ATTACHMENT_LOAD_OP_CLEAR : VK_ATTACHMENT_LOAD_OP_LOAD; da.clearValue.depthStencil = { 1.0f, 0 };
    }
    VkRenderingInfo ri{ VK_STRUCTURE_TYPE_RENDERING_INFO };
    ri.renderArea = { { 0, 0 }, { uint32_t(ci.w), uint32_t(ci.h) } }; ri.layerCount = 1; ri.colorAttachmentCount = 1; ri.pColorAttachments = &ca;
    ri.pDepthAttachment = depthIdx ? &da : nullptr;
    vkCmdBeginRendering(cmd(), &ri);
    pendC = false; if (screen) s.pendClearScreenD = false; else if (depthIdx) s.images[depthIdx].pendClearD = false;
    s.rendering = true; s.renderingScreen = screen; s.renderingImage = screen ? 0 : colorIdx;
    resetCachesForNewCommandBuffer();
    return true;
}
inline void setTargetScreen() { State& s = S(); if (!s.target.screen) { endRendering(); s.target = Target{}; } }
inline void setTargetImage(unsigned img, unsigned depth = 0) { State& s = S(); if (s.target.screen || s.target.image != img || s.target.depth != depth) { endRendering(); s.target.screen = false; s.target.image = img; s.target.depth = depth; } }
inline void targetSize(int& w, int& h) {
    State& s = S();
    if (s.target.screen) { w = int(s.scW); h = int(s.scH); }
    else if (s.target.image && s.images[s.target.image].alive) { w = s.images[s.target.image].w; h = s.images[s.target.image].h; }
    else w = h = 0;
}
inline void clear(bool color, bool depth, float r, float g, float b, float a) {
    State& s = S();
    if (!s.alive) return;
    if (!s.frameOpen) beginFrame();
    const bool screen = s.target.screen;
    const unsigned offDepth = (!screen && s.target.depth && s.target.depth < s.images.size() && s.images[s.target.depth].alive) ? s.target.depth : 0;
    const bool hasDepth = screen || offDepth != 0;      // the screen, and an offscreen target that was given a depth picture
    if (s.rendering) {
        VkClearAttachment arr[2]; uint32_t n = 0;
        if (color) { arr[n] = {}; arr[n].aspectMask = VK_IMAGE_ASPECT_COLOR_BIT; arr[n].colorAttachment = 0; arr[n].clearValue.color.float32[0] = r; arr[n].clearValue.color.float32[1] = g; arr[n].clearValue.color.float32[2] = b; arr[n].clearValue.color.float32[3] = a; ++n; }
        if (depth && hasDepth) { arr[n] = {}; arr[n].aspectMask = VK_IMAGE_ASPECT_DEPTH_BIT; arr[n].clearValue.depthStencil = { 1.0f, 0 }; ++n; }
        if (!n) return;
        int w, h; targetSize(w, h);
        VkClearRect rect{ { { 0, 0 }, { uint32_t(w), uint32_t(h) } }, 0, 1 };
        vkCmdClearAttachments(cmd(), n, arr, 1, &rect);
        return;
    }
    if (screen) { if (color) { s.pendClearScreenC = true; s.clearScreen[0] = r; s.clearScreen[1] = g; s.clearScreen[2] = b; s.clearScreen[3] = a; } if (depth) s.pendClearScreenD = true; }
    else if (s.target.image) {
        if (color) { Image& im = s.images[s.target.image]; im.pendClearC = true; im.clearColor[0] = r; im.clearColor[1] = g; im.clearColor[2] = b; im.clearColor[3] = a; }
        if (depth && offDepth) s.images[offDepth].pendClearD = true;
    }
}

// ---- drawing -----------------------------------------------------------------------------------------------------------------------------
inline void bindTextureUnit(int kind, int unit, unsigned img) { if (unit < 0 || unit >= 16) return; (kind == 0 ? st().tex2D : kind == 1 ? st().texArr : st().tex3D)[unit] = img; }

inline VkDescriptorSet textureSet(ProgramObj& prog, const VkDescriptorImageInfo* infos, int n) {
    State& s = S(); Frame& f = frame();
    uint64_t h = 1469598103934665603ull;
    auto mix = [&](uint64_t v) { h ^= v; h *= 1099511628211ull; };
    mix(uint64_t(n));
    for (int i = 0; i < n; ++i) { mix(reinterpret_cast<uint64_t>(infos[i].imageView)); mix(reinterpret_cast<uint64_t>(infos[i].sampler)); mix(uint64_t(infos[i].imageLayout)); }
    auto it = f.descCache.find(h);
    if (it != f.descCache.end()) return it->second;
    VkDescriptorSet set = VK_NULL_HANDLE;
    for (int attempt = 0; attempt < 2 && !set; ++attempt) {
        if (f.descPoolCur >= f.descPools.size()) {
            VkDescriptorPoolSize ps{ VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 4096 * 12 };
            VkDescriptorPoolCreateInfo pi{ VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO }; pi.maxSets = 4096; pi.poolSizeCount = 1; pi.pPoolSizes = &ps;
            VkDescriptorPool np; if (vkCreateDescriptorPool(s.dev, &pi, nullptr, &np) != VK_SUCCESS) return VK_NULL_HANDLE;
            f.descPools.push_back(np);
        }
        VkDescriptorSetAllocateInfo ai{ VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO };
        ai.descriptorPool = f.descPools[f.descPoolCur]; ai.descriptorSetCount = 1; ai.pSetLayouts = &s.texLayouts[n];
        VkResult r = vkAllocateDescriptorSets(s.dev, &ai, &set);
        if (r != VK_SUCCESS) { set = VK_NULL_HANDLE; ++f.descPoolCur; }
    }
    if (!set) return VK_NULL_HANDLE;
    VkWriteDescriptorSet w[16];
    for (int i = 0; i < n; ++i) { w[i] = { VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET }; w[i].dstSet = set; w[i].dstBinding = uint32_t(i); w[i].descriptorCount = 1; w[i].descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER; w[i].pImageInfo = &infos[i]; }
    vkUpdateDescriptorSets(s.dev, uint32_t(n), w, 0, nullptr);
    f.descCache[h] = set;
    return set;
}

// Everything a draw needs except the vertex data: the render pass, the pipeline, dynamic state, uniforms, textures.
inline bool prepareDraw(int topo, int layoutId) {
    State& s = S(); Draw& d = D(); GfxState& g = d.st;
    if (!s.alive) return false;
    if (!s.frameOpen) beginFrame();
    ProgramObj* prog = programAt(g.program);
    if (!prog) return false;
    const ShaderBlob& blob = *prog->blob;
    // textures: every sampler needs an image that is readable right now; a late fix-up ends the pass (rare)
    const int ns = std::min(blob.samplerCount, 16);
    unsigned imgs[16];
    for (int i = 0; i < ns; ++i) {
        const ShaderSampler& sm = blob.samplers[i];
        const int unit = prog->unit[sm.binding];
        unsigned idx = sm.kind == 0 ? g.tex2D[unit & 15] : sm.kind == 1 ? g.texArr[unit & 15] : g.tex3D[unit & 15];
        if (!idx || idx >= s.images.size() || !s.images[idx].alive || (!s.target.screen && idx == s.target.image)) idx = sm.kind == 0 ? s.dummy2D : sm.kind == 1 ? s.dummyArray : s.dummy3D;
        imgs[i] = idx;
        if (s.images[idx].layout != sampledLayout(s.images[idx])) { endRendering(); toLayout(idx, sampledLayout(s.images[idx])); flushBarriers(); }
    }
    if (!ensureRendering()) return false;
    int tw, th; targetSize(tw, th);
    const bool screen = s.target.screen;
    // pipeline
    PipeKey k; std::memset(&k, 0, sizeof(k));
    k.program = g.program; k.layout = uint32_t(layoutId); k.topo = uint8_t(topo);
    k.colorFmt = uint32_t(screen ? s.scFormat : s.images[s.target.image].format);
    const unsigned offDepthIdx = (!screen && s.target.depth && s.target.depth < s.images.size() && s.images[s.target.depth].alive) ? s.target.depth : 0;
    const bool hasDepthAtt = screen || offDepthIdx != 0;
    k.depthFmt = screen ? uint32_t(s.depthFormat) : offDepthIdx ? uint32_t(s.images[offDepthIdx].format) : 0;
    k.blend = uint8_t(g.blend);
    k.depthTest = (hasDepthAtt && g.depthTest) ? 1 : 0; k.depthWrite = (hasDepthAtt && g.depthTest && g.depthWrite) ? 1 : 0; k.depthLEqual = g.depthLEqual ? 1 : 0;
    k.cull = !g.cull ? 0 : g.cullMode == 0x0404 ? 2 : g.cullMode == 0x0408 ? 3 : 1;
    k.frontCW = screen ? g.frontCW : !g.frontCW;      // (the offscreen picture is stored the OpenGL way up, which flips the winding Vulkan sees)
    const Pipe* pipe = getPipeline(k, *prog);
    if (!pipe) return false;
    VkCommandBuffer c = cmd();
    if (d.lastPipeline != pipe->pipeline) { vkCmdBindPipeline(c, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe->pipeline); d.lastPipeline = pipe->pipeline; }
    if (pipe->dummy) { VkDeviceSize zero = 0; vkCmdBindVertexBuffers(c, 1, 1, &s.zeroBuffer.buf, &zero); }
    // dynamic state: the viewport and scissor are converted to Vulkan's top-left origin on the screen (offscreen pictures keep OpenGL's)
    VkViewport vp; VkRect2D sc;
    if (screen) { vp = { float(g.vp[0]), float(th - g.vp[1]), float(g.vp[2]), -float(g.vp[3]), 0.0f, 1.0f }; }
    else vp = { float(g.vp[0]), float(g.vp[1]), float(g.vp[2]), float(g.vp[3]), 0.0f, 1.0f };
    int sx = 0, sy = 0, sw = tw, sh = th;
    if (g.scissorOn) { sx = g.sc[0]; sy = g.sc[1]; sw = g.sc[2]; sh = g.sc[3]; if (screen) sy = th - (sy + sh); }
    if (sx < 0) { sw += sx; sx = 0; } if (sy < 0) { sh += sy; sy = 0; }
    sw = std::max(0, std::min(sw, tw - sx)); sh = std::max(0, std::min(sh, th - sy));
    sc = { { sx, sy }, { uint32_t(sw), uint32_t(sh) } };
    if (!d.dynValid || std::memcmp(&vp, &d.lastVp, sizeof(vp)) != 0) { vkCmdSetViewport(c, 0, 1, &vp); d.lastVp = vp; }
    if (!d.dynValid || std::memcmp(&sc, &d.lastSc, sizeof(sc)) != 0) { vkCmdSetScissor(c, 0, 1, &sc); d.lastSc = sc; }
    if (!d.dynValid || std::memcmp(g.blendConst, d.lastBlend, 16) != 0) { vkCmdSetBlendConstants(c, g.blendConst); std::memcpy(d.lastBlend, g.blendConst, 16); }
    const float bias[2] = { g.polyOffset ? g.polyUnits : 0.0f, g.polyOffset ? g.polyFactor : 0.0f };
    if (!d.dynValid || bias[0] != d.lastBias[0] || bias[1] != d.lastBias[1]) { vkCmdSetDepthBias(c, bias[0], 0.0f, bias[1]); d.lastBias[0] = bias[0]; d.lastBias[1] = bias[1]; }
    const float lw = s.wideLines ? std::max(1.0f, g.lineWidth) : 1.0f;
    if (!d.dynValid || lw != d.lastLine) { vkCmdSetLineWidth(c, lw); d.lastLine = lw; }
    d.dynValid = true;
    // uniform block -> the ring, bound with a dynamic offset
    if (prog->clipMember >= 0) {
        int on = g.clipPlane ? 1 : 0, prev; std::memcpy(&prev, prog->shadow.data() + blob.uniforms[prog->clipMember].offset, 4);
        if (prev != on) { std::memcpy(prog->shadow.data() + blob.uniforms[prog->clipMember].offset, &on, 4); prog->dirty = true; }
    }
    if (blob.blockSize > 0) {
        if (prog->dirty || prog->ringSerial != s.frameSerial) {
            RingAlloc r = ringAlloc(size_t(blob.blockSize), std::max<VkDeviceSize>(s.props.limits.minUniformBufferOffsetAlignment, 16), true);
            if (!r.buf || !r.set) return false;
            std::memcpy(r.ptr, prog->shadow.data(), size_t(blob.blockSize));
            prog->ringBuf = r.buf; prog->ringOff = r.offset; prog->ringSet = r.set; prog->ringSerial = s.frameSerial; prog->dirty = false;
        }
        if (d.lastUboBuf != prog->ringBuf || d.lastUboOff != prog->ringOff) {
            const uint32_t off = uint32_t(prog->ringOff);
            vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_GRAPHICS, s.pipeLayouts[ns], 0, 1, &prog->ringSet, 1, &off);
            d.lastUboBuf = prog->ringBuf; d.lastUboOff = prog->ringOff; d.lastTexSet = VK_NULL_HANDLE;   // (a new set 0 under a layout change can unbind set 1: bind it again)
        }
    }
    // textures
    if (ns > 0) {
        VkDescriptorImageInfo infos[16];
        for (int i = 0; i < ns; ++i) { const Image& im = s.images[imgs[i]]; infos[i] = { samplerFor(im), im.view, sampledLayout(im) }; }
        VkDescriptorSet set = textureSet(*prog, infos, ns);
        if (!set) return false;
        if (set != d.lastTexSet || d.lastLayoutN != uint32_t(ns)) { vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_GRAPHICS, s.pipeLayouts[ns], 1, 1, &set, 0, nullptr); d.lastTexSet = set; d.lastLayoutN = uint32_t(ns); }
    }
    if (blob.usesFragCoord) {
        const float pc[2] = { screen ? float(th) : 0.0f, screen ? -1.0f : 1.0f };
        vkCmdPushConstants(c, s.pipeLayouts[ns], VK_SHADER_STAGE_FRAGMENT_BIT, 0, 8, pc);
    }
    s.vertexReadHazard = true;
    return true;
}

// ---- vertex buffers -------------------------------------------------------------------------------------------------------------------------
struct VB {
    int layout = 0, strideBytes = 0; bool stream = false;
    Buffer gpu; size_t gpuBytes = 0;              // device-local contents (static / arena)
    std::vector<uint8_t> shadow; bool dirty = true; uint64_t ringSerial = 0; VkBuffer ringBuf = VK_NULL_HANDLE; VkDeviceSize ringOff = 0;   // streamed contents
    Buffer index; int indexCount = 0;
    bool valid() const { return layout != 0; }
};
inline void vbSetLayout(VB& v, int strideBytes, const std::vector<VAttr>& attrs) { v.layout = internLayout(strideBytes, attrs); v.strideBytes = strideBytes; }

// Copies bytes into a device-local buffer through the ring (outside a render pass)
inline void bufferWrite(Buffer& dst, size_t offset, const void* data, size_t bytes) {
    State& s = S();
    if (!bytes || !dst.valid() || !ensureOutside()) return;
    RingAlloc r = ringAlloc(bytes, 16);
    if (!r.buf) return;
    std::memcpy(r.ptr, data, bytes);
    if (s.vertexReadHazard) {   // earlier draws may still be reading what is about to be replaced
        VkMemoryBarrier2 mb{ VK_STRUCTURE_TYPE_MEMORY_BARRIER_2 };
        mb.srcStageMask = VK_PIPELINE_STAGE_2_VERTEX_INPUT_BIT; mb.dstStageMask = VK_PIPELINE_STAGE_2_TRANSFER_BIT; mb.dstAccessMask = VK_ACCESS_2_TRANSFER_WRITE_BIT;
        VkDependencyInfo di{ VK_STRUCTURE_TYPE_DEPENDENCY_INFO }; di.memoryBarrierCount = 1; di.pMemoryBarriers = &mb;
        vkCmdPipelineBarrier2(cmd(), &di);
        s.vertexReadHazard = false;
    }
    VkBufferCopy c{ r.offset, offset, bytes };
    vkCmdCopyBuffer(cmd(), r.buf, dst.buf, 1, &c);
    s.transferPending = true;
}
inline void vbReleaseGpu(VB& v) { destroyBufferLater(v.gpu); v.gpuBytes = 0; }
inline void vbRelease(VB& v) {
    if (!S().alive) { v = VB{}; return; }
    destroyBufferLater(v.gpu); destroyBufferLater(v.index);
    v = VB{};
}
// OpenGL's glBufferData: new contents (and size)
inline void vbSetData(VB& v, const void* data, size_t bytes, bool stream) {
    if (!S().alive) return;
    v.stream = stream;
    if (stream) {
        if (v.gpu.valid()) vbReleaseGpu(v);
        v.shadow.resize(bytes);
        if (data && bytes) std::memcpy(v.shadow.data(), data, bytes);
        v.dirty = true;
        return;
    }
    v.shadow.clear(); v.shadow.shrink_to_fit();
    if (!bytes) { vbReleaseGpu(v); return; }
    if (!v.gpu.valid() || v.gpu.size < bytes || v.gpu.size > bytes * 2 + 4096) {
        vbReleaseGpu(v);
        if (!createBuffer(bytes, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT, false, v.gpu)) { report("vertex buffer: out of memory"); return; }
    }
    v.gpuBytes = bytes;
    if (data) bufferWrite(v.gpu, 0, data, bytes);
}
inline void vbUpdate(VB& v, size_t offset, const void* data, size_t bytes) {
    if (v.stream) { if (offset + bytes <= v.shadow.size()) { std::memcpy(v.shadow.data() + offset, data, bytes); v.dirty = true; } return; }
    if (v.gpu.valid() && offset + bytes <= v.gpu.size) bufferWrite(v.gpu, offset, data, bytes);
}
inline void vbSetIndices(VB& v, const unsigned* idx, int count) {
    if (!S().alive) return;
    destroyBufferLater(v.index); v.indexCount = count;
    if (count <= 0) return;
    if (!createBuffer(size_t(count) * 4, VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT, false, v.index)) return;
    bufferWrite(v.index, 0, idx, size_t(count) * 4);
}
// Where the card reads this buffer's vertices from for the current frame
inline bool vbSource(VB& v, VkBuffer& buf, VkDeviceSize& off) {
    if (v.stream) {
        if (v.shadow.empty()) return false;
        if (v.dirty || v.ringSerial != S().frameSerial) {
            RingAlloc r = ringAlloc(v.shadow.size(), 16);
            if (!r.buf) return false;
            std::memcpy(r.ptr, v.shadow.data(), v.shadow.size());
            v.ringBuf = r.buf; v.ringOff = r.offset; v.ringSerial = S().frameSerial; v.dirty = false;
        }
        buf = v.ringBuf; off = v.ringOff; return true;
    }
    if (!v.gpu.valid()) return false;
    buf = v.gpu.buf; off = 0; return true;
}
inline void vbDraw(VB& v, int topo, int first, int count) {
    if (count <= 0 || !v.valid()) return;
    VkBuffer b; VkDeviceSize o;
    if (!vbSource(v, b, o)) return;
    if (!prepareDraw(topo, v.layout)) return;
    o += VkDeviceSize(first) * 0;   // (the first vertex goes to vkCmdDraw, the binding stays at the buffer start)
    vkCmdBindVertexBuffers(cmd(), 0, 1, &b, &o);
    vkCmdDraw(cmd(), uint32_t(count), 1, uint32_t(first), 0);
}
inline void vbDrawMulti(VB& v, const int* firsts, const int* counts, int n) {
    if (n <= 0 || !v.valid()) return;
    VkBuffer b; VkDeviceSize o;
    if (!vbSource(v, b, o)) return;
    if (!prepareDraw(0, v.layout)) return;
    vkCmdBindVertexBuffers(cmd(), 0, 1, &b, &o);
    for (int i = 0; i < n; ++i) if (counts[i] > 0) vkCmdDraw(cmd(), uint32_t(counts[i]), 1, uint32_t(firsts[i]), 0);
}
inline void vbDrawIndexed(VB& v, int count) {
    if (count <= 0 || !v.valid() || !v.index.valid()) return;
    VkBuffer b; VkDeviceSize o;
    if (!vbSource(v, b, o)) return;
    if (!prepareDraw(0, v.layout)) return;
    vkCmdBindVertexBuffers(cmd(), 0, 1, &b, &o);
    vkCmdBindIndexBuffer(cmd(), v.index.buf, 0, VK_INDEX_TYPE_UINT32);
    vkCmdDrawIndexed(cmd(), uint32_t(count), 1, 0, 0, 0);
}
inline void drawFullscreenTriangle() { if (prepareDraw(0, 0)) vkCmdDraw(cmd(), 3, 1, 0, 0); }

// ---- images the engine sees as textures -------------------------------------------------------------------------------------------------------
inline unsigned textureCreate2D(int w, int h, VkFormat fmt, bool depth, bool colorTarget, unsigned reuse) { return createImage(0, w, h, 1, fmt, depth, colorTarget ? 1 : 0, reuse); }

// glCopyTexSubImage2D: the lower-left w x h of what is drawn to now (colour, or depth when the texture is a depth one)
inline bool copyFromTarget(unsigned dst, int w, int h) {
    State& s = S();
    if (!dst || !ensureOutside() || !s.images[dst].alive) return false;
    const bool wantDepth = s.images[dst].depth;
    unsigned src = 0; bool flip = false;
    if (s.target.screen) { if (!s.screenOK) return false; src = wantDepth ? s.depthImage : screenImage(); flip = true; }
    else { if (wantDepth || !s.target.image) return false; src = s.target.image; }
    if (!src || src == dst) return false;
    Image& si = s.images[src]; Image& di = s.images[dst];
    w = std::min(w, std::min(si.w, di.w)); h = std::min(h, std::min(si.h, di.h));
    if (w <= 0 || h <= 0) return false;
    if (wantDepth && si.format != di.format) return false;
    toLayout(src, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL); toLayout(dst, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL); flushBarriers();
    VkImageBlit b{};
    const VkImageAspectFlags asp = wantDepth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT;
    b.srcSubresource = { asp, 0, 0, 1 }; b.dstSubresource = { asp, 0, 0, 1 };
    if (flip) { b.srcOffsets[0] = { 0, si.h, 0 }; b.srcOffsets[1] = { w, si.h - h, 1 }; }   // the screen is stored top row first: read it upside down
    else { b.srcOffsets[0] = { 0, 0, 0 }; b.srcOffsets[1] = { w, h, 1 }; }
    b.dstOffsets[0] = { 0, 0, 0 }; b.dstOffsets[1] = { w, h, 1 };
    vkCmdBlitImage(cmd(), si.image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, di.image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &b, VK_FILTER_NEAREST);
    s.dirty.push_back(dst);
    return true;
}

// ---- the card's own timer ------------------------------------------------------------------------------------------------------------------------
struct GpuTimer {
    static constexpr int kRing = 4;
    int base = -1, head = 0; bool busy[kRing] = {}, open = false;
    bool setup() {
        State& s = S(); Draw& d = D();
        if (!s.alive || !s.timestamps) return false;
        if (!d.timerPool) {
            VkQueryPoolCreateInfo qi{ VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO }; qi.queryType = VK_QUERY_TYPE_TIMESTAMP; qi.queryCount = 64;
            if (vkCreateQueryPool(s.dev, &qi, nullptr, &d.timerPool) != VK_SUCCESS) { s.timestamps = false; return false; }
        }
        if (base < 0) { if (d.timerNext + kRing * 2 > 64) return false; base = d.timerNext; d.timerNext += kRing * 2; }
        return true;
    }
    void begin() {
        if (!setup() || busy[head]) return;
        if (!S().frameOpen) beginFrame();
        vkResetQueryPool(S().dev, D().timerPool, uint32_t(base + head * 2), 2);
        vkCmdWriteTimestamp2(cmd(), VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, D().timerPool, uint32_t(base + head * 2));
        open = true;
    }
    double end() {
        if (!setup() || !open) return poll();
        vkCmdWriteTimestamp2(cmd(), VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, D().timerPool, uint32_t(base + head * 2 + 1));
        busy[head] = true; head = (head + 1) % kRing; open = false;
        return poll();
    }
    double poll() {
        double r = -1.0;
        if (base < 0) return r;
        for (int i = 0; i < kRing; ++i) {
            const int k = (head + i) % kRing;
            if (!busy[k]) continue;
            uint64_t res[4] = {};   // (value, availability) x 2
            VkResult q = vkGetQueryPoolResults(S().dev, D().timerPool, uint32_t(base + k * 2), 2, sizeof(res), res, 16, VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WITH_AVAILABILITY_BIT);
            if ((q != VK_SUCCESS && q != VK_NOT_READY) || !res[1] || !res[3]) continue;
            busy[k] = false;
            r = double(res[2] - res[0]) * double(S().props.limits.timestampPeriod) / 1.0e6;
        }
        return r;
    }
};

}} // namespace rhi::vk
