#!/usr/bin/env python3
"""Draws the AidokuWatch app icon into the asset catalog.

Deterministic Pillow rendering (no model, no network): a manga page with
panel lines and a speech bubble, drawn at 4x and downsampled for clean edges.
The watch masks the square into a circle, so the motif stays centered.

Usage:
    python Tools/make_app_icon.py
"""

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "AidokuWatch", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")

SIZE = 1024
SCALE = 4
BG = (28, 28, 30)          # #1C1C1E
PAPER = (245, 245, 247)    # #F5F5F7
ACCENT = (92, 158, 250)    # #5C9EFA, matches AccentColor


def s(value):
    return int(round(value * SCALE))


def main():
    side = SIZE * SCALE
    canvas = Image.new("RGB", (side, side), BG)

    # --- Manga page, slightly tilted -------------------------------------
    page = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    draw = ImageDraw.Draw(page)
    cx, cy = s(470), s(470)
    half_w, half_h = s(200), s(250)
    box = (cx - half_w, cy - half_h, cx + half_w, cy + half_h)
    draw.rounded_rectangle(box, radius=s(44), fill=PAPER + (255,))
    draw.rounded_rectangle((box[0] + s(34), box[1] + s(34), box[2] - s(34), box[3] - s(34)),
                           radius=s(20), outline=BG + (255,), width=s(10))
    for index in range(1, 3):
        y = box[1] + s(34) + index * s(110)
        draw.line((box[0] + s(56), y, box[2] - s(56), y), fill=BG + (255,), width=s(12))
    page = page.rotate(-10, resample=Image.BICUBIC, center=(cx, cy))
    canvas.paste(page, (0, 0), page)

    # --- Speech bubble ---------------------------------------------------
    draw = ImageDraw.Draw(canvas)
    bx, by = s(690), s(700)
    half_bw, half_bh = s(130), s(90)
    draw.rounded_rectangle((bx - half_bw, by - half_bh, bx + half_bw, by + half_bh),
                           radius=half_bh, fill=ACCENT)
    draw.polygon([(bx - s(60), by + half_bh - s(10)),
                  (bx - s(112), by + half_bh + s(64)),
                  (bx + s(10), by + half_bh - s(6))], fill=ACCENT)
    for index in (-1, 0, 1):
        dx = bx + index * s(52)
        draw.ellipse((dx - s(12), by - s(12), dx + s(12), by + s(12)), fill=BG)

    # --- Downsample and save --------------------------------------------
    icon = canvas.resize((SIZE, SIZE), Image.LANCZOS)
    os.makedirs(os.path.dirname(DEST), exist_ok=True)
    icon.save(DEST, "PNG")
    print("wrote", os.path.relpath(DEST, ROOT), icon.size)


if __name__ == "__main__":
    main()
