-- tree_types - Craft & Ruin's trees. Each is a .json file in trees/ (see the tree API, trees.lua
-- in the base mod): copy one, change it, add its name below, and the terrain plants it.
for _, file in ipairs({ "oak", "birch", "big_oak", "spruce", "acacia", "dark_oak", "mangrove", "cherry", "balsa", "jungle", "jungle_small", "swamp_oak", "jungle_bush" }) do
    trees.register_json("trees/" .. file .. ".json")
end
