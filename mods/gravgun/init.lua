-- Gravity + Portal Gun mod for BlockSmith (with Moon-shot lethality & exit preview)

local GRAVGUN_ITEM = "gravgun:zero_point_gun"
local HOLD_DISTANCE = 3.5
local MAX_REACH = 7.0
local PORTAL_MAX_RANGE = 48.0
local MOON_PITCH_THRESHOLD = -0.82 -- aiming sharply upward toward the sky/moon
local MOON_ALTITUDE_Y = 260
local LAUNCH_SPEED = 24.0
local IMPULSE_STRENGTH = 14.0

local UNBREAKABLE_BLOCKS = {
  ["bedrock"] = true,
  ["water"] = true,
  ["flowing_water"] = true,
  ["lava"] = true,
  ["flowing_lava"] = true,
  ["rift:water"] = true,
  ["rift:flowing_water"] = true,
  ["rift:portal"] = true,
  ["rift:portal_charging"] = true,
  ["prism:portal"] = true,
  ["prism:portal_charging"] = true,
}

local state = {
  held_block = nil,          -- { name = string, meta = any, draw_pos = {x, y, z} }
  held_entity = nil,         -- entity id / handle
  active_portal_slot = "A",  -- "A" (blue) or "B" (orange)
  portals = {
    A = nil,                 -- { x, y, z, nx, ny, nz, dim, is_moon, saved_block, saved_meta }
    B = nil,                 -- { x, y, z, nx, ny, nz, dim, is_moon, saved_block, saved_meta }
  },
  teleport_cooldown = 0.0,
  click_cooldown = 0.0,
  status_msg = nil,
  status_timer = 0.0,
  exit_preview = nil,        -- { x, y, z, landmark, block_ahead, dist, is_moon }
}

local function vec3(v, fallback)
  fallback = fallback or { x = 0, y = 0, z = 0 }
  if type(v) == "table" then
    if v.x ~= nil then
      return { x = v.x or 0, y = v.y or 0, z = v.z or 0 }
    elseif v[1] ~= nil then
      return { x = v[1] or 0, y = v[2] or 0, z = v[3] or 0 }
    end
  end
  return { x = fallback.x, y = fallback.y, z = fallback.z }
end

local function normalize_look(look)
  if type(look) == "table" then
    if look.x ~= nil and look.y ~= nil and look.z ~= nil then
      local len = math.sqrt(look.x * look.x + look.y * look.y + look.z * look.z)
      if len > 1e-6 then
        return { x = look.x / len, y = look.y / len, z = look.z / len }
      end
    elseif look.yaw ~= nil and look.pitch ~= nil then
      local cp = math.cos(look.pitch)
      return {
        x = -math.sin(look.yaw) * cp,
        y = -math.sin(look.pitch),
        z = math.cos(look.yaw) * cp,
      }
    end
  end
  return { x = 0, y = 0, z = -1 }
end

local function get_dim()
  if type(engine.get_player_dimension) == "function" then
    local ok, d = pcall(engine.get_player_dimension)
    if ok and d then
      return tostring(d)
    end
  end
  return "overworld"
end

local function set_status(msg, duration)
  state.status_msg = msg
  state.status_timer = duration or 1.4
  if hud and type(hud.actionbar) == "function" then
    pcall(hud.actionbar, msg)
  end
end

local function play_fx(sound_name, pos)
  if sound and type(sound.play) == "function" then
    pcall(sound.play, sound_name, pos)
  end
end

local function holding_gravgun()
  if type(engine.get_held_item) ~= "function" then
    return true
  end
  local ok, held = pcall(engine.get_held_item)
  if not ok or not held then
    return false
  end
  if type(held) == "string" then
    return held == GRAVGUN_ITEM
  elseif type(held) == "table" then
    return held.name == GRAVGUN_ITEM or held.item == GRAVGUN_ITEM or held.id == GRAVGUN_ITEM
  end
  return false
end

