// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "ShaderCompile.h"

#ifdef BLOCKSMITH_HAS_GLSLANG
#include <glslang/Public/ResourceLimits.h>
#include <glslang/Public/ShaderLang.h>
#include <SPIRV/GlslangToSpv.h>

namespace shadercompile {

bool toSpirv(const std::string& source, bool fragment, std::vector<uint32_t>& out, std::string& error) {
    static const bool ready = glslang::InitializeProcess();
    if (!ready) { error = "the shader compiler could not start"; return false; }
    const EShLanguage stage = fragment ? EShLangFragment : EShLangVertex;
    glslang::TShader shader(stage);
    const char* text = source.c_str();
    shader.setStrings(&text, 1);
    shader.setEnvInput(glslang::EShSourceGlsl, stage, glslang::EShClientVulkan, 100);
    // (the 1.2 target on purpose: with 1.3, `discard` becomes an instruction that needs a device feature the engine doesn't ask for)
    shader.setEnvClient(glslang::EShClientVulkan, glslang::EShTargetVulkan_1_2);
    shader.setEnvTarget(glslang::EShTargetSpv, glslang::EShTargetSpv_1_5);
    const EShMessages messages = static_cast<EShMessages>(EShMsgSpvRules | EShMsgVulkanRules);
    if (!shader.parse(GetDefaultResources(), 450, false, messages)) { error = shader.getInfoLog(); return false; }
    glslang::TProgram program;
    program.addShader(&shader);
    if (!program.link(messages)) { error = program.getInfoLog(); return false; }
    out.clear();
    glslang::GlslangToSpv(*program.getIntermediate(stage), out);
    return !out.empty();
}

}
#else
namespace shadercompile {
bool toSpirv(const std::string&, bool, std::vector<uint32_t>&, std::string& error) {
    error = "this build has no shader compiler, so shader packs need the OpenGL renderer";
    return false;
}
}
#endif
