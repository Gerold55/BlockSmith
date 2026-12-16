#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
"""zip2bsmod.py - turn an ordinary .zip into a BlockSmith package (.bsmod). Python 3, standard library only.

    python tools/zip2bsmod.py some_mod.zip                      -> some_mod.bsmod next to the zip (the name comes from what is inside)
    python tools/zip2bsmod.py pack.zip -o D:/packages           -> into that folder
    python tools/zip2bsmod.py thing.zip --kind game --id my_game --author "Me" --license MIT --version 1.2.0

It does what the game's own converter does (source/ModPackage.h, modpkg::convertZip; the in-game "Convert zip" button and
"Install from file" use that one) - the two follow the same rules and tests/zip2bsmod_test.py checks that they agree:
  * finds the mod / texture pack / game inside: the shallowest mod.conf, pack.conf or game.conf; else pack.mcmeta (a Minecraft
    style resource pack = texture pack); else init.lua (a mod); else only pictures (a texture pack); --kind decides when it can't tell
  * takes the folder it was found in as the package (so GitHub's "name-main/" wrapper goes away) and leaves everything else out
  * leaves out what a package may not hold (.git, __MACOSX, .DS_Store, programs, scripts, Lua inside a texture pack...) and says so
  * tidies odd characters in file names (spaces become _)
  * keeps your mod.conf / pack.conf / game.conf and fills in what is missing: title, version, author, license (it says which)
  * writes <id>.bsmod and checks it the way the game does; exit code 0 = a package the game can install, 1 = it could not be made
"""
import argparse, os, re, struct, sys, zipfile, zlib

MAX_FILES, MAX_FILE, MAX_TOTAL, MAX_ZIP = 2000, 16 * 1024 * 1024, 96 * 1024 * 1024, 64 * 1024 * 1024
ALLOWED = {"lua", "json", "txt", "md", "conf", "png", "jpg", "jpeg", "ogg", "wav", "bbmodel", "obj", "b3d"}
RESERVED = {"default", "base", "clientmods", "cache", "saves", "mods", "games", "lualib", "api", "server", "servers"}
CONF = {"mod": "mod.conf", "texturepack": "pack.conf", "game": "game.conf"}


def valid_id(i):
    return re.fullmatch(r"[a-z][a-z0-9_]{1,31}", i) is not None


def plain_path(p):
    if not p or len(p) > 160 or p[0] == "/" or p[-1] == "/" or not re.fullmatch(r"[A-Za-z0-9_.\-/]+", p):
        return False
    return all(part and part[0] != "." for part in p.split("/"))


def allowed_type(p):
    return "." in p and p.rsplit(".", 1)[1].lower() in ALLOWED


def valid_version(v):
    return re.fullmatch(r"\d+(\.\d+)*", v) is not None


def id_from_name(name):
    o = ""
    for ch in name.lower():
        c = ch if re.fullmatch(r"[a-z0-9_]", ch) else "_"
        if c == "_" and (o == "" or o[-1] == "_"):
            continue
        o += c
    o = o.rstrip("_")
    for suf in ("_main", "_master"):
        if len(o) > len(suf) + 1 and o.endswith(suf):
            o = o[: -len(suf)]
            break
    o = re.sub(r"^[^a-z]+", "", o)
    o = o[:32].rstrip("_")
    return o if len(o) >= 2 else ""


def _pretty(i):
    out, up = "", True
    for c in i:
        if c == "_":
            out += " "; up = True
        else:
            out += c.upper() if up else c; up = False
    return out


def parse_conf(text):
    kv = {}
    for line in text.replace("\r", "").split("\n"):
        line = line.strip()
        if not line or line[0] == "#" or "=" not in line:
            continue
        k, v = line.split("=", 1)
        kv[k.strip()] = v.strip()
    return kv


def merge_conf(original, setlist):
    todo = list(setlist)
    out = ""
    for line in original.replace("\r", "").split("\n")[: -1 if original.endswith("\n") else None]:
        done = False
        st = line.strip()
        if "=" in line and st and st[0] != "#":
            key = line.split("=", 1)[0].strip()
            for i, (k, v) in enumerate(todo):
                if k == key:
                    out += "%s = %s\n" % (k, v); del todo[i]; done = True
                    break
        if not done:
            out += line + "\n"
    for k, v in todo:
        out += "%s = %s\n" % (k, v)
    return out


