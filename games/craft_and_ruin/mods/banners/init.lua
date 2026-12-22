-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Banners and Capes (Craft & Ruin).
--
--   banners.lua   16 banner items (six wool of one colour + a stick). Right-click the TOP of a block to stand one up, the SIDE of a wall to hang it.
--                 A banner is the plain cloth plus up to 6 pattern layers (Minecraft-style): right-click it with an empty hand to choose the next
--                 pattern (stripes, shapes and emblems like a skull or an anchor), right-click with wool to put it on in the wool's colour; sneak + empty
--                 hand takes the top layer off, sneak + wool repaints the cloth. A stick changes the outline (straight, swallowtail, pointed, tattered),
--                 sneak + stick the top edge (tabs). Shears cut a banner on a wall into two smaller ones for castle decor. Punch takes it down.
--   command.lua   /banner: the same with words, design codes you can share, and ready-made presets
--   capes.lua     capes for the player, seen by everybody (the engine's accessories): /cape <colour>, /cape add <pattern> <colour>, /cape undo,
--                 /cape from (copy the banner nearest to you), /cape off, /cape list. Same pictures as the banners.
--   designs.lua   the colours and patterns that pictures exist for (written by tools/make_banners.py)
--
-- For modders: banners.add_pattern(name, function(colour) return picture end) adds a pattern (a transparent 64x72 picture per colour, same layout
-- as textures/banner_layer_*.png); the API (banners.*, banners.cape.*) is documented in docs/guides/banners.md.
banners = banners or {}
local function load(file)
    local f, err = loadfile(g_CurrentModPath .. "/" .. file)
    if not f then print("[Banners] " .. file .. " failed: " .. tostring(err)) return end
    local ok, e2 = pcall(f)
    if not ok then print("[Banners] " .. file .. " failed: " .. tostring(e2)) end
end
banners.mod_path = g_CurrentModPath
for _, f in ipairs({ "banners.lua", "capes.lua", "command.lua" }) do load(f) end
print("[Banners] Ready")
