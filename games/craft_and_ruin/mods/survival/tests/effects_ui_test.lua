-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder with lupa / lua5.4: checks the rows the effect icons and the inventory panel are drawn from (order, levels, time),
-- and that drawing never errors, with few and many effects, wide and narrow windows.
package.path = "../../../../../lualib/?.lua;" .. package.path
local drawn = { rect = 0, text = {}, tips = 0 }
engine = { get_player_name = function() return "Me" end }
ui = { draw_rect = function() drawn.rect = drawn.rect + 1 end, draw_text = function(t) drawn.text[#drawn.text + 1] = t end,
       draw_image = function() end, text_width = function(t, s) return #t * 6 * s end, text_height = function(s) return 8 * s end }
hotbar = {}
survival = { draw_tooltip = function() drawn.tips = drawn.tips + 1 end }
events = require("events")
effects = require("effects")
effects.register("t:good", { title = "Good Thing", color = { 0.2, 0.8, 0.2 } })
effects.register("t:bad", { title = "Bad Thing", color = { 0.8, 0.2, 0.2 }, harmful = true })
effects.register("t:alpha", { title = "Alpha", color = { 0.2, 0.2, 0.8 } })
dofile("../effects_ui.lua")
local U = survival.effects_ui
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

eq(effects.show_hud, false, "the plain text list is switched off")
eq(#U.rows(), 0)
effects.apply("Me", "t:bad", { duration = 30 })
effects.apply("Me", "t:good", { duration = 95, level = 2 })
effects.apply("Me", "t:alpha", { duration = 5 })
local rows = U.rows()
eq(#rows, 3)
eq(rows[1].title, "Alpha", "good ones first, by name"); eq(rows[2].title, "Good Thing"); eq(rows[3].title, "Bad Thing", "harmful last")
eq(rows[2].level, 2); eq(rows[3].harmful, true)

-- a wide window: boxes with names and times
U.draw_panel(400, 100, 534, 498, 3, 10, 10, 1280, 720)
local joined = table.concat(drawn.text, "|")
assert(joined:find("Good Thing II", 1, true), joined); assert(joined:find("1:35", 1, true), joined); assert(joined:find("0:05", 1, true), joined)
-- a narrow one (no room on the left): icons only, a tooltip when pointed at
drawn.text = {}
U.draw_panel(60, 100, 534, 498, 3, 20, 120, 1280, 720)
assert(not table.concat(drawn.text, "|"):find("Good Thing II", 1, true), "icons only")
-- corner icons
drawn.text = {}
U.draw_icons(1280, 720)
assert(table.concat(drawn.text, "|"):find("1:35", 1, true))
-- many effects still draw
for i = 1, 12 do effects.register("t:m" .. i, { title = "Many " .. i }); effects.apply("Me", "t:m" .. i, { duration = 20 + i }) end
U.draw_panel(400, 100, 534, 498, 3, 0, 0, 1280, 720); U.draw_icons(1280, 720)
U.enabled = false; local n = drawn.rect; U.draw_icons(1280, 720); eq(drawn.rect, n, "off draws nothing")
print("effects_ui_test: all passed")
