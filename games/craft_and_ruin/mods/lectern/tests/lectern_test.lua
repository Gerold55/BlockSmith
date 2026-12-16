-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder: lua5.4 lectern_test.lua. Plays the server's side and a joined player's side in one Lua state.
local world, meta, data, texts, ids, names, registered = {}, {}, {}, {}, {}, {}, {}
local function key(x, y, z) return x .. "," .. y .. "," .. z end
local drops, sent_server, sent_to, crafts = {}, {}, {}, {}
local authority, players = true, { bob = { x = 0.5, y = 5, z = 0.5 }, far = { x = 90, y = 5, z = 90 } }
engine = {
  get_block_id = function(n) return ids[n] or 0 end,
  register_block = function(n, r, g, b, tex, ov, props) registered[n] = props; if not ids[n] then ids[n] = #names + 1; names[#names + 1] = n end end,
  get_block_name = function(x, y, z) return world[key(x, y, z)] or "air" end,
  get_metadata = function(x, y, z) return meta[key(x, y, z)] or 0 end,
  set_block_meta = function(x, y, z, n, m) world[key(x, y, z)] = n; meta[key(x, y, z)] = m; data[key(x, y, z)] = nil; texts[key(x, y, z)] = nil end,
  set_block = function(x, y, z, n) world[key(x, y, z)] = n end,
  get_block_data = function(x, y, z) return data[key(x, y, z)] end,
  set_block_data = function(x, y, z, d) data[key(x, y, z)] = d; return true end,
  get_block_text = function(x, y, z) return texts[key(x, y, z)] end,
  set_block_text = function(x, y, z, t) texts[key(x, y, z)] = t; return true end,
  drop_item = function(item, n, x, y, z) drops[#drops + 1] = { item, n } end,
  is_authority = function() return authority end,
  is_server = function() return false end,
  get_player_name = function() return "host" end,
  get_player_info = function(n) return players[n] end,
  send_to_server = function(ch, d) sent_server[#sent_server + 1] = { ch, d } end,
  send_to_player = function(who, ch, d) sent_to[#sent_to + 1] = { who, ch, d } end,
}
local models, rot = {}, {}
local tips, lifts = {}, {}
local bone = { set_rotation = function(_, x, y, z) rot[#rot + 1] = z end, set_position = function(_, x, y, z) lifts[#lifts + 1] = y end }
local tipbone = { set_rotation = function(_, x, y, z) tips[#tips + 1] = z end }
engine.load_model = function() return { is_loaded = function() return true end, get_bone = function(_, n) return n == "tip" and tipbone or bone end } end
engine.add_model = function(m, x, y, z, yaw) models[#models + 1] = { x, y, z, yaw }; return #models end
engine.remove_model = function(id) models[id].removed = true end
local played = {}
sound = { play = function(n, o) played[#played + 1] = { n, o } end, exists = function() return true end }
local handlers = {}
events = { on = function(name, fn) handlers[name] = fn end }
survival = { register_craft = function(r) crafts[r.id] = r end }
for _, n in ipairs({ "planks_oak", "planks_birch", "planks_dark_oak", "planks_balsa", "reeds", "leather", "stick", "feather" }) do engine.register_block(n, 1, 1, 1, "x.png", nil, {}) end
dofile("../init.lua")

local fails = 0
local function check(c, msg) if not c then fails = fails + 1; print("FAIL: " .. msg) end end
local function P(x, y, z) return x .. "," .. y .. "," .. z end

check(registered.lectern and registered.lectern_book and registered.lectern_birch and registered.lectern_birch_book, "oak and birch lecterns, with and without a book")
check(registered.lectern_dark_oak and registered.lectern_balsa, "a lectern for every wood")
check(registered.paper and registered.book, "paper and book exist")
check(crafts["lectern:paper"] and crafts["lectern:book"] and crafts["lectern:lectern"] and crafts["lectern:lectern_birch"], "recipes")
check(registered.lectern_birch_book.drops == "lectern_birch", "the lectern with a book drops its empty self")

-- who gets sent what: the test plays the server's sends into a log
world[key(1, 5, 1)] = "lectern"
check(lectern.handle("bob", "lectern:put", P(1, 5, 1)), "put is ours")
check(world[key(1, 5, 1)] == "lectern_book", "the book is on the lectern")
check(#lectern.pages(1, 5, 1) == 1, "one blank page")
check(next(texts) == nil, "no block text is ever set: the text is not shown to everybody")
world[key(4, 5, 4)] = "lectern_birch"
lectern.handle("bob", "lectern:put", P(4, 5, 4))
check(world[key(4, 5, 4)] == "lectern_birch_book", "a birch lectern gets a birch book")
local function last_to(who) for i = #sent_to, 1, -1 do if sent_to[i][1] == who then return sent_to[i] end end end

lectern.handle("bob", "lectern:write", P(1, 5, 1) .. "|1|first page")
check(last_to("bob") == nil, "writing while nobody reads sends nothing")
for i = 1, 4 do lectern.handle("bob", "lectern:add", P(1, 5, 1)) end       -- 5 pages
check(#lectern.pages(1, 5, 1) == 5, "five pages")
for k = 2, 5 do lectern.handle("bob", "lectern:write", P(1, 5, 1) .. "|" .. k .. "|page " .. k) end
-- a click opens the first spread for bob alone
lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|1")
check(lectern.reading("bob").page == 1, "a click opens the book at pages 1 and 2")
check(last_to("bob")[2] == "lectern:page" and last_to("bob")[3] == "1,5,1|1|5|first page|page 2", "bob is sent both pages: " .. tostring(last_to("bob")[3]))
check(lectern.reading("amy") == nil and last_to("amy") == nil, "amy has nothing open and was sent nothing")
-- amy reads her own spread
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
check(lectern.reading("amy").page == 3 and lectern.reading("bob").page == 1, "each player has their own spread")
check(last_to("amy")[3] == "1,5,1|3|5|page 3|page 4", "amy reads pages 3 and 4")
-- the last spread has one page; past it the book closes for that player only
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
check(lectern.reading("amy").page == 5 and last_to("amy")[3] == "1,5,1|5|5|page 5|", "the last spread has a single page")
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
check(lectern.reading("amy") == nil and last_to("amy")[3]:match("|0|0||$"), "past the last page closes amy's book")
check(lectern.reading("bob").page == 1, "bob is still reading")
lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|-1")
check(lectern.reading("bob") == nil, "sneak-click on the first spread closes it")
-- writing tells the readers of that book, and only them
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|1")
local before = #sent_to
lectern.handle("bob", "lectern:write", P(1, 5, 1) .. "|2|Changed")
local told = {}
for i = before + 1, #sent_to do told[sent_to[i][1]] = (told[sent_to[i][1]] or 0) + 1 end
check(told.bob == 1 and told.amy == 1, "both readers are told the page changed")
-- deleting: readers are kept in range
lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|1"); lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|1")   -- bob on 5
lectern.handle("amy", "lectern:del", P(1, 5, 1) .. "|5")
check(#lectern.pages(1, 5, 1) == 4 and lectern.reading("bob").page == 3, "deleting the last page moves a reader back to the spread before")
lectern.handle("amy", "lectern:del", P(1, 5, 1) .. "|9")
check(#lectern.pages(1, 5, 1) == 4, "deleting a page that is not there does nothing")
-- cleaning
lectern.handle("bob", "lectern:write", P(1, 5, 1) .. "|1|" .. string.rep("x", 600) .. "\n\1ctl | bar")
check(#lectern.pages(1, 5, 1)[1] == 250, "a page is cut to 250 characters: " .. #lectern.pages(1, 5, 1)[1])
lectern.handle("bob", "lectern:write", P(1, 5, 1) .. "|1|a\n\n\1b  |  c")
check(lectern.pages(1, 5, 1)[1] == "a b / c", "control characters and runs of spaces are cleaned")
-- reach and wrong block
world[key(50, 5, 50)] = "lectern"
lectern.handle("far", "lectern:put", P(50, 5, 50))
check(world[key(50, 5, 50)] == "lectern", "a player far away cannot use it")
lectern.handle("bob", "lectern:write", P(3, 5, 3) .. "|1|x")
check(world[key(3, 5, 3)] == nil, "nothing happens on air")
check(lectern.handle("bob", "nonsense", P(1, 5, 1)) == false, "foreign channels are not ours")
for i = 1, 60 do lectern.handle("bob", "lectern:add", P(1, 5, 1)) end
check(#lectern.pages(1, 5, 1) == 50, "50 pages at most")
-- the page that turns (the player's own game): two leaves, bending and lifting, one after the other
world[key(9, 5, 9)] = "lectern_book"; meta[key(9, 5, 9)] = 2
lectern._receive("lectern:page", "9,5,9|1|5|a|b")
check(not lectern.flipping(), "opening the book turns no page")
lectern._receive("lectern:page", "9,5,9|3|5|c|d")
check(played[#played] and played[#played][1] == "lectern_page" and played[#played][2].pos[1] == 9.5, "turning a page plays the swish at the lectern")
check(lectern.flipping() and #models == 2 and models[1][4] == 0, "turning forward starts two leaves, facing the reader (south front: yaw 0)")
check(models[2][3] > models[1][3] - 1 and models[2][2] > models[1][2], "the second leaf lies a hair above the first")
handlers.update({ dt = 0.2 })
local n1 = #rot
check(rot[n1 - 1] > rot[n1] and rot[n1] > 0, "the first leaf is further over than the second (they follow each other): " .. rot[n1 - 1] .. " / " .. rot[n1])
check(tips[#tips] < 0 and lifts[#lifts] > 0, "the leaf bends (outer half trails) and lifts while in the air")
handlers.update({ dt = 0.2 })
handlers.update({ dt = 1 })
check(not lectern.flipping() and models[1].removed and models[2].removed, "both leaves are removed when they have landed")
lectern._receive("lectern:page", "9,5,9|1|5|a|b")
handlers.update({ dt = 0.05 })
check(lectern.flipping() and rot[#rot - 1] > 120, "turning back starts from the left page")
check(tips[#tips] > -1, "and the leaf trails the other way")
handlers.update({ dt = 2 })
lectern._receive("lectern:page", "9,5,9|0|0||")
-- the player's own game
lectern._receive("lectern:page", "1,5,1|3|7|left text|right text")
local v = lectern.view()
check(v and v.page == 3 and v.count == 7 and v.left == "left text" and v.right == "right text", "the game keeps the spread it was sent")
_G.on_server_message("lectern:page", "1,5,1|0|0||")
check(lectern.view() == nil, "page 0 closes the view")
authority = false
handlers.right_click_block({ x = 50, y = 5, z = 50, block = "lectern", item = "book" })
check(sent_server[#sent_server][1] == "lectern:put" and sent_server[#sent_server][2] == "50,5,50", "a joined player asks the server")
check(played[#played][1] == "lectern_put", "setting the book down makes a sound")
handlers.right_click_block({ x = 1, y = 5, z = 1, block = "lectern_book", item = "", sneaking = true })
check(sent_server[#sent_server][1] == "lectern:turn" and sent_server[#sent_server][2] == "1,5,1|-1", "sneak-click asks for the pages before")
authority = true
-- the host's own game is reached without the network
world[key(5, 5, 1)] = "lectern"
lectern.handle("host", "lectern:put", P(5, 5, 1))
lectern.handle("host", "lectern:write", P(5, 5, 1) .. "|1|host page")
lectern.handle("host", "lectern:turn", P(5, 5, 1) .. "|1")
check(lectern.view() and lectern.view().left == "host page" and lectern.view().right == "", "the host's own game gets its pages directly")
check(last_to("host") == nil, "and nothing is sent over the network for it")
-- leaving forgets the page
lectern.handle("amy", "lectern:turn", P(1, 5, 1) .. "|1")
_G.on_player_leave("amy")
check(lectern.reading("amy") == nil, "a player who leaves is forgotten")
-- breaking
lectern.handle("bob", "lectern:turn", P(1, 5, 1) .. "|1")
local n = #drops
_G.on_block_broken(1, 5, 1, "lectern_book", 0, "bob")
check(#drops == n + 1 and drops[#drops][1] == "book", "breaking gives the book back")
check(lectern.reading("bob") == nil, "and closes it for the reader")
world[key(2, 5, 2)] = "lectern"
_G.on_mod_message("bob", "lectern:put", P(2, 5, 2))
check(world[key(2, 5, 2)] == "lectern_book", "the message hook handles lectern: messages")

if fails == 0 then print("lectern: all checks passed") else print("lectern: " .. fails .. " check(s) FAILED"); os.exit(1) end
