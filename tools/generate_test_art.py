#!/usr/bin/env python3
"""Draws the two placeholder pictures of the encyclopaedia's assembly desk.

    tools/generate_test_art.py            # writes them into assets/encyclopaedia/

- `test_page.jpg`: an abstract picture that pages are cut from, busy enough that every
  fragment can be told from the others and placed against its neighbours: a hue field that
  drifts across the whole picture, bands, rings, discs and lines, each region its own mix.
- `test_backdrop.png`: a quiet lattice drawn behind the desk.

Both are generated here, from a fixed seed, so they owe nothing to anyone: they stand in until
the species' illustrations exist. Needs Python 3 and Pillow. The pictures are content
(LAL-1.3); this script is code.
"""

import colorsys
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "assets" / "encyclopaedia"
SEED = 20261208


def hsv(h: float, s: float, v: float, a: int = 255) -> tuple:
    r, g, b = colorsys.hsv_to_rgb(h % 1.0, s, v)
    return (int(r * 255), int(g * 255), int(b * 255), a)


def page(size: int = 1200) -> Image.Image:
    rng = random.Random(SEED)
    # A hue field: the hue turns slowly across the picture, the value with it, so that where a
    # fragment comes from shows in its colour before any shape does.
    small = 120
    field = Image.new("RGB", (small, small))
    for y in range(small):
        for x in range(small):
            u, v = x / small, y / small
            h = 0.55 + 0.45 * u + 0.25 * math.sin(v * 5.0 + u * 2.0)
            s = 0.45 + 0.25 * math.sin(u * 7.0 - v * 3.0)
            val = 0.55 + 0.25 * math.cos(v * 4.0 + 1.3)
            field.putpixel((x, y), hsv(h, s, val)[:3])
    img = field.resize((size, size), Image.BICUBIC).convert("RGBA")

    layer = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(layer)
    # Broad diagonal bands.
    for i in range(9):
        offset = rng.uniform(-size, size)
        width = rng.uniform(25, 90)
        colour = hsv(rng.random(), 0.6, 0.9, 90)
        draw.polygon(
            [(offset, 0), (offset + width, 0), (offset + width + size, size), (offset + size, size)],
            fill=colour,
        )
    # Rings of concentric circles.
    for _ in range(14):
        cx, cy = rng.uniform(0, size), rng.uniform(0, size)
        hue = rng.random()
        for k in range(rng.randint(3, 7)):
            r = 18 + k * rng.uniform(14, 26)
            draw.ellipse(
                (cx - r, cy - r, cx + r, cy + r), outline=hsv(hue + k * 0.07, 0.8, 1.0, 220), width=6
            )
    # Solid discs with a dark rim.
    for _ in range(60):
        cx, cy = rng.uniform(0, size), rng.uniform(0, size)
        r = rng.uniform(10, 55)
        draw.ellipse(
            (cx - r, cy - r, cx + r, cy + r),
            fill=hsv(rng.random(), 0.75, rng.uniform(0.6, 1.0), 230),
            outline=(20, 16, 30, 255),
            width=3,
        )
    # Triangles and squares, turned at random.
    for _ in range(45):
        cx, cy = rng.uniform(0, size), rng.uniform(0, size)
        r = rng.uniform(15, 45)
        sides = rng.choice([3, 4, 5, 6])
        turn = rng.uniform(0, math.tau)
        points = [
            (cx + r * math.cos(turn + i * math.tau / sides), cy + r * math.sin(turn + i * math.tau / sides))
            for i in range(sides)
        ]
        draw.polygon(points, fill=hsv(rng.random(), 0.5, 0.95, 210), outline=(250, 245, 235, 255))
    # Winding lines across the whole picture, so that neighbours continue each other.
    for _ in range(10):
        x, y = rng.uniform(0, size), rng.uniform(0, size)
        heading = rng.uniform(0, math.tau)
        colour = hsv(rng.random(), 0.9, 0.35, 255)
        points = [(x, y)]
        for _ in range(160):
            heading += rng.uniform(-0.25, 0.25)
            x += 12 * math.cos(heading)
            y += 12 * math.sin(heading)
            points.append((x, y))
        draw.line(points, fill=colour, width=7, joint="curve")
    img = Image.alpha_composite(img, layer)
    # Speckles, finer than any shape: texture to match edges by.
    dots = Image.new("RGBA", (size, size))
    dd = ImageDraw.Draw(dots)
    for _ in range(5000):
        x, y = rng.uniform(0, size), rng.uniform(0, size)
        r = rng.uniform(1, 3)
        shade = rng.choice([(255, 255, 255, 110), (0, 0, 0, 110)])
        dd.ellipse((x - r, y - r, x + r, y + r), fill=shade)
    img = Image.alpha_composite(img, dots)
    return img.convert("RGB").filter(ImageFilter.SMOOTH)


def backdrop(width: int = 1380, height: int = 920) -> Image.Image:
    rng = random.Random(SEED + 1)
    img = Image.new("RGB", (width, height), (34, 38, 52))
    draw = ImageDraw.Draw(img)
    # An isometric lattice of lozenges, each a slightly different shade.
    w, h = 92, 52
    for row in range(-1, height // (h // 2) + 2):
        for col in range(-1, width // w + 2):
            cx = col * w + (w // 2 if row % 2 else 0)
            cy = row * (h // 2)
            shade = rng.uniform(0.85, 1.15)
            hue = 0.62 + rng.uniform(-0.04, 0.04)
            r, g, b, _ = hsv(hue, 0.3, 0.24 * shade)
            draw.polygon(
                [(cx, cy - h // 2), (cx + w // 2, cy), (cx, cy + h // 2), (cx - w // 2, cy)],
                fill=(r, g, b),
                outline=(58, 64, 84),
            )
    # A few raised blocks, so that the eye has something to rest on.
    for _ in range(18):
        cx, cy = rng.uniform(0, width), rng.uniform(0, height)
        top = hsv(0.58 + rng.uniform(-0.05, 0.08), 0.35, 0.42)[:3]
        left = tuple(int(c * 0.7) for c in top)
        right = tuple(int(c * 0.5) for c in top)
        lift = rng.choice([24, 40, 56])
        draw.polygon([(cx, cy - h // 2 - lift), (cx + w // 2, cy - lift), (cx, cy + h // 2 - lift), (cx - w // 2, cy - lift)], fill=top)
        draw.polygon([(cx - w // 2, cy - lift), (cx, cy + h // 2 - lift), (cx, cy + h // 2), (cx - w // 2, cy)], fill=left)
        draw.polygon([(cx + w // 2, cy - lift), (cx, cy + h // 2 - lift), (cx, cy + h // 2), (cx + w // 2, cy)], fill=right)
    return img


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    page().save(OUT / "test_page.jpg", quality=88)
    backdrop().save(OUT / "test_backdrop.png", optimize=True)
    print(f"written to {OUT}")


if __name__ == "__main__":
    main()
