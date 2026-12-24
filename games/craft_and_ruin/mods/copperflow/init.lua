-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow: Craft & Ruin's power mod. The RULES are in core.lua (no engine calls, tested on a fake world in tests/);
-- this file does three things: (1) models and blocks, (2) the adapter W that binds the rules to the engine, (3) recipes,
-- copper ore generation, load hooks and two commands. See docs/guides/copperflow.md for the player guide and the modder guide.
--
-- LINEUP (see docs/guides/copperflow.md for what each does; names follow the design sheet "CopperFlow System - Full Block Lineup"):
--   dust (basic wire) / conduit (advanced wire, 2x range) / relay / analyzer / router / resonance sensor / echo sensor / pressure plate /
--   signal plate / tripline hook / actuator / gripping actuator / heavy actuator / rotary actuator / copper lamp / beacon lamp /
--   warning lamp / crystal lantern / signal transmitter / signal receiver / hand controller.
-- Parts (a block's state is part of its NAME, because a block's picture comes from its name; "base" is what you hold and get back):
--   copperflow:dust_0..15             wire. The number is its power; brighter = more
--   copperflow:switch_off/on             a lever. Right-click toggles                  button_off/on   15 for one second
--   copperflow:plate_off/on              pressure plate: on while a player stands on it
--   copperflow:torch_on/off              inverter on a block: lit unless the block it stands on is powered. Burns out when toggled too fast
--   copperflow:lamp_off/on               lit by power from any side
--   copperflow:relay_<1-4>_off/on     meta = facing. Right-click: delay. Refreshes the signal to 15
--   copperflow:booster_off/on           Conduit Booster: any live wire at its back -> full strength out of its front (one way, so it cannot echo back)
--   copperflow:inverter_off/on           like a relay, but lit while its back is NOT powered
--   copperflow:resonance_off/on            meta = the side it WATCHES; gives a 2-tick pulse out of its back when that block changes
--   copperflow:charged                   a block that is always 15
--   copperflow:transmitter_<1-16>_off/on / receiver_<1-16>_off/on / lantern_<1-16>_off/on     WIRELESS. Right-click changes the channel
--   copperflow:sensor_off/on             on while a player is within a few blocks     doorsense_off/on   on while NO player is
--   copperflow:actuator(_sticky)(_ext), actuator_head                meta = facing. Pushes up to 12 blocks; sticky pulls one back
-- 1 redstone tick = 2 game ticks (20 game ticks per second).

local modPath = g_CurrentModPath or "."
local C = dofile(modPath .. "/core.lua")

-- ---- shapes: thin boxes in Minecraft block-model style (0..16 pixels) -------------------------------------------------------
local function box(from, to, faces) return { from = from, to = to, faces = faces } end
local function all(tex) local f = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[s] = { texture = tex } end return f end
local function model(id, textures, elements) engine.register_model(id, { textures = textures, elements = elements }) end
local function tops(top, side) return { north = { texture = side }, east = { texture = side }, south = { texture = side }, west = { texture = side }, up = { texture = top }, down = { texture = side } } end

-- Wire is drawn like redstone: a dot in the middle (dustdot) and ONE arm towards every neighbour it joins (dustarm, written pointing
-- north; the engine turns it). Nothing is stored: place or break a neighbour and the picture changes at once.
for L = 0, 15 do
    model("copperflow_dustdot_" .. L, { ["0"] = "copperflow_dust_" .. L }, { box({ 5.5, 0, 5.5 }, { 10.5, 0.5, 10.5 }, all("#0")) })
    model("copperflow_dustarm_" .. L, { ["0"] = "copperflow_dust_" .. L }, { box({ 6.5, 0, 0 }, { 9.5, 0.5, 5.5 }, all("#0")) })
    model("copperflow_dustrise_" .. L, { ["0"] = "copperflow_dust_" .. L }, { box({ 6.5, 0, 0 }, { 9.5, 16, 0.5 }, all("#0")) })   -- climbs the wall of the step
