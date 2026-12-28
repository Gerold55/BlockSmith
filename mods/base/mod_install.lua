-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- mod_install.lua - Online content (mods, texture packs and games) and installing packages, on the title screen
-- and on top of the Mods screen.
--
--   Title screen > "Online content"     the list of mods / texture packs / games from a content index (a JSON file on
--                                       GitHub), in three tabs; see docs/guides/mod_packages.md for the format
--   "Install from file..."              the system's Open window (a .bsmod, or an ordinary .zip), then a card that shows what is in it
--   "Convert zip..."                    turns an ordinary .zip into a .bsmod file (saved in the game's packages/ folder), then the card
--   a .bsmod or .zip dropped on the window   the same card
--   A .zip that is not a package yet is converted first (engine.modpkg_convert: finds the mod / texture pack / game inside, tidies
--   the names, leaves out what a package may not hold, fills in a missing mod.conf) and the card says what was changed.
--
-- The engine does the work (source/ModPackage.h): engine.modpkg_inspect(path), modpkg_install(path),
-- modpkg_uninstall(id, kind), modpkg_installed(kind), modpkg_pack(id, kind), modpkg_convert(zip [, opts]).
-- A card never installs anything by itself: "Install" is a click, after the player has seen the name, author,
-- licence, what it depends on and any warnings.
--
-- Globals:  online_content_open([tab])   mod_install_open_file()   mod_convert_zip()   mod_install_open(path)
--           (mod_online_open is the older name of online_content_open)
if not (ui and ui.draw_rect and engine.modpkg_inspect)
   or not (product_has("online_content") or product_has("mods") or product_has("texture_packs")) then
    -- (an engine without ModPackage.h: the buttons say so instead of failing)
    function mod_install_open_file() end
    function mod_convert_zip() end
    function online_content_open() end
    mod_online_open = online_content_open
    return
end

local opened0 = on_mods_opened          -- the Mods screen's own refresh
local screen = false                    -- the Online content screen is open
local card = nil                        -- the install card: { path, info, result }
local note = nil                        -- one line after something happened
local OFFICIAL_INDEX = "https://www.blocksmithvoxel.org/index.json"    -- the project's own content index (an https:// address to an index.json); "" = none yet.
                                        -- A player's own source: the ui setting mod_index_url (engine.set_ui_setting).

local TABS = { { id = "mod", label = "Mods", plural = "mods" }, { id = "texturepack", label = "Texture packs", plural = "texture packs" },
               { id = "game", label = "Games", plural = "games" } }
local KIND_NAME = { mod = "mod", texturepack = "texture pack", game = "game" }
local tab = "mod"

local function rect(x, y, w, h, r, g, b, a) if w > 0 and h > 0 then ui.draw_rect(x, y, w, h, r, g, b, a or 1) end end
local function inside(mx, my, x, y, w, h) return mx >= x and mx < x + w and my >= y and my < y + h end
local function th(s) return ui.text_height and ui.text_height(s) or 8 * s end
local function text(str, x, y, s, r, g, b) ui.draw_text(str, x, y + th(s), s, r or 1, g or 1, b or 1, 1) end
local function width(str, s) return ui.text_width and ui.text_width(str, s) or #str * s * 8 end
local function gui_scale(W, H) return math.max(1, math.min(4, math.floor(math.min(W / 480, H / 360) * 2) / 2)) end

local function wrap(str, w, s)
    local lines = {}
    for para in (tostring(str) .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            local try = line == "" and word or (line .. " " .. word)
            if width(try, s) > w and line ~= "" then lines[#lines + 1] = line; line = word else line = try end
        end
        lines[#lines + 1] = line
    end
    return lines
end
local function human_size(n)
    if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
    if n >= 1024 then return string.format("%.0f KB", n / 1024) end
    return string.format("%d bytes", n)
end

-- ---------------------------------------------------------------------------
-- The install card
-- ---------------------------------------------------------------------------
local function base_name(path) return (tostring(path):gsub("\\", "/"):match("([^/]*)$")) end
local function is_zip(path) return tostring(path):lower():sub(-4) == ".zip" end

-- the card for a package file. An ordinary .zip is converted first (nothing of the zip itself is changed); if it can't be, the card
-- says why. `keep`: save the converted .bsmod in the game's packages/ folder instead of the cache. `kind`: "mod", "texturepack" or
-- "game" when the zip does not say what it is (the card then offers the three).
function mod_install_open(path, keep, kind)
    if is_zip(path) and engine.modpkg_convert then
        local first = nil
        local okf, i0 = pcall(engine.modpkg_inspect, path)          -- a zip that already is a package needs no conversion
        if okf and i0 and i0.ok and not keep and not kind then first = i0 end
        if not first then
            local ok, r = pcall(engine.modpkg_convert, path, { keep = keep and true or false, kind = kind })
            if not ok then note = "Could not convert that zip"; print("[Mods] modpkg_convert: " .. tostring(r)); return end
            local notes = {}
            for _, n in ipairs(r.notes or {}) do notes[#notes + 1] = n end
            if not r.ok then
                card = { path = path, converted = { from = base_name(path), notes = notes, failed = true, keep = keep,
                                                    cant_tell = tostring(r.error):find("can't tell", 1, true) ~= nil },
                         info = { id = "", kind = "", title = "", author = "", version = "", license = "", description = "", depends = "", file_count = 0, bytes = 0,
                                  ok = false, problems = { "can't make a package from this zip: " .. tostring(r.error) }, warnings = {} } }
                return
            end
            local ok2, info = pcall(engine.modpkg_inspect, r.out)
            if not ok2 then note = "Could not read the converted package"; return end
            card = { path = r.out, info = info, converted = { from = base_name(path), notes = notes, saved = keep and r.out or nil, zip = path } }
            return
        end
    end
    local ok, info = pcall(engine.modpkg_inspect, path)
    if not ok then note = "Could not read that file"; return end
    card = { path = path, info = info }
end

local PICK_TITLE = "Choose a mod, texture pack or game (a .bsmod or a .zip)"
function mod_install_open_file()
    if not engine.pick_file then
        note = "This game build has no file window yet - drop a .bsmod or .zip on the window"
        return
    end
    local ok, path, why = pcall(engine.pick_file, PICK_TITLE, "Packages and zips", "bsmod;zip")
    if not ok then note = "File window failed: " .. tostring(path); return end
    if path then mod_install_open(path)
    elseif why and why ~= "" then note = why end
end

-- "Convert zip...": any zip becomes a .bsmod file in the game's packages/ folder (to share, or to keep), then its card opens
function mod_convert_zip()
    if not engine.modpkg_convert then note = "This game build can't convert zips yet"; return end
    if not engine.pick_file then
        note = "This game build has no file window yet - drop a .zip on the window"
        return
    end
    local ok, path, why = pcall(engine.pick_file, "Choose a .zip to turn into a .bsmod", "Zip files", "zip")
    if not ok then note = "File window failed: " .. tostring(path); return end
    if path then mod_install_open(path, true)
    elseif why and why ~= "" then note = why end
end

-- on a converted card: keep a copy of the .bsmod in packages/ (the cache copy is cleared now and then)
local function keep_converted()
    local c = card and card.converted
    if not (c and c.zip and engine.modpkg_convert) then return end
    local ok, r = pcall(engine.modpkg_convert, c.zip, { keep = true })
    if ok and r and r.ok then c.saved = r.out else c.save_error = ok and tostring(r and r.error) or "failed" end
end

local AFTER = {
    mod = "Switch it on in the Mods list, then restart the game.",
    texturepack = "Choose it on the Textures screen.",
    game = "Restart the game: it will be in the game list.",
}
local function do_install()
    local id, kind = engine.modpkg_install(card.path)
    if id then
        card.result = { ok = true, text = "Installed " .. id .. ". " .. (AFTER[kind] or "") }
        if opened0 then opened0() end                        -- the Mods list reads the folder again
    else
        card.result = { ok = false, text = tostring(kind) }  -- (on failure the second value is the reason)
    end
end

-- ---------------------------------------------------------------------------
-- The content index (JSON): { "format": 1, "content": [ { type, id, title, author, version, license, description, download, sha256 } ] }
-- ("mods" is read too, as a list of type "mod")
-- ---------------------------------------------------------------------------
local online = { state = "idle", entries = {}, view = nil, page = 0, pages = 1, error = nil, url = "" }

local function index_url()
    local u = engine.get_ui_setting and engine.get_ui_setting("mod_index_url") or nil
    if u and u ~= "" then return u end
    return OFFICIAL_INDEX
end

-- the reviews the website collected (put into the list by the hub builder): { { user, rating 1-5, text }, ... }, newest first
local function read_reviews(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, r in ipairs(list) do
        local n = type(r) == "table" and tonumber(r.rating)
        if n and n >= 1 and n <= 5 and #out < 5 then
            out[#out + 1] = { user = tostring(r.user or "Player"):sub(1, 24), rating = math.floor(n), text = tostring(r.text or ""):sub(1, 200) }
        end
    end
    return out
end

local STATUS_OK = { wip = true, beta = true, complete = true }
local STATUS_LABEL = { wip = "WORK IN PROGRESS", beta = "BETA", complete = "COMPLETE" }
local STATUS_SHORT = { wip = "WIP", beta = "BETA", complete = "COMPLETE" }
local STATUS_COLOR = { wip = { 1, 0.62, 0.25 }, beta = { 0.7, 0.55, 1 }, complete = { 0.45, 0.9, 0.55 } }

-- the pictures of an entry: up to 6 addresses (the first is the cover); an index that only gives "icon" has one
local function read_images(list, icon)
    local out = {}
    if type(list) == "table" then
        for _, u in ipairs(list) do if type(u) == "string" and u ~= "" and #out < 6 then out[#out + 1] = u end end
    end
    if #out == 0 and type(icon) == "string" and icon ~= "" then out[1] = icon end
    return out
end

local function read_entries(list, default_type, out)
    if type(list) ~= "table" then return end
    for _, m in ipairs(list) do
        if type(m) == "table" and type(m.id) == "string" and type(m.title) == "string" then
            local kind = tostring(m.type or default_type)
            if KIND_NAME[kind] then
                out[#out + 1] = { type = kind, id = m.id, title = m.title, author = tostring(m.author or "?"), version = tostring(m.version or "?"),
                                  license = tostring(m.license or "?"), description = tostring(m.description or ""),
                                  download = tostring(m.download or ""), sha256 = tostring(m.sha256 or ""), icon = tostring(m.icon or ""),
                                  images = read_images(m.images, m.icon), status = STATUS_OK[tostring(m.status or "")] and tostring(m.status) or "",
                                  rating = tonumber(m.rating), rating_count = math.floor(tonumber(m.rating_count) or 0), reviews = read_reviews(m.reviews) }
            end
        end
    end
end

local function load_index()
    online.url = index_url()
    online.entries, online.view, online.page, online.error = {}, nil, 0, nil
    if online.url == "" then online.state = "none"; return end
    if not (remote and remote.fetch) then online.state = "error"; online.error = "this game build has no online content support"; return end
    online.state = "loading"
    local id, err = remote.fetch(online.url, function(res)
        if not res.ok then online.state = "error"; online.error = tostring(res.error or "could not load the list"); return end
        local data = res.data
        if type(data) ~= "table" or (type(data.content) ~= "table" and type(data.mods) ~= "table") then
            online.state = "error"; online.error = "the list is not a content index (no \"content\")"; return
        end
        local out = {}
        read_entries(data.content, "mod", out)
        read_entries(data.mods, "mod", out)
        online.entries, online.state = out, "ready"
    end)
    if not id then online.state = "error"; online.error = tostring(err) end
end

function online_content_open(which)
    if not product_has("online_content") then return end     -- (a single-game build without it)
    screen = true
    if KIND_NAME[which or ""] then tab = which end
    load_index()
end
mod_online_open = online_content_open

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
local buttons = {}
local in_card = false
local function add_button(label, x, y, w, h, enabled, primary, fn, mx, my, S)
    local hov = enabled and inside(mx, my, x, y, w, h)
    if primary then rect(x, y, w, h, hov and 1 or 0.95, hov and 0.85 or 0.78, hov and 0.42 or 0.28, enabled and 1 or 0.35)
    else rect(x, y, w, h, hov and 0.4 or 0.28, hov and 0.4 or 0.28, hov and 0.45 or 0.3, 1) end
    local s = 0.4 * S
    local tc = (primary and enabled) and 0.1 or (enabled and 1 or 0.55)
    text(label, x + (w - width(label, s)) / 2, y + (h - th(s)) / 2, s, tc, tc, (primary and enabled) and 0.05 or tc)
    if enabled then buttons[#buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn, card = in_card } end
end

local function render_card(W, H, mx, my)
    local S = gui_scale(W, H)
    local i = card.info
    local cw, ch = math.min(W - 24 * S, 330 * S), math.min(H - 24 * S, 250 * S)
    local cx, cy = math.floor((W - cw) / 2), math.floor((H - ch) / 2)
    rect(0, 0, W, H, 0, 0, 0, 0.55)
    rect(cx, cy, cw, ch, 0.1, 0.1, 0.12, 0.98)
    rect(cx, cy, cw, 1, 1, 1, 1, 0.1)
    local head = "Install " .. (KIND_NAME[i.kind] or "package")
    if card.converted then head = card.converted.failed and "Install from a zip" or ("Convert and install " .. (KIND_NAME[i.kind] or "package")) end
    text(head, cx + 10 * S, cy + 8 * S, 0.5 * S)
    local s, lh = 0.4 * S, th(0.4 * S) + 3 * S
    local y = cy + 30 * S
    local function line(str, r, g, b, size) text(str, cx + 10 * S, y, size or s, r or 0.85, g or 0.86, b or 0.9); y = y + lh end
    if i.id ~= "" then
        line((i.title ~= "" and i.title or i.id) .. (i.version ~= "" and ("   v" .. i.version) or ""), 1, 1, 1, 0.46 * S)
        line("by " .. (i.author ~= "" and i.author or "?") .. "   -   licence: " .. (i.license ~= "" and i.license or "none given"), 0.7, 0.72, 0.78)
        if i.description ~= "" then for _, l in ipairs(wrap(i.description, cw - 20 * S, s)) do if y < cy + ch - 70 * S then line(l) end end end
        line(string.format("%d files, %s once unpacked.%s", i.file_count, human_size(i.bytes), i.depends ~= "" and ("  Needs: " .. i.depends) or ""), 0.6, 0.62, 0.67)
        if i.installed then
            local what = i.update == "update" and "an older version (" .. i.installed_version .. ") is installed: this updates it"
                      or i.update == "same" and "the same version is already installed: this reinstalls it"
                      or i.update == "older" and "a NEWER version (" .. i.installed_version .. ") is installed: this goes back to an older one"
                      or "one with this name is already installed"
            line(what, 1, 0.8, 0.4)
        end
    else
        line("This is not a package the game can install", 1, 0.5, 0.5, 0.46 * S)
    end
    for _, p in ipairs(i.problems) do
        for _, l in ipairs(wrap("x " .. p, cw - 20 * S, s)) do if y < cy + ch - 34 * S then line(l, 1, 0.45, 0.45) end end
    end
    for _, w in ipairs(i.warnings) do
        for _, l in ipairs(wrap("! " .. w, cw - 20 * S, s)) do if y < cy + ch - 34 * S then line(l, 1, 0.8, 0.4) end end
    end
    if card.converted then
        local c = card.converted
        if not c.failed or #c.notes > 0 then
            for _, l in ipairs(wrap((c.failed and "About the zip " or "Made from the zip ") .. c.from .. ":", cw - 20 * S, s)) do if y < cy + ch - 34 * S then line(l, 0.6, 0.8, 1) end end
        end
        for _, n in ipairs(c.notes) do
            for _, l in ipairs(wrap("- " .. n, cw - 20 * S, s)) do if y < cy + ch - 34 * S then line(l, 0.6, 0.8, 1) end end
        end
        if c.saved then for _, l in ipairs(wrap("Saved as " .. c.saved, cw - 20 * S, s)) do if y < cy + ch - 34 * S then line(l, 0.5, 0.9, 0.5) end end end
        if c.save_error then line("Could not save a copy: " .. c.save_error, 1, 0.45, 0.45) end
    end
    if card.result then
        y = math.max(y, cy + ch - 56 * S)
        local r = card.result
        for _, l in ipairs(wrap(r.text, cw - 20 * S, s)) do line(l, r.ok and 0.5 or 1, r.ok and 0.9 or 0.45, r.ok and 0.5 or 0.45) end
    end
    local by, bh, bw = cy + ch - 26 * S, 18 * S, 90 * S
    if card.result and card.result.ok then
        add_button("Done", cx + cw - bw - 10 * S, by, bw, bh, true, true, function() card = nil end, mx, my, S)
    else
        add_button(i.update == "update" and "Update" or "Install", cx + cw - bw - 10 * S, by, bw, bh, i.ok and not card.result, true, do_install, mx, my, S)
        add_button("Cancel", cx + cw - bw * 2 - 16 * S, by, bw, bh, true, false, function() card = nil end, mx, my, S)
        if card.converted and card.converted.zip and not card.converted.saved and i.ok then
            add_button("Keep .bsmod", cx + 10 * S, by, bw, bh, true, false, keep_converted, mx, my, S)
        end
        if card.converted and card.converted.cant_tell then       -- the zip does not say what it is: the player chooses
            local zip, keep = card.path, card.converted.keep
            local ty = by - bh - 6 * S
            text("What is this zip?", cx + 10 * S, ty + (bh - th(s)) / 2, s, 0.85, 0.86, 0.9)
            local bx = cx + 10 * S + width("What is this zip?", s) + 10 * S
            for _, k in ipairs({ { "mod", "A mod" }, { "texturepack", "A texture pack" }, { "game", "A game" } }) do
                local bw2 = width(k[2], 0.4 * S) + 16 * S
                add_button(k[2], bx, ty, bw2, bh, true, false, function() mod_install_open(zip, keep, k[1]) end, mx, my, S)
                bx = bx + bw2 + 6 * S
            end
        end
    end
end

local installed_cache, installed_at = {}, -10
local function installed(kind)
    local now = ui.get_time and ui.get_time() or 0
    if now - installed_at > 1 then
        installed_cache = {}
        for _, t in ipairs(TABS) do installed_cache[t.id] = engine.modpkg_installed(t.id) end
        installed_at = now
    end
    return installed_cache[kind] or {}
end

-- colours for a card without a picture: one hue per id, like the game list's tiles
local function hue_color(name, light)
    local h = 5381
    for i = 1, #name do h = (h * 33 + name:byte(i)) % 360 end
    h = h / 60
    local c, x = 0.55 * (light or 1), 0.55 * (light or 1) * (1 - math.abs(h % 2 - 1))
    local r, g, b = 0, 0, 0
    if h < 1 then r, g, b = c, x, 0 elseif h < 2 then r, g, b = x, c, 0 elseif h < 3 then r, g, b = 0, c, x
    elseif h < 4 then r, g, b = 0, x, c elseif h < 5 then r, g, b = x, 0, c else r, g, b = c, 0, x end
    local m = 0.22 * (light or 1)
    return r + m, g + m, b + m
end
local KIND_CHIP = { mod = "MOD", texturepack = "TEXTURES", game = "GAME" }

-- a card's picture: the entry's own icon when the index gives one (fetched once through the online-content rules), else a coloured tile
local pictures = {}
local function picture_at(url)
    if not url or url == "" or not (remote and remote.fetch) then return nil end
    local p = pictures[url]
    if p == nil then
        pictures[url] = false
        pcall(remote.fetch, url, function(res) if res.ok and res.image then pictures[url] = res.image end end)
        return nil
    end
    return p or nil
end
local function picture_of(e) return picture_at((e.images and e.images[1]) or e.icon) end
-- draw a picture inside a box without stretching it (the box's aspect is kept, the picture is centred); returns true when it was drawn
local function draw_fitted(pic, x, y, w, h)
    local iw, ih = 0, 0
    if ui.get_image_size then local ok, a, b = pcall(ui.get_image_size, pic); if ok then iw, ih = tonumber(a) or 0, tonumber(b) or 0 end end
    if iw <= 0 or ih <= 0 then ui.draw_image(pic, x, y, w, h); return true end
    local k = math.min(w / iw, h / ih)
    local dw, dh = iw * k, ih * k
    ui.draw_image(pic, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh)
    return true
end
local function draw_tile(e, x, y, w, h, S)
    local pic = picture_of(e)
    if pic then ui.draw_image(pic, x, y, w, h); return end
    local r, g, b = hue_color(e.id)
    rect(x, y, w, h, r, g, b, 1)
    rect(x, y + h * 0.55, w, h * 0.45, 0, 0, 0, 0.18)              -- a darker lower half: a little depth
    local letter = e.title:sub(1, 1):upper()
    local ls = math.min(w, h) * 0.034
    text(letter, x + (w - width(letter, ls)) / 2, y + (h - th(ls)) / 2, ls, 1, 1, 1)
end

local function status_of(e, have)
    local v = have[e.id]
    if not v then return nil end
    return tostring(v) == e.version and "Installed" or "Update"
end

local function render_online(W, H, mx, my)
    local S = gui_scale(W, H)
    local s = 0.42 * S
    local px, py, pw, ph = 12 * S, 10 * S, W - 24 * S, H - 20 * S
    rect(0, 0, W, H, 0, 0, 0, 0.7)
    rect(px, py, pw, ph, 0.07, 0.08, 0.11, 0.99)
    -- the store's header band: name, then the tabs
    local hh = 44 * S
    rect(px, py, pw, hh, 0.11, 0.13, 0.19, 1)
    rect(px, py + hh - 1, pw, 1, 1, 0.78, 0.28, 0.55)
    -- a shop-bag mark, then the name
    local k = 14 * S
    rect(px + 12 * S, py + 15 * S, k, k - 3 * S, 1, 0.78, 0.28, 1)
    rect(px + 12 * S + k * 0.28, py + 10 * S, k * 0.12, 6 * S, 1, 0.78, 0.28, 1); rect(px + 12 * S + k * 0.6, py + 10 * S, k * 0.12, 6 * S, 1, 0.78, 0.28, 1)
    text("Online content", px + 32 * S, py + 8 * S, 0.62 * S)
    text("Mods, texture packs and games to add to your game", px + 32 * S, py + 8 * S + th(0.62 * S) + 3 * S, 0.34 * S, 0.62, 0.65, 0.72)
    local tx = px + pw - 12 * S
    for t = #TABS, 1, -1 do
        local tb = TABS[t]
        local w = width(tb.label, s) + 20 * S
        tx = tx - w
        local on = tab == tb.id
        local hov = inside(mx, my, tx, py + 13 * S, w, 18 * S)
        if on then rect(tx, py + 13 * S, w, 18 * S, 1, 0.78, 0.28, 1) else rect(tx, py + 13 * S, w, 18 * S, 1, 1, 1, hov and 0.16 or 0.07) end
        text(tb.label, tx + 10 * S, py + 13 * S + (18 * S - th(s)) / 2, s, on and 0.1 or 0.9, on and 0.08 or 0.9, on and 0.04 or 0.92)
        buttons[#buttons + 1] = { x = tx, y = py + 13 * S, w = w, h = 18 * S, fn = function() tab = tb.id; online.view = nil; online.page = 0 end }
        tx = tx - 4 * S
    end
    local bx, by, bw, bh = px + 12 * S, py + hh + 10 * S, pw - 24 * S, ph - hh - 10 * S - 38 * S
    local lh = th(s) + 3 * S
    local function para(str, x, y, w, r, g, b, size)
        for _, l in ipairs(wrap(str, w, size or s)) do text(l, x, y, size or s, r or 0.85, g or 0.86, b or 0.9); y = y + th(size or s) + 3 * S end
        return y
    end
    local plural = ""
    for _, t in ipairs(TABS) do if t.id == tab then plural = t.plural end end
    local have = installed(tab)

    if online.state ~= "ready" then
        -- nothing to sell yet: an empty shop front that says why
        rect(bx, by, bw, bh, 0.1, 0.11, 0.15, 1)
        local cx = bx + bw / 2
        local msg, sub, colr = "", "", { 0.85, 0.86, 0.9 }
        if online.state == "none" then
            msg = "The shop is empty for now"
            sub = "No content list is set up yet. When one is added, the " .. plural .. " in it show up here as cards you can look at and get.\n\nUntil then you can still add things yourself: download a .bsmod (or an ordinary .zip) from its author and drop it on this window, or press Install from file."
        elseif online.state == "loading" then msg = "Loading..."
        else msg = "Could not load the list"; sub = tostring(online.error) .. "\n" .. online.url; colr = { 1, 0.5, 0.5 } end
        local ms = 0.6 * S
        text(msg, cx - width(msg, ms) / 2, by + bh * 0.25, ms, colr[1], colr[2], colr[3])
        local y = by + bh * 0.25 + th(ms) + 12 * S
        for _, l in ipairs(wrap(sub, math.min(bw - 40 * S, 300 * S), s)) do text(l, cx - math.min(bw - 40 * S, 300 * S) / 2, y, s, 0.7, 0.72, 0.78); y = y + th(s) + 3 * S end
    elseif online.view then
        -- the store page of one thing
        local e = online.view
        local ts = math.min(bw * 0.34, bh * 0.8)
        local shots = e.images or {}
        local cur = math.max(1, math.min(online.shot or 1, math.max(1, #shots)))
        local big = picture_at(shots[cur])
        if big then
            rect(bx, by, ts, ts * 0.72, 0.04, 0.05, 0.07, 1)
            draw_fitted(big, bx, by, ts, ts * 0.72)
        else
            draw_tile(e, bx, by, ts, ts * 0.72, S)
        end
        rect(bx, by + ts * 0.72, ts, 1, 1, 1, 1, 0.1)
        if #shots > 1 then                                  -- a strip of small pictures: click one to see it big
            local n = math.min(#shots, 5)
            local gap = 4 * S
            local tw = math.floor((ts - (n - 1) * gap) / n)
            local th2 = math.floor(tw * 0.62)
            for k2 = 1, n do
                local tx2, ty2 = bx + (k2 - 1) * (tw + gap), by + ts * 0.72 + 6 * S
                rect(tx2 - 1, ty2 - 1, tw + 2, th2 + 2, k2 == cur and 1 or 0.3, k2 == cur and 0.78 or 0.3, k2 == cur and 0.28 or 0.34, 1)
                local sp = picture_at(shots[k2])
                if sp then draw_fitted(sp, tx2, ty2, tw, th2) else rect(tx2, ty2, tw, th2, 0.12, 0.13, 0.18, 1) end
                if inside(mx, my, tx2, ty2, tw, th2) then rect(tx2, ty2, tw, th2, 1, 1, 1, 0.12) end
                buttons[#buttons + 1] = { x = tx2, y = ty2, w = tw, h = th2, fn = function() online.shot = k2 end }
            end
        end
        local st = status_of(e, have)
        local x0 = bx + ts + 14 * S
        local w0 = bx + bw - x0
        text(e.title, x0, by + 2 * S, 0.7 * S)
        local y = by + 2 * S + th(0.7 * S) + 6 * S
        text("by " .. e.author, x0, y, s, 0.7, 0.72, 0.78); y = y + lh + 2 * S
        local chip = KIND_CHIP[e.type] .. "   v" .. e.version .. "   " .. e.license
        rect(x0, y, width(chip, s * 0.9) + 12 * S, th(s * 0.9) + 8 * S, 1, 1, 1, 0.1)
        text(chip, x0 + 6 * S, y + 4 * S, s * 0.9, 0.9, 0.9, 0.95)
        if e.status and e.status ~= "" then            -- how finished it is, in its own colour
            local lab = STATUS_LABEL[e.status]
            local c = STATUS_COLOR[e.status]
            local sx = x0 + width(chip, s * 0.9) + 20 * S
            rect(sx, y, width(lab, s * 0.9) + 12 * S, th(s * 0.9) + 8 * S, c[1], c[2], c[3], 0.22)
            text(lab, sx + 6 * S, y + 4 * S, s * 0.9, c[1], c[2], c[3])
        end
        y = y + th(s * 0.9) + 16 * S
        local getlabel = st == "Installed" and "Installed" or (st == "Update" and "Get the update" or "Get")
        add_button(getlabel, x0, y, 110 * S, 20 * S, e.download ~= "" and st ~= "Installed" and engine.open_url ~= nil, true, function()
            if engine.open_url(e.download) then note = "Opened your browser. When the file is downloaded, drop it on this window." else note = "Could not open the link" end
        end, mx, my, S)
        if st then text(st == "Installed" and ("Installed (v" .. tostring(have[e.id]) .. ")") or ("You have v" .. tostring(have[e.id])), x0 + 118 * S, y + (20 * S - th(s)) / 2, s, 0.5, 0.9, 0.5) end
        y = y + 28 * S
        y = para(e.description ~= "" and e.description or "No description.", x0, y, w0) + 6 * S
        local host = e.download:match("^https://([^/]+)") or ""
        if host ~= "" then y = para("Downloads from " .. host .. ". The game shows what is inside before anything is installed.", x0, y, w0, 0.6, 0.62, 0.67, s * 0.9) end
        if e.sha256 ~= "" then y = para("SHA-256 " .. e.sha256:sub(1, 24) .. "...", x0, y + 2 * S, w0, 0.5, 0.52, 0.57, s * 0.85) end
        -- reviews (written on the website; the game only shows them)
        y = y + 8 * S
        rect(x0, y, w0, 1, 1, 1, 1, 0.1); y = y + 6 * S
        if e.rating and (e.rating_count or 0) > 0 then
            text(("Reviews   %.1f / 5   (%d)"):format(e.rating, e.rating_count), x0, y, s, 1, 0.82, 0.35); y = y + lh + 2 * S
            for _, r in ipairs(e.reviews or {}) do
                if y + lh * 2 > by + bh then text("...", x0, y, s, 0.6, 0.62, 0.67); break end
                text(("%s   %d / 5"):format(r.user, r.rating), x0, y, s * 0.9, 0.85, 0.87, 0.92); y = y + th(s * 0.9) + 2 * S
                if r.text ~= "" then y = para(r.text, x0 + 6 * S, y, w0 - 6 * S, 0.7, 0.72, 0.78, s * 0.9) end
                y = y + 4 * S
            end
            if (e.rating_count or 0) > #(e.reviews or {}) and y + lh < by + bh then text("More reviews on the website.", x0, y, s * 0.9, 0.6, 0.62, 0.67) end
        else
            text("No reviews yet. Review it on the website.", x0, y, s * 0.9, 0.6, 0.62, 0.67)
        end
    else
        -- the shelves: a grid of cards
        local list = {}
        for _, e in ipairs(online.entries) do if e.type == tab then list[#list + 1] = e end end
        if #list == 0 then
            rect(bx, by, bw, bh, 0.1, 0.11, 0.15, 1)
            text("Nothing here yet", bx + 14 * S, by + 14 * S, 0.5 * S, 0.8, 0.8, 0.85)
        else
            local cw0 = 112 * S
            local cols = math.max(2, math.floor((bw + 8 * S) / (cw0 + 8 * S)))
            local cw = math.floor((bw - (cols - 1) * 8 * S) / cols)
            local img = cw * 0.62
            local ch = img + th(s) * 2 + 20 * S
            local rows = math.max(1, math.floor((bh + 8 * S) / (ch + 8 * S)))
            local per = cols * rows
            online.pages = math.max(1, math.ceil(#list / per))
            online.page = math.max(0, math.min(online.page or 0, online.pages - 1))
            for n = 1, per do
                local e = list[online.page * per + n]
                if not e then break end
                local c, r = (n - 1) % cols, math.floor((n - 1) / cols)
                local x, y = bx + c * (cw + 8 * S), by + r * (ch + 8 * S)
                local hov = inside(mx, my, x, y, cw, ch)
                rect(x, y, cw, ch, hov and 0.17 or 0.12, hov and 0.19 or 0.14, hov and 0.25 or 0.19, 1)
                if hov then rect(x, y, cw, 1, 1, 0.78, 0.28, 1) end
                draw_tile(e, x, y, cw, img, S)
                local st = status_of(e, have)
                text(e.title, x + 6 * S, y + img + 5 * S, s)
                text("by " .. e.author, x + 6 * S, y + img + 5 * S + th(s) + 2 * S, s * 0.85, 0.62, 0.65, 0.72)
                local cs = s * 0.7
                local chip = KIND_CHIP[e.type]
                rect(x + 4 * S, y + 4 * S, width(chip, cs) + 8 * S, th(cs) + 6 * S, 0, 0, 0, 0.55)
                text(chip, x + 8 * S, y + 7 * S, cs, 0.95, 0.95, 0.98)
                if e.status == "wip" or e.status == "beta" then       -- (a finished one needs no badge on the shelf)
                    local sl, c = STATUS_SHORT[e.status], STATUS_COLOR[e.status]
                    local sy = y + 4 * S + th(cs) + 6 * S + 3 * S
                    rect(x + 4 * S, sy, width(sl, cs) + 8 * S, th(cs) + 6 * S, 0, 0, 0, 0.7)
                    text(sl, x + 8 * S, sy + 3 * S, cs, c[1], c[2], c[3])
                end
                if st then
                    local lab = st == "Installed" and "INSTALLED" or "UPDATE"
                    local lw = width(lab, cs) + 8 * S
                    rect(x + cw - lw - 4 * S, y + 4 * S, lw, th(cs) + 6 * S, st == "Installed" and 0.2 or 0.9, st == "Installed" and 0.6 or 0.6, st == "Installed" and 0.25 or 0.1, 0.9)
                    text(lab, x + cw - lw, y + 7 * S, cs, 1, 1, 1)
                end
                buttons[#buttons + 1] = { x = x, y = y, w = cw, h = ch, fn = function() online.view = e; online.shot = 1 end }
            end
        end
    end
    -- the footer
    local fy, fh = py + ph - 30 * S, 20 * S
    rect(px + 8 * S, py + ph - 36 * S, pw - 16 * S, 1, 1, 1, 1, 0.07)
    add_button("Install from file", px + 12 * S, fy, 100 * S, fh, true, false, mod_install_open_file, mx, my, S)
    add_button("Reload", px + 12 * S + 106 * S, fy, 58 * S, fh, true, false, function() online.view = nil; load_index() end, mx, my, S)
    if online.view then
        add_button("Back to the shelves", px + 12 * S + 170 * S, fy, 110 * S, fh, true, false, function() online.view = nil end, mx, my, S)
    elseif online.state == "ready" and (online.pages or 1) > 1 then
        local mid = px + pw / 2
        add_button("<", mid - 60 * S, fy, 24 * S, fh, (online.page or 0) > 0, false, function() online.page = online.page - 1 end, mx, my, S)
        local lab = "Page " .. ((online.page or 0) + 1) .. " of " .. online.pages
        text(lab, mid - width(lab, s) / 2, fy + (fh - th(s)) / 2, s, 0.8, 0.82, 0.88)
        add_button(">", mid + 36 * S, fy, 24 * S, fh, (online.page or 0) < online.pages - 1, false, function() online.page = online.page + 1 end, mx, my, S)
    end
    if note then text(note, px + pw - 100 * S - width(note, s * 0.9) - 24 * S, fy + (fh - th(s)) / 2, s * 0.9, 1, 0.8, 0.5) end
    add_button("Close", px + pw - 12 * S - 80 * S, fy, 80 * S, fh, true, true, function() screen = false; online.view = nil end, mx, my, S)
end

-- ---------------------------------------------------------------------------
-- Hooks: the title screen and the Mods screen (the same overlay on both)
-- ---------------------------------------------------------------------------
local function overlay(W, H)
    if engine.take_dropped_package then
        local p = engine.take_dropped_package()
        if p then mod_install_open(p) end
    end
    local mx, my = ui.get_mouse()
    buttons = {}
    if screen then render_online(W, H, mx, my) end
    if card then in_card = true; render_card(W, H, mx, my); in_card = false end
    if not screen and not card and note then
        local S = gui_scale(W, H)
        local s = 0.4 * S
        local w = width(note, s) + 16 * S
        local x, y = math.floor((W - w) / 2), H - 48 * S
        rect(x, y, w, 16 * S, 0.1, 0.1, 0.12, 0.95)
        text(note, x + 8 * S, y + 4 * S, s, 1, 0.8, 0.5)
    end
end
-- a card (or the screen) in front takes every click; returns true when it did
local function overlay_click(mx, my)
    if not (screen or card) then return false end
    -- (the card is on top of the screen: only its buttons count while it is up)
    if card then
        for k = #buttons, 1, -1 do
            local b = buttons[k]
            if b.card and inside(mx, my, b.x, b.y, b.w, b.h) then b.fn(); return true end
        end
    end
    for _, b in ipairs(buttons) do if inside(mx, my, b.x, b.y, b.w, b.h) then b.fn(); return true end end
    return true
end

local function hook(render_name, click_name)
    local r0, c0 = _G[render_name], _G[click_name]
    if not (r0 and c0) then return false end
    _G[render_name] = function(W, H) r0(W, H); overlay(W, H) end
    _G[click_name] = function(mx, my, W, H)
        if overlay_click(mx, my) then return true end
        note = nil
        return c0(mx, my, W, H)
    end
    return true
end

local hooked_title, hooked_mods, hooked_textures = false, false, false
local function install()
    if not hooked_title and render_main_menu and handle_main_menu_click then hooked_title = hook("render_main_menu", "handle_main_menu_click") end
    if not hooked_mods and render_mods and handle_mods_click then
        hooked_mods = hook("render_mods", "handle_mods_click")
        local key0 = handle_mods_key
        function handle_mods_key(key, action, mods)
            if screen or card then
                if key == ui.keys.ESCAPE and action == ui.actions.PRESS then if card then card = nil else screen = false end end
                return true
            end
            return key0 and key0(key, action, mods) or false
        end
        function on_mods_opened() screen, card, note = false, nil, nil; if opened0 then opened0() end end
    end
    -- the Textures screen has its own render and click functions, so the shelf has to be drawn (and clicked) from there too,
    -- or it opens behind that screen
    if not hooked_textures and render_texture_packs and handle_texture_packs_click then
        hooked_textures = hook("render_texture_packs", "handle_texture_packs_click")
        local key1, scroll1 = handle_texture_packs_key, handle_texture_packs_scroll
        function handle_texture_packs_key(key, action, mods)
            if screen or card then
                if key == ui.keys.ESCAPE and action == ui.actions.PRESS then if card then card = nil else screen = false end end
                return true
            end
            return key1 and key1(key, action, mods) or false
        end
        function handle_texture_packs_scroll(dy)
            if screen or card then return end
            if scroll1 then return scroll1(dy) end
        end
    end
end
install()
events.on("update", install)

-- the "Online content" button in the bar at the top of the title screen (main_menu.lua draws the icon: icon = "online",
-- and an `icon_only` button no label, just the icon)
local function add_title_button()
    if not (product_has("online_content") and main_menu and main_menu.top_right) then return false end
    for _, b in ipairs(main_menu.top_right) do if b.id == "online" then return true end end
    -- the last button is the one furthest right: an icon on its own, its name shows when you point at it
    table.insert(main_menu.top_right, { id = "online", label_key = "menu.online", label = "Online content", icon = "online", icon_only = true,
                                        action = function() online_content_open() end })
    return true
end
add_title_button()
events.on("update", function() add_title_button() end)

-- for tests and mods that bring their own index: online_content_set_entries({ { type, id, title, author, version, license, description, download, sha256 }, ... })
function online_content_set_entries(list)
    local out = {}
    read_entries(list, "mod", out)
    online.entries, online.state, online.error = out, "ready", nil
end
-- open the store page of one entry (tests, or a mod that links to its own page): online_content_show("fancy_axes")
function online_content_show(id)
    for _, e in ipairs(online.entries) do if e.id == id then tab = e.type; online.view = e; return true end end
    return false
end
