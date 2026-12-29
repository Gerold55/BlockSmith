-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Example: Settings of one game = the base mod's, plus a banner drawn on top.
local base_render = render_settings
function render_settings(W, H)
    base_render(W, H)
    ui.draw_text("My Game settings (" .. tostring(menu_skin_game) .. ")", 20, 40, 1.2, 1, 0.8, 0.2)
end