local function is_sneaking()
  if type(engine.get_player_state) == "function" then
    local ok, st = pcall(engine.get_player_state)
    if ok and type(st) == "table" then
      return (st.sneaking or st.crouch or st.is_sneaking) and true or false
    end
  end
  if type(engine.is_keybind_down) == "function" then
    local ok, down = pcall(engine.is_keybind_down, "sneak")
    if ok and down then
      return true
    end
  end
  if ui and type(ui.is_key_down) == "function" and ui.keys and ui.keys.shift then
    local ok, down = pcall(ui.is_key_down, ui.keys.shift)
    if ok and down then
      return true
    end
  end
  return false
end

local function get_eye_and_dir()
  local ok_pos, raw_pos = pcall(engine.get_player_position)
  local pos = ok_pos and vec3(raw_pos) or { x = 0, y = 0, z = 0 }
  local eye = { x = pos.x, y = pos.y + 1.62, z = pos.z }

  local dir = { x = 0, y = 0, z = -1 }
  if type(engine.get_player_look) == "function" then
    local ok_look, raw_look = pcall(engine.get_player_look)
    if ok_look and raw_look then
      dir = normalize_look(raw_look)
    end
  end
  return eye, dir
end

local function raymarch_surface(eye, dir, max_dist)
  if type(engine.raycast) == "function" then
    local ok, hit = pcall(engine.raycast, eye, dir, max_dist)
    if ok and type(hit) == "table" then
      local hx = hit.x or (hit.pos and hit.pos.x)
      local hy = hit.y or (hit.pos and hit.pos.y)
      local hz = hit.z or (hit.pos and hit.pos.z)
      if hx and hy and hz then
        local bx, by, bz = math.floor(hx), math.floor(hy), math.floor(hz)
        local nx = hit.nx or (hit.normal and hit.normal.x) or 0
        local ny = hit.ny or (hit.normal and hit.normal.y) or 0
        local nz = hit.nz or (hit.normal and hit.normal.z) or 0
        return bx, by, bz, bx + nx, by + ny, bz + nz
      end
    end
  end

  local step = 0.15
  local dist = 0.5
  local prev_x, prev_y, prev_z = nil, nil, nil

  while dist <= max_dist do
    local x = math.floor(eye.x + dir.x * dist)
    local y = math.floor(eye.y + dir.y * dist)
    local z = math.floor(eye.z + dir.z * dist)

    if x ~= prev_x or y ~= prev_y or z ~= prev_z then
      local ok_n, bname = pcall(engine.get_block_name, x, y, z)
      if ok_n and bname and bname ~= "air" then
        local ok_rep, rep = pcall(engine.is_replaceable, x, y, z)
        if not (ok_rep and rep) then
          return x, y, z, prev_x, prev_y, prev_z
        end
      end
      prev_x, prev_y, prev_z = x, y, z
    end
    dist = dist + step
  end
  return nil
end

local function find_targeted_entity(eye, dir, max_dist)
  if not (entities and type(entities.in_radius) == "function") then
    return nil
  end
  local mid = {
    x = eye.x + dir.x * (max_dist * 0.5),
    y = eye.y + dir.y * (max_dist * 0.5),
    z = eye.z + dir.z * (max_dist * 0.5),
  }
  local ok, list = pcall(entities.in_radius, mid, max_dist * 0.6)
  if not ok or type(list) ~= "table" then
    return nil
  end

  local best_id = nil
  local best_score = 0.85
  for _, ent in ipairs(list) do
    local eid = (type(ent) == "table") and (ent.id or ent.entity or ent) or ent
    local ok_p, raw_p = pcall(entities._pos, eid)
    if ok_p and raw_p then
      local p = vec3(raw_p)
      local to_e = { x = p.x - eye.x, y = p.y - eye.y, z = p.z - eye.z }
      local d = math.sqrt(to_e.x * to_e.x + to_e.y * to_e.y + to_e.z * to_e.z)
      if d > 0.2 and d <= max_dist then
        local dot = (to_e.x * dir.x + to_e.y * dir.y + to_e.z * dir.z) / d
        if dot > best_score then
          best_score = dot
          best_id = eid
        end
      end
    end
  end
  return best_id
end

local function can_pick_block_name(name)
  if not name or name == "air" or UNBREAKABLE_BLOCKS[name] then
    return false
  end
  return true
end

