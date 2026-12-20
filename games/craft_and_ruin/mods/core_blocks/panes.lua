-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Glass panes (Craft & Ruin): a thin sheet that reaches towards neighbouring panes, glass, walls, iron bars and solid blocks.
-- They are model blocks that draw an ARM towards every neighbour they join (the engine's connect_model); label "pane" (the `joins` property).
--   glass_panes.register(name, { texture, description, hardness, inventory_image, edge_texture, plain_texture })
-- Register your own coloured pane the same way:  glass_panes.register("mymod:green_pane", { texture = "green_glass.png", description = "Green Glass Pane" })
glass_panes = glass_panes or {}
function glass_panes.register(name, def)
    local tex = def.texture
    local edge = def.edge_texture or "cw_glass_pane_edge.png"   -- the 2-pixel rim: top, bottom and the end of each arm (Minecraft's pane edge strip)
    local base = (name:gsub(":", "_"))
    -- Like Minecraft: the long faces of an arm show the half of the glass picture next to its block edge, so the picture's own frame column lands
    -- at the block edge (a thin bar against the neighbour) and the picture's top and bottom rows make the rims. The middle of the picture
    -- is clear, so between two neighbours the sheet runs on unbroken. The 2px post and the end caps show only the clear middle columns.
    -- The two long faces of an arm are seen from opposite sides, so one gets its picture slice flipped (u0 > u1) to keep the frame at the edge.
    -- The glint of the glass picture is drawn on one long face only (west); the other (east) and the post use the same picture without it, or the two
    -- glints, 2px apart, read as a doubled, glitching shape.
    local plain = def.plain_texture or "cw_glass_pane_side_plain.png"
    -- (the old 3-row picture made thick opaque bars; the pane pictures now have a 1px frame and a faint translucent sheet)
    if tex == "cw_glass.png" then tex = "cw_glass_pane_side.png" end
    local function pmodel(id, elements) engine.register_model(id, { textures = { ["0"] = tex, ["1"] = edge, ["2"] = plain, ["3"] = "cw_pane_none.png" }, elements = elements }) end
    local function clear(u0, u1, t) return { texture = t or "#2", uv = { u0, 0, u1, 16 } } end
    local rim = { texture = "#1" }
    -- Coplanar faces z-fight: the pane stops a hair short of the block above, the block below and the neighbour at the end of an arm, and an arm has no
    -- end face towards the post (it would sit exactly on the post's face). Nothing visible is lost: the picture's middle columns are clear anyway.
    -- Joints must close: sides run the full block (0..16, arms from the very edge), no gap between neighbours. Only the top and bottom rims are
    -- separate thin plates 0.02 inside the block, so they never share a plane with the block above or below.
    local E = 0.02
    -- Minecraft's pane geometry (the 1.16+ multipart models), drawn the same way:
    --   * ARM: a real 2-pixel-thick box (x 7..9) from the block edge to the CENTRE (z 0..8), with a long face on each side and a rim on top. Two arms
    --     of a straight run meet exactly at z = 8, so the run is one unbroken sheet: no post, no overlap, no doubled (alpha-added) faces.
    --   * An arm has NO end face: the end sits against the neighbour pane / block, and a face there would show as a bar across the join.
    --   * CENTRE (a model per join mask, engine property connect_center_models): the 2x2 post's top rim, plus only the side faces that are still open.
    --     The post has four sides, each split in two 1-pixel halves. A half is drawn only if its own side has no arm AND the arm beside that half is
    --     missing too (an arm's long face already covers it). So: a lone pane = a small post; a straight run = nothing (no post visible);
    --     a corner = two 1-pixel strips that close the outer corner; a T or a cross = nothing extra.
    -- (The `mid` slice - only the clear middle columns - is still used by nothing but kept for packs that want a frameless run.)
    local function box_face(from, to, face, tex, uv) return { from = from, to = to, faces = { [face] = { texture = tex, uv = uv } } } end
    local mid = { 4, 0, 12, 16 }           -- the clear middle columns of the plain picture: only its top and bottom rows show, so a run has no bars at the joints
    -- Minecraft's arm: the half of the picture next to the block edge (u 0..8), so the picture's frame lands at the block's edge and every pane
    -- block looks framed (two neighbours: the frame bar of the join is the two half-frames together). The other long face is seen from the opposite
    -- side, so its slice runs the other way (u 8..0) to keep the frame at the edge; it uses the picture without the glint (one glint per arm).
    local half = { 0, 0, 8, 16 }
    local half_flipped = { 8, 0, 0, 16 }
    local strip = { 7, 0, 8, 16 } -- the clear middle column of the plain picture
    local function top_rim(x0, z0, x1, z1) return { from = { x0, 16 - E, z0 }, to = { x1, 16 - E + 0.01, z1 }, faces = { up = rim } } end
    -- the bottom edge, seen from underneath (the block has `cull = true`: every face is one-sided, like a glass block's - from above you never see the
    -- underside of the top rim and through the sheet you never see the far face)
    local function bottom_rim(x0, z0, x1, z1) return { from = { x0, E, z0 }, to = { x1, E + 0.01, z1 }, faces = { down = rim } } end
    local centers = {}
    for mask = 0, 15 do
        local N, Ea, S, W = mask & 1 ~= 0, mask & 2 ~= 0, mask & 4 ~= 0, mask & 8 ~= 0
        local el = { top_rim(7, 7, 9, 9), bottom_rim(7, 7, 9, 9) }
        local function add(e) el[#el + 1] = e end
        -- west side (x = 7): north half z 7..8, south half z 8..9
        if not W then
            if not N then add(box_face({ 7, 0, 7 }, { 7 + E, 16, 8 }, "west", "#2", strip)) end
            if not S then add(box_face({ 7, 0, 8 }, { 7 + E, 16, 9 }, "west", "#2", strip)) end
        end
        if not Ea then
            if not N then add(box_face({ 9 - E, 0, 7 }, { 9, 16, 8 }, "east", "#2", strip)) end
            if not S then add(box_face({ 9 - E, 0, 8 }, { 9, 16, 9 }, "east", "#2", strip)) end
        end
        if not N then
            if not W then add(box_face({ 7, 0, 7 }, { 8, 16, 7 + E }, "north", "#2", strip)) end
            if not Ea then add(box_face({ 8, 0, 7 }, { 9, 16, 7 + E }, "north", "#2", strip)) end
        end
        if not S then
            if not W then add(box_face({ 7, 0, 9 - E }, { 8, 16, 9 }, "south", "#2", strip)) end
            if not Ea then add(box_face({ 8, 0, 9 - E }, { 9, 16, 9 }, "south", "#2", strip)) end
        end
        local id = base .. "_post_" .. mask
        pmodel(id, el)
        centers[mask] = id
    end
    pmodel(base .. "_post", { top_rim(7, 7, 9, 9), bottom_rim(7, 7, 9, 9) })
    -- the north arm (the engine turns it to each joined side)
    -- ONE sheet down the middle (x = 8), not two faces 2px apart: the renderer draws panes from both sides with blending and no depth
    -- writes, so with two faces the far one (its frame and glint) could be drawn over the near one and the pane looked inside out.
    -- A single sheet has nothing behind it to come out in the wrong order. (Seen from the other side its picture is mirrored, as in Minecraft.)
    pmodel(base .. "_arm", {
        box_face({ 8 - E, 0, 0 }, { 8, 16, 8 }, "west", "#0", half),
        top_rim(7, 0, 9, 7), bottom_rim(7, 0, 9, 7) })   -- (the rims stop at z 7: the post's own rim covers 7..9, so nothing is drawn twice)
    -- A pane on the ground (or under a ceiling) "joins" the solid block there, and the engine tips the arm up/down: nothing to draw, the post is full height.
    pmodel(base .. "_none", {})
    engine.register_block(name, 0.9, 1.0, 1.0, tex, nil, {
        description = def.description or name, inventory_image = def.inventory_image, placeable = true,
        model = base .. "_post", connect_center_models = centers, connect_model = base .. "_arm", connect_models = { up = base .. "_none", down = base .. "_none" },
        connects_to = { "solid", "pane", "wall", "glass" }, joins = "pane",
        selection_box = { 0.4375, 0, 0.4375, 0.5625, 1, 0.5625 }, collision_box = true, collision_height = 1.0,
        hardness = def.hardness or 0.3, transparent = true, blend = true, cull = true, walkable = true, groups = { pane = 1, glass = 1 },
        drops = name,
    })
end

if engine.get_block_id and engine.get_block_id("glass") ~= 0 then
    glass_panes.register("glass_pane", { texture = "cw_glass.png", description = "Glass Pane" })
    if survival and survival.register_craft then
        survival.register_craft({ id = "core_blocks:glass_pane", output = "glass_pane", count = 16, recipe = { { "glass", "glass", "glass" }, { "glass", "glass", "glass" } } })
    end
end
