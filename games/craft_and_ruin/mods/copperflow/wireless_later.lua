-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/wireless_later.lua - the later wireless stages: Relay Tower, Resonance Crystal, Ancient Network Core, World Signal Nexus,
-- Dimensional Beacon, Rift Receiver, and the Hand Controller with a channel of its own per item.
-- The RULES are in core.lua (tower/crystal/netcore/nexus/dimbeacon/rift kinds); this file only gives them blocks, models, recipes and hooks.
-- Loaded by init.lua with X = the helpers init.lua has (model, box, all, tops, reg, callbacks, SOLID ...).
local X = ...
local C = X.C
local box, all, tops, model, reg, callbacks = X.box, X.all, X.tops, X.model, X.reg, X.callbacks

-- ---- models -----------------------------------------------------------------------------------------------------------------------
model("copperflow_tower", { ["0"] = "copperflow_tower" }, {
    box({ 2, 0, 2 }, { 14, 2, 14 }, all("#0")), box({ 7, 2, 7 }, { 9, 12, 9 }, all("#0")),
    box({ 3, 10, 3 }, { 13, 12, 13 }, all("#0")), box({ 6, 12, 6 }, { 10, 16, 10 }, all("#0")) })
model("copperflow_crystal", { ["0"] = "copperflow_crystal" }, {
    box({ 5, 0, 5 }, { 11, 9, 11 }, all("#0")), box({ 6.5, 9, 6.5 }, { 9.5, 14, 9.5 }, all("#0")), box({ 2, 0, 9 }, { 5, 5, 12 }, all("#0")) })
for ch = 1, 16 do
    for _, st in ipairs({ "off", "on" }) do
        model("copperflow_dimbeacon_" .. ch .. "_" .. st, { ["0"] = "copperflow_dimbeacon_" .. ch .. "_" .. st }, {
            box({ 2, 0, 2 }, { 14, 3, 14 }, all("#0")), box({ 5, 3, 5 }, { 11, 12, 11 }, all("#0")) })
        model("copperflow_rift_" .. ch .. "_" .. st, { ["0"] = "copperflow_rift_" .. ch .. "_" .. st }, {
            box({ 1, 0, 1 }, { 15, 3, 15 }, all("#0")), box({ 4, 3, 4 }, { 12, 6, 12 }, all("#0")) })
        model("copperflow_nexus_" .. ch .. "_" .. st, { ["0"] = "copperflow_nexus_" .. ch .. "_" .. st }, {
            box({ 1, 0, 1 }, { 15, 5, 15 }, all("#0")), box({ 4, 5, 4 }, { 12, 12, 12 }, all("#0")) })
    end
end

-- ---- blocks -----------------------------------------------------------------------------------------------------------------------
reg("copperflow:tower", "copperflow_tower", callbacks({ walkable = true }), nil, nil)
reg("copperflow:crystal", "copperflow_crystal", callbacks({ walkable = true, light = 6 }), nil, nil)
X.cube("copperflow:netcore", "copperflow_netcore.png", { light = 4 }, nil)
local NAMES = { dimbeacon = "Dimensional Beacon", rift = "Rift Receiver", nexus = "World Signal Nexus" }
for _, st in ipairs({ "off", "on" }) do
    local on = st == "on"
    for ch = 1, 16 do
        for kind, label in pairs(NAMES) do
            local p = callbacks({ walkable = true, light = on and 8 or 0 })
            p.description = label .. " (channel " .. ch .. ")"
            reg("copperflow:" .. kind .. "_" .. ch .. "_" .. st, "copperflow_" .. kind .. "_" .. ch .. "_" .. st, p,
                (ch == 1 and not on) and nil or ("copperflow:" .. kind .. "_1_off"))
        end
    end
end
X.DISPLAY.tower, X.DISPLAY.crystal, X.DISPLAY.netcore = "Relay Tower", "Resonance Crystal", "Ancient Network Core"

