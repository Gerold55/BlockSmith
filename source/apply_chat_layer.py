#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
"""Chat no longer draws over the creative inventory (or a mod's inventory screen).

  python apply_chat_layer.py <path to main.cpp  (or the folder that has it)>

The chat used to be drawn last, "always on top". Now, while an inventory screen is open and you are not typing in the chat, the chat is
drawn first and the inventory covers it. While you type in the chat it stays on top (so you can see what you write).
Safe to run twice; a .bak is kept."""
import sys, os, shutil
path = sys.argv[1] if len(sys.argv) > 1 else "main.cpp"
if os.path.isdir(path):
    for d in (path, os.path.join(path, "source")):
        if os.path.exists(os.path.join(d, "main.cpp")): path = os.path.join(d, "main.cpp"); break
if not os.path.exists(path): sys.exit("Can't find main.cpp")
s = open(path, encoding="utf-8", newline="").read()
nl = "\r\n" if "\r\n" in s else "\n"
def rep(name, old, new, marker):
    global s
    if marker in s: print("  already: " + name); return
    o, n = old.replace("\n", nl), new.replace("\n", nl)
    if s.count(o) != 1: sys.exit("!! couldn't place '%s' (found %d times): nothing was changed" % (name, s.count(o)))
    s = s.replace(o, n); print("  ok: " + name)
rep("chat first when an inventory is open",
    "                // 2. Creative inventory (drawn by inventory.lua)\n",
    '''                // Chat under an open inventory (it is drawn first and the inventory covers it); typing in it keeps it on top
                const bool chatUnderInventory = (g_Inventory.isCreativeOpen() || g_LuaInventoryOpen) && g_ChatSystem && !g_ChatSystem->isOpen;
                if (chatUnderInventory) {
                    resetUIRenderState();
                    g_ChatSystem->renderChatOverlay(g_FontRenderer, fontProgram, width, height);
                }

                // 2. Creative inventory (drawn by inventory.lua)
''', "const bool chatUnderInventory")
rep("chat on top otherwise",
    "                // 5. Chat always on top\n                resetUIRenderState();\n                if (g_ChatSystem) g_ChatSystem->renderChatOverlay(g_FontRenderer, fontProgram, width, height);\n",
    "                // 5. Chat on top (unless it was drawn under an open inventory above)\n                resetUIRenderState();\n                if (g_ChatSystem && !chatUnderInventory) g_ChatSystem->renderChatOverlay(g_FontRenderer, fontProgram, width, height);\n",
    "&& !chatUnderInventory) g_ChatSystem->renderChatOverlay")
if not os.path.exists(path + ".bak"): shutil.copy(path, path + ".bak")
open(path, "w", encoding="utf-8", newline="").write(s)
print("done")
