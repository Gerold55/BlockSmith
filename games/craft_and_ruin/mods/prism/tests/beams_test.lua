-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 beams_test.lua   (the pure tracer, with a fake world)
dofile("../beams.lua")
local B = prism.beams
local W = {}
local function k(x, y, z) return x .. "," .. y .. "," .. z end
local io = { get = function(x, y, z) return W[k(x, y, z)] or "air" end, set = function(x, y, z, n) W[k(x, y, z)] = (n ~= "air") and n or nil end }
local function count(p) local n = 0 for _, v in pairs(W) do if v:sub(1, #p) == p then n = n + 1 end end return n end
-- straight run into a wall: 5 open cells
W[k(6, 0, 0)] = "stone"
local hits = B.trace(io, 0, 0, 0, 1, 0, "place")
assert(count("prism:ray_") == 5, "straight run " .. count("prism:ray_"))
B.trace(io, 0, 0, 0, 1, 0, "erase"); assert(count("prism:ray_") == 0, "erase clears")
-- mirror "/" turns east into north (-z); seal at the end
W = {}; W[k(4, 0, 0)] = "prism:mirror_a"; W[k(4, 0, -5)] = "prism:seal_off"
hits = B.trace(io, 0, 0, 0, 1, 0, "place")
assert(next(hits) == k(4, 0, -5), "seal hit")
assert(W[k(4, 0, -3)] == "prism:ray_z" and W[k(2, 0, 0)] == "prism:ray_x", "legs have the right axis")
-- "\" turns east into south
W = {}; W[k(4, 0, 0)] = "prism:mirror_b"; W[k(4, 0, 5)] = "prism:seal_off"
assert(next((B.trace(io, 0, 0, 0, 1, 0, "place"))) == k(4, 0, 5), "backslash mirror")
-- splitter: straight on plus both sides
W = {}; W[k(3, 0, 0)] = "prism:splitter"; W[k(8, 0, 0)] = "stone"; W[k(3, 0, 4)] = "prism:seal_off"; W[k(3, 0, -4)] = "prism:seal_off"
hits = B.trace(io, 0, 0, 0, 1, 0, "place"); local n = 0; for _ in pairs(hits) do n = n + 1 end
assert(n == 2, "splitter feeds both side seals"); assert(W[k(6, 0, 0)] == "prism:ray_x", "and goes straight on")
-- crossing rays make ray_xz, and erasing one leaves the other
W = {}; W[k(5, 0, 5)] = "stone"; W[k(3, 0, -3)] = "stone"
B.trace(io, 0, 0, 0, 1, 0, "place"); B.trace(io, 3, 0, 3, 0, -1, "place")
assert(W[k(3, 0, 0)] == "prism:ray_xz", "crossing"); B.trace(io, 3, 0, 3, 0, -1, "erase")
assert(W[k(3, 0, 0)] == "prism:ray_x", "one ray survives the other's erase")
-- two facing mirrors do not loop forever
W = {}; W[k(2, 0, 0)] = "prism:mirror_a"; W[k(2, 0, -2)] = "prism:mirror_b"; W[k(0, 0, -2)] = "prism:mirror_a"; W[k(0, 0, 0)] = "prism:mirror_b"
B.trace(io, 1, 0, 0, 1, 0, "place")
-- mirror steps: k turns direction i into (k - i) mod 8; eight right-clicks come back round
assert(B.mirror_name(6) == "prism:mirror_a" and B.mirror_name(2) == "prism:mirror_b" and B.mirror_name(9) == "prism:mirror_1", "mirror names")
-- a 45 degree mirror (k = 7: east becomes north-east) sends a diagonal ray; the cells hold the "/" ray (mask 8)
W = {}; W[k(2, 0, 0)] = "prism:mirror_7"; W[k(5, 0, -3)] = "stone"
B.trace(io, 0, 0, 0, 1, 0, "place")
assert(W[k(3, 0, -1)] == "prism:ray_m8" and W[k(4, 0, -2)] == "prism:ray_m8", "diagonal ray cells")
B.trace(io, 0, 0, 0, 1, 0, "erase"); assert(count("prism:ray_") == 0, "diagonal erase")
-- a diagonal ray crossing a straight one keeps both
W = {}; W[k(3, 0, 0)] = "prism:ray_x"; B.trace(io, 0, 0, 3, 1, -1, "place")
assert(W[k(3, 0, 0)] == "prism:ray_m9", "crossing of straight and diagonal: " .. tostring(W[k(3, 0, 0)]))
-- pedestals: a ray that reaches one reports it; links join two pedestals in line, and in an L
W = {}; W[k(5, 0, 0)] = "prism:lens_socket"
local h, p = B.trace(io, 0, 0, 0, 1, 0, "place"); assert(p[k(5, 0, 0)], "pedestal reached")
W = {}; W[k(0, 0, 0)] = "prism:lens_socket"; W[k(4, 0, 0)] = "prism:lens_socket"; B.link(io, { 0, 0, 0 }, { 4, 0, 0 }, "place")
assert(count("prism:ray_") == 3 and W[k(2, 0, 0)] == "prism:ray_x", "straight link")
B.link(io, { 0, 0, 0 }, { 4, 0, 0 }, "erase"); assert(count("prism:ray_") == 0, "link erased")
W = {}; W[k(0, 0, 0)] = "prism:lens_socket"; W[k(3, 0, 2)] = "prism:lens_socket"; B.link(io, { 0, 0, 0 }, { 3, 0, 2 }, "place")
assert(W[k(3, 0, 0)] == "prism:ray_xz" and W[k(3, 0, 1)] == "prism:ray_z" and W[k(1, 0, 0)] == "prism:ray_x", "L link with a corner")
B.link(io, { 0, 0, 0 }, { 3, 0, 2 }, "erase"); assert(count("prism:ray_") == 0, "L link erased")
print("beams_test OK")