local function kill_player_from_moon()
  state.held_block = nil
  state.held_entity = nil
  set_status("Shot a portal to the MOON — vacuum breach!", 2.5)
  if type(engine.message_player) == "function" then
    pcall(engine.message_player, "You opened a portal to the Moon and were sucked into the vacuum!")
  end
  if survival and type(survival.kill) == "function" then
    pcall(survival.kill)
  elseif type(engine.damage_player) == "function" then
    pcall(engine.damage_player, 9999)
  end
end

local function restore_portal_block(p)
  if not p or p.is_moon then
    return
  end
  local cur_ok, cur_name = pcall(engine.get_block_name, p.x, p.y, p.z)
  if cur_ok and (cur_name == "rift:portal" or cur_name == "prism:portal") then
    pcall(engine.set_block, p.x, p.y, p.z, p.saved_block or "air")
    if p.saved_meta ~= nil and type(engine.set_block_meta) == "function" then
      pcall(engine.set_block_meta, p.x, p.y, p.z, p.saved_meta)
    end
  end
end

local function clear_all_portals()
  restore_portal_block(state.portals.A)
  restore_portal_block(state.portals.B)
  state.portals.A = nil
  state.portals.B = nil
  state.exit_preview = nil
  set_status("Cleared portal pair", 1.0)
end

local function choose_portal_block_name()
  local ok_id, id = pcall(engine.get_block_id, "rift:portal")
  if ok_id and id then
    return "rift:portal"
  end
  return "prism:portal"
end

local function fire_portal(slot)
  local eye, dir = get_eye_and_dir()
  local bx, by, bz, px, py, pz = raymarch_surface(eye, dir, PORTAL_MAX_RANGE)

  -- Shooting sharply upward into open sky / above moon altitude hits the Moon
  local hit_moon = (not bx and dir.y > MOON_PITCH_THRESHOLD) or (by and by >= MOON_ALTITUDE_Y)
  if hit_moon then
    restore_portal_block(state.portals[slot])
    state.portals[slot] = {
      x = math.floor(eye.x + dir.x * 20),
      y = MOON_ALTITUDE_Y,
      z = math.floor(eye.z + dir.z * 20),
      nx = 0,
      ny = -1,
      nz = 0,
      dim = get_dim(),
      is_moon = true,
      saved_block = "air",
      saved_meta = nil,
    }
    play_fx("gravgun:portal_open", eye)
    kill_player_from_moon()
    return true
  end

  if not bx or not px then
    set_status("No valid surface in range", 0.9)
    return true
  end

  local ok_surf, surf_name = pcall(engine.get_block_name, bx, by, bz)
  if not ok_surf or UNBREAKABLE_BLOCKS[surf_name] then
    set_status("Surface rejects portal anchor", 0.9)
    return true
  end

  local ok_dst, dst_name = pcall(engine.get_block_name, px, py, pz)
  if ok_dst and dst_name and dst_name ~= "air" then
    local ok_rep, rep = pcall(engine.is_replaceable, px, py, pz)
    if not (ok_rep and rep) then
      set_status("Portal space obstructed", 0.9)
      return true
    end
  end

  restore_portal_block(state.portals[slot])

  local meta = nil
  if type(engine.get_block_meta) == "function" then
    local ok_m, m = pcall(engine.get_block_meta, px, py, pz)
    if ok_m then
      meta = m
    end
  end

  local portal_blk = choose_portal_block_name()
  if not pcall(engine.set_block, px, py, pz, portal_blk) then
    return false
  end

  state.portals[slot] = {
    x = px,
    y = py,
    z = pz,
    nx = px - bx,
    ny = py - by,
    nz = pz - bz,
    dim = get_dim(),
    is_moon = false,
    saved_block = dst_name or "air",
    saved_meta = meta,
  }

  if portals and type(portals.create) == "function" then
    pcall(portals.create, { x = px, y = py, z = pz }, slot)
  end

  play_fx("gravgun:portal_open", { x = px, y = py, z = pz })
  local label = (slot == "A") and "BLUE" or "ORANGE"
  set_status("Opened " .. label .. " portal", 1.1)
  return true
end

