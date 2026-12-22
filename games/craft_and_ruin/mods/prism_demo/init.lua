-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Prism Demo: a small example mod on top of `prism`. It shows how to build the Prism Chasm's structures on demand from another mod.
--   /prismdemo open          a finished Light-Weaving Portal (sun-well) in the open, right in front of you. Out in the open it needs no mirrors and no shaft.
--   /prismdemo buried        a buried portal room 14 blocks down with a Sun Magnifier on the surface above it (it has already burned the shaft)
--   /prismdemo vault         the whole Sunken Prism Vault dungeon (48x48) built round you, and you are put in its Refraction Atrium
--   /prismdemo tp <atrium|sanctum|portal>   walk to a part of the vault you built (portal = its Portal Chamber with the finished sun-well)
--   /prismdemo dungeon <id>   build any registered dungeon (e.g. prism:moss_crypt, from dungeons/moss_crypt.json) with its entrance at your feet
--   /prismdemo find / goto    the nearest NATURAL vault in this world (they are generated in the overworld, about one per 33 cells of 48x48): its coordinates, or go there
--   /prismdemo kit           the Focus Lens and the parts to try things yourself
-- To ignite a portal: right-click the floor of its basin with the Prism Focus Lens (you get one with every command). Then step into the pool and wait 3 seconds.
-- The pieces used (all from the prism mod): PRISM.build_well(x, G, z), PRISM.vault.build(ox, oz, G, well, Gs), prism.beams.register_emitter/recompute, prism.magnifier.open.
-- Read this file as a recipe: each builder is short.
local demo = { vault = nil }
PRISM_DEMO = demo

local function say(e, msg) if e.reply then e.reply(msg) else print("[PrismDemo] " .. msg) end end
local function set(x, y, z, n) engine.set_block(x, y, z, n, { update = false }) end
local function ground_here()
    local x, y, z = engine.get_player_position()
    local px, pz = math.floor(x), math.floor(z)
    local G = math.floor(y) - 1                                    -- the block under your feet
    if terrain and terrain.column then local c = terrain.column(px, pz); if c and c.y then G = c.y end end
    return px, pz, G
end
local function kit()
    for _, it in ipairs({ { "prism:focus_lens", 1 }, { "prism:sun_crystal", 8 }, { "prism:sun_magnifier", 1 }, { "prism:lens_socket", 2 }, { "prism:mirror_a", 4 }, { "prism:sun_lens_e", 1 } }) do engine.give_item(it[1], it[2]) end
end

-- A finished sun-well in the open: pool plane at G-1, centred on x, z (the player stands on level ground G).
function demo.open_well(x, G, z)
    PRISM.build_well(x, G, z)
    return x, G, z
end

-- A buried portal room: a well `depth` blocks under the surface, and a Sun Magnifier on the surface straight above its middle with the shaft already burned.
function demo.buried_room(x, G, z, depth)
    depth = depth or 14
    local G2 = G - depth
    -- fill the 11x11 block round the room with stone, so we never build into a cave, then cut the well into it
    for dx = -5, 5 do for dz = -5, 5 do for y = G2 - 3, G2 + 7 do set(x + dx, y, z + dz, "prism:limestone") end end end
    PRISM.build_well(x, G2, z)
    -- the room's ceiling over the well (the well builder leaves the roof to the terrain)
    for dx = -5, 5 do for dz = -5, 5 do set(x + dx, G2 + 7, z + dz, "prism:limestone") end end
    -- the Magnifier on the surface, then burn the shaft down to the well
    for yy = G + 1, G + 3 do set(x, yy, z, "air") end
    set(x, G + 1, z, "prism:sun_magnifier")
    local get = engine.get_block_name
    local made, why = prism.magnifier.open(get, set, x, G + 1, z)
    return G2, made, why
end

-- The whole vault: the same builder the world generator uses, applied at once round the player.
function demo.vault(px, pz, G)
    local ox, oz = px - 24, pz + 2                                  -- the stair top is at u 22..26, v 1: you start at its head
    local well = function(wx, G2, wz, setter) PRISM.build_well(wx, G2, wz, { set = setter }) end
    local B, marks = PRISM.vault.build(ox, oz, G, well, G)
    local n = 0
    for key, name in pairs(B) do
        local x, y, z = key:match("(-?%d+),(-?%d+),(-?%d+)")
        engine.set_block(tonumber(x), tonumber(y), tonumber(z), name, { update = false }); n = n + 1
    end
    for _, m in ipairs(marks) do
        if m[1] == "lens" and prism.beams then prism.beams.register_emitter(m[2], m[3], m[4]); prism.beams.recompute(m[2], m[3], m[4]) end
    end
    local F1 = G - 10; local F2 = F1 - 12
    demo.vault_at = { ox = ox, oz = oz, G = G, F1 = F1, F2 = F2 }
    return n
end

local function tp(where)
    local v = demo.vault_at
    if not v then return false, "Build a vault first: /prismdemo vault" end
    local spots = { atrium = { v.ox + 20, v.F1 + 1, v.oz + 20 }, sanctum = { v.ox + 36, v.F2 + 1, v.oz + 33 }, portal = { v.ox + 19, v.F2 + 1, v.oz + 33 } }
    local s = spots[where]; if not s then return false, "Places: atrium, sanctum, portal" end
    engine.set_player_position(s[1] + 0.5, s[2], s[3] + 0.5)
    return true
