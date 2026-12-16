-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Lectern (Craft & Ruin): a stand that holds a book. The page you are on is shown in front of you while you look at it - nothing to open.
--
--   * LOOK    one lectern for every wood (like the chests). With a book on it the top shows an open book.
--             Names: lectern (oak), lectern_birch, ... and lectern_<wood>_book. (The models are placeholders: replace them freely.)
--   * CRAFT   reeds -> paper (3 in a row make 3), 3 paper + leather -> book, planks + stick -> lectern of that wood.
--   * PLACE   right-click the lectern holding a book: the book is set on it (one blank page).
--   * READ    right-click: the book opens at its first two pages, side by side with a line down the middle, floating in front of
--             YOU as white text while you look at the lectern. Each right-click turns to the next two pages; after the last the text
--             goes away (the book is closed). Sneak + right-click: the two pages before. Only the player who clicked sees the text: the server sends the page to that
--             player alone and remembers which page each player is on, so two players at one lectern read their own pages.
--   * TURN    a page really turns, like the enchanting table's book: two leaves swing over the spine one after the other, bending
--             and lifting as they go (models/page_turn.geo.json, 0.6 s), in your game only.
--   * WRITE   right-click holding a feather (the quill): four boxes for each page of the spread (each makes one paragraph).
--             "Save", "New page" (adds an empty page at the end), "Delete" (one button for each page).
--   * LIMITS  250 characters a page (about 12 short lines: it has to fit beside its neighbour), 50 pages a book.
--   * TAKE    breaking the lectern drops the lectern and a blank book. The writing stays with the lectern's own data, not with the book.
--   * SERVERS everything is decided where the world runs. The player's game only sends what the player did ("lectern:turn", ...);
--             the server checks reach, cleans the text and keeps the book in the block's data (saved with the chunk). The text
--             of a page is never put in the block's text or sent to everybody: only "lectern:page" messages to the reader.
--
-- For modders: lectern.pages(x, y, z) -> { "page text", ... }   lectern.is_lectern(block)   lectern.reading(player) -> { x, y, z, page = the left page } or nil   lectern.limits (chars, pages, reach)
--   lectern.register(wood, { description, planks, texture })   a lectern of your own wood (models: tools/make_lectern_assets.py)
--   lectern.handle(player, channel, data) is the server's side (the tests call it directly).
-- Docs: docs/guides/lectern.md.  Tests: mods/lectern/tests/lectern_test.lua

lectern = lectern or {}
local L = lectern

L.limits = { chars = 250, boxes = 4, pages = 50, reach = 8 }   -- 250 characters is about 12 short lines: one page of the open book
local floor = math.floor

local function have(name) return engine.get_block_id and (engine.get_block_id(name) or 0) ~= 0 end
local function is_authority() return not engine.is_authority or engine.is_authority() end
local info = {}                      -- block name -> { wood, empty, book }
L.names = L.names or {}              -- wood -> the empty lectern's block name
function L.is_lectern(block) return info[block] ~= nil end
local function has_book(block) return info[block] ~= nil and info[block].book == block end

local function item(name, picture, desc)
    if have(name) then return end
    engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture })
end
item("paper", "cw_paper.png", "Paper")
item("book", "cw_book.png", "Book")

function L.register(wood, def)
    def = def or {}
    local empty = def.name or ((wood == "oak") and "lectern" or ("lectern_" .. wood))
    local book = empty .. "_book"
    local tex = def.texture or (def.planks and (def.planks .. ".png")) or "planks_oak.png"
    local desc = def.description or ((wood:gsub("^%l", string.upper):gsub("_", " ")) .. " Lectern")
    local function props(model, shown)
        return { description = desc, rotation = "facing", model = model, item_model = "models/" .. empty .. ".json",
                 selection_box = { 0, 0, 0, 1, 13 / 16, 1 }, collision_box = true, hardness = 2, tool = "axe",
                 groups = { wood = 1, flammable = 5 }, drops = empty, in_creative = shown }
    end
    engine.register_block(empty, 1, 1, 1, tex, nil, props("models/" .. empty .. ".json", true))
    engine.register_block(book, 1, 1, 1, tex, nil, props("models/" .. book .. ".json", false))
    info[empty] = { wood = wood, empty = empty, book = book }
    info[book] = info[empty]
    L.names[wood] = empty
    if def.craft ~= false and def.planks and survival and survival.register_craft then
        local p = def.planks
        survival.register_craft({ id = "lectern:" .. empty, output = empty, count = 1, recipe = { { p, p, p }, { "", "stick", "" }, { "", p, "" } } })
    end
    return true
