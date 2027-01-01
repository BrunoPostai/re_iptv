"""Generates the neutral placeholder artwork used by the player.

These assets are intentionally generic (an R with a play mark in its bowl, plus a
stylised dotted world map) so that the repository does not ship anybody else's artwork.
Replace the files in `app/assets/branding/` with your own — or point
`app_config.json` at absolute file paths — to personalise the build.

Usage:
    python tools/make_branding.py
"""

from __future__ import annotations

import math
import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app", "assets", "branding")

# The mark's two colours: the Plum theme's accent, and the plum it sits on.
PLATE = (239, 111, 146)
MARK = (43, 29, 54)

# The same mark for the other themes, as (plate, mark).
THEME_LOGOS = {
    "main": ((44, 111, 187), (255, 255, 255)),
    "honor": ((224, 168, 60), (36, 26, 8)),
    "black": ((16, 22, 32), (110, 160, 214)),
}

# Pillow draws shapes without antialiasing, so they are drawn large and reduced.
SUPERSAMPLE = 8

# Rough landmass ellipses (cx, cy, rx, ry) in normalised 2:1 map space.
LAND = [
    (0.20, 0.28, 0.085, 0.10),
    (0.155, 0.19, 0.06, 0.05),
    (0.255, 0.45, 0.028, 0.05),
    (0.315, 0.63, 0.048, 0.115),
    (0.50, 0.27, 0.05, 0.055),
    (0.53, 0.56, 0.068, 0.135),
    (0.585, 0.30, 0.075, 0.10),
    (0.72, 0.30, 0.115, 0.105),
    (0.675, 0.50, 0.038, 0.062),
    (0.79, 0.47, 0.045, 0.05),
    (0.845, 0.72, 0.055, 0.055),
]


def _lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def _radial_gradient(size, inner, outer, center=(0.5, 0.5), radius=1.0):
    width, height = size
    image = Image.new("RGB", size, outer)
    draw = ImageDraw.Draw(image)
    steps = 220
    cx, cy = center[0] * width, center[1] * height
    max_dist = math.hypot(width, height) * radius
    for step in range(steps, 0, -1):
        t = step / steps
        colour = _lerp(inner, outer, t)
        rx = max_dist * t
        ry = max_dist * t * 0.62
        draw.ellipse(
            [cx - rx, cy - ry, cx + rx, cy + ry],
            fill=colour,
        )
    return image.filter(ImageFilter.GaussianBlur(6))


def _inside_land(x: float, y: float) -> bool:
    for cx, cy, rx, ry in LAND:
        if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
            return True
    return False


