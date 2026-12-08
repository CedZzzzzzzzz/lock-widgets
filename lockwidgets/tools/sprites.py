"""Placeholder sprite pack for Nyx, following the sprite pack format in pets/<id>/<id>.json.

32x32 frames, transparent PNG strips, facing right, feet on the anchor (16, 31).
Drawn as a 16x16 pixel map at 2x so it stays crisp. No overlays baked in.
"""
import json, os, sys
from PIL import Image

OUT = sys.argv[1] if len(sys.argv) > 1 else 'pets/nyx'
os.makedirs(OUT, exist_ok=True)
os.makedirs(os.path.join(OUT, 'preview'), exist_ok=True)

PAL = {
    'k': (11, 11, 15, 255),     # outline
    'o': (42, 38, 56, 255),     # body
    'w': (58, 52, 80, 255),     # belly
    'e': (201, 184, 255, 255),  # eyes
    'm': (139, 119, 191, 255),  # crescent mark + tail tip
    'l': (90, 72, 140, 255),    # special shimmer body
}

# Facing LEFT as authored; mirrored below so the final art faces right.
BASE = [
    "..k........k....",
    ".kok......kok...",
    ".kook....kook...",
    ".kooookkkooook..",
    "kooooommoooook.m",
    "kooeeomooeeook.k",
    "kooeeooooeeook.k",
    "koooooowoooook.k",
    "kooooooooooookk.",
    ".kowwwwwwwwok...",
    ".kowwwwwwwwok...",
    ".kookkkkkkook...",
    ".kkk.....kkkk...",
]


def rows_replace(m, i, row):
    m = list(m)
    m[i] = row
    return m


def blink(m):
    m = rows_replace(m, 5, m[5].replace('e', 'o'))
    return rows_replace(m, 6, m[6].replace('e', 'k'))


def wide_eyes(m):
    m = rows_replace(m, 4, m[4][:3] + 'ee' + m[4][5:9] + 'ee' + m[4][11:])
    return m


def happy_eyes(m):
    m = rows_replace(m, 5, m[5].replace('e', 'k'))
    return rows_replace(m, 6, m[6].replace('e', 'o'))


WALK_A = rows_replace(BASE, 12, "..kkk....kkk....")
WALK_B = rows_replace(BASE, 12, ".kk.....kkk.....")
SIT = rows_replace(rows_replace(BASE, 11, ".kooooooooook..."), 12, ".kkkkkkkkkkkk...")
SLEEP = [".........." + "......"] * 3 + [
    "..k........k....",
    ".kook....kook...",
    "koooookkkoooook.",
    "kooooommooooook.",
    "kookkoooookkook.",
    "kooooooooooooook",
    ".kowwwwwwwwwwokm",
    ".kkkkkkkkkkkkkk.",
]
SLEEP = SLEEP[-13:]
SLEEP_BREATH = rows_replace(SLEEP, 10, "kowwwwwwwwwwwwok")


def tail_flick(m):
    m = rows_replace(m, 4, m[4][:15] + '.')
    m = rows_replace(m, 3, m[3][:15] + 'm')
    return m


def recolor(m, frm, to):
    return [r.replace(frm, to) for r in m]


def render(m, dy=0, flip_v=False, rotate=0):
    """Map -> 32x32 RGBA, mirrored to face right, feet on row 31."""
    cell = Image.new('RGBA', (16, 16), (0, 0, 0, 0))
    top = 16 - len(m) + dy
    for y, row in enumerate(m):
        for x, ch in enumerate(row):
            if ch in PAL and 0 <= top + y < 16:
                cell.putpixel((15 - x, top + y), PAL[ch])  # mirror: face right
    if flip_v:
        cell = cell.transpose(Image.FLIP_TOP_BOTTOM)
    if rotate:
        cell = cell.rotate(rotate, expand=False)
    return cell.resize((32, 32), Image.NEAREST)


STATES = {
    'idle':    ([render(BASE), render(BASE), render(blink(BASE)), render(BASE)], 160, True),
    'walk':    ([render(WALK_A), render(BASE), render(WALK_B), render(WALK_A, -1), render(BASE), render(WALK_B)], 120, True),
    'sit':     ([render(SIT), render(blink(SIT))], 400, True),
    'sleep':   ([render(SLEEP), render(SLEEP), render(SLEEP_BREATH), render(SLEEP_BREATH)], 250, True),
    'play':    ([render(BASE), render(WALK_A, -1), render(tail_flick(WALK_B), -2), render(WALK_A, -1), render(BASE), render(tail_flick(BASE))], 120, True),
    'react':   ([render(BASE), render(wide_eyes(BASE), -1), render(wide_eyes(BASE))], 120, False),
    'happy':   ([render(happy_eyes(BASE)), render(happy_eyes(tail_flick(BASE)), -1), render(happy_eyes(BASE))], 120, False),
    'climb':   ([render(WALK_A, rotate=90), render(BASE, rotate=90), render(WALK_B, rotate=90), render(BASE, rotate=90)], 140, True),
    'hang':    ([render(BASE, flip_v=True), render(blink(BASE), flip_v=True)], 300, True),
    'special': ([render(recolor(BASE, 'o', 'l') if i in (2, 3, 4, 5) else BASE, -1 if i in (3, 4) else 0) for i in range(8)], 100, False),
}

config = {
    "id": "nyx",
    "name": "Nyx",
    "type": "cat",
    "frame_size": [32, 32],
    "anchor": [16, 31],
    "facing": "right",
    "placeholder": True,
    "palette": ['#%02X%02X%02X' % c[:3] for c in PAL.values()],
    "states": {},
    "lockscreen_pose": {"walk": 2, "special": 4},
    "overlay_offset": {"bubble": [22, -6], "mark": [26, -2]},
}

for name, (frames, dur, loop) in STATES.items():
    strip = Image.new('RGBA', (32 * len(frames), 32), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        strip.paste(f, (32 * i, 0))
    fn = f'nyx_{name}.png'
    strip.save(os.path.join(OUT, fn))
    config['states'][name] = {"file": fn, "frames": len(frames), "duration_ms": dur, "loop": loop}
    # GIF preview at 4x on a mid-grey background
    gif = [Image.alpha_composite(Image.new('RGBA', (32, 32), (128, 128, 136, 255)), f).resize((128, 128), Image.NEAREST).convert('P', palette=Image.ADAPTIVE)
           for f in frames]
    gif[0].save(os.path.join(OUT, 'preview', f'nyx_{name}.gif'), save_all=True, append_images=gif[1:], duration=dur, loop=0)

with open(os.path.join(OUT, 'nyx.json'), 'w') as f:
    json.dump(config, f, indent=2)

# contact sheet for checking
rows = list(STATES.items())
sheet = Image.new('RGBA', (8 * 32 * 4 + 16, len(rows) * 32 * 4 + 16), (128, 128, 136, 255))
for r, (name, (frames, _, _)) in enumerate(rows):
    for i, f in enumerate(frames):
        sheet.alpha_composite(f.resize((128, 128), Image.NEAREST), (8 + i * 128, 8 + r * 128))
sheet.save(os.path.join(OUT, 'preview', 'nyx_sheet.png'))
print('ok', len(rows), 'states')
