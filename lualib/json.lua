-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- json.lua - reads and writes JSON (data only: it never runs anything).
--   local json = require("json")
--   local t, err = json.decode(text)     -- a table / string / number / boolean, or nil + why
--   local s = json.encode(value [, true]) -- text (true: indented); tables with 1..n keys become lists
--   json.null                             -- what a JSON null reads as (nil can't sit in a table)
-- Limits: 64 levels deep. Numbers are Lua numbers (whole numbers stay integers).

local json = { null = setmetatable({}, { __tostring = function() return "null" end }) }

local MAX_DEPTH = 64
local ESC = { ['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' }

local function utf8_of(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F))
    elseif cp < 0x10000 then return string.char(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F))
    else return string.char(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F)) end
end

local function fail(s, i, why)
    local line, col = 1, 1
    for k = 1, math.min(i, #s) do if s:sub(k, k) == "\n" then line, col = line + 1, 1 else col = col + 1 end end
    error({ json = true, msg = ("%s (line %d, column %d)"):format(why, line, col) }, 0)
end

local value

local function skip(s, i)
    return s:find("[^ \t\r\n]", i) or (#s + 1)
end

local function string_at(s, i)
    local out, start = {}, i + 1
    i = i + 1
    while true do
        local j = s:find('["\\%c]', i)
        if not j then fail(s, i, "unterminated string") end
        local c = s:sub(j, j)
        if c == '"' then out[#out + 1] = s:sub(start, j - 1); return table.concat(out), j + 1 end
        if c == "\\" then
            out[#out + 1] = s:sub(start, j - 1)
            local e = s:sub(j + 1, j + 1)
            if e == "u" then
                local hex = s:match("^%x%x%x%x", j + 2)
                if not hex then fail(s, j, "bad \\u escape") end
                local cp = tonumber(hex, 16)
                local used = 6
                if cp >= 0xD800 and cp < 0xDC00 then          -- a surrogate pair
                    local lo = s:match("^\\u(%x%x%x%x)", j + 6)
                    if lo and tonumber(lo, 16) >= 0xDC00 then
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (tonumber(lo, 16) - 0xDC00); used = 12
                    end
                end
                out[#out + 1] = utf8_of(cp)
                i = j + used
            elseif ESC[e] then out[#out + 1] = ESC[e]; i = j + 2
            else fail(s, j, "bad escape") end
            start = i
        else
            fail(s, j, "control character in string")
        end
    end
end

function value(s, i, depth)
    if depth > MAX_DEPTH then fail(s, i, "nested too deeply") end
    i = skip(s, i)
    local c = s:sub(i, i)
    if c == "{" then
        local t = {}
        i = skip(s, i + 1)
        if s:sub(i, i) == "}" then return t, i + 1 end
        while true do
            if s:sub(i, i) ~= '"' then fail(s, i, "a key (in quotes) was expected") end
            local k; k, i = string_at(s, i)
            i = skip(s, i)
            if s:sub(i, i) ~= ":" then fail(s, i, "':' was expected") end
            local v; v, i = value(s, i + 1, depth + 1)
            t[k] = v
            i = skip(s, i)
            local d = s:sub(i, i)
            if d == "," then i = skip(s, i + 1)
            elseif d == "}" then return t, i + 1
            else fail(s, i, "',' or '}' was expected") end
        end
    elseif c == "[" then
        local t, n = {}, 0
        i = skip(s, i + 1)
        if s:sub(i, i) == "]" then return t, i + 1 end
        while true do
            local v; v, i = value(s, i, depth + 1)
            n = n + 1; t[n] = v
            i = skip(s, i)
            local d = s:sub(i, i)
            if d == "," then i = i + 1
            elseif d == "]" then return t, i + 1
            else fail(s, i, "',' or ']' was expected") end
        end
    elseif c == '"' then return string_at(s, i)
    elseif s:sub(i, i + 3) == "true" then return true, i + 4
    elseif s:sub(i, i + 4) == "false" then return false, i + 5
    elseif s:sub(i, i + 3) == "null" then return json.null, i + 4
    else
        local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
        if not num or num == "" or num == "-" then fail(s, i, "a value was expected") end
        local n = tonumber(num)
        if not n then fail(s, i, "bad number") end
        if math.type(n) == "float" and n == math.floor(n) and not num:find("[%.eE]") then n = math.tointeger(n) or n end
        return n, i + #num
    end
end

function json.decode(text)
    if type(text) ~= "string" then return nil, "json.decode: text expected" end
    if text:sub(1, 3) == "\239\187\191" then text = text:sub(4) end          -- a byte order mark
    local ok, v, i = pcall(value, text, 1, 0)
    if not ok then
        if type(v) == "table" and v.json then return nil, v.msg end
        return nil, tostring(v)
    end
    i = skip(text, i)
    if i <= #text then return nil, "extra text after the value" end
    return v
end

local function quote(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t", ["\b"] = "\\b", ["\f"] = "\\f" }
        return m[c] or ("\\u%04x"):format(c:byte())
    end) .. '"'
end

local function encode(v, pretty, indent, depth)
    if depth > MAX_DEPTH then error("json.encode: nested too deeply", 0) end
    local t = type(v)
    if v == json.null or v == nil then return "null"
    elseif t == "boolean" then return tostring(v)
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then error("json.encode: a number that has no JSON form", 0) end
        return math.type(v) == "integer" and tostring(v) or (("%.14g"):format(v))
    elseif t == "string" then return quote(v)
    elseif t == "table" then
        local n = #v
        local count = 0
        for _ in pairs(v) do count = count + 1 end
        local nl = pretty and ("\n" .. indent .. "  ") or ""
        local close = pretty and ("\n" .. indent) or ""
        local sep = pretty and ("," .. nl) or ","
        if count == 0 then return "[]" end
        local parts = {}
        if n == count then
            for i = 1, n do parts[i] = encode(v[i], pretty, indent .. "  ", depth + 1) end
            return "[" .. nl .. table.concat(parts, sep) .. close .. "]"
        end
        local keys = {}
        for k in pairs(v) do
            if type(k) ~= "string" then error("json.encode: keys must be text", 0) end
            keys[#keys + 1] = k
        end
        table.sort(keys)
        for i, k in ipairs(keys) do parts[i] = quote(k) .. (pretty and ": " or ":") .. encode(v[k], pretty, indent .. "  ", depth + 1) end
        return "{" .. nl .. table.concat(parts, sep) .. close .. "}"
    end
    error("json.encode: can't write a " .. t, 0)
end

function json.encode(v, pretty)
    local ok, out = pcall(encode, v, pretty and true or false, "", 0)
    if not ok then return nil, out end
    return out
end

return json
