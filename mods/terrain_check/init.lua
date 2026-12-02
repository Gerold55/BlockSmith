-- terrain_check: /terraincheck [radius]   and   /terraincheck surface [radius]   (radius default 48, up to 128)
-- Compares the real top block of every column around you with what the terrain generator (mapgen.lua's get_surface_height)
-- says it should be, and says where they disagree. That tells apart:
--   * chunks made by another version of the generator (whole 16x16 squares disagree, by about the same amount),
--   * the generator's own shape (nothing disagrees: the pits are what mapgen.lua makes),
--   * something that changed blocks afterwards (a few columns disagree, in odd shapes).
if not (engine.get_block_name and engine.get_player_position) then return end

local function is_cover(name)       -- things that sit on top of the ground and aren't it
    return name == "air" or name:find("^leaves") or name:find("^log_") or name:find("_log$") or name:find("^cattail")
        or name:find("^short_grass") or name:find("^flower_") or name == "poppy" or name:find("^sapling") or name:find("^reed")
        or name:find("^mushroom") or name:find("^fern") or name == "dead_bush" or name:find("^tall_") or name:find("vine")
end

local function real_top(x, z, from)
    for y = from, 20, -1 do
        local n = engine.get_block_name(x, y, z)
        if n and n ~= "" and not is_cover(n) then return y, n end
    end
    return nil
end

local function check(radius)
    local px, py, pz = engine.get_player_position()
    px, pz = math.floor(px), math.floor(pz)
    if not get_surface_height then return { "This game has no get_surface_height (no mapgen.lua loaded here): nothing to compare with." } end
    local chunks, total, bad = {}, 0, 0
    for x = px - radius, px + radius, 2 do
        for z = pz - radius, pz + radius, 2 do
            local expected = get_surface_height(x, z)
            local y, name = real_top(x, z, math.min(250, expected + 40))
            if y then
                total = total + 1
                local d = y - expected
                if math.abs(d) >= 3 and y > 60 and expected > 60 then          -- (water and the sea floor change on purpose)
                    bad = bad + 1
                    local key = math.floor(x / 16) .. "," .. math.floor(z / 16)
                    local c = chunks[key] or { n = 0, sum = 0, cells = 0, name = name }
                    c.n, c.sum = c.n + 1, c.sum + d
                    chunks[key] = c
                end
            end
        end
    end
    local out = { string.format("Looked at %d columns within %d blocks: %d differ from the generator by 3+ blocks (%.1f%%).", total, radius, bad, total > 0 and bad * 100 / total or 0) }
    -- a few scattered columns always differ (caves opening onto the surface, trees, water); a pit or a seam makes a lot of
    -- columns in the same chunk differ. A chunk is sampled in 64 columns: 20 or more is not caves.
    local worst = 0
    for _, c in pairs(chunks) do worst = math.max(worst, c.n) end
    if worst < 20 then
        out[#out + 1] = "The world matches the generator here. If you see pits, the generator itself makes them (look at mapgen.lua's rivers, or make a new world with the same seed and see if they are there too)."
        return out
    end
    local keys = {}
    for k in pairs(chunks) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return chunks[a].n > chunks[b].n end)
    local full = 0
    for _, k in ipairs(keys) do if chunks[k].n >= 50 then full = full + 1 end end      -- a 16x16 chunk has 64 sampled columns
    out[#out + 1] = string.format("%d chunks differ; %d of them almost completely (whole 16x16 squares: a different version of the generator made them, or they were rebuilt).", #keys, full)
    for i = 1, math.min(6, #keys) do
        local c = chunks[keys[i]]
        if c.n < 8 then break end
        out[#out + 1] = string.format("  chunk %s: %d of 64 columns differ, on average %+d blocks (top block: %s)", keys[i], c.n, math.floor(c.sum / c.n + 0.5), c.name)
    end
    out[#out + 1] = full > 0 and "Whole chunks differ: that is old saved chunks next to new ones, or two versions of mapgen.lua. Raising terrain_version in mapgen.lua rebuilds saved chunks nobody built in."
                              or "Only parts of chunks differ: something changed blocks after the terrain was made (a structure, a world edit, a mod)."
    return out
end


-- /terraincheck surface [radius]: which chunks have a different top block than the rest of their biome around you
-- (green squares in the snow, sand in a forest...): squares like that are chunks made by another generator pass.
local function check_surface(radius)
    local px, py, pz = engine.get_player_position()
    px, pz = math.floor(px), math.floor(pz)
    local by_biome, cols = {}, {}
    for x = px - radius, px + radius, 2 do
        for z = pz - radius, pz + radius, 2 do
            local biome = get_biome and get_biome(x, z) or "?"
            local y, name = real_top(x, z, 200)
            if y and y > 62 then
                local t = by_biome[biome] or {}
                t[name] = (t[name] or 0) + 1
                by_biome[biome] = t
                cols[#cols + 1] = { x = x, z = z, biome = biome, name = name }
            end
        end
    end
    local majority = {}
    for biome, t in pairs(by_biome) do
        local best, bn, total = nil, 0, 0
        for name, n in pairs(t) do total = total + n; if n > bn then best, bn = name, n end end
        if total >= 30 and bn >= total * 0.6 then majority[biome] = best end
    end
    local chunks = {}
    for _, c in ipairs(cols) do
        local m = majority[c.biome]
        if m and c.name ~= m and not c.name:find("^stone") and c.name ~= "gravel" and c.name ~= "andesite" then
            local key = math.floor(c.x / 16) .. "," .. math.floor(c.z / 16)
            local e = chunks[key] or { n = 0, what = c.name, usual = m, biome = c.biome }
            e.n = e.n + 1
            chunks[key] = e
        end
    end
    local keys = {}
    for k, e in pairs(chunks) do if e.n >= 20 then keys[#keys + 1] = k end end       -- 20+ of the 64 sampled columns in a chunk
    table.sort(keys, function(a, b) return chunks[a].n > chunks[b].n end)
    local out = {}
    if #keys == 0 then
        out[#out + 1] = "No chunk around you has a different top block from the rest of its biome."
        return out
    end
    out[#out + 1] = string.format("%d chunks have a different top block from the rest of their biome:", #keys)
    for i = 1, math.min(8, #keys) do
        local e = chunks[keys[i]]
        out[#out + 1] = string.format("  chunk %s (%s): %d of 64 columns are %s, the rest of the %s is %s", keys[i], e.biome, e.n, e.what, e.biome, e.usual)
    end
    out[#out + 1] = "Whole squares like that were made by a different generator pass: chunks saved before terrain versions existed (the engine always keeps those), or chunks someone built in. A new world has none."
    return out
end

local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local surface, r = text:match("^/?terraincheck%s*(surface)%s*(%d*)")
    if not surface then r = text:match("^/?terraincheck%s*(%d*)") end
    if r == nil then
        if previous then return previous(text, player, is_operator, reply, ...) end
        return false
    end
    local radius = math.max(16, math.min(128, tonumber(r) or 48))
    for _, line in ipairs(surface and check_surface(radius) or check(radius)) do reply(line) end
    return true
end

if chat and chat.register_command then
    chat.register_command("terraincheck", "/terraincheck [surface] [radius]", "Compares the world around you with what the terrain generator says it should be")
end
print("[terrain_check] /terraincheck ready")
