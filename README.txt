Online content: automatic patch for the menus (replaces INSTALL_MODPKG.md by hand)

1. Close BlockSmith.
2. Unzip this folder anywhere (for example D:\Dev\online_content_patch).
3. In PowerShell:
     cd D:\Dev\BlockSmith
     python D:\Dev\online_content_patch\patch_menus.py
   (no "python"? try  py D:\Dev\online_content_patch\patch_menus.py  - or tell me and I will write a PowerShell version)
4. It prints one line per step: done / skipped (already there) / FAILED (with the file and what it could not find).
   Paste me the FAILED lines if there are any. Backups are <file>.bak_online.
5. If it says "C++ changed", rebuild:
     & "C:\Program Files\CMake\bin\cmake.exe" --build build --config Release 2>&1 | Tee-Object build_log.txt | Select-Object -Last 40
6. Start the game with:   .\build\Release\BlockSmith.exe *> log.txt
   log.txt must now contain the line   [Mod] Loaded ...mod_install.lua
   and the title bar has a download-tray icon at the far right.
