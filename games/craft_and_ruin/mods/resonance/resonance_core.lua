-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Resonance Forge rules in plain Lua (no engine calls), so they can be tested with any Lua 5.4. See docs/guides/resonance_forge.md.
--   shard + tool material -> attunement; a tool holds as many attunements as its material's capacity; each costs motes; no random rolls.
local C = {}
C.CAPACITY = { copper = 1, iron = 1, bronze = 2, diamond = 3 }   -- attunement slots by tool material (C.set_capacity to add yours)
C.MOTE_COST = 3          -- Resonance Motes one attunement takes
C.RECLAIM_COST = 1       -- motes to lift one attunement back off (the shard comes back whole)
C.ATTUNE_TIME = 6        -- seconds the forge channels
C.MOTE = "resonance:mote"
C.LENS = "prism:focus_lens"

C.shards = {}            -- id -> { id, title, item }
C.attunements = {}       -- id -> { id, title, shard, material, types, ... }
local by_pair = {}       -- shard .. "|" .. material -> attunement id

function C.register_shard(def)
    assert(def.id and def.title, "shard needs id and title")
    def.item = def.item or ("resonance:shard_" .. def.id)
    C.shards[def.id] = def
    return def
end
-- def: id, title, shard (shard id), material ("iron"), types (tool types it fits, nil = any), description, + your own fields
function C.register_attunement(def)
    assert(def.id and def.shard and def.material, "attunement needs id, shard and material")
    assert(C.shards[def.shard], "unknown shard " .. tostring(def.shard))
    C.attunements[def.id] = def
    by_pair[def.shard .. "|" .. def.material] = def.id
    return def
end
function C.set_capacity(material, n) C.CAPACITY[material] = n end

function C.shard_of_item(item) for id, s in pairs(C.shards) do if s.item == item then return id end end end
function C.is_shard(item) return C.shard_of_item(item) ~= nil end
-- "iron_sword" / "tools:diamond_pickaxe" -> "iron" / "diamond"
function C.material_of(item)
    if type(item) ~= "string" then return nil end
    local base = item:match("[^:]+$") or item
    local m = base:match("^(%a+)_%a+$")
    if m and C.CAPACITY[m] then return m end
    local m2 = base:match("^(%a+)_.+$")
    if m2 and C.CAPACITY[m2] then return m2 end
end
function C.capacity(item) local m = C.material_of(item); return m and C.CAPACITY[m] or 0 end
function C.count(have) local n = 0; for _ in pairs(have or {}) do n = n + 1 end; return n end

-- what shard + tool would make. have = { attunement_id = true } the tool already carries.
-- returns attunement, or nil and a reason: "no_tool" "no_shard" "no_material" "no_match" "has" "full" "wrong_type"
function C.plan(tool, shard_id, have, tool_type)
    if not tool or tool == "" then return nil, "no_tool" end
    if not shard_id then return nil, "no_shard" end
    local mat = C.material_of(tool)
    if not mat then return nil, "no_material" end
    local id = by_pair[shard_id .. "|" .. mat]
    if not id then return nil, "no_match" end
    local a = C.attunements[id]
    if have and have[id] then return nil, "has" end
    if C.count(have) >= (C.CAPACITY[mat] or 0) then return nil, "full" end
    if a.types and tool_type then       -- tool_type: one type name, or a list of them (what tools.types_of gives)
        local mine = type(tool_type) == "table" and tool_type or { tool_type }
        local ok = false
        for _, t in ipairs(a.types) do for _, u in ipairs(mine) do if t == u then ok = true end end end
        if not ok then return nil, "wrong_type" end
    end
    return a
end
C.reasons = {
    no_tool = "Put a tool on the hearth", no_shard = "Set a shard on a pedestal", no_material = "This tool can't hold attunements",
    no_match = "That shard doesn't resonate with this metal", has = "Already attuned that way", full = "No attunement slots left",
    wrong_type = "That attunement doesn't suit this kind of tool", no_lens = "The Prism Focus Lens is missing overhead",
    no_motes = "Not enough Resonance Motes",
}
-- the whole check a forge makes before channelling: returns attunement, or nil and the reason
function C.ready(tool, shard_id, have, lens, motes, tool_type)
    local a, why = C.plan(tool, shard_id, have, tool_type)
    if not a then return nil, why end
    if not lens then return nil, "no_lens" end
    if (motes or 0) < C.MOTE_COST then return nil, "no_motes" end
    return a
end

-- the matrix from the poster
C.register_shard({ id = "sun_fused", title = "Sun-Fused Shard" })
C.register_shard({ id = "cyan_lantern", title = "Cyan Lantern Shard" })
C.register_shard({ id = "verdigris_pearl", title = "Verdigris Pearl" })
C.register_shard({ id = "void_rift", title = "Void-Rift Shard" })
C.register_attunement({ id = "sun_edge", title = "Sun-Edge", shard = "sun_fused", material = "iron", types = { "sword", "axe" },
    description = "Sets what you hit alight and glows." })
C.register_attunement({ id = "solar_flare", title = "Solar Flare", shard = "sun_fused", material = "diamond", types = { "sword", "axe" },
    description = "Every third hit bursts for extra damage." })
C.register_attunement({ id = "tide_stride", title = "Tide-Stride", shard = "verdigris_pearl", material = "bronze",
    description = "Move faster under water." })
C.register_attunement({ id = "abyssal_anchor", title = "Abyssal Anchor", shard = "verdigris_pearl", material = "diamond",
    description = "Hold your ground under water." })
C.register_attunement({ id = "rift_reach", title = "Rift-Reach", shard = "void_rift", material = "iron",
    description = "Reach further (effects value 'reach')." })
C.register_attunement({ id = "canopy_swiftness", title = "Canopy Swiftness", shard = "cyan_lantern", material = "copper",
    description = "Dig faster." })
return C
