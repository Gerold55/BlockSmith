-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The enchanting bell. Right-click a diving bell holding a tool or weapon:
--   it spends pearl dust (reef.enchant_cost per level, default 3) and puts one fitting enchantment on the item.
--   hold luminous gel in your OFF hotbar slot (the slot right after the one you hold) to allow level 3 and above; otherwise the cap is 2.
-- It picks at random from the enchantments that fit the item (enchantments.list), so repeat it for more. Needs the magic mod.
--   reef.enchant_cost = 3      reef.enchant_max_plain = 2
reef.enchant_cost = reef.enchant_cost or 3
reef.enchant_max_plain = reef.enchant_max_plain or 2
local function say(t) if chat and chat.send then chat.send(t, 0.7, 0.95, 1) end end

-- how many of an item the hotbar holds, and take n from the first slots that have it
local function hotbar_count(name)
    local n = 0
    for i = 1, 9 do local it, c = hotbar.get_slot(i); if it == name then n = n + (c or 1) end end
    return n
end
local function hotbar_take(name, n)
    for i = 1, 9 do
        local it, c = hotbar.get_slot(i)
        if it == name and n > 0 then
            local use = math.min(n, c or 1); n = n - use
            if (c or 1) - use > 0 then hotbar.set_slot(i, it, (c or 1) - use) else hotbar.set_slot(i, "", 0) end
        end
    end
end

function reef.enchant_held()
    if not (enchantments and enchantments.list and enchantments.apply and hotbar and hotbar.get_active_slot) then return false, "no enchanting here" end
    local slot = hotbar.get_active_slot()
    local held = hotbar.get_slot(slot)
    if held == "" or held == nil then return false, "hold a tool or weapon" end
    local options = enchantments.list(held) or {}
    if #options == 0 then return false, "nothing fits this item" end
    local cost = reef.enchant_cost
    local creative = engine.is_creative and engine.is_creative()
    if not creative and hotbar_count("reef:pearl_dust") < cost then return false, "needs " .. cost .. " pearl dust in your hotbar" end
    local gel = false
    local nxt = hotbar.get_slot((slot % 9) + 1)
    if nxt == "reef:luminous_gel" then gel = true end
    local name = options[math.random(#options)]
    local cap = gel and 3 or reef.enchant_max_plain
    local level = math.random(1, cap)
    local ok, why = enchantments.apply(slot, name, level)
    if not ok then return false, tostring(why) end
    if not creative then
        hotbar_take("reef:pearl_dust", cost)
        if gel then local it, c = hotbar.get_slot((slot % 9) + 1); if (c or 1) > 1 then hotbar.set_slot((slot % 9) + 1, it, c - 1) else hotbar.set_slot((slot % 9) + 1, "", 0) end end
    end
    return true, enchantments.title and enchantments.title(name, level) or name
end

function reef.bell_click(pos)
    if not (hotbar and hotbar.get_active_slot) then return false end
    local ok, msg = reef.enchant_held()
    if ok then say("The bell hums. Enchanted: " .. msg) else say("The bell stays silent: " .. msg) end
    return true
end
