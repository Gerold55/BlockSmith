#!/usr/bin/env python3
# v67: steadier frame limiter (sleep most of the wait, spin the last 1.5 ms). Run from the repo root.
import re, sys, os, shutil
p = os.path.join("source", "GraphicsOptions.h")
if not os.path.isfile(p): sys.exit("ANCHOR PROBLEM: run this from the repo root (source/GraphicsOptions.h not found)")
b = open(p, "rb").read().decode("utf-8")
if "v67 precise limiter" in b: sys.exit("already applied")
old = re.compile(r"([ \t]*)if \(now < next\) std::this_thread::sleep_for\(next - now\);(\r*\n)")
m = old.search(b)
if not m: sys.exit("ANCHOR PROBLEM: limiter line not found, nothing changed")
nl = m.group(2); ind = m.group(1)
new = nl.join([
 ind + "// v67 precise limiter: sleep_for on Windows can overshoot by a few ms, which shows up as fps jitter.",
 ind + "// Sleep until 1.5 ms before the target, then yield-spin the rest.",
 ind + "if (now < next) {",
 ind + "    const auto spinFrom = next - std::chrono::microseconds(1500);",
 ind + "    if (now < spinFrom) std::this_thread::sleep_for(spinFrom - now);",
 ind + "    while (clock::now() < next) std::this_thread::yield();",
 ind + "}"]) + nl
shutil.copy(p, p + ".bak_v67")
open(p, "wb").write((b[:m.start()] + new + b[m.end():]).encode("utf-8"))
print("v67 applied: source/GraphicsOptions.h (backup .bak_v67). Rebuild.")