-- Scans what is visible past the destination portal opening so the player can see where they are going
local function compute_exit_view(dest)
  if not dest then
    return nil
  end
  if dest.is_moon then
    return {
      is_moon = true,
      landmark = "LUNAR SURFACE / VACUUM (LETHAL)",
      block_ahead = "regolith",
      dist = 384400,
    }
  end

  local out_x = dest.x + 0.5 + (dest.nx or 0) * 0.75
  local out_y = dest.y + 1.2 + (dest.ny or 0) * 0.5
  local out_z = dest.z + 0.5 + (dest.nz or 0) * 0.75

  local look_x = (dest.nx ~= 0 or dest.ny ~= 0 or dest.nz ~= 0) and dest.nx or 0
  local look_y = (dest.nx ~= 0 or dest.ny ~= 0 or dest.nz ~= 0) and dest.ny or 0
  local look_z = (dest.nx ~= 0 or dest.ny ~= 0 or dest.nz ~= 0) and dest.nz or -1

  local first_hit = "open air"
  local hit_dist = 12
  for step = 1, 12 do
    local sx = math.floor(out_x + look_x * step)
    local sy = math.floor(out_y + look_y * step)
    local sz = math.floor(out_z + look_z * step)
    local ok_b, bname = pcall(engine.get_block_name, sx, sy, sz)
    if ok_b and bname and bname ~= "air" then
      first_hit = bname
      hit_dist = step
      break
    end
  end

  local biome_label = nil
  if biomes and type(biomes.get) == "function" then
    local ok_bm, bm = pcall(biomes.get, math.floor(out_x), math.floor(out_z))
    if ok_bm and bm then
      biome_label = tostring(bm)
    end
  end

  return {
    is_moon = false,
    x = math.floor(out_x),
    y = math.floor(out_y),
    z = math.floor(out_z),
    landmark = biome_label or tostring(dest.dim),
    block_ahead = first_hit,
    dist = hit_dist,
  }
end

local function update_exit_preview()
  local pA, pB = state.portals.A, state.portals.B
  if not (pA and pB) then
    state.exit_preview = nil
    return
  end

  local eye, dir = get_eye_and_dir()
  local cur_dim = get_dim()

  -- Check if aiming near Portal A or Portal B, or standing within 3 blocks of either
  local candidates = {
    { src = pA, dst = pB },
    { src = pB, dst = pA },
  }

  for _, pair in ipairs(candidates) do
    local s = pair.src
    if s and s.dim == cur_dim then
      local cx, cy, cz = s.x + 0.5, s.y + 0.5, s.z + 0.5
      local dx, dy, dz = cx - eye.x, cy - eye.y, cz - eye.z
      local d = math.sqrt(dx * dx + dy * dy + dz * dz)
      local near_portal = d <= 3.0
      local aiming_at_portal = false
      if d > 0.1 and d <= 24.0 then
        local dot = (dx * dir.x + dy * dir.y + dz * dir.z) / d
        aiming_at_portal = dot > 0.94
      end
      if near_portal or aiming_at_portal then
        state.exit_preview = compute_exit_view(pair.dst)
        return
      end
    end
  end

  state.exit_preview = nil
end

local function check_and_teleport_player()
  if state.teleport_cooldown > 0 then
    return
  end
  local pA, pB = state.portals.A, state.portals.B
  if not (pA and pB) then
    return
  end

  local cur_dim = get_dim()
  if pA.dim ~= cur_dim or pB.dim ~= cur_dim then
    return
  end

  local ok_pos, raw_pos = pcall(engine.get_player_position)
  if not ok_pos or not raw_pos then
    return
  end
  local pos = vec3(raw_pos)
  local px, py, pz = math.floor(pos.x), math.floor(pos.y + 0.8), math.floor(pos.z)

  local dest = nil
  if px == pA.x and py == pA.y and pz == pA.z then
    dest = pB
  elseif px == pB.x and py == pB.y and pz == pB.z then
    dest = pA
  end

  if dest then
    if dest.is_moon then
      kill_player_from_moon()
      return
    end

    local out_x = dest.x + 0.5 + (dest.nx or 0) * 0.85
    local out_y = dest.y + 0.1 + math.max(0, (dest.ny or 0) * 0.6)
    local out_z = dest.z + 0.5 + (dest.nz or 0) * 0.85

    if type(engine.teleport_player) == "function" then
      pcall(engine.teleport_player, out_x, out_y, out_z)
    elseif type(engine.set_player_position) == "function" then
      pcall(engine.set_player_position, out_x, out_y, out_z)
    end

    if state.held_block then
      state.held_block.draw_pos = { x = out_x, y = out_y + 1.5, z = out_z }
    end

    state.teleport_cooldown = 0.45
    play_fx("gravgun:portal_warp", { x = out_x, y = out_y, z = out_z })
    set_status("Warped through portal!", 1.0)
  end
