// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// GLSL to SPIR-V while the game runs (glslang), for shader packs on Vulkan.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace shadercompile {
// False and a message in `error` if the text does not compile, or the engine was built without the compiler.
bool toSpirv(const std::string& source, bool fragment, std::vector<uint32_t>& out, std::string& error);
}