end
for sv = 0, 30 do
    local tex = "copperflow_conduit_" .. ((sv + 1) // 2)
    model("copperflow_conduitdot_" .. sv, { ["0"] = tex }, { box({ 5, 0, 5 }, { 11, 2, 11 }, all("#0")) })
    model("copperflow_conduitarm_" .. sv, { ["0"] = tex }, { box({ 5.5, 0, 0 }, { 10.5, 2, 5 }, all("#0")) })
    model("copperflow_conduitrise_" .. sv, { ["0"] = tex }, { box({ 5.5, 0, 0 }, { 10.5, 16, 1 }, all("#0")) })
end
for _, m in ipairs({ "c", "s" }) do
    for _, lvl in ipairs({ "0", "1" }) do
        model("copperflow_analyzer_" .. m .. "_" .. lvl, { top = "copperflow_analyzer_" .. m .. "_" .. lvl, side = "copperflow_relay_side" }, { box({ 0, 0, 0 }, { 16, 3, 16 }, tops("#top", "#side")) })
    end
end
for mode = 1, 2 do for sel = 0, 2 do for _, st in ipairs({ "off", "on" }) do
    model("copperflow_router_" .. mode .. "_" .. sel .. "_" .. st, { top = "copperflow_router_" .. mode .. "_" .. sel .. "_" .. st, side = "copperflow_relay_side" }, { box({ 0, 0, 0 }, { 16, 4, 16 }, tops("#top", "#side")) })
end end end
for _, st in ipairs({ "off", "on" }) do
    model("copperflow_signalplate_" .. st, { ["0"] = "copperflow_signalplate_" .. st }, { box({ 1, 0, 1 }, { 15, st == "on" and 1 or 2, 15 }, all("#0")) })
    model("copperflow_tripline_" .. st, { ["0"] = "copperflow_tripline_" .. st }, { box({ 6, 0, 6 }, { 10, 12, 10 }, all("#0")), box({ 4, 8, 4 }, { 12, 10, 12 }, all("#0")) })
end
for _, st in ipairs({ "off", "on" }) do
    model("copperflow_switch_" .. st, { ["0"] = "copperflow_switch_" .. st, ["1"] = "copperflow_switch_base" }, {
        box({ 5, 0, 5 }, { 11, 2, 11 }, all("#1")), box({ 7.5, 2, st == "on" and 7 or 3 }, { 8.5, 3, st == "on" and 13 or 9 }, all("#0")) })
    model("copperflow_button_" .. st, { ["0"] = "copperflow_button_" .. st }, { box({ 5, 0, 6 }, { 11, st == "on" and 1 or 2, 10 }, all("#0")) })
    model("copperflow_plate_" .. st, { ["0"] = "copperflow_plate_" .. st }, { box({ 1, 0, 1 }, { 15, st == "on" and 0.5 or 1, 15 }, all("#0")) })
    model("copperflow_torch_" .. st, { ["0"] = "copperflow_torch_" .. st }, { box({ 7, 0, 7 }, { 9, st == "on" and 10 or 8, 9 }, all("#0")) })
    -- Relay: our own look, a copper coil standing on a base plate. The coil is taller the longer the delay (1-4), so the setting can be read at a glance.
    for d = 1, 4 do
        model("copperflow_relay_" .. d .. "_" .. st, { top = "copperflow_relay_" .. st, side = "copperflow_relay_side", coil = "copperflow_relay_coil_" .. st }, {
            box({ 0, 0, 0 }, { 16, 2, 16 }, tops("#top", "#side")),
            box({ 4, 2, 5 }, { 12, 2 + d * 2, 11 }, all("#coil")) })
    end
    model("copperflow_booster_" .. st, { top = "copperflow_booster_" .. st, side = "copperflow_relay_side" }, { box({ 0, 0, 0 }, { 16, 3, 16 }, tops("#top", "#side")) })
    model("copperflow_inverter_" .. st, { top = "copperflow_inverter_" .. st, side = "copperflow_relay_side" }, { box({ 0, 0, 0 }, { 16, 2, 16 }, tops("#top", "#side")) })
    model("copperflow_resonance_" .. st, { front = "copperflow_resonance_front", back = "copperflow_resonance_back_" .. st, side = "copperflow_resonance_side" }, {
        box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
    for ch = 1, 16 do
        for _, k in ipairs({ "tx", "rx" }) do
            model("copperflow_" .. k .. "_" .. ch .. "_" .. st, { top = "copperflow_" .. k .. "_" .. ch .. "_" .. st, side = "copperflow_relay_side" },
                { box({ 2, 0, 2 }, { 14, 4, 14 }, tops("#top", "#side")) })
        end
    end
end
for _, v in ipairs({ { "actuator", "copperflow_actuator_front" }, { "gripper", "copperflow_gripper_front" } }) do
    model("copperflow_" .. v[1], { front = v[2], side = "copperflow_actuator_side", back = "copperflow_actuator_back" }, {
        box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
    model("copperflow_" .. v[1] .. "_ext", { inner = "copperflow_actuator_inner", side = "copperflow_actuator_side", back = "copperflow_actuator_back", shaft = "copperflow_actuator_shaft" }, {
        box({ 0, 0, 4 }, { 16, 16, 16 }, { north = { texture = "#inner" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }),
        box({ 5, 5, 0 }, { 11, 11, 4 }, all("#shaft")) })  -- the shaft comes out of the body (no gap to the head)
end
for _, v in ipairs({ { "heavy", "copperflow_heavy_front" } }) do
    model("copperflow_" .. v[1], { front = v[2], side = "copperflow_heavy_side", back = "copperflow_actuator_back" }, {
        box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
    model("copperflow_" .. v[1] .. "_ext", { inner = "copperflow_actuator_inner", side = "copperflow_heavy_side", back = "copperflow_actuator_back", shaft = "copperflow_actuator_shaft" }, {
        box({ 0, 0, 4 }, { 16, 16, 16 }, { north = { texture = "#inner" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }),
        box({ 5, 5, 0 }, { 11, 11, 4 }, all("#shaft")) })
end
model("copperflow_rotary_off", { front = "copperflow_rotary_front_off", side = "copperflow_rotary_side", back = "copperflow_actuator_back" }, {
    box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
        west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
model("copperflow_rotary_on", { front = "copperflow_rotary_front_on", side = "copperflow_rotary_side", back = "copperflow_actuator_back" }, {
    box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
        west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
model("copperflow_actuator_head", { front = "copperflow_actuator_front", shaft = "copperflow_actuator_shaft", side = "copperflow_actuator_side" }, {
    box({ 0, 0, 0 }, { 16, 16, 4 }, { north = { texture = "#front" }, south = { texture = "#side" }, east = { texture = "#side" },
        west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }),
    box({ 5, 5, 4 }, { 11, 11, 16 }, all("#shaft")) })

-- ---- blocks -------------------------------------------------------------------------------------------------------------------
local core            -- the rules, created below (the callbacks look it up when they run)
local function callbacks(extra)
    local t = {
        on_neighbor_change = function(pos, info) core.on_change(pos.x, pos.y, pos.z, info) end,
        on_state_change    = function(pos, info) core.on_change(pos.x, pos.y, pos.z, info) end,
        on_scheduled_tick  = function(pos) core.on_tick(pos.x, pos.y, pos.z) end,
        on_construct       = function(pos) core.on_change(pos.x, pos.y, pos.z, nil) end,
        on_rightclick      = function(pos, node, who, item) return core.on_use(pos.x, pos.y, pos.z, item and item.name ~= "" and item.name or nil, who) end,
    }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end
local SOLID = {}                      -- our blocks that are full cubes: they carry power like stone does
local DISPLAY = { dust = "CopperFlow Dust", conduit = "Copper Conduit", relay = "Relay", analyzer = "Analyzer", router = "Signal Router",
    resonance = "Resonance Sensor", echo = "Echo Sensor", plate = "Pressure Plate", signalplate = "Signal Plate", tripline = "Tripline Hook",
    actuator = "Actuator", gripper = "Gripping Actuator", heavy = "Heavy Actuator", rotary = "Rotary Actuator", lamp = "Copper Lamp",
    beacon = "Beacon Lamp", warning = "Warning Lamp", lantern = "Crystal Lantern", transmitter = "Signal Transmitter", receiver = "Signal Receiver",
    switch = "Switch", button = "Button", torch = "Copper Torch", inverter = "Inverter", booster = "Conduit Booster", charged = "Charged Block", sensor = "Proximity Sensor",
    doorsense = "Door Sensor", head = "Actuator Head" }
local function reg(name, mdl, props, base, texture)
    props = props or {}
    if mdl then props.model = mdl end
    props.drops = base or name
    props.pick = base or name
    if base then props.in_creative = false end
    props.hardness = props.hardness or 1.0
    do local k = C.kind(name); if k and k ~= "lamp" and k ~= "lantern" and k ~= "actuator" and k ~= "gripper" and k ~= "heavy" and k ~= "rotary" and k ~= "head"
        and k ~= "beacon" and k ~= "warning" then props.joins = props.joins or "copperflow_wire" end end
    local kind, num = C.kind(name)
    local label = DISPLAY[kind] or name:gsub("^copperflow:", ""):gsub("_", " ")
    if (kind == "transmitter" or kind == "receiver" or kind == "lantern") and num then label = label .. " (channel " .. num .. ")" end
    if kind == "relay" and num then label = label .. " (delay " .. num .. ")" end
    props.description = props.description or label
    engine.register_block(name, 1, 1, 1, texture or "copperflow_base.png", nil, props)
end
local function flat(extra) local p = callbacks(extra); p.walkable = false; p.cutout = true; return p end
-- Camouflage: right-click a cube part (lamp, sensors, lantern, charged block, echo sensor, beacon/warning lamp) holding a plain block
-- and it is drawn as that block, so it disappears into a wall. Right-click with an empty hand to show it again. The part keeps working;
-- only the picture changes (engine.set_block_skin, kept with the block in the save, so it survives reloads and joins).
local function disguise_click(pos, node, who, item, pointed)
    local held = item and item.name or ""
    local skin = engine.get_block_skin and engine.get_block_skin(pos.x, pos.y, pos.z)
    if skin and held == "" then engine.set_block_skin(pos.x, pos.y, pos.z, nil); return true end
    if held ~= "" and not held:find("^copperflow:") and engine.set_block_skin and held ~= skin then
        if engine.set_block_skin(pos.x, pos.y, pos.z, held) then return true end
    end
    return core.on_use(pos.x, pos.y, pos.z)
end
local function cube(name, tex, extra, base)
    local p = callbacks(extra); SOLID[name] = true
    p.on_rightclick = disguise_click
    reg(name, nil, p, base, tex)
end

-- every part wire can attach to carries the label "copperflow_wire"; dust and conduit list that label in connects_to
-- connect_steps + update_diagonals: the wire also joins a piece one step up or down on a side (like redstone on a stair). The engine draws
-- the arm, plus `rise` (the climbing piece on the wall) for an upward step, and tells the wire when a piece on a step changes.
local function wire_piece(p, arm, rise) p.joins = "copperflow_wire"; p.connect_model = arm; p.connects_to = { "copperflow_wire" }
    p.connect_steps = true; p.update_diagonals = true; p.connect_step_model = rise; return p end
for L = 0, 15 do reg("copperflow:dust_" .. L, "copperflow_dustdot_" .. L, wire_piece(flat(), "copperflow_dustarm_" .. L, "copperflow_dustrise_" .. L), L > 0 and "copperflow:dust_0" or nil) end
for _, st in ipairs({ "off", "on" }) do
    local on = st == "on"
    reg("copperflow:switch_" .. st, "copperflow_switch_" .. st, flat(), on and "copperflow:switch_off" or nil)
    reg("copperflow:button_" .. st, "copperflow_button_" .. st, flat(), on and "copperflow:button_off" or nil)
    reg("copperflow:plate_" .. st, "copperflow_plate_" .. st, flat(), on and "copperflow:plate_off" or nil)
    local tp = flat({ light = on and 7 or 0 })
    reg("copperflow:torch_" .. st, "copperflow_torch_" .. st, tp, (not on) and "copperflow:torch_on" or nil)
    cube("copperflow:lamp_" .. st, "copperflow_lamp_" .. st .. ".png", { light = on and 15 or 0 }, on and "copperflow:lamp_off" or nil)
    cube("copperflow:sensor_" .. st, "copperflow_sensor_" .. st .. ".png", nil, on and "copperflow:sensor_off" or nil)
    cube("copperflow:doorsense_" .. st, "copperflow_doorsense_" .. st .. ".png", nil, on and "copperflow:doorsense_off" or nil)
    local wp = callbacks({ rotation = "facing" }); SOLID["copperflow:resonance_" .. st] = true
    reg("copperflow:resonance_" .. st, "copperflow_resonance_" .. st, wp, on and "copperflow:resonance_off" or nil)
    reg("copperflow:booster_" .. st, "copperflow_booster_" .. st, callbacks({ rotation = "facing", walkable = true }), on and "copperflow:booster_off" or nil)
    reg("copperflow:inverter_" .. st, "copperflow_inverter_" .. st, callbacks({ rotation = "facing", walkable = true }), on and "copperflow:inverter_off" or nil)
    for d = 1, 4 do
        reg("copperflow:relay_" .. d .. "_" .. st, "copperflow_relay_" .. d .. "_" .. st, callbacks({ rotation = "facing", walkable = true }),
            (d == 1 and not on) and nil or "copperflow:relay_1_off")
    end
    for ch = 1, 16 do
        reg("copperflow:transmitter_" .. ch .. "_" .. st, "copperflow_tx_" .. ch .. "_" .. st, callbacks({ walkable = true, light = on and 5 or 0 }),
            (ch == 1 and not on) and nil or "copperflow:transmitter_1_off")
        reg("copperflow:receiver_" .. ch .. "_" .. st, "copperflow_rx_" .. ch .. "_" .. st, callbacks({ walkable = true, light = on and 5 or 0 }),
            (ch == 1 and not on) and nil or "copperflow:receiver_1_off")
        cube("copperflow:lantern_" .. ch .. "_" .. st, "copperflow_lantern_" .. ch .. "_" .. st .. ".png", { light = on and 15 or 0 },
            (ch == 1 and not on) and nil or "copperflow:lantern_1_off")
    end
end
cube("copperflow:charged", "copperflow_charged.png")
for sv = 0, 30 do reg("copperflow:conduit_" .. sv, "copperflow_conduitdot_" .. sv, wire_piece(flat(), "copperflow_conduitarm_" .. sv, "copperflow_conduitrise_" .. sv), sv > 0 and "copperflow:conduit_0" or nil) end
for _, m in ipairs({ "c", "s" }) do
    for lvl = 0, 15 do
        reg("copperflow:analyzer_" .. m .. "_" .. lvl, "copperflow_analyzer_" .. m .. "_" .. (lvl > 0 and "1" or "0"), callbacks({ rotation = "facing", walkable = true }),
            (m == "c" and lvl == 0) and nil or "copperflow:analyzer_c_0")
    end
end
for mode = 1, 2 do for sel = 0, 2 do for _, st in ipairs({ "off", "on" }) do
    reg("copperflow:router_" .. mode .. "_" .. sel .. "_" .. st, "copperflow_router_" .. mode .. "_" .. sel .. "_" .. st,
        callbacks({ rotation = "facing", walkable = true }), (mode == 1 and sel == 0 and st == "off") and nil or "copperflow:router_1_0_off")
end end end
for _, st in ipairs({ "off", "on" }) do
    local on = st == "on"
    reg("copperflow:signalplate_" .. st, "copperflow_signalplate_" .. st, flat(), on and "copperflow:signalplate_off" or nil)
    reg("copperflow:tripline_" .. st, "copperflow_tripline_" .. st, flat(), on and "copperflow:tripline_off" or nil)
    cube("copperflow:echo_" .. st, "copperflow_echo_" .. st .. ".png", nil, on and "copperflow:echo_off" or nil)
    local rp = callbacks({ rotation = "facing" }); SOLID["copperflow:rotary_" .. st] = true
    reg("copperflow:rotary_" .. st, "copperflow_rotary_" .. st, rp, on and "copperflow:rotary_off" or nil)
end
for _, k in ipairs({ "beacon", "warning" }) do
    for _, st in ipairs({ "off", "lit", "dim" }) do
        cube("copperflow:" .. k .. "_" .. st, "copperflow_" .. k .. "_" .. st .. ".png",
            { light = (st == "lit") and (k == "beacon" and 15 or 12) or (st == "dim" and 3 or 0) }, st == "off" and nil or "copperflow:" .. k .. "_off")
    end
end
-- Note block: plays a note when it gets power. Right-click tunes it (0..24, two octaves). The block UNDER it picks the instrument.
for _, st in ipairs({ "off", "on" }) do
    local n = "copperflow:note_" .. st
    local p = callbacks(); SOLID[n] = true
    reg(n, nil, p, st == "on" and "copperflow:note_off" or nil, "copperflow_note_" .. st .. ".png")
end
local INSTRUMENTS = {      -- pattern in the name of the block below -> sound event (first match wins)
    { "plank", "bass" }, { "log", "bass" }, { "wood", "bass" }, { "stone", "drum" }, { "cobble", "drum" }, { "brick", "drum" }, { "obsidian", "drum" },
    { "ore", "drum" }, { "sand", "snare" }, { "gravel", "snare" }, { "glass", "click" }, { "gold", "bell" }, { "copper", "bell" }, { "charged", "bell" } }
local INSTRUMENT_NAMES = { harp = "Harp", bass = "Bass", drum = "Bass Drum", snare = "Snare", click = "Click", bell = "Bell" }
if sounds and sounds.register then
    for id, label in pairs(INSTRUMENT_NAMES) do
        sounds.register("copperflow:note_" .. id, { files = { "copperflow_note_" .. (id == "harp" and "harp" or id) }, gain = 1, group = "effects", max_distance = 48, subtitle = "Note block (" .. label .. ")" })
    end
end
copperflow = copperflow or {}
copperflow.instruments = INSTRUMENTS          -- add your own:  table.insert(copperflow.instruments, 1, { "slime", "bell" })
function copperflow.instrument_below(x, y, z)
    local below = engine.get_block_name(x, y - 1, z) or "air"
    for _, e in ipairs(copperflow.instruments) do if below:find(e[1], 1, true) then return e[2] end end
    return "harp"
end
local function play_note(x, y, z, note)
    local inst = copperflow.instrument_below(x, y, z)
    local pitch = 2 ^ (((note or 0) - 12) / 12)
    if sounds and sounds.play then sounds.play("copperflow:note_" .. inst, { pos = { x + 0.5, y + 0.5, z + 0.5 }, pitch = pitch }) end
    if particles and particles.emit then pcall(particles.emit, "copperflow:note", { pos = { x + 0.5, y + 1.2, z + 0.5 }, amount = 1 }) end
end
if particles and particles.register then
    particles.register("copperflow:note", { texture = "copperflow_note_on.png", color = "#ffffff", life = 1.0, size = 0.3, size_end = 0.15,
        velocity = { 0, 1.2, 0 }, velocity_spread = { 0.2, 0.1, 0.2 }, spread = { 0.2, 0, 0.2 }, gravity = 0, glow = true, amount = 1 })
end

SOLID["copperflow:heavy"] = true; SOLID["copperflow:heavy_ext"] = true
reg("copperflow:heavy", "copperflow_heavy", callbacks({ rotation = "facing" }))
reg("copperflow:heavy_ext", "copperflow_heavy_ext", callbacks({ rotation = "facing" }), "copperflow:heavy")
for _, v in ipairs({ "actuator", "gripper" }) do
    SOLID["copperflow:" .. v] = true; SOLID["copperflow:" .. v .. "_ext"] = true
    reg("copperflow:" .. v, "copperflow_" .. v, callbacks({ rotation = "facing" }))
    reg("copperflow:" .. v .. "_ext", "copperflow_" .. v .. "_ext", callbacks({ rotation = "facing" }), "copperflow:" .. v)
end
reg("copperflow:actuator_head", "copperflow_actuator_head", callbacks({ rotation = "facing" }), "copperflow:actuator")

-- ---- the adapter: the rules' view of the world, from the engine's public API ----------------------------------------------------
local W = {}
function W.name(x, y, z) return engine.get_block_name(x, y, z) or "air" end
function W.meta(x, y, z) return engine.get_metadata(x, y, z) or 0 end
function W.opaque(x, y, z)
    local n = W.name(x, y, z)
    if n:find("^copperflow:") then return SOLID[n] or false end
    return engine.is_opaque(x, y, z)
end
function W.replaceable(x, y, z) return engine.is_replaceable(x, y, z) end
function W.has_data(x, y, z) return engine.get_block_data and engine.get_block_data(x, y, z) ~= nil end
function W.now() local i = engine.tick_info and engine.tick_info(); return i and i.tick or 0 end
function W.schedule(x, y, z, t) engine.schedule_tick(x, y, z, t) end
-- dimensions: code runs in the dimension of the block it handles; W.dim says which one (the wireless lists are kept per dimension).
function W.dim() return dimensions and dimensions.current and dimensions.current() or "overworld" end
-- A part changes by swapping to another block (lamp_off -> lamp_on), and the engine drops a block's text, and so its skin
-- (camouflage), whenever the block id changes. So the skin is read first and put back after: a disguised lamp stays disguised.
function W.set(x, y, z, name, meta)
    local skin = engine.get_block_skin and engine.get_block_skin(x, y, z)
    engine.set_block_meta(x, y, z, name, meta or 0)
    if skin and engine.set_block_skin and not engine.get_block_skin(x, y, z) and name ~= "air" then
        engine.set_block_skin(x, y, z, skin)
    end
end
function W.update_around(x, y, z)
    for _, d in ipairs(C.DIR) do
        local nx, ny, nz = x + d[1], y + d[2], z + d[3]
        if W.opaque(nx, ny, nz) then engine.update_neighbors(nx, ny, nz) end
    end
end
function W.rotatable(x, y, z)
    local n = W.name(x, y, z)
    if n == "air" then return false end
    if n:find("^copperflow:") then local k = C.kind(n); return k == "analyzer" or k == "router" or k == "relay" or k == "inverter" or k == "booster" or k == "rotary" or k == "actuator" or k == "gripper" or k == "heavy" end
    local ok, def = pcall(engine.get_block_def, n)
    return ok and def ~= nil and (def.rotation == "facing" or def.rotation == 4 or def.rotatable == true)
end
function W.player_in_line(ax, ay, az, bx, by, bz)        -- a thin line at the hooks' height; a player's body (1.8 tall) is checked against it
    local cy = ay + 0.5
    for _, p in ipairs(entities.get_players() or {}) do
        if p.y <= cy and p.y + 1.8 >= cy then
            local minx, maxx = math.min(ax, bx) + 0.5, math.max(ax, bx) + 0.5
            local minz, maxz = math.min(az, bz) + 0.5, math.max(az, bz) + 0.5
            local cx, cz = ax + 0.5, az + 0.5
            if ax == bx then   -- the line runs along z
                if math.abs(p.x - cx) <= 0.55 and p.z >= minz and p.z <= maxz then return true end
            elseif math.abs(p.z - cz) <= 0.55 and p.x >= minx and p.x <= maxx then return true end
        end
    end
    return false
end
local function who() local ok, list = pcall(entities.get_players); return ok and list or {} end
function W.player_near(x, y, z, r)
    for _, p in ipairs(who()) do
        local dx, dy, dz = p.x - (x + 0.5), p.y + 0.9 - (y + 0.5), p.z - (z + 0.5)
        if dx * dx + dy * dy + dz * dz <= r * r then return true end
    end
    return false
end
function W.occupied(x, y, z)                      -- a player's feet are inside this block's column, standing on or just above it
    for _, p in ipairs(who()) do
        if math.floor(p.x) == x and math.floor(p.z) == z and p.y >= y - 0.2 and p.y < y + 1.0 then return true end
    end
    return false
end

copperflow = copperflow or {}
copperflow.C = C                                                  -- the rules module: copperflow.C.register_kind(kind, def) adds a part of your own (docs/guides/copperflow.md)
copperflow.register_kind = C.register_kind
copperflow.immovable = { bedrock = true, obsidian = true }       -- add yours:  copperflow.immovable["mymod:vault"] = true
W.play_note = play_note
copperflow.core = C.new(W, { immovable = copperflow.immovable,
    push_limit = tonumber(engine.get_setting and engine.get_setting("copperflow_push_limit")),
    range = tonumber(engine.get_setting and engine.get_setting("copperflow_range")),
    sensor_radius = tonumber(engine.get_setting and engine.get_setting("copperflow_sensor_radius")) })
core = copperflow.core

-- after a load: wireless parts sign in again and sensors/plates start polling again
local names = {}
for _, st in ipairs({ "off", "on" }) do
    names[#names + 1] = "copperflow:sensor_" .. st; names[#names + 1] = "copperflow:doorsense_" .. st; names[#names + 1] = "copperflow:plate_" .. st
    for _, k in ipairs({ "signalplate", "tripline", "echo", "rotary" }) do names[#names + 1] = "copperflow:" .. k .. "_" .. st end
    for _, k in ipairs({ "beacon", "warning" }) do names[#names + 1] = "copperflow:" .. k .. "_" .. (st == "on" and "lit" or "off") end
    for ch = 1, 16 do for _, k in ipairs({ "transmitter", "receiver", "lantern" }) do names[#names + 1] = "copperflow:" .. k .. "_" .. ch .. "_" .. st end end
end
engine.register_lbm({ name = "copperflow:sign_in", nodenames = names, run_at_every_load = true,
    action = function(x, y, z) core.on_change(x, y, z, nil) end })

-- ---- echo sensors hear blocks being broken and placed; the hand controller ---------------------------------------------------------------------
events.on("block_broken", function(e) core.vibration(e.x, e.y, e.z) end, { name = "copperflow_echo_break" })
events.on("block_placed", function(e) core.vibration(e.x, e.y, e.z) end, { name = "copperflow_echo_place" })
-- A part placed next to a live wire has to look at its own surroundings once, or it waits (a lamp beside a powered conduit stayed dark
-- until the wire next changed). core.on_change(x, y, z, nil) is what the engine's on_construct does; it is not always sent.
events.on("block_placed", function(e)
    if type(e.block) == "string" and e.block:find("^copperflow:") then core.on_change(e.x, e.y, e.z, nil) end
end, { name = "copperflow_look_when_placed" })

-- Hand controller: right-click holds its channel on, right-click again lets go. There is one item per channel (see wireless_later.lua).
engine.register_block("copperflow:hand_controller", 1, 1, 1, "copperflow_hand_controller.png", nil,
    { description = "Hand Controller", inventory_image = "copperflow_hand_controller.png", hardness = 1.0 })
-- (its right-click, and the 15 other channels, are in wireless_later.lua: one item per channel)

-- ---- recipes (blocks are the items in this game; ores are used as they are) -----------------------------------------------------------
local recipes_added = false
events.on("update", function()
    if recipes_added then return end
    recipes_added = true
    if not (survival and survival.register_craft) then return end
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local function craft(id, out, count, grid, ...)
        if have(...) then survival.register_craft({ id = "copperflow:" .. id, output = out, count = count, recipe = grid }) end
    end
    local Cu, Co, St, Cb, Pl, Cl = "ore_copper", "ore_coal", "stick", "cobble", "planks_oak", "clay"
    craft("dust",   "copperflow:dust_0", 6, { { Cu, Cu, Cu } }, Cu)
    craft("switch",    "copperflow:switch_off", 1, { { St }, { Cb } }, St, Cb)
    craft("button",    "copperflow:button_off", 1, { { Cu } }, Cu)
    craft("plate",     "copperflow:plate_off", 1, { { Cb, Cu } }, Cb, Cu)
    craft("torch",     "copperflow:torch_on", 2, { { Cu }, { St } }, Cu, St)
    craft("note",      "copperflow:note_off", 1, { { Pl, Pl, Pl }, { Pl, Cu, Pl }, { Pl, Pl, Pl } }, Pl, Cu)
    craft("lamp",      "copperflow:lamp_off", 1, { { Cu, Co, Cu } }, Cu, Co)
    craft("relay",  "copperflow:relay_1_off", 1, { { "copperflow:torch_on", "copperflow:torch_on" }, { Cb, Cb } }, Cb)
    craft("booster",   "copperflow:booster_off", 1, { { "copperflow:conduit_0", "copperflow:torch_on", "copperflow:conduit_0" }, { Cb, Cb, Cb } }, Cb)
    craft("inverter",  "copperflow:inverter_off", 1, { { "copperflow:torch_on", Cb } }, Cb)
    craft("resonance",   "copperflow:resonance_off", 1, { { Cb, Cb, Cb }, { Cu, Cu, Co } }, Cb, Cu, Co)
    local D, T, Rl, Lm = "copperflow:dust_0", "copperflow:torch_on", "copperflow:relay_1_off", "copperflow:lamp_off"
    craft("conduit",   "copperflow:conduit_0", 3, { { D, D, D }, { Cu, Cu, Cu } }, Cu)
    craft("analyzer",  "copperflow:analyzer_c_0", 1, { { T, Cu, T }, { Cb, Cb, Cb } }, Cu, Cb)
    craft("router",    "copperflow:router_1_0_off", 1, { { Cu, Rl, Cu }, { Cb, Cb, Cb } }, Cu, Cb)
    craft("echo",      "copperflow:echo_off", 1, { { Cb, Cu, Cb }, { Cb, "copperflow:resonance_off", Cb } }, Cu, Cb)
    craft("signalplate", "copperflow:signalplate_off", 1, { { "copperflow:plate_off", "copperflow:switch_off" } }, Cu)
    craft("tripline",  "copperflow:tripline_off", 2, { { St, Cu, St } }, Cu, St)
    craft("heavy",     "copperflow:heavy", 1, { { Cu, Cu, Cu }, { Cu, "copperflow:actuator", Cu } }, Cu)
    craft("rotary",    "copperflow:rotary_off", 1, { { Cu, Cb }, { "copperflow:actuator", Cu } }, Cu, Cb)
    craft("beacon",    "copperflow:beacon_off", 1, { { Lm, Rl } }, Cu)
    craft("warning",   "copperflow:warning_off", 1, { { Lm, "copperflow:inverter_off" } }, Cu)
    craft("hand_controller", "copperflow:hand_controller", 1, { { "copperflow:transmitter_1_off" }, { St } }, St)
    craft("charged",   "copperflow:charged", 1, { { Cu, Cu }, { Cu, Cu } }, Cu)
    craft("actuator",    "copperflow:actuator", 1, { { Pl, Pl, Pl }, { Cb, Cu, Cb }, { Cb, St, Cb } }, Pl, Cb, Cu, St)
    craft("gripper", "copperflow:gripper", 1, { { Cl }, { "copperflow:actuator" } }, Cl)
    craft("transmitter", "copperflow:transmitter_1_off", 1, { { Cu, St, Cu }, { Cb, Cb, Cb } }, Cu, St, Cb)
    craft("receiver",  "copperflow:receiver_1_off", 1, { { Cb, Cb, Cb }, { Cu, St, Cu } }, Cu, St, Cb)
    craft("lantern",     "copperflow:lantern_1_off", 1, { { "copperflow:lamp_off", "copperflow:receiver_1_off" } }, Cu)
    craft("sensor",    "copperflow:sensor_off", 1, { { Cu, Co, Cu }, { Cb, Cb, Cb } }, Cu, Co, Cb)
    craft("doorsense", "copperflow:doorsense_off", 1, { { "copperflow:sensor_off", "copperflow:torch_on" } }, Cu)
end, { name = "copperflow_recipes" })

-- ---- copper ore: Craft & Ruin defines ore_copper but nothing generated it; Copperflow does, if the mapgen can --------------------------
if terrain and terrain.register_ore and engine.get_block_id("ore_copper") ~= 0 then
    terrain.register_ore("copper", { block = "ore_copper", count = 7, radius = 1.9, y = { 2, 70 } })
end

-- ---- commands -----------------------------------------------------------------------------------------------------------------------
chat.register_command("copperflow", "/copperflow", "Get one of every Copperflow part")
chat.register_command("copperflow_channel", "/copperflow_channel <1-16>", "Get a hand controller set to a channel (1-16)")
chat.register_command("copperflow_demo", "/copperflow_demo", "Build a machine in front of you: wire and lamp, a wireless lamp, and an automatic actuator door")
local GIVE = { "conduit_0", "analyzer_c_0", "router_1_0_off", "echo_off", "signalplate_off", "tripline_off", "heavy", "rotary_off", "beacon_off", "warning_off", "hand_controller", "dust_0", "switch_off", "button_off", "plate_off", "torch_on", "lamp_off", "relay_1_off", "booster_off", "inverter_off", "resonance_off", "charged",
    "transmitter_1_off", "receiver_1_off", "lantern_1_off", "sensor_off", "doorsense_off", "actuator", "gripper", "note_off" }
events.on("chat_command", function(e)
    local cmd = e.text:match("^(%S+)")
    if cmd == "copperflow" then
        e:handle()
        for _, n in ipairs(GIVE) do engine.give_item("copperflow:" .. n, 16) end
        e.reply("Copperflow parts given. Right-click a switch, relay, transmitter, receiver or wireless lamp (it changes channel 1-16).")
    elseif cmd == "copperflow_channel" then
        e:handle()
        local n = tonumber(e.text:match("^%S+%s+(%d+)"))
        if n and n >= 1 and n <= 16 then
            engine.give_item(copperflow.hand_name(n), 1)
            e.reply("Hand controller for channel " .. n .. " given. (Craft a remote on its own to turn its dial to the next channel.)")
        else e.reply("Usage: /copperflow_channel <1-16>   gives a hand controller set to that channel") end
    elseif cmd == "copperflow_demo" then
        e:handle()
        local me = engine.get_player_info(e.player)
        if not me then return end
        local x0, y0, z0 = math.floor(me.x) + 3, math.floor(me.y), math.floor(me.z)
        local function put(dx, dy, dz, name, meta) engine.set_block_meta(x0 + dx, y0 + dy, z0 + dz, name, meta or 0) end
        engine.without_updates(function()
            for x = -1, 16 do for z = -5, 9 do put(x, -1, z, "stone") end end
            for x = -1, 16 do for z = -5, 9 do for y = 0, 4 do put(x, y, z, "air") end end end
        end)
        put(0, 0, 0, "copperflow:switch_off")                                              -- row 1: switch, six dusts, lamp
        for x = 1, 6 do put(x, 0, 0, "copperflow:dust_0") end
        put(7, 0, 0, "copperflow:lamp_off")
        put(0, 0, 2, "copperflow:switch_off"); put(1, 0, 2, "copperflow:transmitter_1_off")  -- row 2: wireless, no wire
        put(14, 0, 2, "copperflow:lantern_1_off"); put(14, 0, 0, "copperflow:lantern_2_off")      -- (channel 1 lights, channel 2 stays dark)
        for x = 0, 8 do for y = 0, 2 do put(x, y, 6, "stone") end end                          -- row 3: automatic door in a wall at z=6
        for y = 0, 1 do put(3, y, 6, "air") end                                                  -- the doorway (x=3)
        put(1, 0, 6, "copperflow:gripper", 1); put(1, 1, 6, "copperflow:gripper", 1)  -- two sticky actuators face east ...
        put(2, 0, 6, "planks_oak"); put(2, 1, 6, "planks_oak")                                   -- ... and hold the door panels
        put(1, 2, 6, "copperflow:doorsense_off"); put(1, -1, 6, "copperflow:doorsense_off")      -- on while nobody is near: actuators out = door shut
        put(0, 0, -3, "copperflow:tripline_off"); put(8, 0, -3, "copperflow:tripline_off"); put(0, 0, -4, "copperflow:warning_off")   -- row 0: walk between the hooks
        put(10, 0, -3, "copperflow:signalplate_off"); put(11, 0, -3, "copperflow:beacon_off")                                   -- step on the plate: the beacon blinks
        put(13, 0, -3, "copperflow:echo_off"); put(14, 0, -3, "copperflow:lamp_off")                                           -- break a block nearby: the lamp blinks
        -- ---- stage 2 (behind the first rows, z -8 to -14): item pipes, funnels, droppers, belt, drawbridge, elevator, quarry ----------------
        engine.without_updates(function()
            for x = -1, 16 do for z = -14, -6 do put(x, -1, z, "stone"); for y = 0, 5 do put(x, y, z, "air") end end end
            for x = 11, 15 do for z = -14, -10 do for y = -5, -2 do put(x, y, z, "stone") end end end            -- the quarry's rock
        end)
        local function stock(dx, dy, dz, items)
            local h = capabilities and capabilities.get and capabilities.get({ x = x0 + dx, y = y0 + dy, z = z0 + dz }, "item")
            if h then for _, it in ipairs(items) do h.insert({ name = it[1], count = it[2] }) end end
        end
        -- pipes: chest -> intake -> pipes -> sorter (filter iron) -> chest ahead, the rest to the side chests
        put(0, 0, -8, "chest"); put(1, 0, -8, "copperflow:intake_open"); put(2, 0, -8, "copperflow:pipe"); put(3, 0, -8, "copperflow:pipe")
        put(4, 0, -8, "copperflow:sorter", 1); put(5, 0, -8, "chest"); put(4, 0, -9, "chest"); put(4, 0, -7, "chest")
        if copperflow.machines_env and copperflow.machines_env.set_data then copperflow.machines_env.set_data(x0 + 4, y0, z0 - 8, "iron_ingot") end
        stock(0, 0, -8, { { "iron_ingot", 16 }, { "cobble", 24 } })
        -- a funnel line: chest above, funnel, chest below
        put(8, 2, -8, "chest"); put(8, 1, -8, "copperflow:funnel_open"); put(8, 0, -8, "chest"); stock(8, 2, -8, { { "cobble", 24 } })
        -- a dropper into a chest and a dispenser that places planks, both fired by a charged block on top
        put(10, 0, -8, "copperflow:dropper_off", 1); put(11, 0, -8, "chest"); stock(10, 0, -8, { { "apple", 5 } }); put(10, 1, -8, "copperflow:charged")   -- (stocked BEFORE the signal: a dropper fires once when the signal arrives)
        put(13, 0, -8, "copperflow:dispenser_off", 1); stock(13, 0, -8, { { "planks_oak", 3 } }); put(13, 1, -8, "copperflow:charged")
        -- conveyor belt (east) with a switch-free stretch: stand on it
        for x = 0, 6 do put(x, 0, -11, "copperflow:belt", 1) end
        -- drawbridge (east, length 4) and an elevator, each powered by a charged block
        put(0, 0, -13, "copperflow:drawbridge_4_off", 1); put(0, 1, -13, "copperflow:charged")
        put(8, 0, -13, "copperflow:elevator_4_off"); put(8, 1, -13, "copperflow:lift"); put(9, 0, -13, "copperflow:charged")
        -- a quarry digging the rock below into the chest beside it
        put(13, 0, -12, "copperflow:quarry_2_off"); put(14, 0, -12, "chest"); put(13, 1, -12, "copperflow:charged")
        e.reply("Copperflow demo east of you: switch+dusts+lamp, a wireless lamp (channel 1), and an automatic door in the wall at the back. Walk up to the door. Behind it: item pipes with a sorter (iron goes ahead), a funnel line, a dropper and a dispenser, a conveyor belt, a drawbridge, an elevator and a quarry. The machines are powered by charged blocks: swap one for a switch to control it.")
    end
end, { name = "copperflow_commands" })

-- ---- the later stages --------------------------------------------------------------------------------------------------------------
-- X is what the later files share with this one. Their parts follow the same rules: core.lua knows the kinds.
local X = { C = C, W = W, modPath = modPath, box = box, all = all, tops = tops, model = model, reg = reg, cube = cube, callbacks = callbacks, SOLID = SOLID, DISPLAY = DISPLAY,
            core = function() return core end }
local function later(file) local f = assert(loadfile(modPath .. "/" .. file)); return f(X) end
later("wireless_later.lua")
later("machines_later.lua")
later("logistics_later.lua")
later("automation_later.lua")
later("demo.lua")
copperflow.hand_name = X.hand_name
for _, n in ipairs({ "tower", "crystal", "netcore", "nexus_1_off", "dimbeacon_1_off", "rift_1_off", "pipe", "intake_open", "sorter", "belt", "drawbridge_4_off",
                     "lift", "elevator_4_off", "quarry_2_off", "bridge", "funnel_open", "dropper_off", "dispenser_off",
                     "clock_1_off", "toggler_off", "gauge_0" }) do GIVE[#GIVE + 1] = n end
for ch = 2, 16 do GIVE[#GIVE + 1] = "hand_controller_" .. ch end

-- ---- its own creative tab ---------------------------------------------------------------------------------------------------------
if creative and creative.register_tab then
    local items = {}
    for _, n in ipairs(GIVE) do items[#items + 1] = "copperflow:" .. n end
    creative.register_tab({ name = "Copperflow", icon = "copperflow:note_off", items = items })
end

print("[Copperflow] loaded: dust, switches, gates, wireless (16 channels), note blocks, sensors, actuators")
