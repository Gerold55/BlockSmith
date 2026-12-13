#!/bin/bash
# Greedy meshing must not change the picture. Renders one fixed scene (same seed, camera and time of day) three times:
# greedy, greedy off (BS_NO_GREEDY=1), greedy again - the last pair is the noise floor (waving plants, water).
# Needs: a built client (pass its path), Xvfb, ImageMagick `import`, python3 with Pillow + numpy. Software GL is fine.
#   tests/render/greedy_equivalence.sh /path/to/BlockSmith
# Run from the game folder. It appends scene_probe.lua to mods/base/init.lua for the run and puts the file back after.
BIN=${1:?path to the BlockSmith binary}
NAME=$(basename "$BIN")
cp mods/base/init.lua /tmp/init_before_equiv.lua
cat tests/render/scene_probe.lua >> mods/base/init.lua
trap 'cp /tmp/init_before_equiv.lua mods/base/init.lua' EXIT
for cfg in "A BS_X=1" "B BS_NO_GREEDY=1" "C BS_X=1"; do set -- $cfg; n=$1; shift
  pkill -9 -x "$NAME"; pkill Xvfb; sleep 1
  (nohup Xvfb :97 -screen 0 1280x720x24 >/dev/null 2>&1 &); sleep 2; export DISPLAY=:97
  (env "$@" LIBGL_ALWAYS_SOFTWARE=1 MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 nohup "$BIN" > /tmp/equiv_$n.log 2>&1 &)
  for i in $(seq 1 150); do sleep 1; grep -aq "\[SHOT\] scene 1" /tmp/equiv_$n.log && { sleep 1; import -window root /tmp/equiv_$n.png; break; }; done
  pkill -9 -x "$NAME"; pkill Xvfb
done
python3 - <<'PY'
from PIL import Image
import numpy as np, sys
a, b, c = [np.asarray(Image.open(f'/tmp/equiv_{k}.png').convert('RGB')).astype(int) for k in "ABC"]
def diff(x, y):
    d = np.abs(x - y).max(axis=2); return (d > 8).mean() * 100, d.max()
noise, _ = diff(a, c); real, mx = diff(a, b)
print(f"noise floor (greedy vs greedy): {noise:.3f}% of pixels differ by more than 8")
print(f"greedy vs no-greedy          : {real:.3f}% of pixels differ by more than 8 (max {mx})")
ok = real < 0.25
print("PASS" if ok else "FAIL: greedy meshing changed the picture")
sys.exit(0 if ok else 1)
PY
