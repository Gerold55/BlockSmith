-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Magic (Craft & Ruin): status effects, enchantments and the commands for them.
--
--   effects.lua   night vision, strength, weakness, resistance, fire resistance, water breathing, invisibility, hunger, saturation,
--                 blindness, nausea, levitation, glowing, mining fatigue, wither, absorption, health boost, luck, bad luck,
--                 instant health, instant damage - on top of the library's speed, slowness, haste, jump boost, slow falling,
--                 regeneration and poison.
--   enchants.lua  sharpness, smite-like "bane", efficiency, unbreaking, silk touch, fortune, fire aspect, lifesteal, lumberjack.
--   commands.lua  /effect, /enchant, /effects (see docs/guides/magic.md)
--   potions.lua   a bottle for each effect (drink it with right-click), brewed from a glass bottle + one ingredient
--
-- Everything is plain Lua on the public API (effects.*, enchantments.*, chat.register_command). Copy any part for your own mod.
magic = magic or {}
local function load(file)
    local ok, err = pcall(dofile, g_CurrentModPath .. "/" .. file)
    if not ok then print("[Magic] " .. file .. " failed: " .. tostring(err)) end
end
for _, f in ipairs({ "effects.lua", "enchants.lua", "potions.lua", "commands.lua" }) do load(f) end
print("[Magic] Ready")
