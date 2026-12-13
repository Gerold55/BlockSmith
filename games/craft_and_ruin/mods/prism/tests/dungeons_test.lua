-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 dungeons_test.lua   (the JSON dungeon format: validation, building, palettes, the example file)
dofile("../dungeons.lua")
local D = PRISM.dungeons
local function at(B, x, y, z) return B[x .. "," .. y .. "," .. z] end

-- validation names the step that is wrong
assert(D.validate({ id = "x", ops = {} }), "id needs a colon")
assert(D.validate({ id = "t:a", ops = {} }), "ops needed")
local e = D.validate({ id = "t:a", ops = { { op = "fill", from = { 0, 0, 0 }, to = { 99, 0, 0 }, block = "a" } } })
assert(e and e:find("ops%[1%]") and e:find("outside"), e)
assert(D.validate({ id = "t:a", ops = { { op = "bogus" } } }):find("one of"))
assert(D.validate({ id = "t:a", chance = 2, ops = { { op = "set", at = { 0, 0, 0 }, block = "a" } } }))
assert(D.validate({ id = "t:a", ops = { { op = "set", at = { 0, 0, 0 }, block = "a" } } }) == nil)

-- fill / room / set / stair / mark, relative to the ground
local def = assert(D.register({ id = "t:box", size = { 16, 16 }, anchor = { 8, 2 }, palette = { w = { "m:a", "m:b" } }, ops = {
    { op = "room", from = { 2, -4, 2 }, to = { 6, -2, 6 }, wall = "w", floor = "m:floor" },
    { op = "set", at = { 4, -2, 4 }, block = "m:lamp" },
    { op = "mark", at = { 5, -3, 5 }, block = "m:seed", name = "boss" },
    { op = "stair", from = { 8, 0, 2 }, dir = "+v", steps = 4, width = 2, block = "m:step" },
    { op = "fill", from = { 10, 0, 0 }, to = { 14, 0, 0 }, step = { 2, 1, 1 }, block = "m:dot" },
} }))
local B, marks = D.build("t:box", 160, 320, 70)
assert(at(B, 163, 67, 323) == "air" and at(B, 164, 68, 324) == "m:lamp", "room interior + set")
assert(at(B, 163, 65, 323) == "m:floor", "floor under the interior")
local w = at(B, 161, 67, 323); assert(w == "m:a" or w == "m:b", "wall mix " .. tostring(w))
assert(at(B, 165, 67, 325) == "m:seed" and marks[1][1] == "boss" and marks[1][2] == 165 and marks[1][3] == 67, "mark")
assert(at(B, 168, 70, 322) == "m:step" and at(B, 169, 69, 323) == "m:step" and at(B, 168, 71, 322) == "air", "stair steps down, headroom")
assert(at(B, 170, 70, 320) == "m:dot" and at(B, 172, 70, 320) == "m:dot" and at(B, 171, 70, 320) == nil, "fill step")

-- a column function drives shaft + surface
local B2 = D.build(D.register({ id = "t:s", ops = {
    { op = "shaft", from = { 4, 4 }, to = { 5, 5 }, y = -3, above = 2 },
    { op = "surface", at = { 7, 7 }, height = { 2, 2 }, block = "m:rock" } } }), 0, 0, 50, { column = function() return { y = 56 } end })
assert(at(B2, 4, -3 + 50, 4) == "air" and at(B2, 5, 58, 5) == "air" and at(B2, 5, 59, 5) == nil, "shaft reaches the surface (56) + 2")
assert(at(B2, 7, 57, 7) == "m:rock" and at(B2, 7, 58, 7) == "m:rock" and at(B2, 7, 59, 7) == nil, "surface blocks sit on the ground")

-- a Lua build function is allowed too
D.register({ id = "t:fn", build = function(ox, oz, G) return { [ox .. "," .. G .. "," .. oz] = "m:x" } end })
assert(at(D.build("t:fn", 1, 2, 3), 1, 3, 2) == "m:x")

-- a runaway fill is stopped
D.MAX_BLOCKS = 100
D.register({ id = "t:big", ops = { { op = "fill", from = { 0, -50, 0 }, to = { 40, 50, 40 }, block = "m:x" } } })
assert(not pcall(D.build, "t:big", 0, 0, 0), "block limit")
D.MAX_BLOCKS = 600000

-- the shipped example file, read with the engine's own JSON library
json = dofile("../../../../../lualib/json.lua")
local f = io.open("../dungeons/moss_crypt.json"); local text = f:read("a"); f:close()
local def2, why = D.load_text(text, "moss_crypt.json"); assert(def2, why)
local M = D.build("prism:moss_crypt", 0, 0, 70, { column = function() return { y = 71 } end })
local n = 0; for _ in pairs(M) do n = n + 1 end
assert(n > 2000, n)
assert(at(M, 20, 60, 21) == "prism:travertine", "travertine under the shaft")
for y = 66, 74 do assert(at(M, 20, y, 21) == "air", "sun shaft open at " .. y) end
assert(at(M, 20, 60, 13) == "prism:limestone" and at(M, 20, 61, 14) == "air", "stair reaches the hall")
assert(at(M, 20, 62, 31) == "air" and at(M, 20, 63, 29) == "air", "the alcove door is open")
-- a bad file is refused with the reason, not a crash
local bad = D.load_text('{"id":"t:bad","ops":[{"op":"fill","from":[0,0,0],"to":[1,1,1]}]}', "bad.json"); assert(bad == nil)
assert(D.load_text("{not json", "broken.json") == nil)
print("dungeons_test OK")