def _world_map(size, dot_colour, spacing=15, radius=1.9, alpha=110):
    width, height = size
    # Fit the 2:1 map across the middle 92% of the canvas.
    map_w = width * 0.98
    map_h = map_w / 2.0
    origin_x = (width - map_w) / 2.0
    origin_y = (height - map_h) / 2.0
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    rows = int(map_h // spacing) + 1
    cols = int(map_w // spacing) + 1
    for row in range(rows):
        for col in range(cols):
            nx = col / cols
            ny = row / rows
            if not _inside_land(nx, ny):
                continue
            # Fade the dots towards the edges of the map.
            edge = min(nx, 1 - nx, ny, 1 - ny)
            fade = max(0.0, min(1.0, edge * 6.0))
            if fade <= 0:
                continue
            x = origin_x + col * spacing + (spacing / 2 if row % 2 else 0)
            y = origin_y + row * spacing
            a = int(alpha * fade)
            draw.ellipse(
                [x - radius, y - radius, x + radius, y + radius],
                fill=(*dot_colour, a),
            )
    return layer


def make_background(path, inner, outer, dots, spacing=15, alpha=110, dot_colour=None):
    size = (1920, 1080)
    base = _radial_gradient(size, inner, outer, center=(0.42, 0.28), radius=0.95)
    base = base.convert("RGBA")
    if dots:
        base = Image.alpha_composite(base, _world_map(size, dot_colour or dots, spacing=spacing, alpha=alpha))
    # Vignette
    vignette = Image.new("L", size, 0)
    vdraw = ImageDraw.Draw(vignette)
    vdraw.ellipse([-size[0] * 0.25, -size[1] * 0.35, size[0] * 1.25, size[1] * 1.35], fill=255)
    vignette = vignette.filter(ImageFilter.GaussianBlur(180))
    dark = Image.new("RGBA", size, (0, 0, 0, 255))
    base = Image.composite(base, Image.alpha_composite(base, dark), vignette)
    base.convert("RGB").save(path, "JPEG", quality=88, optimize=True)
    print("wrote", path)


def mark_scale(size):
    """How much to enlarge the mark on a plate of [size] pixels.

    In the taskbar the margin that looks right on a large icon costs pixels the
    letter needs, so the mark grows into it.
    """
    if size <= 24:
        return 1.38
    return 1.25 if size <= 48 else 1.12


def _rounded_polygon(draw, points, radius, fill):
    """A polygon whose corners are rounded outwards by [radius] pixels."""
    draw.polygon(points, fill=fill)
    for (x0, y0), (x1, y1) in zip(points, points[1:] + points[:1]):
        length = math.hypot(x1 - x0, y1 - y0)
        nx, ny = (y1 - y0) / length * radius, (x0 - x1) / length * radius
        draw.polygon(
            [(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)],
            fill=fill,
        )
        draw.ellipse([x0 - radius, y0 - radius, x0 + radius, y0 + radius], fill=fill)


def mark_mask(size, scale=1.0):
    """The mark as an antialiased mask: an R whose bowl is a play button.

    The play button is a hole rather than a second colour, so the one shape also
    serves as the themed icon of Android 13 and later.
    """
    big = size * SUPERSAMPLE
    mask = Image.new("L", (big, big), 0)
    draw = ImageDraw.Draw(mask)

    def at(x, y):
        # The letter spans 0.290-0.745 by 0.240-0.770; centre it on the plate.
        return (
            (0.5 + (x - 0.5175) * scale) * big,
            (0.5 + (y - 0.505) * scale) * big,
        )

    def block(x0, y0, x1, y1, radius):
        draw.rounded_rectangle([at(x0, y0), at(x1, y1)], radius=radius * scale * big, fill=255)

    block(0.29, 0.24, 0.72, 0.60, 0.18)  # bowl
    block(0.29, 0.24, 0.50, 0.60, 0.045)  # its square left side
    block(0.29, 0.24, 0.43, 0.77, 0.045)  # stem
    draw.polygon([at(0.47, 0.56), at(0.625, 0.56), at(0.745, 0.77), at(0.585, 0.77)], fill=255)
    _rounded_polygon(
        draw,
        [at(0.465, 0.353), at(0.465, 0.487), at(0.580, 0.420)],
        0.022 * scale * big,
        0,
    )
    return mask.resize((size, size), Image.LANCZOS)


def plate_mask(size, pad=0.0, radius=0.22):
    """A rounded square, antialiased. [pad] and [radius] are fractions of [size]."""
    big = size * SUPERSAMPLE
    mask = Image.new("L", (big, big), 0)
    inset = pad * big
    ImageDraw.Draw(mask).rounded_rectangle(
        [inset, inset, big - 1 - inset, big - 1 - inset], radius=radius * big, fill=255
    )
    return mask.resize((size, size), Image.LANCZOS)


def draw_icon(size, plate=PLATE, mark=MARK):
    """The mark on a full-bleed square plate, without transparency."""
    image = Image.new("RGB", (size, size), plate)
    image.paste(mark, (0, 0), mark_mask(size, mark_scale(size)))
    return image


def make_logo(path, size, plate=PLATE, mark=MARK):
    """The logo shown inside the app: the icon with rounded corners."""
    image = draw_icon(size, plate, mark).convert("RGBA")
    image.putalpha(plate_mask(size))
    image.save(path, "PNG", optimize=True)
    print("wrote", path)


def main():
    os.makedirs(OUT, exist_ok=True)

    make_background(
        os.path.join(OUT, "bg_main.jpg"),
        inner=(18, 54, 96),
        outer=(4, 10, 20),
        dots=(120, 170, 220),
        spacing=15,
        alpha=125,
    )
    make_background(
        os.path.join(OUT, "bg_honor.jpg"),
        inner=(64, 46, 16),
        outer=(10, 8, 4),
        dots=(224, 168, 60),
        spacing=16,
        alpha=105,
    )
    make_background(
        os.path.join(OUT, "bg_black.jpg"),
        inner=(14, 16, 22),
        outer=(2, 3, 5),
        dots=(120, 170, 220),
        spacing=22,
        alpha=60,
    )

    make_logo(os.path.join(OUT, "logo.png"), 512)
    make_logo(os.path.join(OUT, "logo_small.png"), 128)
    for theme, colours in THEME_LOGOS.items():
        make_logo(os.path.join(OUT, f"logo_{theme}.png"), 512, *colours)
        make_logo(os.path.join(OUT, f"logo_{theme}_small.png"), 128, *colours)


if __name__ == "__main__":
    main()