end

local function try_pickup()
  if state.held_block or state.held_entity then
    return false
  end
  local eye, dir = get_eye_and_dir()

  local eid = find_targeted_entity(eye, dir, MAX_REACH)
  if eid ~= nil then
    state.held_entity = eid
    play_fx("gravgun:pickup", eye)
    set_status("Grav-locked entity", 1.0)
    return true
  end

  local bx, by, bz = raymarch_surface(eye, dir, MAX_REACH)
  if not bx then
    return false
  end

  local ok_name, bname = pcall(engine.get_block_name, bx, by, bz)
  if not ok_name or not can_pick_block_name(bname) then
    set_status("Cannot grav-lock block", 0.9)
    return true
  end

  local meta = nil
  if type(engine.get_block_meta) == "function" then
    local ok_m, m = pcall(engine.get_block_meta, bx, by, bz)
    if ok_m then
      meta = m
    end
  end

  if not pcall(engine.set_block, bx, by, bz, "air") then
    return false
  end

  state.held_block = {
    name = bname,
    meta = meta,
    draw_pos = {
      x = eye.x + dir.x * HOLD_DISTANCE,
      y = eye.y + dir.y * HOLD_DISTANCE,
      z = eye.z + dir.z * HOLD_DISTANCE,
    },
  }
  play_fx("gravgun:pickup", { x = bx, y = by, z = bz })
  set_status("Holding: " .. tostring(bname), 1.1)
  return true
end

local function try_launch()
  local eye, dir = get_eye_and_dir()

  if state.held_entity ~= nil then
    local eid = state.held_entity
    state.held_entity = nil
    pcall(entities._set_vel, eid, {
      x = dir.x * LAUNCH_SPEED,
      y = dir.y * LAUNCH_SPEED + 4.0,
      z = dir.z * LAUNCH_SPEED,
    })
    play_fx("gravgun:launch", eye)
    set_status("Launched entity!", 1.0)
    return true
  end

  if state.held_block ~= nil then
    local held = state.held_block
    state.held_block = nil

    local step = 0.5
    local dist = 1.0
    local max_flight = 28.0
    local place_x, place_y, place_z = nil, nil, nil

    while dist <= max_flight do
      local fx = eye.x + dir.x * dist
      local fy = eye.y + dir.y * dist
      local fz = eye.z + dir.z * dist
      local ix, iy, iz = math.floor(fx), math.floor(fy), math.floor(fz)

      if entities and type(entities.in_radius) == "function" then
        local ok_e, near = pcall(entities.in_radius, { x = fx, y = fy, z = fz }, 1.5)
        if ok_e and type(near) == "table" then
          for _, ent in ipairs(near) do
            local eid = (type(ent) == "table") and (ent.id or ent.entity or ent) or ent
            pcall(entities._set_vel, eid, {
              x = dir.x * LAUNCH_SPEED,
              y = dir.y * LAUNCH_SPEED + 3.0,
              z = dir.z * LAUNCH_SPEED,
            })
            if type(entities._damage) == "function" then
              pcall(entities._damage, eid, 6)
            end
          end
        end
      end

      local ok_n, bname = pcall(engine.get_block_name, ix, iy, iz)
      if ok_n and bname and bname ~= "air" then
        local ok_rep, rep = pcall(engine.is_replaceable, ix, iy, iz)
        if not (ok_rep and rep) then
          break
        end
      end

      place_x, place_y, place_z = ix, iy, iz
      dist = dist + step
    end

    if place_x then
      pcall(engine.set_block, place_x, place_y, place_z, held.name)
      if held.meta ~= nil and type(engine.set_block_meta) == "function" then
        pcall(engine.set_block_meta, place_x, place_y, place_z, held.meta)
      end
    end

    play_fx("gravgun:launch", eye)
    set_status("Launched " .. tostring(held.name) .. "!", 1.0)
    return true
  end

  local eid = find_targeted_entity(eye, dir, MAX_REACH)
  if eid ~= nil then
    pcall(entities._set_vel, eid, {
      x = dir.x * IMPULSE_STRENGTH,
      y = dir.y * IMPULSE_STRENGTH + 3.5,
      z = dir.z * IMPULSE_STRENGTH,
    })
    play_fx("gravgun:launch", eye)
    return true
  end

  local bx = raymarch_surface(eye, dir, MAX_REACH)
  if bx and dir.y < -0.35 then
    local recoil = {
      x = -dir.x * IMPULSE_STRENGTH,
      y = math.max(8.0, -dir.y * IMPULSE_STRENGTH),
      z = -dir.z * IMPULSE_STRENGTH,
    }
    if type(engine.push_player) == "function" then
      pcall(engine.push_player, recoil.x, recoil.y, recoil.z)
    elseif type(engine.add_player_velocity) == "function" then
      pcall(engine.add_player_velocity, recoil.x, recoil.y, recoil.z)
    end
    play_fx("gravgun:launch", eye)
    set_status("Grav-boost!", 1.0)
    return true
  end

  return false
