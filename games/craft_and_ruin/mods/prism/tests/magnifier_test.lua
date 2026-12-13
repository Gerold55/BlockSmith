-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 magnifier_test.lua
dofile("../magnifier.lua")
local M = prism.magnifier
local W = {}
local function get(x, y, z) return W[x .. "," .. y .. "," .. z] or "air" end
local function set(x, y, z, n) W[x .. "," .. y .. "," .. z] = (n ~= "air") and n or nil end
for y = 0, 40 do set(0, y, 0, "stone") end
set(0, 10, 0, "prism:tile")
local made = M.open(get, set, 0, 41, 0)
assert(made == 30 and get(0, 11, 0) == "prism:shaft" and get(0, 40, 0) == "prism:shaft" and get(0, 10, 0) == "prism:tile", "shaft stops above the well's parts: " .. tostring(made))
assert(M.close(get, set, 0, 41, 0) == 30 and get(0, 20, 0) == "air" and get(0, 9, 0) == "stone", "close leaves air above the well, not below it")
set(0, 45, 0, "stone"); assert(M.open(get, set, 0, 41, 0) == nil, "no sky, no shaft")
print("magnifier_test OK")
