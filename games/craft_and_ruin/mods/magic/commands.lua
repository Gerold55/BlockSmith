-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- /effect give <effect> [seconds] [level] [player]    /effect clear [effect] [player]    /effect list
-- /effects                                            what is on you now
-- /enchant <name> [level]    /enchant list    /enchant clear      (the tool in your hand)
-- Operators only for giving (in single player you are one). Handled where the game runs: single player, hosting, dedicated server.
if not (chat and chat.register_command and events and events.on) then return end
chat.register_command("effect", "/effect give <effect> [seconds] [level] [player] | clear [effect] [player] | list", "Give or remove a status effect (night_vision, strength, invisibility...)")
chat.register_command("effects", "/effects", "Show the effects on you")
chat.register_command("enchant", "/enchant <name> [level] | list | clear", "Enchant the tool in your hand")

local function authority() return not engine.is_authority or engine.is_authority() end
local function words(text) local a = {}; for w in text:gmatch("%S+") do a[#a + 1] = w end; return a end
local function secs(n) return effects.time_text and effects.time_text(n) or (math.floor(n) .. "s") end

local function describe(player)
    local list, out = effects.list(player) or {}, {}
    for _, e in ipairs(list) do
        local d = effects.get_def(e.id) or {}
        out[#out + 1] = string.format("%s %s (%s)", d.title or e.id, effects.level_text(e.level), secs(e.remaining or 0))
    end
    return #out > 0 and table.concat(out, ", ") or "no effects"
end

events.on("chat_command", function(e)
    local a = words(e.text or "")
    local cmd = a[1]
    if cmd ~= "effect" and cmd ~= "effects" and cmd ~= "enchant" then return false end
    if not authority() then return false end
    local say = e.reply or function(t) chat.send(t, 0.8, 0.9, 1) end
    local self_name = e.player or (engine.get_player_name and engine.get_player_name())

    if cmd == "effects" or (cmd == "effect" and a[2] == "list" and false) then
        say("Effects: " .. describe(self_name)); return true
    end

    if cmd == "effect" then
        local sub = a[2]
        if sub == "list" then
            say("Effects you can give: " .. table.concat(magic.effect_ids, ", ")); return true
        end
        if e.is_operator == false then say("Only operators can change effects"); return true end
        if sub == "give" then
            local id = a[3]
            if not id then say("/effect give <effect> [seconds] [level] [player]"); return true end
            local def = effects.get_def("magic:" .. id) or effects.get_def(id) or effects.get_def("base:" .. id)
            if not def then say("No effect called '" .. id .. "'. /effect list shows them"); return true end
            local seconds, level = tonumber(a[4]) or 30, tonumber(a[5]) or 1
            local target = a[6] or self_name
            if seconds <= 0 or seconds > 100000 then say("Seconds must be between 1 and 100000"); return true end
            local ok = effects.apply(target, effects.get_def("magic:" .. id) and ("magic:" .. id) or id, { duration = seconds, level = level, source = "command" })
            say(ok and string.format("%s: %s %s for %s", target, def.title or id, effects.level_text(level), secs(seconds)) or "Not applied (a stronger one is already on)")
            return true
        elseif sub == "clear" then
            local target = a[4] or self_name
            if a[3] and a[3] ~= "all" then
                local full = effects.get_def("magic:" .. a[3]) and ("magic:" .. a[3]) or a[3]
                effects.remove(target, full); say("Removed " .. a[3] .. " from " .. target)
            else effects.clear(target); say("All effects cleared on " .. target) end
            return true
        end
        say("/effect give <effect> [seconds] [level] [player]   /effect clear [effect] [player]   /effect list")
        return true
    end

    -- /enchant: the tool in the hand (hotbar), so single player and hosting
    if not (enchantments and hotbar and hotbar.get_active_slot) then say("Enchanting is not available here"); return true end
    if a[2] == "list" or not a[2] then
        local slot = hotbar.get_active_slot()
        local held = hotbar.get_slot(slot)
        local names = enchantments.list and enchantments.list(held ~= "" and held or nil) or {}
        local have = enchantments.describe and enchantments.describe(slot) or {}
        say("Fits this item: " .. (#names > 0 and table.concat(names, ", ") or "nothing") .. ((#have > 0) and ("   On it: " .. table.concat(have, ", ")) or ""))
        return true
    end
    if e.is_operator == false then say("Only operators can enchant with a command"); return true end
    local slot = hotbar.get_active_slot()
    if a[2] == "clear" then enchantments.clear(slot); say("Enchantments removed"); return true end
    if not enchantments.exists(a[2]) then say("No enchantment called '" .. a[2] .. "'. /enchant list shows what fits"); return true end
    local ok, why = enchantments.apply(slot, a[2], tonumber(a[3]) or 1)
    say(ok and ("Enchanted: " .. enchantments.title(a[2], tonumber(a[3]) or 1)) or ("Can't: " .. tostring(why)))
    return true
end)
