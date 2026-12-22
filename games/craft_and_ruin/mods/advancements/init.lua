-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- advancements - Craft & Ruin's advancements. Each is a .json file in advancements/ (see the
-- advancement API, advancements.lua in the base mod). Copy one, change it, add its name below.
-- The first one is the root of the tree; the others name their parent inside.
for _, file in ipairs({ "root", "adventuring_time", "benched", "deep", "florist", "getting_wood", "grow_a_tree", "sapling", "stone_age", "summit" }) do
    advancements.register_json("advancements/" .. file .. ".json", "craft_and_ruin:" .. file)
end