end

local function release_held()
  if state.held_entity ~= nil then
    state.held_entity = nil
    set_status("Released entity", 0.8)
    return true
  end

  if state.held_block ~= nil then
    local held = state.held_block
    state.held_block = nil
    local eye, dir = get_eye_and_dir()
    local tx = math.floor(eye.x + dir.x * HOLD_DISTANCE)
    local ty = math.floor(eye.y + dir.y * HOLD_DISTANCE)
    local tz = math.floor(eye.z + dir.z * HOLD_DISTANCE)
    pcall(engine.set_block, tx, ty, tz, held.name)
    if held.meta ~= nil and type(engine.set_block_meta) == "function" then
      pcall(engine.set_block_meta, tx, ty, tz, held.meta)
    end
    set_status("Placed " .. tostring(held.name), 0.8)
    return true
  end

  return false
end

if type(engine.register_item) == "function" then
  engine.register_item({
    name = GRAVGUN_ITEM,
    description = "Zero-Point Gravity & Portal Gun\nRight-Click: Grab / Release\nLeft-Click: Launch / Grav-Boost\nSneak + Right-Click: Fire Portal (Sky/Moon = Lethal!)\nSneak + Left-Click: Clear Portals",
    stackable = false,
  })
end

if type(engine.register_keybind) == "function" then
  pcall(engine.register_keybind, "gravgun:toggle_portal_channel", "Toggle Portal Channel (Blue/Orange)", "v")
elseif keybinds and type(keybinds.register) == "function" then
  pcall(keybinds.register, "gravgun:toggle_portal_channel", "Toggle Portal Channel (Blue/Orange)", "v")
end

if type(engine.register_craft) == "function" then
  pcall(engine.register_craft, {
    output = GRAVGUN_ITEM,
    recipe = {
      { "iron_ingot", "rift:rift_core", "iron_ingot" },
      { "prism:sun_crystal", "iron_block", "prism:focus_lens" },
      { "", "iron_ingot", "" },
    },
  })
end

function on_player_click(button)
  if not holding_gravgun() then
    return false
  end
  if state.click_cooldown > 0 then
    return true
  end

  local sneaking = is_sneaking()

  if sneaking then
    if button == "right" then
      state.click_cooldown = 0.18
      local slot = state.active_portal_slot
      state.active_portal_slot = (slot == "A") and "B" or "A"
      return fire_portal(slot)
    elseif button == "left" then
      state.click_cooldown = 0.18
      clear_all_portals()
      return true
    end
  end

  if button == "right" then
    state.click_cooldown = 0.15
    if state.held_block or state.held_entity then
      return release_held()
    else
      return try_pickup()
    end
  elseif button == "left" then
    state.click_cooldown = 0.20
    return try_launch()
  end

  return false
end

