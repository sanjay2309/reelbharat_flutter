"""Regenerate ReelBharat Android launcher + splash assets from one source logo.

Usage:  python tool/gen_android_icons.py <source-logo> [preview-out-dir]

Run from the Flutter project root. Rewrites ic_launcher / ic_launcher_round /
ic_launcher_foreground (mipmap-*) and splash_logo (drawable-*) at all 5 densities.

The source may have a solid black (or white) background around the mark; it is
keyed out by flood-filling inward from the border, so background enclosed *inside*
the mark is preserved. The mark is then trimmed and re-rendered at every density.
"""
import sys, os
from collections import deque
from PIL import Image, ImageDraw

import tempfile
SRC = sys.argv[1]
SP = sys.argv[2] if len(sys.argv) > 2 else tempfile.gettempdir()
RES = 'android/app/src/main/res'
DENS = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0}

# ── 1. load, key out the surrounding background, trim to the mark ──────────────
im = Image.open(SRC).convert('RGBA')

# Crop to the coloured logo mark first, so any wordmark text beside/below it
# (e.g. the iOS icon's "Bharat Reel") is excluded rather than keyed and kept.
_rgb = im.convert('RGB'); _p = _rgb.load()
_W, _H = im.size
_xs, _ys = [], []
for _y in range(0, _H, 2):
    for _x in range(0, _W, 2):
        r, g, b = _p[_x, _y]
        if max(r, g, b) - min(r, g, b) > 40:      # chromatic => part of the mark
            _xs.append(_x); _ys.append(_y)
if _xs:
    cx, cy = (min(_xs) + max(_xs)) / 2, (min(_ys) + max(_ys)) / 2
    half = max(max(_xs) - min(_xs), max(_ys) - min(_ys)) / 2 + 14
    im = im.crop((int(max(0, cx - half)), int(max(0, cy - half)),
                  int(min(_W, cx + half)), int(min(_H, cy + half))))
    print('cropped to mark:', im.size)

W, H = im.size
px = im.load()
corner = px[0, 0]
dark_bg = sum(corner[:3]) < 384          # decide black-bg vs white-bg from a corner
TOL = 60

def isbg(p):
    r, g, b, a = p
    if a == 0:
        return True
    return (max(r, g, b) <= TOL) if dark_bg else (min(r, g, b) >= 255 - TOL)

seen = bytearray(W * H)
q = deque()
for x in range(W):
    for y in (0, H - 1):
        if isbg(px[x, y]) and not seen[y * W + x]:
            seen[y * W + x] = 1; q.append((x, y))
for y in range(H):
    for x in (0, W - 1):
        if isbg(px[x, y]) and not seen[y * W + x]:
            seen[y * W + x] = 1; q.append((x, y))
while q:
    x, y = q.popleft()
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        nx, ny = x + dx, y + dy
        if 0 <= nx < W and 0 <= ny < H and not seen[ny * W + nx] and isbg(px[nx, ny]):
            seen[ny * W + nx] = 1; q.append((nx, ny))
for y in range(H):
    for x in range(W):
        if seen[y * W + x]:
            px[x, y] = (0, 0, 0, 0)

print(f'source {SRC} {im.size}  bg={"black" if dark_bg else "white"}  '
      f'keyed {sum(seen)/(W*H):.1%}')
mark = im.crop(im.getchannel('A').getbbox())
print('mark trimmed:', mark.size)
mark.save(f'{SP}/master_keyed.png')

# ── 2. render helper ──────────────────────────────────────────────────────────
def render(canvas_dp, mark_dp, scale, white_circle=False):
    """Mark centered on a square canvas; sizes in dp. Optional white disc behind."""
    canvas = int(round(canvas_dp * scale))
    target = int(round(mark_dp * scale))
    out = Image.new('RGBA', (canvas, canvas), (0, 0, 0, 0))
    if white_circle:
        ImageDraw.Draw(out).ellipse((0, 0, canvas - 1, canvas - 1), fill=(255, 255, 255, 255))
    w, h = mark.size
    k = target / max(w, h)
    m = mark.resize((max(1, round(w * k)), max(1, round(h * k))), Image.LANCZOS)
    out.alpha_composite(m, ((canvas - m.width) // 2, (canvas - m.height) // 2))
    return out

# canvas_dp, mark_dp, dir prefix, filename, white disc behind?
JOBS = [
    # Adaptive foreground: 108dp canvas, mark fills the 72dp guaranteed-visible
    # safe zone. White comes from the <background> layer, so this stays transparent.
    (108, 72, 'mipmap', 'ic_launcher_foreground.png', False),
    # Legacy icons (API < 26 only) — no adaptive layers there, so bake the white disc in.
    (48, 46, 'mipmap', 'ic_launcher.png', True),
    (48, 46, 'mipmap', 'ic_launcher_round.png', True),
    # Native launch splash logo — transparent, sits on the theme background.
    (140, 140, 'drawable', 'splash_logo.png', False),
]

for canvas_dp, mark_dp, prefix, name, disc in JOBS:
    for dens, scale in DENS.items():
        d = f'{RES}/{prefix}-{dens}'
        os.makedirs(d, exist_ok=True)
        img = render(canvas_dp, mark_dp, scale, disc)
        img.save(f'{d}/{name}', optimize=True)
    print(f'  {prefix}-*/{name}')
print('done')
