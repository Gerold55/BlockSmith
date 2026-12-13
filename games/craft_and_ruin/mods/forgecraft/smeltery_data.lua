-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/smeltery_data.lua: what the smeltery ships with. Plain Lua (given the core), another mod adds its own the same way:
--   forgecraft.smeltery.add_fluid{ name = "ruby", title = "Molten Ruby", color = { 220, 40, 80 }, ingot = "ruby_ingot", block = "ruby_block" }
--   forgecraft.smeltery.add_melting("ruby_ingot", "ruby", 144, 800)       -- item, liquid, mB, melting point
--   forgecraft.smeltery.add_alloy("bronze", { copper = 3, tin = 1 }, 4)   -- 3 parts + 1 part make 4 parts
return function(S)
    local I, B = S.INGOT, S.BLOCK
    local function metal(name, title, color, temp, ore)
        S.add_fluid{ name = name, title = "Molten " .. title, color = color, ingot = name .. "_ingot", block = name .. "_block" }
        S.add_melting(name .. "_ingot", name, I, temp)
        S.add_melting(name .. "_block", name, B, temp)
        if ore then S.add_melting(ore, name, 2 * I, temp) end          -- an ore gives two ingots, like Tinkers' Construct
    end
    metal("iron",   "Iron",   { 205, 205, 215 }, 800, "ore_iron")
    metal("gold",   "Gold",   { 250, 214, 55 },  600, "ore_gold")
    metal("copper", "Copper", { 200, 110, 60 },  700, "ore_copper")
    metal("tin",    "Tin",    { 190, 200, 210 }, 500, "ore_tin")
    -- alloys: only made by mixing liquids; their ingots can be melted down again
    metal("bronze",    "Bronze",    { 190, 140, 60 },  760)
    metal("steel",     "Steel",     { 120, 130, 150 }, 950)
    metal("riftsteel", "Riftsteel", { 150, 100, 255 }, 1000)
    S.add_fluid{ name = "obsidian", title = "Molten Obsidian", color = { 60, 30, 100 } }
    S.add_melting("obsidian", "obsidian", 2 * I, 1000)
    S.add_fluid{ name = "rift", title = "Molten Rift Crystal", color = { 190, 120, 255 } }
    S.add_melting("rift:rift_crystal", "rift", I, 900)

    S.add_alloy("bronze", { copper = 3, tin = 1 }, 4)
    S.add_alloy("steel", { iron = 2, obsidian = 1 }, 2)          -- (some of the obsidian is the "carbon")
    S.add_alloy("riftsteel", { steel = 2, rift = 1 }, 2)

    S.add_fuel("lava", 1000)

    -- casts: what a casting table or basin does with a liquid
    S.add_cast("forgecraft:cast_ingot", { amount = I, time = 4, product = function(fluid) local f = S.fluids[fluid]; return f and f.ingot end })
    S.add_cast("forgecraft:basin", { amount = B, time = 12, product = function(fluid) local f = S.fluids[fluid]; return f and f.block end, no_cast = true })
end