end

if chat and chat.register_command and events and events.on then
    chat.register_command("prismdemo", "/prismdemo open|buried|vault|dungeon <id>|tp <atrium|sanctum|portal>|find [id]|goto [id]|kit", "Builds Prism Chasm examples round you: an open sun-well, a buried portal room, the whole Sunken Prism Vault")
    events.on("chat_command", function(e)
        local cmd, arg, arg2 = (e.text or ""):match("^(%S+)%s*(%S*)%s*(%S*)")
        if cmd ~= "prismdemo" then return end
        if e.handle then e:handle() end
        if not (PRISM and PRISM.build_well and prism and prism.magnifier) then say(e, "The prism mod is not loaded."); return end
        local px, pz, G = ground_here()
        if arg == "open" then
            local x, z = px + 6, pz
            for dx = -6, 6 do for dz = -6, 6 do for y = G + 1, G + 8 do if engine.get_block_name(x + dx, y, z + dz) ~= "air" then set(x + dx, y, z + dz, "air") end end end end
            demo.open_well(x, G, z); kit()
            engine.set_player_position(x + 0.5, G + 1, z - 6.5)
            say(e, "A sun-well stands ready. Right-click the floor of the basin with the Prism Focus Lens; then step into the pool. No mirrors or shaft are needed in the open.")
        elseif arg == "buried" then
            local x, z = px + 6, pz
            local G2, made, why = demo.buried_room(x, G, z, 14)
            kit()
            engine.set_player_position(x + 0.5, G2 + 1, z - 3.5)
            say(e, "You are in a buried portal room. " .. (made and ("The Sun Magnifier above has burned a shaft of " .. made .. " blocks.") or ("The shaft failed: " .. tostring(why))) .. " Ignite the pool with the Focus Lens. Break the Magnifier (on the surface above) and the shaft closes.")
        elseif arg == "vault" then
            say(e, "Building the vault (a moment)...")
            local n = demo.vault(px, pz, G); kit()
            tp("atrium")
            say(e, ("The Sunken Prism Vault is built (%d blocks). You are in the Refraction Atrium: right-click the Bronze Mirrors to bounce the ray onto the Sun Seal. /prismdemo tp portal takes you to the Portal Chamber."):format(n))
        elseif arg == "find" or arg == "goto" then
            -- /prismdemo find [dungeon id]: the nearest natural dungeon (of that id, or of any registered kind)
            local D = PRISM.dungeons
            local v, d
            if D then if arg2 and arg2 ~= "" then v, d = D.find(arg2, px, pz, 2000) else v, d = D.find_any(px, pz, 2000) end end
            if not v then say(e, "No natural dungeon within 2000 blocks" .. ((arg2 and arg2 ~= "") and (" with the id " .. arg2) or "") .. ". Registered: " .. (D and table.concat(D.list(), ", ") or "none"))
            elseif arg == "find" then say(e, ("The nearest dungeon (%s): its entrance is at x %d, z %d (%d blocks away). /prismdemo goto takes you there."):format(v.id or "?", v.x, v.z, d))
            else engine.set_player_position(v.x + 0.5, v.G + 4, v.z + 0.5); say(e, ("At the entrance of %s (x %d, z %d). Chunks may need a moment to load."):format(v.id or "?", v.x, v.z)) end
        elseif arg == "dungeon" then
            -- /prismdemo dungeon <id>: build any registered dungeon (JSON or Lua) round you, anchored at your feet
            local D = PRISM.dungeons
            if not (D and arg2 and D.defs[arg2]) then say(e, "Usage: /prismdemo dungeon <id>. Registered: " .. (D and table.concat(D.list(), ", ") or "none"))
            else
                local def = D.defs[arg2]
                local ox, oz = px - def.anchor[1], pz - def.anchor[2]
                local ctx = { column = function() return { y = G } end, Gs = G, well = function(x, G2, z, set) PRISM.build_well(x, G2, z, { set = set }) end }
                local B = D.build(def, ox, oz, G, ctx)
                local n = 0
                for key, name in pairs(B) do
                    local x, y, z = key:match("(-?%d+),(-?%d+),(-?%d+)")
                    engine.set_block(tonumber(x), tonumber(y), tonumber(z), name); n = n + 1
                end
                engine.set_player_position(px + 0.5, G + 1, pz + 0.5)
                say(e, ("Built %s (%d blocks) with its entrance at your feet. Follow the stair down."):format(arg2, n))
            end
        elseif arg == "tp" then
            local ok, why = tp(arg2); say(e, ok and ("Teleported to the " .. arg2 .. ".") or why)
        elseif arg == "kit" then
            kit(); say(e, "Given: Focus Lens, Sun Crystals, Sun Magnifier, pedestals, mirrors, a Sun Lens.")
        else
            say(e, "/prismdemo open | buried | vault | dungeon <id> | tp <atrium|sanctum|portal> | find [id] | goto [id] | kit")
        end
    end)
end
print("[PrismDemo] Ready: /prismdemo")