function on_update(dt)
  dt = dt or 0.016
  if state.click_cooldown > 0 then
    state.click_cooldown = math.max(0, state.click_cooldown - dt)
  end
  if state.teleport_cooldown > 0 then
    state.teleport_cooldown = math.max(0, state.teleport_cooldown - dt)
  end
  if state.status_timer > 0 then
    state.status_timer = math.max(0, state.status_timer - dt)
    if state.status_timer == 0 then
      state.status_msg = nil
    end
  end

  if type(engine.is_keybind_down) == "function" then
    local ok, pressed = pcall(engine.is_keybind_down, "gravgun:toggle_portal_channel")
    if ok and pressed and state.click_cooldown <= 0 then
      state.click_cooldown = 0.25
      state.active_portal_slot = (state.active_portal_slot == "A") and "B" or "A"
      set_status("Next Portal: " .. (state.active_portal_slot == "A" and "BLUE" or "ORANGE"), 1.0)
    end
  end

  check_and_teleport_player()
  update_exit_preview()

  if not holding_gravgun() then
    if state.held_block or state.held_entity then
      release_held()
    end
    return
  end

  local eye, dir = get_eye_and_dir()
  local hold_pos = {
    x = eye.x + dir.x * HOLD_DISTANCE,
    y = eye.y + dir.y * HOLD_DISTANCE,
    z = eye.z + dir.z * HOLD_DISTANCE,
  }

  if state.held_block then
    state.held_block.draw_pos = hold_pos
  end

  if state.held_entity ~= nil then
    local ok_p, raw_p = pcall(entities._pos, state.held_entity)
    if not ok_p or not raw_p then
      state.held_entity = nil
    else
      local ep = vec3(raw_p)
      local vx = (hold_pos.x - ep.x) * 14.0
      local vy = (hold_pos.y - ep.y) * 14.0
      local vz = (hold_pos.z - ep.z) * 14.0
      pcall(entities._set_vel, state.held_entity, { x = vx, y = vy, z = vz })
    end
  end
end

local function draw_hud_line(text, x, y)
  if type(engine.draw_text) == "function" then
    pcall(engine.draw_text, text, x, y)
  elseif ui and type(ui.draw_text) == "function" then
    pcall(ui.draw_text, text, x, y)
  end
end

function render_hud(W, H)
  if not holding_gravgun() then
    return
  end

  local next_channel = (state.active_portal_slot == "A") and "BLUE" or "ORANGE"
  local a_status = state.portals.A and (state.portals.A.is_moon and "MOON" or "ON") or "--"
  local b_status = state.portals.B and (state.portals.B.is_moon and "MOON" or "ON") or "--"

  local line = string.format("GRAV+PORTAL [Next:%s | B:%s O:%s]", next_channel, a_status, b_status)
  if state.held_block then
    line = line .. " | Held: " .. tostring(state.held_block.name)
  elseif state.held_entity ~= nil then
    line = line .. " | Held: ENTITY"
  end

  local cx = math.floor(W * 0.5) + 14
  local cy = math.floor(H * 0.5) - 8
  draw_hud_line(line, cx, cy)

  -- Portal opening view / destination preview when looking at or standing next to a portal
  if state.exit_preview then
    local p = state.exit_preview
    local box_x = math.floor(W * 0.5) + 14
    local box_y = math.floor(H * 0.5) + 12

    if ui and type(ui.draw_rect) == "function" then
      pcall(ui.draw_rect, box_x - 4, box_y - 4, 250, 44, 0xCC101828)
      if type(ui.draw_rect_outline) == "function" then
        pcall(ui.draw_rect_outline, box_x - 4, box_y - 4, 250, 44, 0xFF38BDF8)
      end
    end

    if p.is_moon then
      draw_hud_line("PORTAL VIEW: MOON VACUUM", box_x, box_y)
      draw_hud_line("WARNING: LETHAL EXIT", box_x, box_y + 14)
    else
      draw_hud_line(string.format("EXIT VIEW (%d, %d, %d)", p.x, p.y, p.z), box_x, box_y)
      draw_hud_line(string.format("%s | Ahead: %s (%dm)", p.landmark, p.block_ahead, p.dist), box_x, box_y + 14)
    end
  end
end