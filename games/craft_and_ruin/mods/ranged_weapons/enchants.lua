-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Enchantments for bows, crossbows and thrown weapons (ranged.register_enchant). Put one on the weapon in hand with /enchant <name> [level].
-- Each one is saved in the item's data. The player's game reads them when the weapon is used and sends them to the world, which checks
-- the names and levels (a level above the maximum is cut down) before it uses them.
if not (ranged and ranged.register_enchant) then return end
local function once(name, def) if not ranged.enchants[name] then ranged.register_enchant(name, def) end end

once("power", { title = "Power", max_level = 5, types = { "bow", "crossbow" },
    modify = function(ctx, level) ctx.damage = ctx.damage * (1 + 0.25 * (level + 1)) end })

once("punch", { title = "Punch", max_level = 2, types = { "bow", "crossbow" },
    on_hit = function(ctx)
        local d = ctx.body and ctx.body.data or {}
        if ctx.kind == "entity" and ctx.target.add_velocity then
            ctx.target:add_velocity((d.dx or 0) * 3 * ctx.level, 2, (d.dz or 0) * 3 * ctx.level)
        end
    end })

once("flame", { title = "Flame", max_level = 1, types = { "bow", "crossbow", "thrown" },
    on_hit = function(ctx) if ctx.kind == "entity" and ctx.target.set_fire then ctx.target:set_fire(5) end end })

once("infinity", { title = "Infinity", max_level = 1, types = { "bow", "crossbow" },
    keeps_ammo = function(level, ammo) return ammo == "arrow" end })

once("quick_charge", { title = "Quick Charge", max_level = 3, types = { "bow", "crossbow" },
    draw_time = function(level) return 1 - 0.2 * level end })

once("multishot", { title = "Multishot", max_level = 1, types = { "crossbow" },
    modify = function(ctx) ctx.pellets = math.max(ctx.pellets, 3); ctx.spread = math.max(ctx.spread, 7) end })

once("piercing", { title = "Piercing", max_level = 4, types = { "crossbow", "bow" },
    modify = function(ctx, level) ctx.pierce = math.max(ctx.pierce or 0, level) end })