-- ---- after a load: the parts sign in again --------------------------------------------------------------------------------------------
local names = { "copperflow:tower", "copperflow:crystal", "copperflow:netcore" }
for _, st in ipairs({ "off", "on" }) do
    for ch = 1, 16 do for kind in pairs(NAMES) do names[#names + 1] = "copperflow:" .. kind .. "_" .. ch .. "_" .. st end end
end
engine.register_lbm({ name = "copperflow:sign_in_later", nodenames = names, run_at_every_load = true,
    action = function(x, y, z) X.core().on_change(x, y, z, nil) end })
-- a tower, crystal or core that is BROKEN changes the network: nobody is told by the engine, so we tell everyone
local NETWORK = { ["copperflow:tower"] = true, ["copperflow:crystal"] = true, ["copperflow:netcore"] = true }
events.on("block_broken", function(e) if NETWORK[e.block] then X.core().network_changed() end end, { name = "copperflow_network_broken" })

-- ---- recipes ----------------------------------------------------------------------------------------------------------------------
local done = false
events.on("update", function()
    if done then return end
    done = true
    if not (survival and survival.register_craft) then return end
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local function craft(id, out, count, grid, ...)
        if have(...) then survival.register_craft({ id = "copperflow:" .. id, output = out, count = count, recipe = grid }) end
    end
    local Cu, St, Cb, Co = "ore_copper", "stick", "cobble", "ore_coal"
    local Tx, Rx, Cn, Ch = "copperflow:transmitter_1_off", "copperflow:receiver_1_off", "copperflow:conduit_0", "copperflow:charged"
    craft("tower",     "copperflow:tower", 1, { { St, Tx, St }, { St, Cu, St }, { Cb, Cb, Cb } }, St, Cu, Cb)
    craft("crystal",   "copperflow:crystal", 1, { { Co, Cu, Co }, { Cu, Ch, Cu }, { Co, Cu, Co } }, Co, Cu)
    craft("netcore",   "copperflow:netcore", 1, { { Cb, Tx, Cb }, { Rx, "copperflow:crystal", Rx }, { Cb, Ch, Cb } }, Cb)
    craft("nexus",     "copperflow:nexus_1_off", 1, { { "copperflow:crystal", Tx, "copperflow:crystal" }, { Cn, "copperflow:netcore", Cn } }, Cn)
    craft("dimbeacon", "copperflow:dimbeacon_1_off", 1, { { "copperflow:crystal" }, { Tx }, { Ch } }, Cn)
    craft("rift",      "copperflow:rift_1_off", 1, { { "copperflow:crystal" }, { Rx }, { Ch } }, Cn)
end, { name = "copperflow_recipes_later" })

-- ---- the hand controller: one item per channel ---------------------------------------------------------------------------------------
-- copperflow:hand_controller is channel 1 (the item you already had). copperflow:hand_controller_2 ... _16 are the same remote on
-- another channel. Right-click holds the channel on, right-click again lets go. To change the channel CRAFT the remote alone: it
-- turns the dial to the next channel (16 -> 1). Each remote remembers its own channel because the channel IS the item.
-- Joined players: the click is sent to the server (copperflow:hand "<channel>") because the rules run there.
local hand_held = {}                       -- channel -> player name that holds it on ("" for a local player)
local function hand_name(ch) return ch == 1 and "copperflow:hand_controller" or ("copperflow:hand_controller_" .. ch) end
X.hand_name = hand_name
local function hand_toggle(ch, who)
    local core = X.core()
    local was = core.hand[ch]
    if was then hand_held[ch] = nil else hand_held[ch] = who or "" end
    core.set_hand(ch, not was)
    return not was
end
X.hand_toggle = hand_toggle
for ch = 1, 16 do
    local name = hand_name(ch)
    if ch > 1 then
        engine.register_block(name, 1, 1, 1, "copperflow_hand_controller_" .. ch .. ".png", nil,
            { description = "Hand Controller (channel " .. ch .. ")", inventory_image = "copperflow_hand_controller_" .. ch .. ".png", hardness = 1.0,
              drops = name, pick = name, in_creative = false })
    end
    engine.register_item_use(name, function(pointed)
        if engine.is_authority and engine.is_authority() then hand_toggle(ch, "")
        elseif engine.send_to_server then engine.send_to_server("copperflow:hand", tostring(ch)) end
        return true
    end)
end
-- the server side of a joined player's click (the rules run on the server)
local prev_msg = _G.on_mod_message
_G.on_mod_message = function(who, channel, data, ...)
    if channel == "copperflow:hand" then
        local ch = tonumber(data)
        if ch and ch >= 1 and ch <= 16 and ch == math.floor(ch) then hand_toggle(ch, who) end
        return
    end
    if prev_msg then return prev_msg(who, channel, data, ...) end
end
-- a player who leaves lets go of what they held
local prev_leave = _G.on_player_leave
_G.on_player_leave = function(who, ...)
    for ch, w in pairs(hand_held) do if w == who then hand_held[ch] = nil; X.core().set_hand(ch, false) end end
    if prev_leave then return prev_leave(who, ...) end
end
-- crafting a remote alone turns its dial
local done2 = false
events.on("update", function()
    if done2 then return end
    done2 = true
    if not (survival and survival.register_craft) then return end
    for ch = 1, 16 do
        survival.register_craft({ id = "copperflow:hand_dial_" .. ch, output = hand_name(ch % 16 + 1), count = 1, recipe = { { hand_name(ch) } } })
    end
end, { name = "copperflow_hand_dial" })