def mcmeta_description(text):
    k = text.find('"description"')
    if k < 0:
        return ""
    q = text.find(":", k)
    if q < 0:
        return ""
    q += 1
    while q < len(text) and text[q] in " \t\r\n":
        q += 1
    if q >= len(text) or text[q] != '"':
        return ""
    out, i = "", q + 1
    while i < len(text) and text[i] != '"':
        c = text[i]
        if c == "\\" and i + 1 < len(text):
            i += 1
            if text[i] == "n": out += " "
            elif text[i] == "u":
                code = text[i + 1:i + 5].lower(); i += 4
                if code == "00a7": i += 1            # "\u00a7a": a formatting code (the letter after it goes too)
            else: out += text[i]
            i += 1
            continue
        if c == "\u00a7":          # "§x"
            i += 2
            continue
        out += c
        i += 1
    return out.rstrip(" ")[:200]


def convert(zip_path, out_dir, kind="", id="", title="", author="", version="", license="", description=""):
    """Returns (ok, kind, id, out_file, notes, error)."""
    notes = []

    def fail(why):
        return (False, "", "", "", notes, why)

    if not os.path.isfile(zip_path):
        return fail("the file does not exist")
    if os.path.getsize(zip_path) > MAX_ZIP:
        return fail("the file is bigger than 64 MB or can't be read")
    try:
        zf = zipfile.ZipFile(zip_path)
    except (zipfile.BadZipFile, OSError):
        return fail("this is not a zip file")
    infos = [i for i in zf.infolist() if not i.filename.endswith("/")]
    for i in infos:
        if i.flag_bits & 1:
            return fail("encrypted zips are not supported")
        if (i.create_system == 3) and ((i.external_attr >> 16) & 0xF000) == 0xA000:
            return fail("the zip contains a symbolic link (%s)" % i.filename)
    if not infos:
        return fail("the zip is empty")

    items, junk, unsafe = [], 0, 0
    for i in infos:
        n = i.filename.replace("\\", "/")
        while n.startswith("./"):
            n = n[2:]
        n = n.lstrip("/")
        if not n or n.endswith("/"):
            continue
        parts = n.split("/")
        if any(p == "" or p == ".." for p in parts):
            unsafe += 1; continue
        if any(p[0] == "." or p in ("__MACOSX", "Thumbs.db", "desktop.ini") for p in parts):
            junk += 1; continue
        items.append((n, i))
    if unsafe: notes.append("%d file(s) with unsafe paths (..) were left out" % unsafe)
    if junk: notes.append("%d hidden or system file(s) (.git, __MACOSX, .DS_Store...) were left out" % junk)
    if not items:
        return fail("the zip holds nothing usable")

    def dir_of(n): return n[: n.rfind("/") + 1]
    def base_of(n): return n[n.rfind("/") + 1:]
    def depth(d): return d.count("/")

    root, root_found, have_mcmeta = "", False, False
    k = kind
    best, best_dirs = 99, set()
    for n, _ in items:
        b = base_of(n)
        if b not in ("mod.conf", "pack.conf", "game.conf"):
            continue
        d = dir_of(n); dep = depth(d)
        if dep > 3: continue
        if kind and CONF[kind] != b: continue
        if dep < best: best, best_dirs = dep, set()
        if dep == best: best_dirs.add(d)
    if len(best_dirs) > 1:
        return fail("this zip holds several packages (%d config files side by side); convert them one at a time" % len(best_dirs))
    if best_dirs:
        root = next(iter(best_dirs)); root_found = True
        names = {n for n, _ in items}
        if root + "mod.conf" in names: k = "mod"
        if root + "pack.conf" in names: k = "texturepack"
        if root + "game.conf" in names: k = "game"

    def shallowest(base):
        bd, bestd, found = 99, "", False
        for n, _ in items:
            if base_of(n) != base: continue
            d = dir_of(n); dep = depth(d)
            if dep <= 2 and dep < bd: bd, bestd, found = dep, d, True
        return found, bestd

    if not root_found and kind in ("", "texturepack"):
        f, d = shallowest("pack.mcmeta")
        if f: root, root_found, have_mcmeta, k = d, True, True, "texturepack"
    if not root_found and kind in ("", "mod"):
        f, d = shallowest("init.lua")
        if f: root, root_found, k = d, True, "mod"
    if not root_found:
        any_lua = any(n.lower().endswith(".lua") for n, _ in items)
        any_png = any(n.lower().endswith(".png") for n, _ in items)
        if not k:
            if any_png and not any_lua: k = "texturepack"
            else: return fail("can't tell what this zip is (no mod.conf, pack.conf, game.conf, pack.mcmeta or init.lua); choose mod, texture pack or game")
        tops = {n[: n.index("/") + 1] if "/" in n else "" for n, _ in items}
        root = next(iter(tops)) if len(tops) == 1 and next(iter(tops)) != "" else ""
    if kind and k != kind:
        return fail("this zip is not a %s" % kind)
    if k == "texturepack" and not have_mcmeta:
        f, d = shallowest("pack.mcmeta")
        if f and d == root: have_mcmeta = True

    # the id
    if id and not valid_id(id):
        return fail("'%s' is not a valid id (lower case letters, digits and _, 2-32, starting with a letter)" % id)
    if not id:
        src = root
        if src:
            src = src[:-1]; src = src[src.rfind("/") + 1:]
        id = id_from_name(src) or id_from_name(os.path.splitext(os.path.basename(zip_path))[0])
        if not id: id = {"texturepack": "my_pack", "game": "my_game"}.get(k, "my_mod")
        if id in RESERVED:
            notes.append("'%s' is a name the game uses itself: it became '%s_content'" % (id, id)); id += "_content"
        id = id[:32]
    elif id in RESERVED:
        return fail("'%s' is a name the game uses itself" % id)

    conf_name = CONF[k]
    out, seen = [], set()
    dropped, outside, renamed, too_big, dupes, lua_dropped, bad_name, total = {}, 0, 0, 0, 0, 0, 0, 0
    conf_text, mcmeta_text = "", ""
    for n, info in items:
        if not n.startswith(root):
            outside += 1; continue
        rel = n[len(root):]
        if rel == "pack.mcmeta":
            try: mcmeta_text = zf.read(info).decode("utf-8", "replace")
            except Exception: pass
            continue
        if rel in ("mod.conf", "pack.conf", "game.conf"):
            if rel != conf_name: continue
            try: conf_text = zf.read(info).decode("utf-8", "replace")
            except Exception as e: return fail(str(e))
            continue
        fixed = "".join(c if re.fullmatch(r"[A-Za-z0-9_.\-/]", c) else "_" for c in rel)
        if fixed != rel: renamed += 1
        full = id + "/" + fixed
        if not plain_path(full):
            bad_name += 1; continue
        if not allowed_type(fixed):
            ext = ("." + fixed.rsplit(".", 1)[1].lower()) if "." in fixed else "(none)"
            dropped[ext] = dropped.get(ext, 0) + 1; continue
        if k == "texturepack" and fixed.lower().endswith(".lua"):
            lua_dropped += 1; continue
        if info.file_size > MAX_FILE:
            too_big += 1; continue
        if full.lower() in seen:
            dupes += 1; continue
        seen.add(full.lower())
        total += info.file_size
        if total > MAX_TOTAL: return fail("the content is bigger than 96 MB")
        if len(out) >= MAX_FILES: return fail("more than %d files" % MAX_FILES)
        try: data = zf.read(info)
        except Exception as e: return fail(str(e))
        out.append((full, data))
    if outside:
        notes.append("%d file(s) outside the %s folder were left out" % (outside, "package" if not root else "'%s'" % root[:-1]))
    if dropped:
        keys = sorted(dropped)
        notes.append("%d file(s) of types a package may not hold were left out (%s%s)" % (sum(dropped.values()), " ".join(keys[:6]), " ..." if len(keys) > 6 else ""))
    if lua_dropped: notes.append("%d Lua file(s) were left out: a texture pack holds pictures and settings, not code" % lua_dropped)
    if renamed: notes.append("%d file name(s) had odd characters, now '_' (a file the mod loads by its old name needs the new one)" % renamed)
    if bad_name: notes.append("%d file(s) with names that can't be used were left out" % bad_name)
    if too_big: notes.append("%d file(s) over 16 MB were left out" % too_big)
    if dupes: notes.append("%d file(s) whose names differ only by upper/lower case were left out" % dupes)
    if not out:
        return fail("nothing is left after leaving out what a package may not hold")

    have = parse_conf(conf_text)
    setl = []

    def fill(key, forced, fallback, why):
        if forced:
            setl.append((key, forced)); return
        if have.get(key):
            return
        setl.append((key, fallback))
        if why: notes.append("%s was not given: set to '%s' (%s)" % (key, fallback, why))

    if not version and have.get("version") and not valid_version(have["version"]):
        m = re.match(r"[0-9]+(?:\.[0-9]+)*", have["version"])
        v = m.group(0) if m else "1.0.0"
        notes.append("version '%s' is not numbers and dots: now '%s'" % (have["version"], v))
        have["version"] = v; setl.append(("version", v))
    mc = mcmeta_description(mcmeta_text) if have_mcmeta else ""
    fill("title", title, _pretty(id), "" if not conf_text else "from the folder name")
    fill("version", version, "1.0.0", "edit it in " + conf_name)
    fill("author", author, "Unknown", "edit it in " + conf_name)
    fill("license", license, "Unknown", "ask the author; edit it in " + conf_name)
    if description: setl.append(("description", description))
    elif not have.get("description") and mc: setl.append(("description", mc))
    if not conf_text:
        conf = "# %s made by the zip converter: please check these lines\n" % conf_name
        notes.append("%s was missing: a new one was written; please check it" % conf_name)
    else:
        conf = conf_text if conf_text.endswith("\n") else conf_text + "\n"
    out.append((id + "/" + conf_name, merge_conf(conf, setl).encode("utf-8")))
    if k == "texturepack" and have_mcmeta:
        notes.append("a Minecraft-style resource pack: its pictures are kept as they are, in the folders they came in; they only show where BlockSmith looks for them")

    out.sort(key=lambda t: t[0])
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, id + ".bsmod")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as w:
        for name, data in out:
            zi = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_STORED
            w.writestr(zi, data)
    problems = check(path, k)
    if problems:
        os.remove(path)
        return fail("the package that was made is not valid: " + problems[0])
    return (True, k, id, path, notes, "")