end

if survival and survival.register_craft then
    if have("reeds") then survival.register_craft({ id = "lectern:paper", output = "paper", count = 3, recipe = { { "reeds", "reeds", "reeds" } } }) end
    survival.register_craft({ id = "lectern:book", type = "shapeless", output = "book", count = 1, recipe = { "paper", "paper", "paper", "leather" } })
end

local WOODS = { oak = "planks_oak.png", birch = "planks_birch.png", spruce = "cw_spruce_planks.png", jungle = "planks_jungle.png",
                acacia = "acacia_planks.png", dark_oak = "planks_dark_oak.png", mangrove = "planks_mangrove.png",
                cherry = "planks_cherry.png", balsa = "planks_balsa.png" }
for _, w in ipairs({ "oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "mangrove", "cherry", "balsa" }) do
    local planks = "planks_" .. w
    if have(planks) then L.register(w, { planks = planks, texture = WOODS[w] }) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The book in the block's data. Page k is values["p" .. k]: one paragraph of text (the reader's game wraps it to fit).
-- ---------------------------------------------------------------------------------------------------------------------
local function clean_text(s)
    s = tostring(s or ""):gsub("[%z\1-\31\127]", " "):gsub("|", "/"):gsub("%s+", " ")
    s = s:gsub("^ ", "")
    if #s > L.limits.chars then s = s:sub(1, L.limits.chars) end
    return s
end


-- The book of the lectern at x, y, z: the list of pages
function L.pages(x, y, z)
    local d = engine.get_block_data and engine.get_block_data(x, y, z)
    local v = d and d.values or {}
    local n = math.max(1, tonumber(v.n) or 1)
    local list = {}
    for k = 1, n do list[k] = v["p" .. k] or "" end
    return list
end
local function save(x, y, z, list)
    local values = { n = tostring(#list) }
    for k, p in ipairs(list) do values["p" .. k] = p end
    engine.set_block_data(x, y, z, { values = values })
end

local function set_shape(x, y, z, name, keep_meta)
    local meta = engine.get_metadata and engine.get_metadata(x, y, z) or 0
    if engine.set_block_meta then engine.set_block_meta(x, y, z, name, keep_meta and meta or 0)
    else engine.set_block(x, y, z, name) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The server's side. Who is reading what: reading[player] = { x, y, z, page }. Only that player is ever sent the text.
-- ---------------------------------------------------------------------------------------------------------------------
local reading = {}
function L.reading(player) return reading[player] end
local receive                            -- this player's game (below); the host's own game is reached without the network

local function send(player, channel, data)
    if is_authority() and engine.get_player_name and engine.get_player_name() == player and receive then receive(channel, data) return end
    if engine.send_to_player then engine.send_to_player(player, channel, data) end
end

-- "lectern:page": x,y,z|left page|count|left text|right text   (left page 0: the book is closed for this player)
-- The open book shows two pages side by side: the left one is always an odd number (1, 3, 5 ...).
local function show(player)
    local r = reading[player]
    local pos = r and (r.x .. "," .. r.y .. "," .. r.z) or "0,0,0"
    if not r then send(player, "lectern:page", pos .. "|0|0||") return end
    local list = L.pages(r.x, r.y, r.z)
    if r.page < 1 or r.page > #list then reading[player] = nil; send(player, "lectern:page", pos .. "|0|0||") return end
    send(player, "lectern:page", pos .. "|" .. r.page .. "|" .. #list .. "|" .. list[r.page] .. "|" .. (list[r.page + 1] or ""))
end
local function show_all_at(x, y, z)       -- the page changed (written, added, deleted): everybody reading this book sees it
    for name, r in pairs(reading) do if r.x == x and r.y == y and r.z == z then show(name) end end
end

local function near(player, x, y, z)
    local info = engine.get_player_info and engine.get_player_info(player)
    if not (info and info.x) then return not engine.is_server or not engine.is_server() end   -- the host's own game has no entry: allowed; a server without one: refused
    local dx, dy, dz = info.x - (x + 0.5), (info.y or y) - y, info.z - (z + 0.5)
    local r = L.limits.reach
    return dx * dx + dy * dy + dz * dz <= r * r
end

local function numbers(data)
    local t = {}
    for v in tostring(data):gmatch("[^,|]+") do t[#t + 1] = floor(tonumber(v) or 0) end
    return t
end

function L.handle(player, channel, data)
    local op = tostring(channel):match("^lectern:(%a+)$")
    if not op then return false end
    data = tostring(data or "")
    local head, rest = data:match("^([^|]*)|?(.*)$")
    local pos = numbers(head)
    local x, y, z = pos[1], pos[2], pos[3]
    if not (x and y and z) or not near(player, x, y, z) then return true end
    local name = engine.get_block_name(x, y, z)
    if op == "put" then
        if not (info[name] and info[name].empty == name) then return true end
        set_shape(x, y, z, info[name].book, true)
        save(x, y, z, { "" })
        return true
    end
    if not has_book(name) then return true end
    local list = L.pages(x, y, z)
    local r = reading[player]
    local mine = r and r.x == x and r.y == y and r.z == z
    if op == "turn" then
        -- a click: the first one opens the book at page 1, then the next page; past the last page (or before the first) it closes
        local dir = (tonumber(rest) or 1) < 0 and -2 or 2          -- a spread is two pages
        local page = mine and (r.page + dir) or 1
        if page < 1 or page > #list then reading[player] = nil
        else reading[player] = { x = x, y = y, z = z, page = page } end
        show(player)
    elseif op == "write" then
        local k, text = rest:match("^(%d+)|?(.*)$")
        k = tonumber(k)
        if not k or k < 1 or k > #list then return true end
        list[k] = clean_text(text)
        save(x, y, z, list)
        show_all_at(x, y, z)
    elseif op == "add" then
        -- a new empty page at the end; this reader is taken to the spread that has it
        if #list >= L.limits.pages then return true end
        list[#list + 1] = ""
        save(x, y, z, list)
        if mine then reading[player].page = (#list % 2 == 1) and #list or (#list - 1) end
        show_all_at(x, y, z)
    elseif op == "del" then
        local k = tonumber(rest:match("^(%d+)")) or 0
        if k < 1 or k > #list then return true end
        if #list > 1 then table.remove(list, k) else list[1] = "" end
        save(x, y, z, list)
        for _, o in pairs(reading) do
            if o.x == x and o.y == y and o.z == z then
                if o.page > #list then o.page = (#list % 2 == 1) and #list or (#list - 1) end
                if o.page < 1 then o.page = 1 end
            end
        end
        show_all_at(x, y, z)
    end
    return true
end

-- Breaking: the book comes back (blank); whoever was reading it is told it closed
local prev_broken = _G.on_block_broken
_G.on_block_broken = function(x, y, z, name, ...)
    if has_book(name) and is_authority() then
        if engine.drop_item then engine.drop_item("book", 1, x + 0.5, y + 0.5, z + 0.5) end
        for other, o in pairs(reading) do
            if o.x == x and o.y == y and o.z == z then reading[other] = nil; show(other) end
        end
    end
    if prev_broken then return prev_broken(x, y, z, name, ...) end
end

local prev_msg = _G.on_mod_message
_G.on_mod_message = function(player, channel, data, ...)
    if type(channel) == "string" and channel:sub(1, 8) == "lectern:" then
        local ok, err = pcall(L.handle, player, channel, data)
        if not ok then print("[Lectern] message from " .. tostring(player) .. ": " .. tostring(err)) end
        return
    end
    if prev_msg then return prev_msg(player, channel, data, ...) end
end

local prev_leave = _G.on_player_leave
_G.on_player_leave = function(player, ...)
    reading[player] = nil
    if prev_leave then return prev_leave(player, ...) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- This player's game: clicks, the writing screen and the page in front of you (only the one this player's server sent)
-- ---------------------------------------------------------------------------------------------------------------------
local function ask(op, x, y, z, rest)
    local data = x .. "," .. y .. "," .. z .. (rest and ("|" .. rest) or "")
    if is_authority() then
        local me = engine.get_player_name and engine.get_player_name() or ""
        return L.handle(me, "lectern:" .. op, data)
    end
    if engine.send_to_server then engine.send_to_server("lectern:" .. op, data) end
end
L.ask = ask

-- The page that turns, like the book of Minecraft's enchanting table: two leaves swing over the spine one after the other, each bending
-- (its outer half trails behind the inner half) and lifting as it goes. Models/page_turn.geo.json has the bones "page" (pivot on the spine)
-- and "tip" (the outer half, a child of "page"). It is made in this player's game only.
local leaf_models = {}
local function leaf(i)
    if leaf_models[i] == nil then
        leaf_models[i] = false
        if engine.load_model and engine.add_model then
            local ok, m = pcall(engine.load_model, "page_turn.geo.json", "lectern_pages.png")   -- (one pose per model: one load for each leaf)
            if ok and m and (not m.is_loaded or m:is_loaded()) then leaf_models[i] = m end
        end
    end
    return leaf_models[i] or nil
end
local flip                                -- { dir, t, dur, leaves = { { id, page, tip, delay } } }
L.flip_seconds = 0.6
L.leaves = 2
-- yaw of the model for the way the lectern's front faces (meta 0 north, 1 east, 2 south, 3 west): its +x is the reader's right
local YAW = { [0] = 180, [1] = -90, [2] = 0, [3] = 90 }
local function stop_flip()
    if flip and engine.remove_model then for _, l in ipairs(flip.leaves) do pcall(engine.remove_model, l.id) end end
    flip = nil
end
local function play(name, x, y, z, gain)
    if sound and sound.play and (not sound.exists or sound.exists(name)) then
        pcall(sound.play, name, { pos = { x + 0.5, y + 0.9, z + 0.5 }, gain = gain or 0.8, pitch = 0.94 + math.random() * 0.12, max_distance = 12 })
    end
end
L._play = play
local function start_flip(x, y, z, dir)
    play("lectern_page", x, y, z, 0.8)                         -- the swish is there even if the model is missing
    if not leaf(1) then return end
    stop_flip()
    local meta = engine.get_metadata and engine.get_metadata(x, y, z) or 0
    local f = { dir = dir, t = 0, dur = L.flip_seconds, leaves = {} }
    for i = 1, L.leaves do
        local m = leaf(i)
        if m then
            local ok, id = pcall(engine.add_model, m, x + 0.5, y + 13.9 / 16 + (i - 1) * 0.004, z + 0.5, YAW[(meta or 0) % 4] or 0)
            if ok and id then
                f.leaves[#f.leaves + 1] = { id = id, page = m.get_bone and m:get_bone("page"), tip = m.get_bone and m:get_bone("tip"),
                                            delay = (i - 1) * 0.16, span = 1 - (i - 1) * 0.16 }
            end
        end
    end
    if #f.leaves == 0 then return end
    flip = f
end
L._start_flip = start_flip
local function ease(k) return k * k * (3 - 2 * k) end
events.on("update", function(e)
    if not flip then return end
    if not L.flip_hold then flip.t = flip.t + ((e and e.dt) or 0.016) end      -- (flip_hold: a test freezes the leaf where it is)
    local all = true
    for _, l in ipairs(flip.leaves) do
        local k = math.max(0, math.min(1, (flip.t / flip.dur - l.delay) / l.span))
        if k < 1 then all = false end
        local p = flip.dir > 0 and ease(k) or (1 - ease(k))                  -- 0 = on the right page, 1 = on the left
        local bend = math.sin(math.pi * ease(k))                              -- most while it is in the air
        local sign = flip.dir > 0 and 1 or -1
        if l.page then
            l.page:set_rotation(0, 0, p * 180)
            if l.page.set_position then l.page:set_position(0, bend * 0.03, 0) end   -- it lifts off the book as it goes
        end
        if l.tip then l.tip:set_rotation(0, 0, -sign * bend * 38) end            -- the outer half trails behind
    end
    if all then stop_flip() end
end)
function L.flipping() return flip ~= nil end
function L._flip_to(k) if flip then flip.t = k * flip.dur end end

local view                               -- { x, y, z, page (the left one), count, left, right }: the spread this player has open (nil: none)
function L.view() return view end
receive = function(channel, data)
    if channel ~= "lectern:page" then return false end
    local head, page, count, left, right = tostring(data):match("^([^|]*)|(%d+)|(%d+)|([^|]*)|?(.*)$")
    if not head then return true end
    local pos = numbers(head)
    page = tonumber(page)
    if view and page > 0 and view.x == pos[1] and view.y == pos[2] and view.z == pos[3] and page ~= view.page then
        start_flip(pos[1], pos[2], pos[3], page > view.page and 1 or -1)    -- a real page turns
    end
    if page == 0 then view = nil
    else view = { x = pos[1], y = pos[2], z = pos[3], page = page, count = tonumber(count), left = left, right = right } end
    return true
end
L._receive = receive

local prev_srv = _G.on_server_message
_G.on_server_message = function(channel, data, ...)
    if type(channel) == "string" and channel:sub(1, 8) == "lectern:" then
        local ok, err = pcall(receive, channel, tostring(data))
        if not ok then print("[Lectern] server message: " .. tostring(err)) end
        return
    end
    if prev_srv then return prev_srv(channel, data, ...) end
end

-- The writing screen (feather in hand): the open spread, four boxes for each page (they make one paragraph each)
local editor
local PER_BOX = L.limits.chars // L.limits.boxes + 1
local function join(boxes)
    local out = {}
    for i = 1, L.limits.boxes do out[i] = boxes[i] or "" end
    return table.concat(out, " ")
end
local function split_boxes(text)
    local boxes = {}
    for i = 1, L.limits.boxes do boxes[i] = (text or ""):sub((i - 1) * PER_BOX + 1, i * PER_BOX) end
    return boxes
end
local function make_editor()
    local ok, kit = pcall(require, "ui_kit")
    if not ok or not kit then return nil end
    return kit.form{
        width = 17, height = 8.6, title = "Write in the book",
        draw = function(f, st)
            local has_right = st.page + 1 <= st.count
            f:label(0, 0, "Page " .. st.page)
            if has_right then f:label(8.8, 0, "Page " .. (st.page + 1)) end
            for i = 1, L.limits.boxes do
                local v = f:field("a" .. i, 0, 0.4 + i * 1.1, 8, 1, st.a[i] or "", { placeholder = "" })
                if type(v) == "string" then st.a[i] = v:sub(1, PER_BOX) end
                if has_right then
                    local w = f:field("b" .. i, 8.8, 0.4 + i * 1.1, 8, 1, st.b[i] or "", { placeholder = "" })
                    if type(w) == "string" then st.b[i] = w:sub(1, PER_BOX) end
                end
            end
            local function save()
                ask("write", st.x, st.y, st.z, st.page .. "|" .. join(st.a))
                if has_right then ask("write", st.x, st.y, st.z, (st.page + 1) .. "|" .. join(st.b)) end
            end
            local y = L.limits.boxes * 1.1 + 1.8
            if f:button("save", 13, y, 4, 1, "Save") then save(); f:close() end
            if f:button("add", 6.5, y, 6, 1, "New page") then save(); ask("add", st.x, st.y, st.z); f:close() end
            if f:button("dela", 0, y, 3, 1, "Delete") then ask("del", st.x, st.y, st.z, tostring(st.page)); f:close() end
            if has_right and f:button("delb", 3.2, y, 3, 1, "Delete") then ask("del", st.x, st.y, st.z, tostring(st.page + 1)); f:close() end
        end,
    }
end
function L.open_editor(x, y, z)
    local v = view and view.x == x and view.y == y and view.z == z and view
    if not v then ask("turn", x, y, z, "1"); return false end       -- open the book first; the next feather click writes
    editor = editor or make_editor()
    if not editor then return false end
    editor:open({ x = x, y = y, z = z, page = v.page, count = v.count, a = split_boxes(v.left), b = split_boxes(v.right) })
    return true
end

events.on("right_click_block", function(e)
    if not L.is_lectern(e.block) or e.repeating then return end
    local held = e.item or ""
    if not has_book(e.block) then
        if held == "book" then
            ask("put", e.x, e.y, e.z)
            play("lectern_put", e.x, e.y, e.z, 0.9)
            if not (engine.is_creative and engine.is_creative()) and hotbar and hotbar.get_active_slot and hotbar.set_slot then
                local slot = hotbar.get_active_slot()
                local _, count = hotbar.get_slot and hotbar.get_slot(slot)
                if (count or 1) > 1 then hotbar.set_slot(slot, "book", count - 1) else hotbar.set_slot(slot, "", 0) end
            end
        end
        return true
    end
    if held == "feather" then L.open_editor(e.x, e.y, e.z) return true end
    ask("turn", e.x, e.y, e.z, e.sneaking and "-1" or "1")
    return true
end)

-- The page in front of you: plain white text with a shadow, wrapped to fit, while you look at the lectern you opened
local function wrap(text, width, scale)
    local lines, line = {}, ""
    local tw = function(s) return ui and ui.text_width and ui.text_width(s, scale) or #s * 6 * scale end
    for word in text:gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if tw(try) <= width or line == "" then line = try else lines[#lines + 1] = line; line = word end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end
L._wrap = wrap

events.on("render_hud", function(e)
    if not (view and ui and ui.draw_text and hud and hud.draw_text and e and e.W and engine.get_pointed_block) then return end
    local hit = engine.get_pointed_block(6)
    if not hit or hit.x ~= view.x or hit.y ~= view.y or hit.z ~= view.z then return end
    if not has_book(engine.get_block_name(view.x, view.y, view.z)) then view = nil return end
    local H = e.H or 720
    local scale = (H >= 600) and 2 or 1
    local col = math.min(e.W * 0.24, 330)                    -- one page's width
    local gap = 28                                           -- the line down the middle sits in this gap
    local function layout(sc)
        local l, r = wrap(view.left or "", col, sc), wrap(view.right or "", col, sc)
        local lh = (ui.text_height and ui.text_height(sc) or 8 * sc) + 4
        return l, r, lh
    end
    local lines_l, lines_r, lh = layout(scale)
    if scale > 1 and math.max(#lines_l, #lines_r) * lh > H * 0.5 then scale = 1; lines_l, lines_r, lh = layout(scale) end
    local top = H * 0.08
    local left_x = (e.W - (2 * col + gap)) / 2
    local right_x = left_x + col + gap
    local function put(s, px, py, sc, r, g, b)
        hud.draw_text(s, px + sc, py + sc, sc, 0, 0, 0, 0.75)   -- the shadow
        hud.draw_text(s, px, py, sc, r, g, b, 1)
    end
    local rows = math.max(#lines_l, #lines_r, 1)
    if #lines_l == 0 then put("(empty)", left_x, top, scale, 0.7, 0.7, 0.7) end
    for i, l in ipairs(lines_l) do put(l, left_x, top + (i - 1) * lh, scale, 1, 1, 1) end
    for i, l in ipairs(lines_r) do put(l, right_x, top + (i - 1) * lh, scale, 1, 1, 1) end
    if view.page + 1 <= view.count and #lines_r == 0 then put("(empty)", right_x, top, scale, 0.7, 0.7, 0.7) end
    local h = rows * lh
    if ui.draw_rounded_rect then ui.draw_rounded_rect(left_x + col + gap / 2 - 1, top - 2, 2, h + 4, 0, 1, 1, 1, 0.55) end   -- the spine
    local last = math.min(view.page + 1, view.count)
    local footer = (last > view.page) and ("Pages " .. view.page .. "-" .. last .. " / " .. view.count) or ("Page " .. view.page .. " / " .. view.count)
    local fw = ui.text_width and ui.text_width(footer, 1) or 80
    put(footer, (e.W - fw) / 2, top + h + 8, 1, 0.85, 0.8, 0.65)
end)
