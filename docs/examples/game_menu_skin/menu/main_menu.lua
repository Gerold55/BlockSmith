-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Example: the title screen of one game = the base mod's, plus a button and a footer line.
main_menu.copyright = "My Studio 2026"
main_menu.add_button{ id = "wiki", label = "Wiki", action = function() print("open the wiki") end, before = "quit" }
