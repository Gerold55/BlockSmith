#!/usr/bin/env python3
"""Writes docs/guides/library_reference.md from the comment at the top of every lualib/*.lua file.

The libraries document themselves in their first comment block (what each call does, one line per call). This tool
collects those blocks so the book always matches the code. Run before build_modding.py:
    python3 docs/tools/gen_lib_reference.py
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent.parent
LIB = ROOT / "lualib"
OUT = ROOT / "docs" / "guides" / "library_reference.md"

def header(path):
    lines, out = path.read_text(encoding="utf-8", errors="replace").splitlines(), []
    for ln in lines:
        s = ln.rstrip()
        if s.startswith("--"):
            out.append(re.sub(r"^--+ ?", "", s))
        elif not s.strip() and not out:
            continue
        else:
            break
    while out and not out[-1].strip():
        out.pop()
    return out

def main():
    parts = ["# Library reference\n",
             "Every base library (`lualib/*.lua`) starts with a comment that lists its calls. This chapter is that comment, copied "
             "word for word by `docs/tools/gen_lib_reference.py`, so it cannot drift from the code. For the *why* and worked examples, "
             "read the chapter named in the contents; for every call of one library, read it here.\n"]
    n = 0
    for p in sorted(LIB.glob("*.lua")):
        h = header(p)
        if len(h) < 3:
            continue
        n += 1
        title = p.stem
        first = h[0].strip()
        parts.append(f"\n## `{title}`\n")
        if first:
            parts.append(f"*{first}*\n")
        body = "\n".join(h[1:] if first and len(h) > 1 else h)
        parts.append("```text\n" + body.replace("```", "'''") + "\n```\n")
        parts.append(f"Source: `lualib/{p.name}`.\n")
    OUT.write_text("\n".join(parts), encoding="utf-8")
    print(f"library_reference.md: {n} libraries, {len(OUT.read_text().splitlines())} lines")

main()