def check(path, kind):
    """A short version of the game's own check: names, types, config keys."""
    with zipfile.ZipFile(path) as z:
        names = [i.filename for i in z.infolist()]
        tops = {n.split("/")[0] for n in names}
        if len(tops) != 1: return ["a package holds one folder"]
        i = next(iter(tops))
        if not valid_id(i) or i in RESERVED: return ["bad id " + i]
        for n in names:
            if not plain_path(n) or not allowed_type(n): return ["file not allowed: " + n]
        c = [n for n in names if n in (i + "/mod.conf", i + "/pack.conf", i + "/game.conf")]
        if len(c) != 1: return ["needs exactly one config file"]
        kv = parse_conf(z.read(c[0]).decode("utf-8", "replace"))
        for key in ("title", "author", "license", "version"):
            if not kv.get(key): return [c[0] + " needs a " + key]
        if not valid_version(kv["version"]): return ["version must be numbers and dots"]
        if kind == "texturepack" and any(n.lower().endswith(".lua") for n in names): return ["a texture pack holds no Lua"]
    return []


def main(argv=None):
    ap = argparse.ArgumentParser(description="Turn a .zip into a BlockSmith package (.bsmod).")
    ap.add_argument("zip")
    ap.add_argument("-o", "--out", help="folder for the .bsmod (default: next to the zip)")
    ap.add_argument("--kind", choices=["mod", "texturepack", "game"], default="")
    for f in ("id", "title", "author", "version", "license", "description"):
        ap.add_argument("--" + f, default="")
    a = ap.parse_args(argv)
    out_dir = a.out or os.path.dirname(os.path.abspath(a.zip))
    ok, kind, id, path, notes, err = convert(a.zip, out_dir, a.kind, a.id, a.title, a.author, a.version, a.license, a.description)
    for n in notes:
        print("NOTE " + n)
    if not ok:
        print("ERROR " + err)
        return 1
    print("OK %s %s %s" % (kind, id, path))
    return 0


if __name__ == "__main__":
    sys.exit(main())
