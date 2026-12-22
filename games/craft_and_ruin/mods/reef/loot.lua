-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- What the sunken ruins hold. Change it from any mod: loot.add_entry("reef:chests/salvage", { item = "...", weight = 5 })
if not (loot and loot.register) then return end
loot.register("reef:chests/salvage", { pools = {
    { rolls = { 3, 5 }, entries = {
        { item = "reef:pearl_dust",    count = { 2, 6 }, weight = 14 },
        { item = "reef:abyssal_fiber", count = { 3, 8 }, weight = 10 },
        { item = "reef:rope",          count = { 1, 3 }, weight = 8 },
        { item = "reef:canvas",        count = { 1, 2 }, weight = 6 },
        { item = "copper_ingot",       count = { 2, 6 }, weight = 10 },
        { item = "ore_gold",           count = { 1, 3 }, weight = 6 },
        { item = "gold_ingot",         count = { 1, 3 }, weight = 5 },
        { item = "verdigris_masonry",  count = { 4, 10 }, weight = 8 },
        { item = "bone",               count = { 1, 4 }, weight = 5 },
        { empty = true, weight = 4 } } },
    { chance = 0.30, rolls = 1, entries = {
        { item = "reef:air_tank", weight = 3 }, { item = "diving_bell", weight = 2 }, { item = "ore_diamond", count = { 1, 2 }, weight = 2 } } } } })
