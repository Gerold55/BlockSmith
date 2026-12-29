-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- product.lua: in a single-game build (engine.product()) the title screen has no buttons for what was left out.
-- product_has(feature) -> false only in such a build without it: "mods", "online_content", "texture_packs",
-- "shader_packs", "client_mods", "multiplayer". (The engine refuses these itself; this is only what the menus show.)
local made = engine.product and engine.product()

function product_has(feature)
    return not made or made[feature] ~= false
end

if not made then return end

local BUTTON = { multiplayer = "multiplayer", mods = "mods", texturepacks = "texture_packs", online = "online_content" }
local before = on_update
function on_update(dt, ...)                       -- (other scripts add their buttons later, so look again each time)
    if main_menu and main_menu.remove_button then
        for id, feature in pairs(BUTTON) do
            if not product_has(feature) then main_menu.remove_button(id) end
        end
    end
    if before then return before(dt, ...) end
end
