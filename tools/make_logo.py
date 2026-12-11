"""Draws the project logo (.github/logo.png, 400x400) for CurseForge and GitHub.

A white loot table on a dark blue tile, its rows an item square in each quality's colour and a
line, with a gold badge holding a map pin: a dungeon's loot, on its map. Run from the repository
root with Pillow installed:
    python3 tools/make_logo.py
"""

import os
import sys

from PIL import Image, ImageDraw

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
S = 2048  # drawing size; scaled down at the end for smooth edges

GOLD = (230, 184, 92, 255)
WHITE = (245, 247, 250, 255)
DARK = (14, 22, 36, 255)
LINE = (196, 204, 216, 255)
QUALITIES = [(163, 53, 238, 255), (0, 112, 221, 255), (30, 255, 0, 255), (255, 128, 0, 255)]


def box(x0, y0, x1, y1):
    return [x0 * S, y0 * S, x1 * S, y1 * S]


def tile():
    # A rounded tile with a vertical gradient, drawn as stripes clipped by a mask.
    grad = Image.new("RGBA", (S, S))
    gd = ImageDraw.Draw(grad)
    top, bottom = (36, 58, 92), (12, 18, 32)
    for y in range(S):
        t = y / (S - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        gd.line([(0, y), (S, y)], fill=color)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.2), fill=255)
    return grad, mask


def table(draw):
    # The sheet, and four rows: an item square of a quality's colour, and its name as a line.
    draw.rounded_rectangle(box(0.14, 0.14, 0.70, 0.80), radius=int(S * 0.05), fill=WHITE)
    for i, color in enumerate(QUALITIES):
        y = 0.21 + i * 0.145
        draw.rounded_rectangle(box(0.20, y, 0.30, y + 0.10), radius=int(S * 0.018), fill=color)
        draw.rounded_rectangle(box(0.35, y + 0.025, 0.64 - (i % 2) * 0.08, y + 0.075), radius=int(S * 0.025), fill=LINE)


def badge(draw):
    # A gold disc with a dark ring, a white map pin in it.
    cx, cy, r = 0.72, 0.72, 0.21
    draw.ellipse(box(cx - r - 0.025, cy - r - 0.025, cx + r + 0.025, cy + r + 0.025), fill=DARK)
    draw.ellipse(box(cx - r, cy - r, cx + r, cy + r), fill=GOLD)
    # the pin: a circle on top of a triangle pointing down
    pr = 0.085
    py = cy - 0.045
    draw.polygon([(S * (cx - pr * 0.86), S * (py + pr * 0.5)), (S * (cx + pr * 0.86), S * (py + pr * 0.5)), (S * cx, S * (cy + 0.13))], fill=WHITE)
    draw.ellipse(box(cx - pr, py - pr, cx + pr, py + pr), fill=WHITE)
    hole = 0.035
    draw.ellipse(box(cx - hole, py - hole, cx + hole, py + hole), fill=GOLD)


def render():
    grad, mask = tile()
    image = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    image.paste(grad, (0, 0), mask)
    draw = ImageDraw.Draw(image)
    table(draw)
    badge(draw)
    return image


def main():
    image = render()
    os.makedirs(os.path.join(ROOT, ".github"), exist_ok=True)
    image.resize((400, 400), Image.LANCZOS).save(os.path.join(ROOT, ".github", "logo.png"), optimize=True)


if __name__ == "__main__":
    main()
