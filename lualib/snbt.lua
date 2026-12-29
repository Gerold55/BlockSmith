-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- snbt.lua - "stringified" tags: {name:"Bob",Items:[{Slot:0b,Count:2}]}, the text form used by /data style commands.
--   snbt.decode("{a:1}") -> table            snbt.encode(value [, types]) -> text
--        types = { Health = "f", Count = "b" }: the number suffix written for those keys
--   snbt.matches(pattern, value) -> bool     every part of the pattern is in the value (lists: each element somewhere)
--   snbt.path("a.b[0].c") -> parts           snbt.get(value, parts), snbt.remove(value, parts)
--   snbt.words(line) -> { ... }              split at spaces, but never inside {..}, [..] or quotes
--   snbt.split(text) -> { ... }              split at commas, the same way
local snbt = {}
local LIST = { __snbt_list = true }          -- marks a list, so that an empty one is not an empty compound
function snbt.list(t) return setmetatable(t or {}, LIST) end
function snbt.is_list(t) return type(t) == "table" and (getmetatable(t) == LIST or t[1] ~= nil) end

local function cut(text, separator)          -- pieces of `text`, not cutting inside brackets or quotes
    local out, depth, quote, from, i = {}, 0, nil, 1, 1
    while i <= #text do
        local c = text:sub(i, i)
        if quote then
            if c == "\\" then i = i + 1 elseif c == quote then quote = nil end
        elseif c == '"' or c == "'" then quote = c
        elseif c == "{" or c == "[" then depth = depth + 1
        elseif c == "}" or c == "]" then depth = depth - 1
        elseif depth <= 0 and c:find(separator) then
            out[#out + 1] = text:sub(from, i - 1)
            from = i + 1
        end
        i = i + 1
    end
    out[#out + 1] = text:sub(from)
    return out
end
function snbt.words(line)
    local out = {}
    for _, w in ipairs(cut(tostring(line), "%s")) do if w ~= "" then out[#out + 1] = w end end
    return out
end
function snbt.split(text)
    local out = {}
    for _, w in ipairs(cut(tostring(text), ",")) do
        w = w:match("^%s*(.-)%s*$")
        if w ~= "" then out[#out + 1] = w end
    end
    return out
end

local function parse(text)
    local at, value = 1, nil
    local function skip() at = text:find("%S", at) or #text + 1 end
    local function peek() skip() return text:sub(at, at) end
    local function take(c)
        if peek() ~= c then error("expected '" .. c .. "' at " .. at, 0) end
        at = at + 1
    end
    local function quoted()
        local q, out = text:sub(at, at), {}
        at = at + 1
        while at <= #text do
            local c = text:sub(at, at)
            if c == "\\" then at = at + 1; out[#out + 1] = text:sub(at, at)
            elseif c == q then at = at + 1 return table.concat(out)
            else out[#out + 1] = c end
            at = at + 1
        end
        error("unfinished text", 0)
    end
    local function bare()
        local s, e = text:find("^[%w_%.%+%-:]+", at)
        if not s then error("unexpected '" .. text:sub(at, at) .. "' at " .. at, 0) end
        at = e + 1
        return text:sub(s, e)
    end
    function value(depth)
        if depth > 32 then error("nested too deep", 0) end
        local c = peek()
        if c == "{" then
            at = at + 1
            local out = {}
            while peek() ~= "}" do
                local k
                if peek() == '"' or peek() == "'" then k = quoted()
                else
                    local s, e = text:find("^[%w_%.%+%-]+", at)
                    if not s then error("a name expected at " .. at, 0) end
                    k, at = text:sub(s, e), e + 1
                end
                take(":")
                out[k] = value(depth + 1)
                if peek() ~= "," then break end
                at = at + 1
            end
            take("}")
            return out
        elseif c == "[" then
            at = at + 1
            if text:find("^%s*[BIL]%s*;", at) then at = text:find(";", at, true) + 1 end
            local out = snbt.list()
            while peek() ~= "]" do
                out[#out + 1] = value(depth + 1)
                if peek() ~= "," then break end
                at = at + 1
            end
            take("]")
            return out
        elseif c == '"' or c == "'" then return quoted()
        end
        local w = bare()
        if w == "true" then return 1 elseif w == "false" then return 0 end
        local n = w:match("^([%+%-]?%d*%.?%d+)[bBsSlLfFdD]?$") or w:match("^([%+%-]?%d+%.)[fFdD]?$")
        return n and tonumber(n) or w
    end
    local out = value(0)
    skip()
    if at <= #text then error("something after the end at " .. at, 0) end
    return out
end
-- -> the value, or nil and what is wrong
function snbt.decode(text)
    local ok, v = pcall(parse, tostring(text))
    if ok then return v end
    return nil, v
end

local function number(n, suffix)
    if suffix == "b" or suffix == "s" then return string.format("%d%s", math.floor(n), suffix) end
    if suffix == "f" or suffix == "d" then
        local s = string.format("%.4f", n):gsub("0+$", ""):gsub("%.$", ".0")
        return s .. suffix
    end
    if n == math.floor(n) then return string.format("%d", math.floor(n)) end
    return (string.format("%.4f", n):gsub("0+$", "")) .. "d"
end
function snbt.encode(value, types, key, depth)
    depth = depth or 0
    if type(value) == "number" then return number(value, types and types[key]) end
    if type(value) == "boolean" then return value and "1b" or "0b" end
    if type(value) ~= "table" then return '"' .. tostring(value):gsub('[\\"]', "\\%0") .. '"' end
    if depth > 32 then return "{}" end
    local out = {}
    if snbt.is_list(value) then
        for i, v in ipairs(value) do out[i] = snbt.encode(v, types, key, depth + 1) end
        return "[" .. table.concat(out, ", ") .. "]"
    end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, k in ipairs(keys) do
        local name = tostring(k)
        if not name:find("^[%w_%.%+%-]+$") then name = '"' .. name .. '"' end
        out[i] = name .. ": " .. snbt.encode(value[k], types, tostring(k), depth + 1)
    end
    return "{" .. table.concat(out, ", ") .. "}"
end

function snbt.matches(pattern, value)
    if type(pattern) ~= "table" then
        if type(value) == "boolean" then value = value and 1 or 0 end
        if type(pattern) == "number" and type(value) == "number" then return math.abs(pattern - value) < 1e-4 end
        return pattern == value
    end
    if type(value) ~= "table" then return false end
    if snbt.is_list(pattern) then
        if #pattern == 0 then return next(value) == nil end
        for _, p in ipairs(pattern) do
            local found = false
            for _, v in ipairs(value) do if snbt.matches(p, v) then found = true break end end
            if not found then return false end
        end
        return true
    end
    for k, p in pairs(pattern) do
        if value[k] == nil or not snbt.matches(p, value[k]) then return false end
    end
    return true
end

-- "Items[0].tag.name", "Items[{Slot:1}]", '"odd name".x' -> { {key=} | {index=} | {filter=} , ... }
function snbt.path(text)
    local parts, i = {}, 1
    text = tostring(text)
    while i <= #text do
        local c = text:sub(i, i)
        if c == "." then i = i + 1
        elseif c == "[" then
            local depth, j, quote = 0, i, nil
            while j <= #text do
                local d = text:sub(j, j)
                if quote then if d == quote then quote = nil end
                elseif d == '"' or d == "'" then quote = d
                elseif d == "[" then depth = depth + 1
                elseif d == "]" then depth = depth - 1; if depth == 0 then break end end
                j = j + 1
            end
            if j > #text then return nil end
            local inside = text:sub(i + 1, j - 1)
            if tonumber(inside) then parts[#parts + 1] = { index = math.floor(tonumber(inside)) }
            elseif inside == "" then parts[#parts + 1] = { filter = {} }
            else
                local f = snbt.decode(inside)
                if type(f) ~= "table" then return nil end
                parts[#parts + 1] = { filter = f }
            end
            i = j + 1
        elseif c == '"' then
            local j = text:find('"', i + 1, true)
            if not j then return nil end
            parts[#parts + 1] = { key = text:sub(i + 1, j - 1) }
            i = j + 1
        else
            local s, e = text:find("^[^%.%[]+", i)
            parts[#parts + 1] = { key = text:sub(s, e) }
            i = e + 1
        end
    end
    return #parts > 0 and parts or nil
end

local function step(value, part, fn)            -- every child of `value` that `part` names
    if type(value) ~= "table" then return end
    if part.key then
        if value[part.key] ~= nil then fn(value, part.key) end
    elseif part.index then
        local i = part.index < 0 and #value + part.index + 1 or part.index + 1
        if value[i] ~= nil then fn(value, i) end
    else
        for i = #value, 1, -1 do
            if snbt.matches(part.filter, value[i]) or next(part.filter) == nil then fn(value, i) end
        end
    end
end
function snbt.get(value, parts)
    local now = { value }
    for _, part in ipairs(parts) do
        local nxt = {}
        for _, v in ipairs(now) do step(v, part, function(t, k) table.insert(nxt, part.filter and 1 or #nxt + 1, t[k]) end) end
        now = nxt
    end
    return now[1], #now
end
function snbt.remove(value, parts)
    local now = { value }
    for i = 1, #parts - 1 do
        local nxt = {}
        for _, v in ipairs(now) do step(v, parts[i], function(t, k) nxt[#nxt + 1] = t[k] end) end
        now = nxt
    end
    local n = 0
    for _, v in ipairs(now) do
        step(v, parts[#parts], function(t, k)
            if type(k) == "number" then table.remove(t, k) else t[k] = nil end
            n = n + 1
        end)
    end
    return n
end

return snbt
