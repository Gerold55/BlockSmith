// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// FileDialog.h: the system's own "open file" window, for the engine and for mods (engine.pick_file).
//   Windows: the standard Open dialog (comdlg32, loaded when first asked, so no extra library to link).
//   macOS:   osascript "choose file".   Linux: zenity, else kdialog (when neither is installed: an empty answer and a reason).
// It waits until the player answers, so call it from a click, never every frame.
#pragma once
#include <string>
#include <vector>
#include <cstdio>
#include <cstdlib>
#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <commdlg.h>
#endif

namespace filedialog {

// One chosen file: its full path, or "" (cancelled, or no dialog available: reason says which).
// ext: e.g. "png" (no dot), several as "bsmod;zip" (";" or "," between them), "" for any file.
inline std::string openFile(const std::string& title, const std::string& what, const std::string& ext, std::string& reason) {
    reason.clear();
    std::vector<std::string> exts;
    {
        std::string cur;
        for (size_t i = 0; i <= ext.size(); ++i) {
            const char c = i < ext.size() ? ext[i] : ';';
            if (c == ';' || c == ',') { if (!cur.empty()) exts.push_back(cur); cur.clear(); continue; }
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'))) { reason = "bad extension"; return {}; }
            cur += c;
        }
        if (exts.size() > 8) { reason = "bad extension"; return {}; }
    }
    auto joined = [&](const std::string& pre, const std::string& post, const std::string& sep) { std::string o; for (const auto& e : exts) { if (!o.empty()) o += sep; o += pre + e + post; } return o; };
    // Titles and descriptions go to a command line on some systems: keep to plain printable characters
    auto clean = [](std::string s) {
        std::string o;
        for (unsigned char c : s) if (c >= 32 && c < 127 && c != '"' && c != '\'' && c != '\\' && c != '`' && c != '$' && c != '%' && c != '&' && c != ';' && c != '|' && c != '<' && c != '>') o += (char)c;
        return o.size() > 80 ? o.substr(0, 80) : o;
    };
    const std::string t = clean(title.empty() ? "Choose a file" : title), w = clean(what.empty() ? "Files" : what);
#if defined(_WIN32)
    HMODULE lib = LoadLibraryA("comdlg32.dll");
    if (!lib) { reason = "no file dialog on this system"; return {}; }
    typedef BOOL (WINAPI *OpenFn)(LPOPENFILENAMEW);
    OpenFn fn = (OpenFn)(void*)GetProcAddress(lib, "GetOpenFileNameW");
    if (!fn) { FreeLibrary(lib); reason = "no file dialog on this system"; return {}; }
    auto wide = [](const std::string& s) { return std::wstring(s.begin(), s.end()); };   // (cleaned to ASCII above)
    const std::wstring pattern = exts.empty() ? L"*.*" : wide(joined("*.", "", ";"));
    std::wstring filter = wide(w) + L" (" + pattern + L")";
    filter.push_back(L'\0'); filter += pattern; filter.push_back(L'\0'); filter.push_back(L'\0');
    std::wstring wt = wide(t);
    wchar_t file[MAX_PATH * 2] = {0};
    OPENFILENAMEW ofn; ZeroMemory(&ofn, sizeof(ofn));
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = GetActiveWindow();
    ofn.lpstrFilter = filter.c_str();
    ofn.lpstrFile = file; ofn.nMaxFile = (DWORD)(sizeof(file) / sizeof(file[0]));
    ofn.lpstrTitle = wt.c_str();
    ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR | OFN_EXPLORER;   // (NOCHANGEDIR: the game's own folder stays the working one)
    const BOOL ok = fn(&ofn);
    FreeLibrary(lib);
    if (!ok) return {};   // cancelled
    int n = WideCharToMultiByte(CP_UTF8, 0, file, -1, nullptr, 0, nullptr, nullptr);
    if (n <= 1) return {};
    std::string out((size_t)n - 1, '\0');
    WideCharToMultiByte(CP_UTF8, 0, file, -1, &out[0], n, nullptr, nullptr);
    return out;
#else
    std::string cmd;
#if defined(__APPLE__)
    cmd = "osascript -e 'POSIX path of (choose file with prompt \"" + t + "\"" + (exts.empty() ? "" : " of type {" + joined("\"", "\"", ",") + "}") + ")' 2>/dev/null";
#else
    const bool zen = std::system("command -v zenity >/dev/null 2>&1") == 0;
    const bool kde = !zen && std::system("command -v kdialog >/dev/null 2>&1") == 0;
    if (zen) cmd = "zenity --file-selection --title=\"" + t + "\"" + (exts.empty() ? "" : " --file-filter=\"" + w + " | " + joined("*.", "", " ") + "\"") + " 2>/dev/null";
    else if (kde) cmd = "kdialog --getopenfilename . \"" + (exts.empty() ? std::string("*") : joined("*.", "", " ")) + "\" --title \"" + t + "\" 2>/dev/null";
    else { reason = "no file dialog here (install zenity); drop the file on the window instead"; return {}; }
#endif
    FILE* p = popen(cmd.c_str(), "r");
    if (!p) { reason = "could not open the file dialog"; return {}; }
    std::string out; char buf[512];
    while (fgets(buf, sizeof(buf), p)) out += buf;
    pclose(p);
    while (!out.empty() && (out.back() == '\n' || out.back() == '\r')) out.pop_back();
    return out;
#endif
}

} // namespace filedialog
